import { useCallback, useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import type { Session } from '@supabase/supabase-js'
import { supabase } from '../lib/supabase'
import { resolverEstado, type EstadoAuth, type MotivoSinAcceso, type NivelAal, type Perfil } from './estado'
import { MENSAJES, mensajeAuth } from './errores'
import { Contexto, type AvisoLogin, type ContextoAuth } from './contexto'
import {
  CLAVE_ACTIVIDAD,
  actividadMasReciente,
  debeCerrarPorInactividad,
  debeEnviarLatido,
  describirNavegador,
  leerResultadoSesion,
  mensajeOtraSesion,
  type ResultadoSesion,
} from './sesionUnica'

/**
 * Sesión de HU-01 (diagrama 05 del EV2: «Custom Hook» useAuth).
 * Supabase Auth guarda la sesión; aquí solo se lee el perfil y el nivel AAL
 * para decidir qué pantalla mostrar.
 */

type FilaPerfil = {
  id: string
  nombre: string
  correo: string
  rol: Perfil['rol']
  activo: boolean
  consentimiento_en: string | null
  corredor: { id: number; razon_social: string } | null
}

async function leerPerfil(uid: string): Promise<Perfil | null> {
  const { data, error } = await supabase
    .from('usuarios')
    .select('id, nombre, correo, rol, activo, consentimiento_en, corredor:corredores(id, razon_social)')
    .eq('id', uid)
    .maybeSingle<FilaPerfil>()
  if (error) throw error
  if (!data) return null
  return {
    id: data.id,
    nombre: data.nombre,
    correo: data.correo,
    rol: data.rol,
    activo: data.activo,
    corredora: data.corredor ? { id: data.corredor.id, razonSocial: data.corredor.razon_social } : null,
    consentimientoEn: data.consentimiento_en,
  }
}

/** D12: registra esta sesión en la base (o informa actividad) y devuelve si sigue vigente. */
async function registrarActividad(actividad: boolean): Promise<ResultadoSesion> {
  const { data, error } = await supabase.rpc('registrar_actividad', {
    p_navegador: describirNavegador(navigator.userAgent),
    p_actividad: actividad,
  })
  if (error) throw error
  return leerResultadoSesion(data)
}

const SIN_SESION = { haySesion: false, perfil: null, aalActual: null, aalSiguiente: null, factorTotpVerificado: null } as const

async function calcularEstado(sesion: Session | null): Promise<EstadoAuth> {
  if (!sesion) return resolverEstado({ ...SIN_SESION, sesion: { estado: 'sin_sesion' } })

  // Primero la regla de sesión única: si no es vigente, no hace falta leer nada más.
  const resultado = await registrarActividad(false)
  if (resultado.estado !== 'vigente') return resolverEstado({ ...SIN_SESION, haySesion: true, sesion: resultado })

  const [perfil, aal, factores] = await Promise.all([
    leerPerfil(sesion.user.id),
    supabase.auth.mfa.getAuthenticatorAssuranceLevel(),
    supabase.auth.mfa.listFactors(),
  ])
  if (aal.error) throw aal.error
  if (factores.error) throw factores.error

  return resolverEstado({
    haySesion: true,
    sesion: resultado,
    perfil,
    aalActual: (aal.data.currentLevel as NivelAal | null) ?? null,
    aalSiguiente: (aal.data.nextLevel as NivelAal | null) ?? null,
    factorTotpVerificado: factores.data.totp[0]?.id ?? null,
  })
}

function avisoDe(estado: Extract<EstadoAuth, { tipo: 'sin_acceso' }>): AvisoLogin {
  const textos: Record<MotivoSinAcceso, AvisoLogin> = {
    sin_rol: { texto: MENSAJES.sinRol, tono: 'error' },
    inactivo: { texto: MENSAJES.inactivo, tono: 'error' },
    revocada: { texto: MENSAJES.revocada, tono: 'info' },
    inactividad: { texto: MENSAJES.inactividad, tono: 'info' },
    otra_sesion: {
      texto: mensajeOtraSesion(estado.otraSesion?.navegador ?? null, estado.otraSesion?.desde ?? null),
      tono: 'error',
    },
  }
  return textos[estado.motivo]
}

export function AuthProvider({ children }: { children: ReactNode }) {
  const [estado, setEstado] = useState<EstadoAuth>({ tipo: 'cargando' })
  const [avisoLogin, setAvisoLogin] = useState<AvisoLogin | null>(null)
  const turno = useRef(0)

  const refrescar = useCallback(async (sesion: Session | null) => {
    const mio = ++turno.current // descarta respuestas viejas si llegan desordenadas
    try {
      const nuevo = await calcularEstado(sesion)
      if (mio !== turno.current) return
      if (nuevo.tipo === 'sin_acceso') {
        // RF-01 / D12: sin rol, inactivo u otra sesión abierta no entra; se cierra la sesión
        // que Auth alcanzó a abrir (si era la segunda, la del otro navegador no se toca).
        setAvisoLogin(avisoDe(nuevo))
        await supabase.auth.signOut({ scope: 'local' })
        return
      }
      setEstado(nuevo)
    } catch {
      if (mio !== turno.current) return
      setAvisoLogin({ texto: MENSAJES.sinConexion, tono: 'error' })
      setEstado({ tipo: 'anonimo' })
    }
  }, [])

  useEffect(() => {
    supabase.auth.getSession().then(({ data }) => refrescar(data.session))
    const { data } = supabase.auth.onAuthStateChange((_evento, sesion) => {
      // No llamar a Supabase dentro del callback (puede bloquear el cliente): se difiere.
      setTimeout(() => void refrescar(sesion), 0)
    })
    return () => data.subscription.unsubscribe()
  }, [refrescar])

  // D12: mide la actividad real del usuario, la informa a la base (máx. 1 vez por minuto)
  // y cierra la sesión tras 30 minutos sin actividad. La renovación del token no cuenta.
  const conSesion = estado.tipo !== 'cargando' && estado.tipo !== 'anonimo'
  useEffect(() => {
    if (!conSesion) return
    let ultimaActividad = Date.now()
    let ultimoLatido = Date.now()
    let cerrando = false

    const cerrarPorInactividad = async () => {
      if (cerrando) return
      cerrando = true
      setAvisoLogin({ texto: MENSAJES.inactividad, tono: 'info' })
      await supabase.auth.signOut({ scope: 'local' })
    }

    // La sesión es compartida por todas las pestañas: se considera la actividad de cualquiera.
    const leerGuardada = () => {
      try {
        return localStorage.getItem(CLAVE_ACTIVIDAD)
      } catch {
        return null
      }
    }
    const guardar = (t: number) => {
      try {
        localStorage.setItem(CLAVE_ACTIVIDAD, String(t))
      } catch {
        /* almacenamiento bloqueado: se usa solo la actividad de esta pestaña */
      }
    }
    guardar(ultimaActividad)

    const revisar = () => {
      ultimaActividad = actividadMasReciente(ultimaActividad, leerGuardada())
      if (debeCerrarPorInactividad(ultimaActividad, Date.now())) void cerrarPorInactividad()
    }

    const alActuar = () => {
      const ahora = Date.now()
      ultimaActividad = actividadMasReciente(ultimaActividad, leerGuardada())
      if (debeCerrarPorInactividad(ultimaActividad, ahora)) {
        void cerrarPorInactividad()
        return
      }
      if (ahora - ultimaActividad >= 5_000) guardar(ahora) // no escribir en cada tecla
      ultimaActividad = ahora
      if (!debeEnviarLatido(ultimoLatido, ahora)) return
      ultimoLatido = ahora
      registrarActividad(true)
        .then(async (r) => {
          if (r.estado === 'vigente' || cerrando) return
          // La base ya no la considera vigente (inactiva, revocada…): se recalcula y se cierra.
          const { data } = await supabase.auth.getSession()
          await refrescar(data.session)
        })
        .catch(() => {
          /* sin red: se reintenta con la próxima acción */
        })
    }

    const eventos = ['pointerdown', 'keydown', 'wheel', 'touchstart'] as const
    eventos.forEach((e) => window.addEventListener(e, alActuar, { passive: true }))
    const alVolver = () => {
      if (document.visibilityState === 'visible') revisar()
    }
    document.addEventListener('visibilitychange', alVolver)
    const reloj = window.setInterval(revisar, 30_000)
    return () => {
      eventos.forEach((e) => window.removeEventListener(e, alActuar))
      document.removeEventListener('visibilitychange', alVolver)
      window.clearInterval(reloj)
    }
  }, [conSesion, refrescar])

  const iniciarSesion = useCallback(async (correo: string, clave: string) => {
    setAvisoLogin(null)
    const { error } = await supabase.auth.signInWithPassword({ email: correo.trim(), password: clave })
    return error ? mensajeAuth(error) : null
  }, [])

  const cerrarSesion = useCallback(async () => {
    // RF-02: revoca en el servidor el refresh token de esta sesión.
    const { error } = await supabase.auth.signOut({ scope: 'local' })
    if (error) await supabase.auth.signOut({ scope: 'local' })
    setAvisoLogin(null)
  }, [])

  const enrolarTotp = useCallback(async () => {
    const lista = await supabase.auth.mfa.listFactors()
    if (lista.error) return { error: mensajeAuth(lista.error) }
    // Un intento anterior abandonado deja factores sin verificar; se eliminan para no acumularlos.
    for (const f of lista.data.all.filter((x) => x.factor_type === 'totp' && x.status === 'unverified')) {
      await supabase.auth.mfa.unenroll({ factorId: f.id })
    }
    const { data, error } = await supabase.auth.mfa.enroll({
      factorType: 'totp',
      issuer: 'nuam Calificaciones',
      friendlyName: `nuam-${Date.now()}`,
    })
    if (error) return { error: mensajeAuth(error) }
    return { factorId: data.id, qr: data.totp.qr_code, secreto: data.totp.secret }
  }, [])

  const verificarTotp = useCallback(async (factorId: string, codigo: string) => {
    const { error } = await supabase.auth.mfa.challengeAndVerify({ factorId, code: codigo })
    return error ? mensajeAuth(error) : null
  }, [])

  const aceptarConsentimiento = useCallback(async () => {
    const { error } = await supabase.rpc('registrar_consentimiento')
    if (error) return MENSAJES.generico
    // Ningún evento de Auth avisa de este cambio: se recalcula el estado a mano.
    const { data } = await supabase.auth.getSession()
    await refrescar(data.session)
    return null
  }, [refrescar])

  const valor = useMemo<ContextoAuth>(
    () => ({ estado, avisoLogin, iniciarSesion, cerrarSesion, enrolarTotp, verificarTotp, aceptarConsentimiento }),
    [estado, avisoLogin, iniciarSesion, cerrarSesion, enrolarTotp, verificarTotp, aceptarConsentimiento],
  )
  return <Contexto.Provider value={valor}>{children}</Contexto.Provider>
}
