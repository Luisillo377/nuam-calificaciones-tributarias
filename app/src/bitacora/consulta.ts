/**
 * HU-03 · Consulta de v_bitacora con paginación y filtros en el servidor.
 * Las fechas del filtro son días calendario de Chile (America/Santiago),
 * incluidos los cambios de horario de abril y septiembre.
 *
 * Paginación por cursor (keyset), no por OFFSET: v_bitacora calcula la llave
 * vigente y los números exactos por fila, y con OFFSET Postgres los calcularía
 * también para cada fila saltada (la página 501 tardaba 11 s con 50.000 registros).
 * Con el cursor, cada página lee y calcula solo sus 50 filas.
 */
import type { Json } from '../lib/database.types'
import { supabase } from '../lib/supabase'

export const ZONA = 'America/Santiago'
export const POR_PAGINA = 50
export const DIAS_POR_DEFECTO = 7

export type Accion = 'INSERT' | 'UPDATE' | 'DELETE'

export interface FiltrosBitacora {
  /** Día inicial inclusive, «AAAA-MM-DD» en hora de Chile. */
  desde: string
  /** Día final inclusive, «AAAA-MM-DD» en hora de Chile. */
  hasta: string
  accion?: Accion | null
  /** Id de corredora, o 'bolsa' para los cambios sin corredora (oficiales). */
  corredora?: number | 'bolsa' | null
  usuarioId?: string | null
  calificacionId?: number | null
  /**
   * Un cursor por cada página ya recorrida: cursores[i] es la última fila de la
   * página i. La página actual es cursores.length (0 = la primera).
   */
  cursores: Cursor[]
}

/** Última fila de una página, en el orden de la consulta (fecha_hora DESC, id DESC). */
export interface Cursor {
  /** Texto exacto que entrega la API (microsegundos), sin pasar por Date. */
  fecha_hora: string
  id: number
}

export interface FilaBitacora {
  id: number
  fecha_hora: string
  accion: Accion
  origen: 'SISTEMA' | 'MANUAL' | 'ARCHIVO' | null
  calificacion_id: number | null
  usuario_id: string | null
  usuario_nombre: string | null
  corredor_id: number | null
  corredor_nombre: string | null
  instrumento: string | null
  mercado: string | null
  ejercicio: number | null
  secuencia_evento: number | null
  /** JSON con cada número como string exacto (json_numeros_exactos, RNF-02). */
  valor_anterior: Json | null
  valor_nuevo: Json | null
}

const formatoFecha = new Intl.DateTimeFormat('en-CA', { timeZone: ZONA, year: 'numeric', month: '2-digit', day: '2-digit' })

/** Día calendario de Chile («AAAA-MM-DD») de un instante. */
export function diaChile(instante: Date): string {
  return formatoFecha.format(instante)
}

/** Suma días a un «AAAA-MM-DD» (aritmética de calendario, sin zona horaria). */
export function sumarDias(dia: string, dias: number): string {
  const [a, m, d] = dia.split('-').map(Number)
  return new Date(Date.UTC(a, m - 1, d + dias)).toISOString().slice(0, 10)
}

/**
 * Primer instante (UTC) del día «AAAA-MM-DD» en Chile.
 * Chile cambia la hora a medianoche: el día en que se adelanta empieza a la 01:00.
 * Se busca, en pasos de 30 minutos alrededor de la medianoche UTC, el primer
 * instante cuyo día en Chile es el pedido.
 */
export function inicioDiaChile(dia: string): Date {
  const [a, m, d] = dia.split('-').map(Number)
  const base = Date.UTC(a, m - 1, d)
  for (let minutos = 0; minutos <= 10 * 60; minutos += 30) {
    const t = new Date(base + minutos * 60_000)
    if (diaChile(t) === dia) return t
  }
  throw new Error(`No se pudo calcular el inicio del día ${dia} en ${ZONA}`)
}

export function validarDia(dia: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(dia)) return false
  const [a, m, d] = dia.split('-').map(Number)
  const t = new Date(Date.UTC(a, m - 1, d))
  return t.getUTCFullYear() === a && t.getUTCMonth() === m - 1 && t.getUTCDate() === d
}

/** Filtros por defecto: los últimos 7 días (hoy incluido) en hora de Chile. */
export function filtrosPorDefecto(ahora: Date = new Date()): FiltrosBitacora {
  const hoy = diaChile(ahora)
  return { desde: sumarDias(hoy, -(DIAS_POR_DEFECTO - 1)), hasta: hoy, cursores: [] }
}

export interface ParametrosConsulta {
  /** fecha_hora >= desde */
  desde: string
  /** fecha_hora < hasta (inicio del día siguiente al «hasta» del filtro) */
  hasta: string
  igual: Array<[columna: 'accion' | 'corredor_id' | 'usuario_id' | 'calificacion_id', valor: string | number]>
  esNulo: Array<'corredor_id'>
  /** Filtro PostgREST «después del cursor», o null en la primera página. */
  despuesDe: string | null
  /** Filas ya mostradas en las páginas anteriores (para «51–100 de N»). */
  saltadas: number
}

