import { useState, type FormEvent } from 'react'
import { useAuth } from '../auth/contexto'
import { Aviso, PantallaAcceso } from '../componentes/PantallaAcceso'

/** Pantalla 04 del prototipo · primer ingreso (Ley 19.628). */
export default function ConsentimientoPage() {
  const { aceptarConsentimiento, cerrarSesion } = useAuth()
  const [acepta, setAcepta] = useState(false)
  const [enviando, setEnviando] = useState(false)
  const [error, setError] = useState<string | null>(null)

  async function enviar(e: FormEvent<HTMLFormElement>) {
    e.preventDefault()
    if (!acepta || enviando) return
    setEnviando(true)
    setError(null)
    const mensaje = await aceptarConsentimiento()
    setEnviando(false)
    if (mensaje) setError(mensaje)
  }

  return (
    <PantallaAcceso>
      <h1 className="acceso-titulo">Antes de comenzar</h1>

      <ul className="consentimiento">
        <li>
          Tus acciones sobre calificaciones (ingresar, modificar, eliminar y cargar archivos) quedan registradas en una
          bitácora con tu usuario, la fecha y los valores anteriores y nuevos.
        </li>
        <li>
          Solo guardamos tu nombre, RUT, correo y corredora. El RUT identifica tus registros y solo lo ven tú, el
          administrador y el auditor.
        </li>
        <li>
          La bitácora no se puede modificar ni borrar, y solo la consultan los roles de auditor y administrador (Ley
          19.628).
        </li>
      </ul>

      {error && <Aviso tono="error">{error}</Aviso>}

      <form className="formulario" onSubmit={enviar}>
        <label className="casilla">
          <input type="checkbox" checked={acepta} onChange={(e) => setAcepta(e.target.checked)} disabled={enviando} />
          <span>Entiendo y acepto el registro de mis acciones</span>
        </label>
        <button type="submit" className="boton boton-primario boton-ancho" disabled={!acepta || enviando}>
          {enviando ? 'Guardando…' : 'Continuar'}
        </button>
      </form>

      <button type="button" className="boton-texto boton-volver" onClick={() => void cerrarSesion()}>
        Cancelar y cerrar sesión
      </button>
    </PantallaAcceso>
  )
}
