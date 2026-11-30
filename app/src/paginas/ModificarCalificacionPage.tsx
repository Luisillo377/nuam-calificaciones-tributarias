import { useEffect, useState } from 'react'
import { Link, Navigate, useParams } from 'react-router'
import { FUENTE_INGRESO, type FuenteIngreso } from '../calificaciones/fuenteIngreso'
import { FUENTE_MANTENCION, type FuenteMantencion } from '../calificaciones/fuenteMantencion'
import type { ResultadoCargar } from '../calificaciones/mantencion'
import { Aviso } from '../componentes/PantallaAcceso'
import { Cargando } from '../componentes/Cargando'
import IngresoCalificacionPage from './IngresoCalificacionPage'

/**
 * HU-08 · D25 E-7: /calificaciones/:id/modificar, solo para el analista (la ruta
 * usa SoloRoles y la base lo exige otra vez). Carga la fila y reutiliza el
 * formulario de la HU-06 y la HU-07 en modo modificación; no duplica la página.
 * Si la corredora ya tiene el ajuste de una oficial, abre el ajuste (adenda de D25, H-1).
 */
export default function ModificarCalificacionPage({
  fuente = FUENTE_INGRESO,
  mantencion = FUENTE_MANTENCION,
}: {
  fuente?: FuenteIngreso
  mantencion?: FuenteMantencion
}) {
  const { id: idTexto } = useParams()
  const id = idTexto && /^[1-9]\d{0,17}$/.test(idTexto) ? Number(idTexto) : null
  const [carga, setCarga] = useState<{ id: number; vuelta: number; r: ResultadoCargar } | null>(null)
  const [vuelta, setVuelta] = useState(0)

  useEffect(() => {
    if (id === null) return
    let vigente = true
    mantencion.cargar(id).then((r) => vigente && setCarga({ id, vuelta, r }))
    return () => {
      vigente = false
    }
  }, [id, vuelta, mantencion])

  if (id === null) return <Navigate to="/calificaciones" replace />
  if (!carga || carga.id !== id || carga.vuelta !== vuelta) return <Cargando />
  const r = carga.r
  if (r.ok && 'ajusteId' in r) return <Navigate to={`/calificaciones/${r.ajusteId}/modificar`} replace />
  if (!r.ok) {
    return (
      <>
        <header className="contenido-encabezado">
          <h1 className="contenido-titulo">Modificar calificación</h1>
        </header>
        <Aviso tono="error">{r.mensaje}</Aviso>
        <p>
          <Link to="/calificaciones" className="boton boton-secundario">
            Volver a la grilla
          </Link>
        </p>
      </>
    )
  }
  return (
    <IngresoCalificacionPage
      // Una versión nueva de la fila vuelve a montar el formulario con sus datos.
      key={`${r.calificacion.id}-${r.calificacion.version}-${vuelta}`}
      fuente={fuente}
      edicion={{ calificacion: r.calificacion, mantencion, alRecargar: () => setVuelta((n) => n + 1) }}
    />
  )
}
