import { useEffect, useId, useRef, useState, type FormEvent } from 'react'
import { Link, useNavigate } from 'react-router'
import { FRAGMENTO_INICIAL, supabase } from '../lib/supabase'
import { Aviso, PantallaAcceso } from '../componentes/PantallaAcceso'
import { Cargando } from '../componentes/Cargando'
import { leerEnlace, mensajeGuardarClave, MENSAJES_ACTIVACION } from '../cuentas/activacion'
import { errorContrasena, LARGO_MAXIMO, revisarContrasena, TEXTO_REGLAS, type ReglasContrasena } from '../cuentas/contrasena'

/**
 * HU-04 T1 · Ruta pública /activar-cuenta (D19 punto 2).
 * La persona invitada define su contraseña; luego se cierra la sesión del
 * enlace y entra por el login normal (consentimiento y, si es administrador,
 * segundo factor). Vive fuera de AuthProvider: la sesión del enlace no debe
 * registrarse como sesión de trabajo (D12) ni pasar por las guardias.
 */
type Estado =
  | { tipo: 'cargando' }
  | { tipo: 'error'; mensaje: string }
  | { tipo: 'formulario'; correo: string }

export default function ActivarCuentaPage() {
  const navegar = useNavigate()
  // El fragmento se lee una vez: un error del enlace se muestra sin esperar a la red.
  const [estado, setEstado] = useState<Estado>(() => {
    const lectura = leerEnlace(FRAGMENTO_INICIAL)
    return lectura.tipo === 'error' ? { tipo: 'error', mensaje: MENSAJES_ACTIVACION[lectura.motivo] } : { tipo: 'cargando' }
  })
  const [clave, setClave] = useState('')
  const [confirmacion, setConfirmacion] = useState('')
  const [verClave, setVerClave] = useState(false)
  const [intentado, setIntentado] = useState(false)
  const [enviando, setEnviando] = useState(false)
  const [errorEnvio, setErrorEnvio] = useState<string | null>(null)
  const claveRef = useRef<HTMLInputElement>(null)
  const idReglas = useId()

  const esperandoSesion = estado.tipo === 'cargando'
  useEffect(() => {
    if (!esperandoSesion) return
    // supabase-js ya tomó la sesión del fragmento al iniciar; getSession espera a que termine.
    let vigente = true
    supabase.auth.getSession().then(({ data }) => {
      if (!vigente) return
      const correo = data.session?.user.email
      setEstado(correo ? { tipo: 'formulario', correo } : { tipo: 'error', mensaje: MENSAJES_ACTIVACION.vencido })
    })
    return () => {
      vigente = false
    }
  }, [esperandoSesion])

  const reglas = revisarContrasena(clave)
  const problema = errorContrasena(clave, confirmacion)

  async function guardar(e: FormEvent<HTMLFormElement>) {
    e.preventDefault()
    if (enviando) return
    setIntentado(true)
    setErrorEnvio(null)
    if (problema) {
      claveRef.current?.focus()
      return
    }
    setEnviando(true)
    const { error } = await supabase.auth.updateUser({ password: clave })
    if (error) {
      setEnviando(false)
      setErrorEnvio(mensajeGuardarClave(error))
      return
    }
    // La sesión del enlace se cierra en el servidor: se entra por el login normal.
    await supabase.auth.signOut()
    navegar('/login', { replace: true, state: { aviso: MENSAJES_ACTIVACION.activada } })
  }

  if (estado.tipo === 'cargando') return <Cargando />

  if (estado.tipo === 'error') {
    return (
      <PantallaAcceso>
        <h1 className="acceso-titulo">Activar cuenta</h1>
        <Aviso tono="error">{estado.mensaje}</Aviso>
        <Link className="boton boton-secundario boton-ancho" to="/login" replace>
          Ir al inicio de sesión
        </Link>
      </PantallaAcceso>
    )
  }

  const mostrarError = intentado ? (errorEnvio ?? problema?.mensaje ?? null) : errorEnvio
  return (
    <PantallaAcceso>
      <h1 className="acceso-titulo">Activar cuenta</h1>
      <p className="acceso-texto">
        Define la contraseña de <strong className="texto-quiebre">{estado.correo}</strong>. Solo tú la conocerás.
      </p>

      {mostrarError && <Aviso tono="error">{mostrarError}</Aviso>}

      <form className="formulario" onSubmit={guardar} noValidate>
        {/* Para que el gestor de contraseñas asocie la clave nueva a este correo */}
        <input type="email" name="usuario" autoComplete="username" value={estado.correo} readOnly hidden />
        <div className="campo">
          <label htmlFor="clave-nueva">Contraseña nueva</label>
          <div className="campo-con-accion">
            <input
              ref={claveRef}
              id="clave-nueva"
              type={verClave ? 'text' : 'password'}
              autoComplete="new-password"
              maxLength={LARGO_MAXIMO}
              value={clave}
              onChange={(e) => setClave(e.target.value)}
              aria-describedby={idReglas}
              aria-invalid={intentado && problema?.campo === 'clave' ? true : undefined}
              disabled={enviando}
              autoFocus
            />
            <button
              type="button"
              className="boton-texto campo-accion"
              onClick={() => setVerClave((v) => !v)}
              aria-pressed={verClave}
              aria-controls="clave-nueva clave-confirmacion"
            >
              {verClave ? 'Ocultar' : 'Mostrar'}
            </button>
          </div>
          <ul className="reglas" id={idReglas} aria-label="Requisitos de la contraseña">
            {(Object.keys(TEXTO_REGLAS) as (keyof ReglasContrasena)[]).map((r) => (
              <li key={r} className={reglas[r] ? 'regla-cumple' : undefined}>
                <span className="sr-only">{reglas[r] ? 'Cumple: ' : 'Falta: '}</span>
                {TEXTO_REGLAS[r]}
              </li>
            ))}
          </ul>
        </div>

        <div className="campo">
          <label htmlFor="clave-confirmacion">Repite la contraseña</label>
          <input
            id="clave-confirmacion"
            type={verClave ? 'text' : 'password'}
            autoComplete="new-password"
            maxLength={LARGO_MAXIMO}
            value={confirmacion}
            onChange={(e) => setConfirmacion(e.target.value)}
            aria-invalid={intentado && problema?.campo === 'confirmacion' ? true : undefined}
            disabled={enviando}
          />
        </div>

        <button type="submit" className="boton boton-primario boton-ancho" disabled={enviando}>
          {enviando ? 'Guardando…' : 'Guardar contraseña'}
        </button>
      </form>
    </PantallaAcceso>
  )
}
