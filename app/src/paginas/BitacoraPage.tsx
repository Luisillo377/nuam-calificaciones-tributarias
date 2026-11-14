import { Fragment, useEffect, useMemo, useState, type FormEvent } from 'react'
import { supabase } from '../lib/supabase'
import { Aviso } from '../componentes/PantallaAcceso'
import { Cargando } from '../componentes/Cargando'
import {
  POR_PAGINA,
  consultarBitacora,
  filtrosPorDefecto,
  formatearFechaHora,
  type Accion,
  type FilaBitacora,
  type FiltrosBitacora,
  type ResultadoBitacora,
} from '../bitacora/consulta'
import { diferencias } from '../bitacora/diferencias'

/**
 * HU-03 · Bitácora de auditoría (prototipo EV2, pantallas 26 y 28).
 * Solo lectura para auditor y administrador: no hay acciones de edición.
 * La RLS de la base (bitacora_select) es la que decide quién la ve.
 */

const ACCIONES: Record<Accion, { texto: string; clase: string }> = {
  INSERT: { texto: 'Creó', clase: 'etiqueta-creo' },
  UPDATE: { texto: 'Modificó', clase: 'etiqueta-modifico' },
  DELETE: { texto: 'Eliminó', clase: 'etiqueta-elimino' },
}
const ORIGENES: Record<string, { texto: string; clase: string }> = {
  SISTEMA: { texto: 'Sistema', clase: 'origen-sistema' },
  MANUAL: { texto: 'Manual', clase: 'origen-manual' },
  ARCHIVO: { texto: 'Archivo', clase: 'origen-archivo' },
}

export type Opcion = { valor: string; texto: string }
type Estado = { tipo: 'cargando' } | { tipo: 'error' } | { tipo: 'listo'; filas: FilaBitacora[]; total: number }

export interface FuenteBitacora {
  cargar: (f: FiltrosBitacora) => Promise<ResultadoBitacora>
  cargarOpciones: () => Promise<{ corredoras: Opcion[]; usuarios: Opcion[] }>
}

/** Opciones de los filtros (auditor y administrador pueden leer ambas tablas por RLS). */
async function opcionesReales() {
  const [c, u] = await Promise.all([
    supabase.from('corredores').select('id, razon_social').order('razon_social'),
    supabase.from('usuarios').select('id, nombre').order('nombre'),
  ])
  return {
    corredoras: (c.data ?? []).map((x) => ({ valor: String(x.id), texto: x.razon_social })),
    usuarios: (u.data ?? []).map((x) => ({ valor: x.id, texto: x.nombre })),
  }
}

const FUENTE_REAL: FuenteBitacora = { cargar: consultarBitacora, cargarOpciones: opcionesReales }

