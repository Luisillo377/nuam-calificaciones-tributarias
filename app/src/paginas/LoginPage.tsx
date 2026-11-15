import { useEffect, useRef, useState, type FormEvent } from 'react'
import { useLocation } from 'react-router'
import { useAuth } from '../auth/contexto'
import { MENSAJES } from '../auth/errores'
import { BLOQUEO_MS, CLAVE_BLOQUEO, formatearRestante, restanteBloqueo } from '../auth/bloqueoLogin'
import { Aviso, PantallaAcceso } from '../componentes/PantallaAcceso'

function leerBloqueo(): string | null {
  try {
    return localStorage.getItem(CLAVE_BLOQUEO)
  } catch {
    return null
  }
}

function guardarBloqueo(hasta: number | null) {
  try {
    if (hasta === null) localStorage.removeItem(CLAVE_BLOQUEO)
    else localStorage.setItem(CLAVE_BLOQUEO, String(hasta))
  } catch {
    /* almacenamiento bloqueado: el bloqueo dura mientras la pestaña esté abierta */
  }
}

/** Pantallas 01 y 02 del prototipo · HU-01, RF-01. */
export default function LoginPage() {
  const { iniciarSesion, avisoLogin } = useAuth()
  // HU-04: /activar-cuenta llega aquí con «Cuenta activada…»
  const avisoRuta = (useLocation().state as { aviso?: string } | null)?.aviso ?? null
  const [correo, setCorreo] = useState('')
  const [clave, setClave] = useState('')
  const [verClave, setVerClave] = useState(false)
  const [enviando, setEnviando] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const claveRef = useRef<HTMLInputElement>(null)

  // D13: tras un 429 de Supabase el formulario queda bloqueado BLOQUEO_MS en este navegador.
  const [bloqueadoHasta, setBloqueadoHasta] = useState(() => {
    const ahora = Date.now()
    const restante = restanteBloqueo(leerBloqueo(), ahora)
    return restante > 0 ? ahora + restante : 0
  })
  const [ahora, setAhora] = useState(() => Date.now())
  const restante = Math.max(bloqueadoHasta - ahora, 0)
  const bloqueado = restante > 0

  useEffect(() => {
    if (!bloqueadoHasta) return
    const reloj = window.setInterval(() => {
      const t = Date.now()
      setAhora(t)
      if (t >= bloqueadoHasta) {
        window.clearInterval(reloj)
        guardarBloqueo(null)
        setBloqueadoHasta(0)
        setError(null)
      }
    }, 1000)
    return () => window.clearInterval(reloj)
  }, [bloqueadoHasta])

  // Si la sesión se cerró después de entrar (otra sesión abierta, sin rol, inactiva…),
  // la contraseña no debe quedar escrita en el campo. Se ajusta durante el render
  // cuando cambia el aviso (patrón recomendado por React en vez de un efecto).
  const [avisoVisto, setAvisoVisto] = useState(avisoLogin)
  if (avisoLogin !== avisoVisto) {
    setAvisoVisto(avisoLogin)
    if (avisoLogin) setClave('')
  }

  async function enviar(e: FormEvent<HTMLFormElement>) {
    e.preventDefault()
    if (enviando || bloqueado) return
    setEnviando(true)
    setError(null)
    const mensaje = await iniciarSesion(correo, clave)
    setEnviando(false)
    if (mensaje) {
      setError(mensaje)
      setClave('')
      if (mensaje === MENSAJES.bloqueado) {
        const t = Date.now()
        guardarBloqueo(t + BLOQUEO_MS)
        setAhora(t)
        setBloqueadoHasta(t + BLOQUEO_MS)
        return
      }
      claveRef.current?.focus()
    }
    // Si no hay error, AuthProvider recalcula el estado y RutaAcceso redirige.
  }

  const horaDesbloqueo = new Date(bloqueadoHasta).toLocaleTimeString('es-CL', {
    hour: '2-digit',
    minute: '2-digit',
    hourCycle: 'h23',
  })
  const aviso = bloqueado
    ? { texto: MENSAJES.bloqueadoHasta(horaDesbloqueo), tono: 'error' as const }
    : error
      ? { texto: error, tono: 'error' as const }
      : (avisoLogin ?? (avisoRuta ? { texto: avisoRuta, tono: 'info' as const } : null))

  return (
    <PantallaAcceso>
      <h1 className="acceso-titulo">Iniciar sesión</h1>
      <p className="acceso-texto">Ingresa con la cuenta que te asignó el administrador.</p>

      {aviso && <Aviso tono={aviso.tono}>{aviso.texto}</Aviso>}

      <form className="formulario" onSubmit={enviar}>
        <div className="campo">
          <label htmlFor="correo">Correo</label>
          <input
            id="correo"
            name="correo"
            type="email"
            inputMode="email"
            autoComplete="username"
            autoCapitalize="none"
            spellCheck={false}
            required
            maxLength={254}
            value={correo}
            onChange={(e) => setCorreo(e.target.value)}
            aria-invalid={error && !bloqueado ? true : undefined}
            disabled={enviando || bloqueado}
          />
        </div>

        <div className="campo">
          <label htmlFor="clave">Contraseña</label>
          <div className="campo-con-accion">
            <input
              ref={claveRef}
              id="clave"
              name="clave"
              type={verClave ? 'text' : 'password'}
              autoComplete="current-password"
              required
              maxLength={72}
              value={clave}
              onChange={(e) => setClave(e.target.value)}
              aria-invalid={error && !bloqueado ? true : undefined}
              disabled={enviando || bloqueado}
            />
            <button
              type="button"
              className="boton-texto campo-accion"
              onClick={() => setVerClave((v) => !v)}
              aria-pressed={verClave}
              aria-controls="clave"
            >
              {verClave ? 'Ocultar' : 'Mostrar'}
            </button>
          </div>
        </div>

        <button type="submit" className="boton boton-primario boton-ancho" disabled={enviando || bloqueado}>
          {bloqueado ? `Disponible en ${formatearRestante(restante)}` : enviando ? 'Ingresando…' : 'Ingresar'}
        </button>
      </form>

      <p className="acceso-pie">
        Conexión segura (HTTPS). Varios intentos fallidos bloquean el acceso por un tiempo.
      </p>
    </PantallaAcceso>
  )
}
