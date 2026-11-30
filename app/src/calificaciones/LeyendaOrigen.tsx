import { useId, useState } from 'react'
import type { Rol } from './consulta'
import { guardarLeyendaVisible, leerLeyendaVisible, leyendaOrigen } from './origen'

/**
 * HU-09 · D26 O-4: leyenda compacta de los orígenes, sobre la grilla.
 * Un solo botón para ocultarla o mostrarla (la única parada de tabulación);
 * la preferencia se guarda en este navegador, si se puede.
 */
export function LeyendaOrigen({ rol }: { rol: Rol }) {
  const id = useId()
  const [visible, setVisible] = useState(() => leerLeyendaVisible())
  const entradas = leyendaOrigen(rol)

  function alternar() {
    const nuevo = !visible
    setVisible(nuevo)
    guardarLeyendaVisible(nuevo)
  }

  return (
    <section className="leyenda-origen" aria-labelledby={`${id}-titulo`}>
      <div className="leyenda-origen-encabezado">
        <h2 className="leyenda-origen-titulo" id={`${id}-titulo`}>
          Qué significa el origen
        </h2>
        <button type="button" className="boton-texto" aria-expanded={visible} aria-controls={`${id}-lista`} onClick={alternar}>
          {visible ? 'Ocultar' : 'Mostrar'}
        </button>
      </div>
      <dl className="leyenda-origen-lista" id={`${id}-lista`} hidden={!visible}>
        {entradas.map((e) => (
          <div key={e.clave} className="leyenda-origen-item">
            <dt>
              <span className={`etiqueta origen-${e.clave}`}>{e.termino}</span>
            </dt>
            <dd>{e.definicion}</dd>
          </div>
        ))}
      </dl>
    </section>
  )
}
