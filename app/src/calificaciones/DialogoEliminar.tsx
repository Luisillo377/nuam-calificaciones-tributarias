import { useEffect, useId, useRef, useState } from 'react'
import { Aviso } from '../componentes/PantallaAcceso'
import type { FilaCalificacion } from './consulta'
import type { FuenteMantencion } from './fuenteMantencion'

/**
 * HU-08 · D25 E-8: confirmación de eliminación. <dialog> nativo como los de la
 * HU-05 (showModal atrapa el foco y Esc cierra). El foco inicial va en Cancelar.
 * La versión se lee al abrir: si otra persona la cambió entre medio, la base
 * responde CALIFICACION_DESACTUALIZADA y nada se elimina.
 * HU-14 · D29 P-6: el administrador retira una oficial con esta misma
 * confirmación, en modo `retirar` (texto «Retirar»). Si alguna corredora la
 * ajustó, la base responde OFICIAL_CON_AJUSTES y nada se retira.
 */
export function DialogoEliminar({
  fila,
  fuente,
  alCerrar,
  modo = 'eliminar',
}: {
  fila: FilaCalificacion
  fuente: FuenteMantencion
  modo?: 'eliminar' | 'retirar'
  /** `eliminada`: la secuencia de la calificación eliminada (o retirada), para el aviso de la grilla. */
  alCerrar: (eliminada: string | null) => void
}) {
  const ref = useRef<HTMLDialogElement>(null)
  const cancelar = useRef<HTMLButtonElement>(null)
  const titulo = useId()
  const texto = useId()
  const [version, setVersion] = useState<string | null>(null)
  const [esAjuste, setEsAjuste] = useState(fila.esAjusteLocal)
  const [error, setError] = useState<string | null>(null)
  const [enviando, setEnviando] = useState(false)
  const retirar = modo === 'retirar'

  useEffect(() => {
    const d = ref.current
    if (d && !d.open) d.showModal()
    cancelar.current?.focus()
    return () => d?.close()
  }, [])

  useEffect(() => {
    let vigente = true
    fuente.cargar(fila.id).then((r) => {
      if (!vigente) return
      if (r.ok && 'calificacion' in r) {
        setVersion(r.calificacion.version)
        setEsAjuste(r.calificacion.esAjuste)
      } else setError(r.ok ? 'La calificación cambió. Cierra y vuelve a seleccionarla.' : r.mensaje)
    })
    return () => {
      vigente = false
    }
  }, [fila.id, fuente])

  async function confirmar() {
    if (!version) return
    setEnviando(true)
    setError(null)
    const r = await fuente.eliminar(fila.id, version)
    setEnviando(false)
    if (r.ok) alCerrar(String(fila.secuencia))
    else setError(r.error.mensaje)
  }

  return (
    <dialog
      ref={ref}
      className="dialogo tarjeta"
      aria-labelledby={titulo}
      aria-describedby={texto}
      onCancel={(e) => {
        e.preventDefault()
        if (!enviando) alCerrar(null)
      }}
    >
      <h2 id={titulo} className="dialogo-titulo">
        {retirar ? '¿Retirar esta calificación oficial?' : '¿Eliminar esta calificación?'}
      </h2>
      <dl className="dialogo-datos">
        <div>
          <dt>Instrumento</dt>
          <dd>{fila.instrumento}</dd>
        </div>
        <div>
          <dt>Fecha de pago</dt>
          <dd className="tabular">{fila.fechaPago}</dd>
        </div>
        <div>
          <dt>Secuencia</dt>
          <dd className="tabular">{fila.secuencia}</dd>
        </div>
      </dl>
      <p className="dialogo-texto" id={texto}>
        {retirar
          ? 'Dejará de verse para todas las corredoras. El retiro no se puede deshacer y queda registrado en la bitácora. Si alguna corredora la ajustó, no se puede retirar.'
          : `La eliminación no se puede deshacer y queda registrada en la bitácora.${
              esAjuste ? ' Es el ajuste de tu corredora: después volverás a ver la calificación oficial de la Bolsa.' : ''
            }`}
      </p>
      {error && <Aviso tono="error">{error}</Aviso>}
      <div className="dialogo-acciones">
        <button ref={cancelar} type="button" className="boton boton-secundario" onClick={() => alCerrar(null)} disabled={enviando}>
          Cancelar
        </button>
        <button type="button" className="boton boton-peligro" onClick={() => void confirmar()} disabled={enviando || version === null}>
          {retirar ? (enviando ? 'Retirando…' : 'Retirar') : enviando ? 'Eliminando…' : 'Eliminar'}
        </button>
      </div>
    </dialog>
  )
}
