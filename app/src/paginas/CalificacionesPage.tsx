import { useCallback, useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from 'react'
import { Link, useLocation, useNavigate } from 'react-router'
import { useAuth } from '../auth/contexto'
import {
  COLUMNAS_FACTOR,
  OPCIONES_ORIGEN,
  POR_PAGINA,
  ejerciciosDisponibles,
  filtrosPorDefecto,
  mercadoPorDefecto,
  MERCADO_POR_DEFECTO,
  temasDeAviso,
  validarFiltros,
  type CatalogosGrilla,
  type FilaCalificacion,
  type FiltroOrigen,
  type FiltrosCalificaciones,
} from '../calificaciones/consulta'
import { FUENTE_CALIFICACIONES, type FuenteCalificaciones } from '../calificaciones/fuente'
import { FUENTE_MANTENCION, type FuenteMantencion } from '../calificaciones/fuenteMantencion'
import {
  TOPE_EXPORTACION,
  ejecutarExportacion,
  estadoBotonExportar,
  textoExportado,
  type ProgresoExportacion,
} from '../calificaciones/exportar'
import { estadoAcciones, estadoAccionesAdmin, NOTA_PUBLICAR, seleccionVigente } from '../calificaciones/seleccion'
import { DialogoEliminar } from '../calificaciones/DialogoEliminar'
import { LeyendaOrigen } from '../calificaciones/LeyendaOrigen'
import { etiquetasOrigen } from '../calificaciones/origen'
import { Aviso } from '../componentes/PantallaAcceso'
import { Ayuda } from '../componentes/Ayuda'
import { Cargando } from '../componentes/Cargando'
import { descargarArchivo } from '../lib/descarga'
import { celdaFactor, celdaFactorActualizacion, factorFueraDeRango } from '../lib/formato'

/**
 * HU-05 · Consultar calificaciones con filtros (RF-03, D22; prototipo EV2 pantallas 05 a 07 y Figura 14).
 * HU-08 · D25 E-6: el analista selecciona una fila y la modifica o la elimina.
 * HU-09 · D26 O-3 y O-4: el origen se lee con texto («Manual» + «Ajuste») y una leyenda única.
 * HU-14 · D29 P-1: el administrador selecciona una oficial para Corregir o Retirar, y publica una nueva.
 * HU-15 · RF-18/RF-19: el auditor consulta en solo lectura y exporta lo filtrado a CSV con fórmulas neutralizadas.
 * La RLS de la base decide qué filas ve cada rol; la página no decide permisos.
 */

type Estado =
  | { tipo: 'cargando' }
  | { tipo: 'error'; mensaje: string }
  | { tipo: 'listo'; filas: FilaCalificacion[]; total: number }

const CATALOGOS_VACIOS: CatalogosGrilla = { mercados: [], columnas: {}, corredoras: {} }
const ANGOSTA = '(max-width: 52rem)'

/** Pantalla angosta según el ancho disponible (media query, no el tipo de dispositivo). */
function useAngosta(): boolean {
  const [angosta, setAngosta] = useState(() => typeof window !== 'undefined' && window.matchMedia(ANGOSTA).matches)
  useEffect(() => {
    const mq = window.matchMedia(ANGOSTA)
    const cambio = () => setAngosta(mq.matches)
    mq.addEventListener('change', cambio)
    return () => mq.removeEventListener('change', cambio)
  }, [])
  return angosta
}

const numero = (n: number) => n.toLocaleString('es-CL')

/** `fuente` solo se reemplaza en la ruta de desarrollo (break-ui); en la app es Supabase. */
export default function CalificacionesPage({
  fuente = FUENTE_CALIFICACIONES,
  mantencion = FUENTE_MANTENCION,
}: {
  fuente?: FuenteCalificaciones
  mantencion?: FuenteMantencion
}) {
  const { estado: auth } = useAuth()
  const ubicacion = useLocation()
  const navegar = useNavigate()
  // HU-06 y HU-08: el aviso «Calificación grabada/modificada · secuencia N» llega en el estado de la navegación.
  const [avisoGrabada, setAvisoGrabada] = useState<string | null>(() => (ubicacion.state as { aviso?: string } | null)?.aviso ?? null)
  const avisoDeNavegacion = (ubicacion.state as { aviso?: string } | null)?.aviso
  useEffect(() => {
    // Se limpia el estado para que el aviso no vuelva al recargar o al volver atrás.
    if (avisoDeNavegacion) navegar(ubicacion.pathname, { replace: true, state: null })
  }, [avisoDeNavegacion, navegar, ubicacion.pathname])
  const perfil = auth.tipo === 'listo' ? auth.perfil : null
  const angosta = useAngosta()

  const [borrador, setBorrador] = useState<FiltrosCalificaciones>(() => filtrosPorDefecto())
  const [aplicados, setAplicados] = useState<FiltrosCalificaciones>(borrador)
  const [pagina, setPagina] = useState(1)
  const [recarga, setRecarga] = useState(0)
  const [estado, setEstado] = useState<Estado>({ tipo: 'cargando' })
  const [catalogos, setCatalogos] = useState<CatalogosGrilla>(CATALOGOS_VACIOS)
  const [catalogosListos, setCatalogosListos] = useState(false)
  const [errorFiltro, setErrorFiltro] = useState<string | null>(null)
  const [anuncio, setAnuncio] = useState('')
  const [hojaAbierta, setHojaAbierta] = useState(false)
  // HU-08 · E-6 y HU-14 · P-1: una fila seleccionada a la vez (el analista y el administrador).
  const [seleccion, setSeleccion] = useState<number | null>(null)
  const [eliminando, setEliminando] = useState<{ fila: FilaCalificacion; modo: 'eliminar' | 'retirar' } | null>(null)
  // HU-15 · RF-19: exportación paginada a CSV del auditor, cancelable al cambiar filtros o desmontar.
  const [exportando, setExportando] = useState<ProgresoExportacion | null>(null)
  const [avisoExportar, setAvisoExportar] = useState<{ tono: 'info' | 'error'; texto: string } | null>(null)
  const abortarExportacion = useRef<AbortController | null>(null)
  const grupoSeleccion = useId()
  const esRecarga = useRef(false)
  const botonFiltros = useRef<HTMLButtonElement>(null)
  const hojaEstuvoAbierta = useRef(false)

  // Al cerrar la hoja, el foco vuelve al botón que la abrió (teclado y lector de pantalla).
  useEffect(() => {
    if (hojaAbierta) hojaEstuvoAbierta.current = true
    else if (hojaEstuvoAbierta.current) {
      hojaEstuvoAbierta.current = false
      botonFiltros.current?.focus()
    }
  }, [hojaAbierta])

  // Catálogos: mercados (filtro), nombres oficiales de F8 a F37 y corredoras.
  useEffect(() => {
    let vigente = true
    fuente
      .catalogos()
      .then((c) => {
        if (!vigente) return
        setCatalogos(c)
        // Z-4: si `AC` no está en el catálogo, el filtro inicial pasa al primer mercado y se busca con él.
        const mercado = mercadoPorDefecto(c.mercados)
        if (mercado !== MERCADO_POR_DEFECTO) {
          setBorrador((f) => (f.mercado === MERCADO_POR_DEFECTO ? { ...f, mercado } : f))
          setAplicados((f) => (f.mercado === MERCADO_POR_DEFECTO ? { ...f, mercado } : f))
        }
      })
      .catch(() => {
        /* sin catálogo: el filtro de mercado ofrece el valor por defecto y los encabezados quedan sin nombre */
      })
      .finally(() => vigente && setCatalogosListos(true))
    return () => {
      vigente = false
    }
  }, [fuente])

  // La página actual con los filtros aplicados. `recarga` la vuelve a pedir tras un aviso de Realtime.
  useEffect(() => {
    let vigente = true
    fuente.consultar(aplicados, pagina).then((r) => {
      if (!vigente) return
      if (!r.ok) {
        esRecarga.current = false
        return setEstado({ tipo: 'error', mensaje: r.mensaje })
      }
      setEstado({ tipo: 'listo', filas: r.filas, total: r.total })
      // E-6: si la fila seleccionada ya no está (otro la eliminó), la selección se limpia.
      setSeleccion((s) => seleccionVigente(s, r.filas))
      if (r.pagina !== pagina) setPagina(r.pagina)
      if (esRecarga.current) {
        esRecarga.current = false
        // Se limpia y se vuelve a poner para que el lector de pantalla lo anuncie cada vez.
        setAnuncio('')
        requestAnimationFrame(() => setAnuncio('Grilla actualizada'))
      }
    })
    return () => {
      vigente = false
    }
  }, [aplicados, pagina, recarga, fuente])

  // Aviso de cambios (adenda de D22, C-7d). Se cancela al salir de la página (y al cerrar sesión, que la desmonta).
  const rol = perfil?.rol ?? null
  const corredoraId = perfil?.corredora?.id ?? null
  const idsCorredoras = Object.keys(catalogos.corredoras).join(',')
  useEffect(() => {
    if (!rol || !catalogosListos) return
    const ids = idsCorredoras ? idsCorredoras.split(',').map(Number) : []
    return fuente.suscribir(temasDeAviso(rol, corredoraId, ids), () => {
      esRecarga.current = true
      setRecarga((n) => n + 1)
    })
  }, [fuente, rol, corredoraId, idsCorredoras, catalogosListos])

  const buscar = useCallback(
    (e?: FormEvent<HTMLFormElement>) => {
      e?.preventDefault()
      const invalido = validarFiltros(borrador)
      if (invalido) return setErrorFiltro(invalido)
      abortarExportacion.current?.abort()
      abortarExportacion.current = null
      setExportando(null)
      setAvisoExportar(null)
      setErrorFiltro(null)
      setEstado({ tipo: 'cargando' })
      setAplicados({ ...borrador })
      setPagina(1)
      setHojaAbierta(false)
    },
    [borrador],
  )

  const limpiar = useCallback(() => {
    const f = filtrosPorDefecto(new Date(), catalogos.mercados)
    abortarExportacion.current?.abort()
    abortarExportacion.current = null
    setExportando(null)
    setAvisoExportar(null)
    setBorrador(f)
    setErrorFiltro(null)
    setEstado({ tipo: 'cargando' })
    setAplicados(f)
    setPagina(1)
    setHojaAbierta(false)
  }, [catalogos.mercados])

  // Si la página se desmonta o cambian los filtros aplicados, se cancela cualquier exportación en curso.
  useEffect(() => {
    return () => {
      abortarExportacion.current?.abort()
      abortarExportacion.current = null
    }
  }, [aplicados])

  const exportarCsv = useCallback(async () => {
    if (exportando || estado.tipo !== 'listo' || estado.total <= 0 || estado.total > TOPE_EXPORTACION) return
    abortarExportacion.current?.abort()
    const controlador = new AbortController()
    abortarExportacion.current = controlador
    setAvisoExportar(null)
    setExportando({ cargadas: 0, total: estado.total })

    const r = await ejecutarExportacion(aplicados, catalogos.corredoras, fuente.exportar, descargarArchivo, {
      senal: controlador.signal,
      alAvanzar: (cargadas, totalActual) => {
        if (!controlador.signal.aborted) setExportando({ cargadas, total: totalActual })
      },
    })

    if (abortarExportacion.current === controlador) {
      abortarExportacion.current = null
      setExportando(null)
    }
    if (!r.ok) {
      if (!r.cancelado) setAvisoExportar({ tono: 'error', texto: r.mensaje })
      return
    }
    setAvisoExportar({ tono: 'info', texto: textoExportado(r.total) })
  }, [aplicados, catalogos.corredoras, estado, exportando, fuente])

  function irA(p: number) {
    setEstado({ tipo: 'cargando' })
    setPagina(p)
  }

  if (!perfil) return null
  const esAuditor = perfil.rol === 'auditor'
  const esAnalista = perfil.rol === 'analista'
  const esAdmin = perfil.rol === 'administrador'
  const conSeleccion = esAnalista || esAdmin
  const filaSeleccionada = estado.tipo === 'listo' ? (estado.filas.find((f) => f.id === seleccion) ?? null) : null
  const acciones = estadoAcciones(filaSeleccionada)
  const accionesAdmin = estadoAccionesAdmin(filaSeleccionada)
  const notaAcciones = filaSeleccionada
    ? filaSeleccionada.corredorId === null
      ? `${acciones.modificar.nota} ${acciones.eliminar.nota}`
      : `Seleccionada: ${filaSeleccionada.instrumento} · ${filaSeleccionada.fechaPago} · secuencia ${filaSeleccionada.secuencia}.`
    : acciones.modificar.nota
  const total = estado.tipo === 'listo' ? estado.total : 0
  const estadoExportar = estadoBotonExportar(estado.tipo, total, exportando)
  const desdeN = total === 0 ? 0 : (pagina - 1) * POR_PAGINA + 1
  const hastaN = Math.min(pagina * POR_PAGINA, total)
  const nombreMercado = catalogos.mercados.find((m) => m.valor === aplicados.mercado)?.texto ?? aplicados.mercado
  const textoOrigen = OPCIONES_ORIGEN.find((o) => o.valor === aplicados.origen)?.texto ?? ''

  const formulario = (
    <FormularioFiltros
      borrador={borrador}
      setBorrador={setBorrador}
      mercados={catalogos.mercados}
      onBuscar={buscar}
      onLimpiar={limpiar}
      enHoja={angosta}
    />
  )

  return (
    <>
      <header className="contenido-encabezado encabezado-con-accion">
        <div>
        <h1 className="contenido-titulo">Calificaciones tributarias</h1>
        <p className="contenido-texto">
          {esAuditor
            ? 'Vista de solo lectura de todas las calificaciones (oficiales y de cada corredora).'
            : perfil.rol === 'analista'
              ? `Ves la versión oficial de la Bolsa y los ajustes de ${perfil.corredora?.razonSocial ?? 'tu corredora'}.`
              : 'Administras la versión oficial de la Bolsa.'}
        </p>
        </div>
        {/* HU-06 · D23 M-5, HU-08 · D25 E-6 y HU-10 · D28 C-1: solo el analista ingresa, modifica, copia y elimina; los demás roles no ven los botones */}
        {esAnalista && (
          <div className="acciones-grilla">
            <div className="acciones-grilla-botones">
              <button
                type="button"
                className="boton boton-secundario"
                disabled={!acciones.modificar.habilitado}
                aria-describedby={`${grupoSeleccion}-nota`}
                onClick={() => filaSeleccionada && navegar(`/calificaciones/${filaSeleccionada.id}/modificar`)}
              >
                Modificar
              </button>
              {/* HU-10 · D28 C-2: cualquier fila seleccionada, también una oficial; su nota se anuncia aparte */}
              <button
                type="button"
                className="boton boton-secundario"
                disabled={!acciones.copiar.habilitado}
                aria-describedby={`${grupoSeleccion}-copiar-nota`}
                onClick={() => filaSeleccionada && navegar(`/calificaciones/${filaSeleccionada.id}/copiar`)}
              >
                Copiar
              </button>
              <button
                type="button"
                className="boton boton-secundario boton-texto-peligro"
                disabled={!acciones.eliminar.habilitado}
                aria-describedby={`${grupoSeleccion}-nota`}
                onClick={() => filaSeleccionada && setEliminando({ fila: filaSeleccionada, modo: 'eliminar' })}
              >
                Eliminar
              </button>
              {/* HU-11 · D27 A-1 */}
              <Link to="/calificaciones/carga" className="boton boton-secundario">
                Carga x Factor
              </Link>
              {/* HU-13 · D31 C-1 */}
              <Link to="/calificaciones/carga-montos" className="boton boton-secundario">
                Carga x Monto
              </Link>
              <Link to="/calificaciones/nueva" className="boton boton-primario">
                Ingresar calificación
              </Link>
            </div>
            <p className="acciones-grilla-nota" id={`${grupoSeleccion}-nota`} aria-live="polite">
              {notaAcciones}
            </p>
            <span className="sr-only" id={`${grupoSeleccion}-copiar-nota`}>
              {acciones.copiar.nota}
            </span>
          </div>
        )}
        {/* HU-14 · D29 P-1: solo el administrador publica, corrige y retira oficiales; el analista y el auditor no ven estos botones */}
        {esAdmin && (
          <div className="acciones-grilla">
            <div className="acciones-grilla-botones">
              <button
                type="button"
                className="boton boton-secundario"
                disabled={!accionesAdmin.corregir.habilitado}
                aria-describedby={`${grupoSeleccion}-corregir-nota`}
                onClick={() => filaSeleccionada && navegar(`/calificaciones/${filaSeleccionada.id}/corregir`)}
              >
                Corregir
              </button>
              <button
                type="button"
                className="boton boton-secundario boton-texto-peligro"
                disabled={!accionesAdmin.retirar.habilitado}
                aria-describedby={`${grupoSeleccion}-retirar-nota`}
                onClick={() => filaSeleccionada && setEliminando({ fila: filaSeleccionada, modo: 'retirar' })}
              >
                Retirar
              </button>
              <Link to="/calificaciones/oficial/nueva" className="boton boton-primario" aria-describedby={`${grupoSeleccion}-publicar-nota`}>
                Publicar calificación
              </Link>
            </div>
            <p className="acciones-grilla-nota" id={`${grupoSeleccion}-nota`} aria-live="polite">
              {filaSeleccionada
                ? `Seleccionada: ${filaSeleccionada.instrumento} · ${filaSeleccionada.fechaPago} · secuencia ${filaSeleccionada.secuencia}.`
                : accionesAdmin.corregir.nota}
            </p>
            <span className="sr-only" id={`${grupoSeleccion}-corregir-nota`}>
              {accionesAdmin.corregir.nota}
            </span>
            <span className="sr-only" id={`${grupoSeleccion}-retirar-nota`}>
              {accionesAdmin.retirar.nota}
            </span>
            <span className="sr-only" id={`${grupoSeleccion}-publicar-nota`}>
              {NOTA_PUBLICAR}
            </span>
          </div>
        )}
        {/* HU-15 · RF-19: solo el auditor exporta las calificaciones filtradas a CSV; cero botones de modificación */}
        {esAuditor && (
          <div className="acciones-grilla">
            <div className="acciones-grilla-botones">
              <button
                type="button"
                className="boton boton-primario"
                disabled={!estadoExportar.habilitado}
                aria-busy={exportando !== null}
                aria-describedby={`${grupoSeleccion}-exportar-nota`}
                onClick={() => void exportarCsv()}
              >
                {estadoExportar.textoBoton}
              </button>
            </div>
            <p className="acciones-grilla-nota" id={`${grupoSeleccion}-exportar-nota`} aria-live="polite">
              {estadoExportar.nota}
            </p>
          </div>
        )}
      </header>

      {avisoGrabada && <Aviso tono="info">{avisoGrabada}</Aviso>}
      {avisoExportar && <Aviso tono={avisoExportar.tono}>{avisoExportar.texto}</Aviso>}

      {eliminando && (
        <DialogoEliminar
          fila={eliminando.fila}
          modo={eliminando.modo}
          fuente={mantencion}
          alCerrar={(secuencia) => {
            const modo = eliminando.modo
            setEliminando(null)
            if (secuencia === null) return
            setAvisoGrabada(`Calificación ${modo === 'retirar' ? 'retirada' : 'eliminada'} · secuencia ${secuencia}`)
            setSeleccion(null)
            esRecarga.current = true
            setRecarga((n) => n + 1)
          }}
        />
      )}

      {angosta ? (
        <>
          <div className="filtros-resumen" aria-label="Filtros aplicados">
            <button
              ref={botonFiltros}
              type="button"
              className="boton boton-secundario boton-filtros"
              onClick={() => setHojaAbierta(true)} aria-haspopup="dialog">
              <svg viewBox="0 0 16 16" width="16" height="16" aria-hidden="true">
                <path d="M2 3.5h12L9.5 9v3.5l-3 1.5V9z" fill="none" stroke="currentColor" strokeWidth="1.4" strokeLinejoin="round" />
              </svg>
              Filtros
            </button>
            <span className="chip">{nombreMercado}</span>
            <span className="chip">{aplicados.origen === 'TODOS' ? 'Todos los orígenes' : textoOrigen}</span>
            <span className="chip tabular">{aplicados.ejercicio}</span>
          </div>
          {hojaAbierta && (
            <HojaFiltros alCerrar={() => setHojaAbierta(false)} error={errorFiltro}>
              {formulario}
            </HojaFiltros>
          )}
        </>
      ) : (
        formulario
      )}

      {errorFiltro && !hojaAbierta && <Aviso tono="error">{errorFiltro}</Aviso>}

      <LeyendaOrigen rol={perfil.rol} />

      <section className="tarjeta tabla-tarjeta" aria-busy={estado.tipo === 'cargando'}>
        <p className="sr-only" aria-live="polite" aria-atomic="true">
          {anuncio}
        </p>
        {estado.tipo === 'cargando' && <Cargando />}
        {estado.tipo === 'error' && (
          <div className="vacio" role="alert">
            <p>{estado.mensaje}</p>
            <button type="button" className="boton boton-secundario vacio-accion" onClick={() => {
                setEstado({ tipo: 'cargando' })
                setRecarga((n) => n + 1)
              }}
            >
              Reintentar
            </button>
          </div>
        )}
        {estado.tipo === 'listo' && estado.filas.length === 0 && (
          <div className="vacio">
            <p>No hay registros</p>
          </div>
        )}
        {estado.tipo === 'listo' && estado.filas.length > 0 && (
          <>
            <p className="desliza-aviso" aria-hidden="true">
              Desliza la grilla hacia los lados para ver los factores 8 a 37.
            </p>
            <div className="tabla-desplazable" tabIndex={0} role="region" aria-label="Grilla de calificaciones">
              <table className={`tabla tabla-calificaciones${esAuditor ? ' con-corredora' : ''}${conSeleccion ? ' con-seleccion' : ''}`}>
                <caption className="sr-only">
                  {`${numero(estado.total)} ${estado.total === 1 ? 'calificación' : 'calificaciones'} · ${nombreMercado} · ${aplicados.ejercicio} · ${
                    aplicados.origen === 'TODOS' ? 'todos los orígenes' : `origen ${textoOrigen}`
                  }. Filas ${numero(desdeN)} a ${numero(hastaN)}.`}
                </caption>
                <thead>
                  <tr>
                    {conSeleccion && (
                      <th scope="col" className="col-seleccion">
                        <span className="sr-only">Seleccionar</span>
                      </th>
                    )}
                    {esAuditor && <th scope="col">Corredora</th>}
                    <th scope="col">Ejercicio</th>
                    <th scope="col">Mercado</th>
                    <th scope="col" className="col-fija">
                      Instrumento
                    </th>
                    <th scope="col">Fecha de pago</th>
                    <th scope="col">Descripción</th>
                    <th scope="col" className="num">
                      Secuencia
                    </th>
                    <th scope="col">ISFUT</th>
                    <th scope="col">Origen</th>
                    <th scope="col" className="num">
                      Factor de actualización
                    </th>
                    {COLUMNAS_FACTOR.map((n) => (
                      <th key={n} scope="col" className="num">
                        {/* Z-9: el nombre oficial (D6) con ayuda propia, no con `title` */}
                        <Ayuda texto={catalogos.columnas[n] ?? `Columna ${n} de la DJ 1949`}>F{n}</Ayuda>
                      </th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {estado.filas.map((f) => (
                    <Fila
                      key={f.id}
                      fila={f}
                      esAuditor={esAuditor}
                      corredoras={catalogos.corredoras}
                      seleccion={conSeleccion ? { grupo: grupoSeleccion, marcada: f.id === seleccion, alSeleccionar: () => setSeleccion(f.id) } : null}
                    />
                  ))}
                </tbody>
              </table>
            </div>
            <footer className="paginacion">
              <p className="paginacion-texto">
                Filas {numero(desdeN)}–{numero(hastaN)} de {numero(total)}
              </p>
              <div className="paginacion-botones">
                <button type="button" className="boton boton-secundario" disabled={pagina <= 1} onClick={() => irA(pagina - 1)}>
                  Anterior
                </button>
                <button type="button" className="boton boton-secundario" disabled={hastaN >= total} onClick={() => irA(pagina + 1)}>
                  Siguiente
                </button>
              </div>
            </footer>
          </>
        )}
      </section>
    </>
  )
}

function FormularioFiltros({
  borrador,
  setBorrador,
  mercados,
  onBuscar,
  onLimpiar,
  enHoja,
}: {
  borrador: FiltrosCalificaciones
  setBorrador: (f: FiltrosCalificaciones) => void
  mercados: { valor: string; texto: string }[]
  onBuscar: (e?: FormEvent<HTMLFormElement>) => void
  onLimpiar: () => void
  enHoja: boolean
}) {
  const id = useId()
  // Sin catálogo todavía: el valor por defecto sigue siendo elegible.
  const opcionesMercado = mercados.length > 0 ? mercados : [{ valor: borrador.mercado, texto: borrador.mercado }]
  return (
    <form className={enHoja ? 'filtros filtros-hoja' : 'tarjeta filtros'} onSubmit={onBuscar} aria-label="Filtros de calificaciones">
      <div className="campo">
        <label htmlFor={`${id}-mercado`}>Mercado</label>
        <select id={`${id}-mercado`} value={borrador.mercado} onChange={(e) => setBorrador({ ...borrador, mercado: e.target.value })}>
          {opcionesMercado.map((m) => (
            <option key={m.valor} value={m.valor}>
              {m.texto}
            </option>
          ))}
        </select>
      </div>
      <div className="campo">
        <label htmlFor={`${id}-origen`}>Origen</label>
        <select
          id={`${id}-origen`}
          value={borrador.origen}
          onChange={(e) => setBorrador({ ...borrador, origen: e.target.value as FiltroOrigen })}
        >
          {OPCIONES_ORIGEN.map((o) => (
            <option key={o.valor} value={o.valor}>
              {o.texto}
            </option>
          ))}
        </select>
      </div>
      <div className="campo">
        <label htmlFor={`${id}-periodo`}>Período comercial</label>
        <select
          id={`${id}-periodo`}
          value={borrador.ejercicio}
          onChange={(e) => setBorrador({ ...borrador, ejercicio: Number(e.target.value) })}
        >
          {ejerciciosDisponibles().map((a) => (
            <option key={a} value={a}>
              {a}
            </option>
          ))}
        </select>
      </div>
      <div className="filtros-acciones">
        {enHoja ? (
          <>
            <button type="button" className="boton boton-secundario" onClick={onLimpiar}>
              Limpiar
            </button>
            <button type="submit" className="boton boton-primario">
              Buscar
            </button>
          </>
        ) : (
          <>
            <button type="submit" className="boton boton-primario">
              Buscar
            </button>
            <button type="button" className="boton boton-secundario" onClick={onLimpiar}>
              Limpiar
            </button>
          </>
        )}
      </div>
    </form>
  )
}

/** Hoja inferior de filtros en pantallas angostas (D22 C-9). <dialog> nativo: atrapa el foco y Esc la cierra. */
function HojaFiltros({ alCerrar, error, children }: { alCerrar: () => void; error: string | null; children: ReactNode }) {
  const ref = useRef<HTMLDialogElement>(null)
  const tituloId = useId()
  useEffect(() => {
    const d = ref.current
    if (d && !d.open) d.showModal()
    return () => d?.close()
  }, [])
  return (
    <dialog
      ref={ref}
      className="hoja"
      aria-labelledby={tituloId}
      onCancel={(e) => {
        e.preventDefault()
        alCerrar()
      }}
      onClick={(e) => {
        // Un toque en el fondo (fuera de la hoja) la cierra, como en el prototipo.
        if (e.target === e.currentTarget) alCerrar()
      }}
    >
      <div className="hoja-asa" aria-hidden="true" />
      <div className="hoja-encabezado">
        <h2 id={tituloId} className="dialogo-titulo">
          Filtros
        </h2>
        <button type="button" className="boton-cerrar" onClick={alCerrar} aria-label="Cerrar filtros">
          <svg viewBox="0 0 16 16" width="16" height="16" aria-hidden="true">
            <path d="M4 4l8 8M12 4l-8 8" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" />
          </svg>
        </button>
      </div>
      {error && <Aviso tono="error">{error}</Aviso>}
      {children}
    </dialog>
  )
}

function Fila({
  fila,
  esAuditor,
  corredoras,
  seleccion,
}: {
  fila: FilaCalificacion
  esAuditor: boolean
  corredoras: Record<number, string>
  /** HU-08 · E-6 y HU-14 · P-1: para el analista y el administrador. Un grupo de radios: clic en la fila o flechas del teclado. */
  seleccion: { grupo: string; marcada: boolean; alSeleccionar: () => void } | null
}) {
  const corredora = fila.corredorId == null ? 'Bolsa' : (corredoras[fila.corredorId] ?? `Corredora #${fila.corredorId}`)
  return (
    <tr
      className={seleccion?.marcada ? 'fila-seleccionada' : undefined}
      onClick={
        seleccion
          ? (e) => {
              // Un clic en la ayuda de una celda no cambia la selección.
              if ((e.target as HTMLElement).closest('.ayuda')) return
              seleccion.alSeleccionar()
            }
          : undefined
      }
    >
      {seleccion && (
        <td className="col-seleccion">
          <input
            type="radio"
            name={seleccion.grupo}
            checked={seleccion.marcada}
            onChange={seleccion.alSeleccionar}
            aria-label={`Seleccionar ${fila.instrumento}, ${fila.fechaPago}, secuencia ${fila.secuencia}${fila.corredorId === null ? ' (oficial)' : ''}`}
          />
        </td>
      )}
      {esAuditor && (
        <td className="col-persona">
          <Ayuda texto={corredora} className="recorte" soloSiRecortado>
            {corredora}
          </Ayuda>
        </td>
      )}
      <td className="tabular">{fila.ejercicio}</td>
      <td>{fila.mercado}</td>
      <th scope="row" className="col-fija nowrap">
        {fila.instrumento}
      </th>
      <td className="nowrap tabular">{fila.fechaPago}</td>
      <td className="col-descripcion">
        <Ayuda texto={fila.descripcion} className="recorte" soloSiRecortado>
          {fila.descripcion}
        </Ayuda>
      </td>
      <td className="num tabular">{fila.secuencia}</td>
      <td>{fila.isfut ? 'Sí' : 'No'}</td>
      <td className="col-origen">
        {/* D26 O-3: texto, no solo color; un ajuste muestra «Manual» y «Ajuste» */}
        <span className="etiquetas-origen">
          {etiquetasOrigen(fila).map((e) => (
            <span key={e.clave} className={`etiqueta origen-${e.clave}`}>
              {e.texto}
            </span>
          ))}
        </span>
      </td>
      <td className="num tabular nowrap">{celdaFactorActualizacion(fila.factorActualizacion)}</td>
      {fila.factores.map((v, i) => {
        const fuera = factorFueraDeRango(v)
        return (
          <td key={COLUMNAS_FACTOR[i]} className={`num tabular nowrap${fuera ? ' celda-fuera-de-rango' : ''}`}>
            {fuera ? <Ayuda texto="Fuera del rango permitido (0 a 1)">{celdaFactor(v)}</Ayuda> : celdaFactor(v)}
          </td>
        )
      })}
    </tr>
  )
}
