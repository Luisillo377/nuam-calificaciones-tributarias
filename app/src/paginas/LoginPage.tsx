import { useRef, useState, type FormEvent } from 'react'
import { useAuth } from '../auth/contexto'
import { Aviso, PantallaAcceso } from '../componentes/PantallaAcceso'

/** Pantallas 01 y 02 del prototipo · HU-01, RF-01. */
export default function LoginPage() {
  const { iniciarSesion, avisoLogin } = useAuth()
  const [correo, setCorreo] = useState('')
  const [clave, setClave] = useState('')
  const [verClave, setVerClave] = useState(false)
  const [enviando, setEnviando] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const claveRef = useRef<HTMLInputElement>(null)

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
    if (enviando) return
    setEnviando(true)
    setError(null)
    const mensaje = await iniciarSesion(correo, clave)
    setEnviando(false)
    if (mensaje) {
      setError(mensaje)
      setClave('')
      claveRef.current?.focus()
    }
    // Si no hay error, AuthProvider recalcula el estado y RutaAcceso redirige.
  }

  const aviso = error ? { texto: error, tono: 'error' as const } : avisoLogin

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
            aria-invalid={error ? true : undefined}
            disabled={enviando}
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
              aria-invalid={error ? true : undefined}
              disabled={enviando}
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

        <button type="submit" className="boton boton-primario boton-ancho" disabled={enviando}>
          {enviando ? 'Ingresando…' : 'Ingresar'}
        </button>
      </form>

      <p className="acceso-pie">
        Conexión segura (HTTPS). Varios intentos fallidos bloquean el acceso por un tiempo.
      </p>
    </PantallaAcceso>
  )
}