/** `fuente` solo se reemplaza en la ruta de desarrollo (break-ui); en la app es Supabase. */
export default function BitacoraPage({ fuente = FUENTE_REAL }: { fuente?: FuenteBitacora }) {
  const [borrador, setBorrador] = useState<FiltrosBitacora>(() => filtrosPorDefecto())
  const [aplicados, setAplicados] = useState<FiltrosBitacora>(borrador)
  const [estado, setEstado] = useState<Estado>({ tipo: 'cargando' })
  const [errorFiltro, setErrorFiltro] = useState<string | null>(null)
  const [abierta, setAbierta] = useState<number | null>(null)
  const [corredoras, setCorredoras] = useState<Opcion[]>([])
  const [usuarios, setUsuarios] = useState<Opcion[]>([])

  useEffect(() => {
    let vigente = true
    fuente
      .cargarOpciones()
      .then((o) => {
        if (!vigente) return
        setCorredoras(o.corredoras)
        setUsuarios(o.usuarios)
      })
      .catch(() => {
        /* sin opciones: los filtros por corredora y usuario quedan en «Todas» */
      })
    return () => {
      vigente = false
    }
  }, [fuente])

  useEffect(() => {
    let vigente = true
    fuente
      .cargar(aplicados)
      .then((r) => {
        if (!vigente) return
        setEstado({ tipo: 'listo', filas: r.filas, total: r.total })
        setAbierta(null)
      })
      .catch(() => vigente && setEstado({ tipo: 'error' }))
    return () => {
      vigente = false
    }
  }, [aplicados, fuente])

  function buscar(e: FormEvent<HTMLFormElement>) {
    e.preventDefault()
    if (!borrador.desde || !borrador.hasta) return setErrorFiltro('Indica las fechas «Desde» y «Hasta».')
    if (borrador.desde > borrador.hasta) return setErrorFiltro('La fecha «Desde» no puede ser posterior a «Hasta».')
    setErrorFiltro(null)
    setEstado({ tipo: 'cargando' })
    setAplicados({ ...borrador, cursores: [] })
  }

  function limpiar() {
    const f = filtrosPorDefecto()
    setBorrador(f)
    setErrorFiltro(null)
    setEstado({ tipo: 'cargando' })
    setAplicados(f)
  }

  const pagina = aplicados.cursores.length

  /** Siguiente: el cursor es la última fila visible. Anterior: se descarta el último cursor. */
  function irSiguiente() {
    if (estado.tipo !== 'listo') return
    const ultima = estado.filas.at(-1)
    if (!ultima) return
    setEstado({ tipo: 'cargando' })
    setAplicados((f) => ({ ...f, cursores: [...f.cursores, { fecha_hora: ultima.fecha_hora, id: ultima.id }] }))
  }

  function irAnterior() {
    setEstado({ tipo: 'cargando' })
    setAplicados((f) => ({ ...f, cursores: f.cursores.slice(0, -1) }))
  }

  const total = estado.tipo === 'listo' ? estado.total : 0
  const desdeN = pagina * POR_PAGINA + 1
  const hastaN = Math.min((pagina + 1) * POR_PAGINA, total)
  const hayAnterior = pagina > 0
  const haySiguiente = hastaN < total

  return (
    <>
      <header className="contenido-encabezado">
        <h1 className="contenido-titulo">Bitácora de auditoría</h1>
        <p className="contenido-texto">
          Quién creó, modificó o eliminó cada calificación, con sus valores anteriores y nuevos. Solo lectura.
        </p>
      </header>

      <form className="tarjeta filtros" onSubmit={buscar} aria-label="Filtros de la bitácora">
        <div className="campo">
          <label htmlFor="f-desde">Desde</label>
          <input
            id="f-desde"
            type="date"
            value={borrador.desde}
            max={borrador.hasta || undefined}
            onChange={(e) => setBorrador({ ...borrador, desde: e.target.value })}
          />
        </div>
        <div className="campo">
          <label htmlFor="f-hasta">Hasta</label>
          <input
            id="f-hasta"
            type="date"
            value={borrador.hasta}
            min={borrador.desde || undefined}
            onChange={(e) => setBorrador({ ...borrador, hasta: e.target.value })}
          />
        </div>
        <div className="campo">
          <label htmlFor="f-corredora">Corredora</label>
          <select
            id="f-corredora"
            value={borrador.corredora == null ? '' : String(borrador.corredora)}
            onChange={(e) => {
              const v = e.target.value
              setBorrador({ ...borrador, corredora: v === '' ? null : v === 'bolsa' ? 'bolsa' : Number(v) })
            }}
          >
            <option value="">Todas</option>
            <option value="bolsa">Bolsa (oficial)</option>
            {corredoras.map((o) => (
              <option key={o.valor} value={o.valor}>
                {o.texto}
              </option>
            ))}
          </select>
        </div>
        <div className="campo">
          <label htmlFor="f-accion">Acción</label>
          <select
            id="f-accion"
            value={borrador.accion ?? ''}
            onChange={(e) => setBorrador({ ...borrador, accion: (e.target.value || null) as Accion | null })}
          >
            <option value="">Todas</option>
            <option value="INSERT">Creó</option>
            <option value="UPDATE">Modificó</option>
            <option value="DELETE">Eliminó</option>
          </select>
        </div>
        <div className="campo">
          <label htmlFor="f-usuario">Usuario</label>
          <select
            id="f-usuario"
            value={borrador.usuarioId ?? ''}
            onChange={(e) => setBorrador({ ...borrador, usuarioId: e.target.value || null })}
          >
            <option value="">Todos</option>
            {usuarios.map((o) => (
              <option key={o.valor} value={o.valor}>
                {o.texto}
              </option>
            ))}
          </select>
        </div>
        <div className="campo">
          <label htmlFor="f-id">ID de calificación</label>
          <input
            id="f-id"
            inputMode="numeric"
            placeholder="Todas"
            value={borrador.calificacionId ?? ''}
            onChange={(e) => {
              const v = e.target.value.replace(/\D/g, '').slice(0, 18)
              setBorrador({ ...borrador, calificacionId: v ? Number(v) : null })
            }}
          />
        </div>
        <div className="filtros-acciones">
          <button type="submit" className="boton boton-primario">
            Buscar
          </button>
          <button type="button" className="boton boton-secundario" onClick={limpiar}>
            Limpiar
          </button>
        </div>
      </form>

      {errorFiltro && <Aviso tono="error">{errorFiltro}</Aviso>}

      <section className="tarjeta tabla-tarjeta" aria-busy={estado.tipo === 'cargando'}>
        {estado.tipo === 'cargando' && <Cargando />}
        {estado.tipo === 'error' && (
          <div className="vacio">
            <p>No se pudo cargar la bitácora. Revisa tu conexión e intenta de nuevo.</p>
          </div>
        )}
        {estado.tipo === 'listo' && estado.filas.length === 0 && (
          <div className="vacio">
            <p>No hay cambios en este rango.</p>
          </div>
        )}
        {estado.tipo === 'listo' && estado.filas.length > 0 && (
          <>
            <p className="desliza-aviso" aria-hidden="true">
              Desliza la tabla hacia los lados para ver todas las columnas.
            </p>
            <div className="tabla-desplazable" tabIndex={0} role="region" aria-label="Registros de la bitácora">
              <table className="tabla tabla-bitacora">
                <caption className="sr-only">Registros de la bitácora, del más reciente al más antiguo</caption>
                <thead>
                  <tr>
                    <th scope="col" className="col-expandir">
                      <span className="sr-only">Detalle</span>
                    </th>
                    <th scope="col">Fecha y hora</th>
                    <th scope="col">Usuario</th>
                    <th scope="col">Corredora</th>
                    <th scope="col">Acción</th>
                    <th scope="col">Origen</th>
                    <th scope="col">Calificación</th>
                  </tr>
                </thead>
                <tbody>
                  {estado.filas.map((f) => (
                    <FilaRegistro key={f.id} fila={f} abierta={abierta === f.id} onAlternar={() => setAbierta(abierta === f.id ? null : f.id)} />
                  ))}
                </tbody>
              </table>
            </div>
            <footer className="paginacion">
              <p className="paginacion-texto">
                {desdeN.toLocaleString('es-CL')}–{hastaN.toLocaleString('es-CL')} de {total.toLocaleString('es-CL')}{' '}
                {total === 1 ? 'registro' : 'registros'}
              </p>
              <div className="paginacion-botones">
                <button type="button" className="boton boton-secundario" disabled={!hayAnterior} onClick={irAnterior}>
                  Anterior
                </button>
                <button type="button" className="boton boton-secundario" disabled={!haySiguiente} onClick={irSiguiente}>
                  Siguiente
                </button>
              </div>
            </footer>
          </>
        )}
      </section>

      <Aviso tono="info">
        La base de datos registra cada cambio automáticamente y ningún rol puede modificar ni eliminar la bitácora. Los inicios de sesión
        se revisan en el registro de auditoría de Supabase Auth.
      </Aviso>
    </>
  )
}

