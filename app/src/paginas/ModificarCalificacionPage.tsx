import { useEffect, useState } from 'react'
import { Link, Navigate, useParams } from 'react-router'
import { idDeRuta } from '../calificaciones/copia'
import { FUENTE_INGRESO, type FuenteIngreso } from '../calificaciones/fuenteIngreso'
import { FUENTE_MANTENCION, type FuenteMantencion } from '../calificaciones/fuenteMantencion'
import type { ResultadoCargar } from '../calificaciones/mantencion'
import { MENSAJE_SOLO_CORREGIR_OFICIAL, tituloFormulario } from '../calificaciones/publicacion'
import { Aviso } from '../componentes/PantallaAcceso'
import { Cargando } from '../componentes/Cargando'
import IngresoCalificacionPage from './IngresoCalificacionPage'

/**
 * HU-08 · D25 E-7: /calificaciones/:id/modificar, solo para el analista (la ruta
 * usa SoloRoles y la base lo exige otra vez). Carga la fila y reutiliza el
 * formulario de la HU-06 y la HU-07 en modo modificación; no duplica la página.
 * Si la corredora ya tiene el ajuste de una oficial, abre el ajuste (adenda de D25, H-1).
 * HU-14 · D29 P-5: en modo `oficial` es /calificaciones/:id/corregir, solo para el
 * administrador: corrige la oficial en el mismo registro y nunca abre un ajuste.
 */
export default function ModificarCalificacionPage({
  fuente = FUENTE_INGRESO,
  mantencion = FUENTE_MANTENCION,
  oficial = false,
}: {
  fuente?: FuenteIngreso
  mantencion?: FuenteMantencion
  /** HU-14: el administrador corrige una oficial. */
  oficial?: boolean
}) {
  const { id: idTexto } = useParams()
  const id = idDeRuta(idTexto)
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
  if (r.ok && 'ajusteId' in r && !oficial) return <Navigate to={`/calificaciones/${r.ajusteId}/modificar`} replace />
  // HU-14: al corregir solo vale una oficial (la RLS no le muestra otra cosa al administrador).
  const noEsOficial = r.ok && ('ajusteId' in r || (oficial && !r.calificacion.esOficial))
  if (!r.ok || 'ajusteId' in r || noEsOficial) {
    const mensaje = r.ok ? MENSAJE_SOLO_CORREGIR_OFICIAL : r.mensaje
    return (
      <>
        <header className="contenido-encabezado">
          <h1 className="contenido-titulo">{tituloFormulario(true, false, oficial)}</h1>
        </header>
        <Aviso tono="error">{mensaje}</Aviso>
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
      oficial={oficial}
    />
  )
}