/** Valor entre comillas para un filtro `or` de PostgREST (la fecha lleva «:», «.» y «+»). */
function citar(valor: string): string {
  return `"${valor.replace(/\\/g, '\\\\').replace(/"/g, '\\"')}"`
}

/** Traduce los filtros a los parámetros de PostgREST (función pura, probada en B6). */
export function parametrosConsulta(f: FiltrosBitacora): ParametrosConsulta {
  if (!validarDia(f.desde) || !validarDia(f.hasta)) throw new Error('Fecha inválida')
  if (f.desde > f.hasta) throw new Error('La fecha «Desde» es posterior a «Hasta»')
  const igual: ParametrosConsulta['igual'] = []
  const esNulo: ParametrosConsulta['esNulo'] = []
  if (f.accion) igual.push(['accion', f.accion])
  if (f.corredora === 'bolsa') esNulo.push('corredor_id')
  else if (typeof f.corredora === 'number') igual.push(['corredor_id', f.corredora])
  if (f.usuarioId) igual.push(['usuario_id', f.usuarioId])
  if (f.calificacionId != null && Number.isInteger(f.calificacionId)) igual.push(['calificacion_id', f.calificacionId])
  const cursor = f.cursores.at(-1)
  return {
    desde: inicioDiaChile(f.desde).toISOString(),
    hasta: inicioDiaChile(sumarDias(f.hasta, 1)).toISOString(),
    igual,
    esNulo,
    despuesDe: cursor
      ? `fecha_hora.lt.${citar(cursor.fecha_hora)},and(fecha_hora.eq.${citar(cursor.fecha_hora)},id.lt.${cursor.id})`
      : null,
    saltadas: f.cursores.length * POR_PAGINA,
  }
}

export interface ResultadoBitacora {
  filas: FilaBitacora[]
  total: number
}

export async function consultarBitacora(f: FiltrosBitacora): Promise<ResultadoBitacora> {
  const p = parametrosConsulta(f)
  let q = supabase
    .from('v_bitacora')
    .select('*', { count: 'exact' })
    .gte('fecha_hora', p.desde)
    .lt('fecha_hora', p.hasta)
  for (const [columna, valor] of p.igual) q = q.eq(columna, valor)
  for (const columna of p.esNulo) q = q.is(columna, null)
  if (p.despuesDe) q = q.or(p.despuesDe)
  const { data, count, error } = await q
    .order('fecha_hora', { ascending: false })
    .order('id', { ascending: false })
    .limit(POR_PAGINA)
  if (error) throw error
  // count cuenta lo que queda desde el cursor; el total suma las páginas anteriores.
  return { filas: (data ?? []) as FilaBitacora[], total: p.saltadas + (count ?? 0) }
}

export type Opcion = { valor: string; texto: string }

/**
 * Opciones de los filtros por corredora y usuario. Auditor y administrador
 * pueden leer ambas tablas por RLS; si una lectura falla, su lista queda
 * vacía y el filtro sigue en «Todas».
 */
export async function opcionesFiltros(): Promise<{ corredoras: Opcion[]; usuarios: Opcion[] }> {
  const [c, u] = await Promise.all([
    supabase.from('corredores').select('id, razon_social').order('razon_social'),
    supabase.from('usuarios').select('id, nombre').order('nombre'),
  ])
  return {
    corredoras: (c.data ?? []).map((x) => ({ valor: String(x.id), texto: x.razon_social })),
    usuarios: (u.data ?? []).map((x) => ({ valor: x.id, texto: x.nombre })),
  }
}

/** Lo que la pantalla necesita; en desarrollo (break-ui) se reemplaza por datos de prueba. */
export interface FuenteBitacora {
  cargar: (f: FiltrosBitacora) => Promise<ResultadoBitacora>
  cargarOpciones: () => Promise<{ corredoras: Opcion[]; usuarios: Opcion[] }>
}

export const FUENTE_BITACORA: FuenteBitacora = { cargar: consultarBitacora, cargarOpciones: opcionesFiltros }

/** Fecha y hora de un registro en hora de Chile, 24 h: «13-11-2026 22:44:18». */
export function formatearFechaHora(iso: string): string {
  const partes = new Intl.DateTimeFormat('es-CL', {
    timeZone: ZONA,
    day: '2-digit',
    month: '2-digit',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
    hourCycle: 'h23',
  }).formatToParts(new Date(iso))
  const v = (t: string) => partes.find((p) => p.type === t)?.value ?? ''
  return `${v('day')}-${v('month')}-${v('year')} ${v('hour')}:${v('minute')}:${v('second')}`
}
