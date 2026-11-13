import { useCallback, useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import type { Session } from '@supabase/supabase-js'
import { supabase } from '../lib/supabase'
import { resolverEstado, type EstadoAuth, type NivelAal, type Perfil } from './estado'
import { MENSAJES, mensajeAuth } from './errores'
import { Contexto, type ContextoAuth } from './contexto'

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

async function calcularEstado(sesion: Session | null): Promise<EstadoAuth> {
  if (!sesion) return resolverEstado({ haySesion: false, perfil: null, aalActual: null, aalSiguiente: null, factorTotpVerificado: null })

  const [perfil, aal, factores] = await Promise.all([
    leerPerfil(sesion.user.id),
    supabase.auth.mfa.getAuthenticatorAssuranceLevel(),
    supabase.auth.mfa.listFactors(),
  ])
  if (aal.error) throw aal.error
  if (factores.error) throw factores.error

  return resolverEstado({
    haySesion: true,
    perfil,
    aalActual: (aal.data.currentLevel as NivelAal | null) ?? null,
    aalSiguiente: (aal.data.nextLevel as NivelAal | null) ?? null,
    factorTotpVerificado: factores.data.totp[0]?.id ?? null,
  })
}

export function AuthProvider({ children }: { children: ReactNode }) {
  const [estado, setEstado] = useState<EstadoAuth>({ tipo: 'cargando' })
  const [avisoLogin, setAvisoLogin] = useState<string | null>(null)
  const turno = useRef(0)

  const refrescar = useCallback(async (sesion: Session | null) => {
    const mio = ++turno.current // descarta respuestas viejas si llegan desordenadas
    try {
      const nuevo = await calcularEstado(sesion)
      if (mio !== turno.current) return
      if (nuevo.tipo === 'sin_acceso') {
        // RF-01: sin rol o inactivo no entra; se cierra la sesión que Auth alcanzó a abrir.
        setAvisoLogin(nuevo.motivo === 'sin_rol' ? MENSAJES.sinRol : MENSAJES.inactivo)
        await supabase.auth.signOut({ scope: 'local' })
        return
      }
      setEstado(nuevo)
    } catch {
      if (mio !== turno.current) return
      setAvisoLogin(MENSAJES.sinConexion)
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
