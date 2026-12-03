import { useEffect, useState } from 'react'
import { Link, Navigate, useParams } from 'react-router'
import { idDeRuta } from '../calificaciones/copia'
import { FUENTE_INGRESO, type FuenteIngreso } from '../calificaciones/fuenteIngreso'
import { FUENTE_MANTENCION, type FuenteMantencion } from '../calificaciones/fuenteMantencion'
import type { ResultadoCargar } from '../calificaciones/mantencion'
import { Aviso } from '../componentes/PantallaAcceso'
import { Cargando } from '../componentes/Cargando'
import IngresoCalificacionPage from './IngresoCalificacionPage'

/**
 * HU-10 · D28 C-7: /calificaciones/:id/copiar, solo para el analista (la ruta
 * usa SoloRoles y la base lo exige otra vez al grabar). Sigue el patrón de
 * ModificarCalificacionPage: carga la fila y reutiliza el formulario de ingreso
 * en modo `copia`; no duplica la página. Copiar no graba nada (C-3).
 * Si la corredora ya tiene el ajuste de una oficial, se copia el ajuste, que es
 * lo que el analista ve en la grilla.
 */
export default function CopiarCalificacionPage({
  fuente = FUENTE_INGRESO,
  mantencion = FUENTE_MANTENCION,
}: {
  fuente?: FuenteIngreso
  mantencion?: FuenteMantencion
}) {
  const { id: idTexto } = useParams()
  const id = idDeRuta(idTexto)
  const [carga, setCarga] = useState<{ id: number; r: ResultadoCargar } | null>(null)

  useEffect(() => {
    if (id === null) return
    let vigente = true
    mantencion.cargar(id).then((r) => vigente && setCarga({ id, r }))
    return () => {
      vigente = false
    }
  }, [id, mantencion])

  if (id === null) return <Navigate to="/calificaciones" replace />
  if (!carga || carga.id !== id) return <Cargando />
  const r = carga.r
  if (r.ok && 'ajusteId' in r) return <Navigate to={`/calificaciones/${r.ajusteId}/copiar`} replace />
  if (!r.ok) {
    return (
      <>
        <header className="contenido-encabezado">
          <h1 className="contenido-titulo">Copiar calificación</h1>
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
  return <IngresoCalificacionPage key={r.calificacion.id} fuente={fuente} copia={r.calificacion} />
}
