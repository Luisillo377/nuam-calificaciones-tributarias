import { useId, useRef, useState, type FormEvent } from 'react'
import { Link, useLocation, useNavigate } from 'react-router'
import { supabase } from '../lib/supabase'
import { Aviso, PantallaAcceso } from '../componentes/PantallaAcceso'
import { leerEnlace, mensajeGuardarClave, MENSAJES_ACTIVACION, verificarInvitacion } from '../cuentas/activacion'
import { errorContrasena, LARGO_MAXIMO, revisarContrasena, TEXTO_REGLAS, type ReglasContrasena } from '../cuentas/contrasena'

/**
 * HU-04 T1 · Ruta pública /activar-cuenta (D19 punto 2, adenda Z-5).
 *
 * 1. Al cargar solo lee ?token_hash: NO llama a Supabase (la vista previa de un
 *    chat no consume la invitación). Esta página no tiene efectos.
 * 2. «Activar mi cuenta» → verifyOtp({ token_hash, type: 'invite' }).
 * 3. Contraseña → updateUser → cerrar sesión → login con «Cuenta activada».
 *
 * Vive fuera de AuthProvider: la sesión de la activación no es una sesión de
 * trabajo (D12) ni pasa por las guardias.
 */
type Estado =
  | { tipo: 'inicio'; tokenHash: string }
  | { tipo: 'error'; mensaje: string }
  | { tipo: 'formulario'; correo: string }

export default function ActivarCuentaPage() {
  const navegar = useNavigate()
  const { search } = useLocation()
  const [estado, setEstado] = useState<Estado>(() => {
    const lectura = leerEnlace(search)
    return lectura.tipo === 'invitacion'
      ? { tipo: 'inicio', tokenHash: lectura.tokenHash }
      : { tipo: 'error', mensaje: MENSAJES_ACTIVACION.invalido }
  })
  const [verificando, setVerificando] = useState(false)
  const [errorVerificacion, setErrorVerificacion] = useState<string | null>(null)

  async function activar(tokenHash: string) {
    if (verificando) return
    setVerificando(true)
    setErrorVerificacion(null)
    const r = await verificarInvitacion(tokenHash, (p) => supabase.auth.verifyOtp(p))
    setVerificando(false)
    if (r.tipo === 'reintentar') setErrorVerificacion(r.mensaje)
    else setEstado(r)
  }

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

  if (estado.tipo === 'inicio') {
    return (
      <PantallaAcceso>
        <h1 className="acceso-titulo">Activar cuenta</h1>
        <p className="acceso-texto">
          El administrador registró una cuenta para ti. Actívala y define tu propia contraseña; nadie más la conocerá.
        </p>
        {errorVerificacion && <Aviso tono="error">{errorVerificacion}</Aviso>}
        <button
          type="button"
          className="boton boton-primario boton-ancho"
          onClick={() => void activar(estado.tokenHash)}
          disabled={verificando}
        >
          {verificando ? 'Activando…' : 'Activar mi cuenta'}
        </button>
      </PantallaAcceso>
    )
  }

  return (
    <FormularioClave
      correo={estado.correo}
      alTerminar={() => navegar('/login', { replace: true, state: { aviso: MENSAJES_ACTIVACION.activada } })}
    />
  )
}

function FormularioClave({ correo, alTerminar }: { correo: string; alTerminar: () => void }) {
  const [clave, setClave] = useState('')
  const [confirmacion, setConfirmacion] = useState('')
  const [verClave, setVerClave] = useState(false)
  const [intentado, setIntentado] = useState(false)
  const [enviando, setEnviando] = useState(false)
  const [errorEnvio, setErrorEnvio] = useState<string | null>(null)
  const claveRef = useRef<HTMLInputElement>(null)
  const idReglas = useId()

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
    // La sesión de la activación se cierra en el servidor: se entra por el login normal.
    await supabase.auth.signOut()
    alTerminar()
  }

  const mostrarError = intentado ? (errorEnvio ?? problema?.mensaje ?? null) : errorEnvio
  return (
    <PantallaAcceso>
      <h1 className="acceso-titulo">Activar cuenta</h1>
      <p className="acceso-texto">
        Define la contraseña de <strong className="texto-quiebre">{correo}</strong>. Solo tú la conocerás.
      </p>

      {mostrarError && <Aviso tono="error">{mostrarError}</Aviso>}

      <form className="formulario" onSubmit={guardar} noValidate>
        {/* Para que el gestor de contraseñas asocie la clave nueva a este correo */}
        <input type="email" name="usuario" autoComplete="username" value={correo} readOnly hidden />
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
