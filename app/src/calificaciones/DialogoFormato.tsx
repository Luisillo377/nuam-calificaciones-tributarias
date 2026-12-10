import { useEffect, useId, useRef } from 'react'
import { AVISO_SIN_NOMBRES, FORMATO_CARGA_FACTORES, textoObligatoria, TITULO_FORMATO, type FormatoCarga } from '../lib/formatoCsv'
import { abrirModal, alCancelar, type EstadoNombres } from './cargaPantalla'

/**
 * HU-12 · «Formato del archivo» (D30 F-3 y F-6, adenda 1). <dialog> nativo con
 * showModal(), como DialogoEliminar: atrapa el foco, deja el fondo inerte y Esc
 * cierra. El foco inicial va en Cerrar; al cerrar, la página lo devuelve a
 * «Ver formato».
 *
 * Todo sale del contrato (formatoCsv.ts). Los factores muestran el nombre
 * oficial de columnas_sii (D6); mientras carga o si la lectura falla, solo «F8».
 *
 * F-6 · En escritorio es una tabla dentro de un marco con desplazamiento propio
 * (tabIndex=0 y nombre accesible), con Campo fijo a la izquierda: las 36 filas
 * se comparan por columna (largo, decimales). E-1 (adenda 2): el marco tiene
 * alto propio y se desplaza en los dos ejes, así los encabezados quedan fijos
 * arriba al bajar por las 36 filas. Bajo 40rem (375 y 320 px) la misma
 * tabla se apila en tarjetas con CSS: en el marco solo cabía columna y media y
 * la regla quedaba fuera de la vista (break-ui). Los roles ARIA explícitos
 * mantienen la semántica de tabla cuando el CSS cambia el display.
 * HU-13 · D31 C-3: el mismo diálogo para los dos formatos; las filas, las
 * reglas y los textos salen del formato que recibe (por omisión, factores).
 */
export type { EstadoNombres } from './cargaPantalla'

const ENCABEZADOS = ['Orden en el ejemplo', 'Campo', 'Tipo', 'Largo', 'Decimales', 'Obligatorio', 'Ejemplo', 'Regla'] as const

export function DialogoFormato({
  nombres,
  estadoNombres,
  alCerrar,
  formato = FORMATO_CARGA_FACTORES,
}: {
  /** numero → nombre oficial (D6); {} mientras carga o si falló. */
  nombres: Record<number, string>
  estadoNombres: EstadoNombres
  alCerrar: () => void
  formato?: FormatoCarga
}) {
  const ref = useRef<HTMLDialogElement>(null)
  const cerrar = useRef<HTMLButtonElement>(null)
  const titulo = useId()
  const leyenda = useId()

  useEffect(() => {
    const d = ref.current
    abrirModal(d, cerrar.current)
    return () => d?.close()
  }, [])

  return (
    <dialog
      ref={ref}
      className="dialogo dialogo-ancho tarjeta"
      aria-labelledby={titulo}
      onCancel={alCancelar(alCerrar)}
    >
      <div className="dialogo-cabecera">
        <h2 id={titulo} className="dialogo-titulo">
          {TITULO_FORMATO}
        </h2>
        <button ref={cerrar} type="button" className="boton boton-secundario" onClick={alCerrar}>
          Cerrar
        </button>
      </div>
      <p className="dialogo-texto">
        Las {formato.columnas.length} columnas que lee «{formato.titulo}». El orden es el del ejemplo: las columnas se reconocen por su nombre.
      </p>
      {estadoNombres === 'error' && (
        <p className="formato-aviso" role="status">
          {AVISO_SIN_NOMBRES}
        </p>
      )}

      <div className="formato-tabla-marco" tabIndex={0} role="region" aria-labelledby={leyenda}>
        <table className="formato-tabla" role="table">
          <caption id={leyenda}>{formato.leyendaTabla}</caption>
          <thead role="rowgroup">
            <tr role="row">
              {ENCABEZADOS.map((e) => (
                <th key={e} scope="col" role="columnheader" className={e === 'Orden en el ejemplo' ? 'formato-orden' : e === 'Campo' ? 'formato-campo' : undefined}>
                  {e}
                </th>
              ))}
            </tr>
          </thead>
          <tbody role="rowgroup">
            {formato.columnas.map((c) => {
              const nombre = c.factor !== undefined ? nombres[c.factor] : undefined
              return (
                <tr key={c.nombre} role="row">
                  <td role="cell" className="formato-orden tabular" data-etiqueta="Orden en el ejemplo">
                    {c.orden}
                  </td>
                  <th scope="row" role="rowheader" className="formato-campo">
                    <code>{c.nombre}</code>
                    {nombre && <span className="formato-nombre">{nombre}</span>}
                  </th>
                  <td role="cell" data-etiqueta="Tipo">
                    {c.tipo}
                  </td>
                  <td role="cell" className="tabular" data-etiqueta="Largo">
                    {c.largo}
                  </td>
                  <td role="cell" className="tabular" data-etiqueta="Decimales">
                    {c.decimales ?? '—'}
                  </td>
                  <td role="cell" className="formato-obligatorio" data-etiqueta="Obligatorio">
                    {textoObligatoria(c)}
                  </td>
                  <td role="cell" className="formato-ejemplo" data-etiqueta="Ejemplo">
                    <code>{c.ejemplo}</code>
                  </td>
                  <td role="cell" className="formato-regla" data-etiqueta="Regla">
                    {c.regla}
                  </td>
                </tr>
              )
            })}
          </tbody>
        </table>
      </div>

      <h3 className="formato-subtitulo">Reglas del archivo</h3>
      <ul className="formato-reglas">
        {formato.reglas.map((r) => (
          <li key={r}>{r}</li>
        ))}
      </ul>
    </dialog>
  )
}
