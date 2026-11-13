import { useEffect, useRef, useState, type FormEvent } from 'react'
import { useAuth } from '../auth/contexto'
import { Aviso, PantallaAcceso } from '../componentes/PantallaAcceso'
import { Cargando } from '../componentes/Cargando'

/**
 * Pantalla 03 del prototipo (verificación) + enrolamiento del primer factor.
 * RNF-01: el administrador no opera sin aal2 (lo exige es_admin() en la base).
 */
export default function VerificacionPage() {
  const { estado, cerrarSesion } = useAuth()
  if (estado.tipo === 'mfa_enrolar') return <Enrolar onSalir={cerrarSesion} />
  if (estado.tipo === 'mfa_verificar') return <Verificar factorId={estado.factorId} onSalir={cerrarSesion} />
  return <Cargando />
}

function Enrolar({ onSalir }: { onSalir: () => Promise<void> }) {
  const { enrolarTotp, verificarTotp } = useAuth()
  const [factor, setFactor] = useState<{ factorId: string; qr: string; secreto: string } | null>(null)
  const [error, setError] = useState<string | null>(null)
  const pedido = useRef(false)

  useEffect(() => {
    if (pedido.current) return // StrictMode monta dos veces en desarrollo: un solo factor
    pedido.current = true
    enrolarTotp().then((r) => ('error' in r ? setError(r.error) : setFactor(r)))
  }, [enrolarTotp])

  return (
    <PantallaAcceso>
      <IconoEscudo />
      <h1 className="acceso-titulo">Activa la verificación en dos pasos</h1>
      <p className="acceso-texto">
        Tu rol es administrador. Escanea el código con una app autenticadora (Google Authenticator, Microsoft
        Authenticator, 1Password…) y escribe el código de 6 dígitos que muestra.
      </p>

      {!factor && !error && <Cargando />}
      {error && !factor && <Aviso tono="error">{error}</Aviso>}

      {factor && (
        <>
          <div className="qr">
            <img src={factor.qr} alt="Código QR para la app autenticadora" width={176} height={176} />
          </div>
          <details className="secreto">
            <summary>¿No puedes escanear? Ingresa la clave a mano</summary>
            <code className="secreto-valor">{factor.secreto}</code>
          </details>
          <FormularioCodigo
            onVerificar={(codigo) => verificarTotp(factor.factorId, codigo)}
            etiquetaBoton="Activar y continuar"
          />
        </>
      )}

      <button type="button" className="boton-texto boton-volver" onClick={() => void onSalir()}>
        Volver al inicio de sesión
      </button>
    </PantallaAcceso>
  )
}

function Verificar({ factorId, onSalir }: { factorId: string; onSalir: () => Promise<void> }) {
  const { verificarTotp } = useAuth()
  return (
    <PantallaAcceso>
      <IconoEscudo />
      <h1 className="acceso-titulo">Verificación en dos pasos</h1>
      <p className="acceso-texto">Ingresa el código de 6 dígitos de tu app autenticadora.</p>
      <FormularioCodigo onVerificar={(codigo) => verificarTotp(factorId, codigo)} etiquetaBoton="Verificar" />
      <button type="button" className="boton-texto boton-volver" onClick={() => void onSalir()}>
        Volver al inicio de sesión
      </button>
    </PantallaAcceso>
  )
}

function FormularioCodigo({
  onVerificar,
  etiquetaBoton,
}: {
  onVerificar: (codigo: string) => Promise<string | null>
  etiquetaBoton: string
}) {
  const [codigo, setCodigo] = useState('')
  const [enviando, setEnviando] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const ref = useRef<HTMLInputElement>(null)

  useEffect(() => ref.current?.focus(), [])

  async function enviar(e: FormEvent<HTMLFormElement>) {
    e.preventDefault()
    if (enviando || codigo.length !== 6) return
    setEnviando(true)
    setError(null)
    const mensaje = await onVerificar(codigo)
    setEnviando(false)
    if (mensaje) {
      setError(mensaje)
      setCodigo('')
      ref.current?.focus()
    }
  }

  return (
    <form className="formulario" onSubmit={enviar}>
      {error && <Aviso tono="error">{error}</Aviso>}
      <div className="campo">
        <label htmlFor="codigo">Código de verificación</label>
        <input
          ref={ref}
          id="codigo"
          name="codigo"
          className="codigo-otp"
          inputMode="numeric"
          autoComplete="one-time-code"
          pattern="[0-9]{6}"
          maxLength={6}
          required
          placeholder="000000"
          value={codigo}
          onChange={(e) => setCodigo(e.target.value.replace(/\D/g, '').slice(0, 6))}
          aria-invalid={error ? true : undefined}
          disabled={enviando}
        />
      </div>
      <button type="submit" className="boton boton-primario boton-ancho" disabled={enviando || codigo.length !== 6}>
        {enviando ? 'Verificando…' : etiquetaBoton}
      </button>
    </form>
  )
}

function IconoEscudo() {
  return (
    <span className="icono-circulo" aria-hidden="true">
      <svg viewBox="0 0 24 24" width="20" height="20">
        <path
          d="M12 3l7 3v5.5c0 4.3-2.9 8.1-7 9.5-4.1-1.4-7-5.2-7-9.5V6l7-3z"
          fill="none"
          stroke="currentColor"
          strokeWidth="1.6"
          strokeLinejoin="round"
        />
        <path d="M9 12l2 2 4-4" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" />
      </svg>
    </span>
  )
}