function FilaRegistro({ fila, abierta, onAlternar }: { fila: FilaBitacora; abierta: boolean; onAlternar: () => void }) {
  const accion = ACCIONES[fila.accion]
  const origen = fila.origen ? ORIGENES[fila.origen] : null
  const cambios = useMemo(() => (abierta ? diferencias(fila.valor_anterior, fila.valor_nuevo) : []), [abierta, fila])
  const idDetalle = `detalle-${fila.id}`
  const calificacion = fila.instrumento
    ? `${fila.instrumento}${fila.secuencia_evento != null ? ` · sec. ${fila.secuencia_evento}` : ''}`
    : fila.calificacion_id != null
      ? `#${fila.calificacion_id}`
      : '—'

  return (
    <Fragment>
      <tr className={abierta ? 'fila-abierta' : undefined}>
        <td className="col-expandir">
          <button
            type="button"
            className="boton-expandir"
            aria-expanded={abierta}
            aria-controls={idDetalle}
            onClick={onAlternar}
            aria-label={`${abierta ? 'Ocultar' : 'Ver'} detalle del registro del ${formatearFechaHora(fila.fecha_hora)}`}
          >
            <svg viewBox="0 0 16 16" width="14" height="14" aria-hidden="true">
              <path d="M6 4l4 4-4 4" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" />
            </svg>
          </button>
        </td>
        <td className="nowrap tabular">{formatearFechaHora(fila.fecha_hora)}</td>
        <td className="col-persona">{fila.usuario_nombre ?? 'Sistema'}</td>
        <td className="col-persona">{fila.corredor_id == null ? 'Bolsa' : (fila.corredor_nombre ?? `Corredora #${fila.corredor_id}`)}</td>
        <td>{accion ? <span className={`etiqueta ${accion.clase}`}>{accion.texto}</span> : fila.accion}</td>
        <td>{origen ? <span className={`etiqueta ${origen.clase}`}>{origen.texto}</span> : '—'}</td>
        <td className="nowrap">{calificacion}</td>
      </tr>
      {abierta && (
        <tr className="fila-detalle" id={idDetalle}>
          <td colSpan={7}>
            {cambios.length === 0 ? (
              <p className="detalle-vacio">Este registro no tiene campos para mostrar.</p>
            ) : (
              <table className="tabla tabla-detalle">
                <caption className="sr-only">Valores anteriores y nuevos</caption>
                <thead>
                  <tr>
                    <th scope="col">Campo</th>
                    <th scope="col">Valor anterior</th>
                    <th scope="col">Valor nuevo</th>
                  </tr>
                </thead>
                <tbody>
                  {cambios.map((c) => (
                    <tr key={c.campo}>
                      <th scope="row">{c.campo}</th>
                      <td className="tabular">{c.antes ?? '—'}</td>
                      <td className="tabular">{c.despues ?? '—'}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </td>
        </tr>
      )}
    </Fragment>
  )
}
