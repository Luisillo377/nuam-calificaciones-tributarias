/**
 * HU-05 · RF-03 «Consultar calificaciones con filtros» (D22).
 *
 * Acceso a datos de la grilla. Las páginas no llaman a Supabase (D20 G-10):
 * usan la fuente de calificaciones/fuente.ts, que liga estas funciones al
 * cliente de la app. Aquí el cliente se recibe como parámetro para que la
 * prueba contra la API real (G5 a G7) ejecute exactamente esta consulta con el
 * token de cada usuario.
 *
 * Fuente: v_calificaciones_vigentes (D22 C-2). La RLS de la base decide qué
 * filas ve cada rol y la vista oculta la oficial cuando la corredora del
 * usuario tiene su ajuste local (D14). La matriz RLS no cambia.
 *
 * RNF-02: factores y factor de actualización se piden como texto (`::text`)
 * para no pasar por punto flotante; lib/formato.ts los muestra con 8 decimales.
 */
import type { SupabaseClient } from '@supabase/supabase-js'
import type { Database } from '../lib/database.types.ts'

type Cliente = SupabaseClient<Database>

export type Origen = Database['public']['Enums']['origen_calif']
export type FiltroOrigen = Origen | 'TODOS'

export interface FiltrosCalificaciones {
  mercado: string
  origen: FiltroOrigen
  ejercicio: number
}

export const POR_PAGINA = 50
/** HU-15 · Bloques secuenciales de exportación (max_rows = 1000 en PostgREST; lección Z-13). */
export const LOTE_EXPORTACION = 500
/** HU-15 · Tope máximo de calificaciones exportables en un CSV (acotar filtros si se supera). */
export const TOPE_EXPORTACION = 10_000
export const EJERCICIO_MINIMO = 2000
/** D22 C-4: por defecto Acciones. Las opciones salen del catálogo `mercados`. */
export const MERCADO_POR_DEFECTO = 'AC'
/** F8 a F37, en el orden de la DJ 1949. */
export const COLUMNAS_FACTOR: readonly number[] = Array.from({ length: 30 }, (_, i) => i + 8)

export const ETIQUETA_ORIGEN: Record<Origen, string> = { SISTEMA: 'Sistema', MANUAL: 'Manual', ARCHIVO: 'Archivo' }
const ORIGENES = Object.keys(ETIQUETA_ORIGEN) as Origen[]

export const OPCIONES_ORIGEN: ReadonlyArray<{ valor: FiltroOrigen; texto: string }> = [
  { valor: 'TODOS', texto: 'Todos' },
  ...ORIGENES.map((o) => ({ valor: o, texto: ETIQUETA_ORIGEN[o] })),
]

/** Mercado: dos letras mayúsculas, como el código del catálogo (char(2)). */
const FORMATO_MERCADO = /^[A-Z]{2}$/

/**
 * Mercado por defecto (D22 C-4 y adenda noche, Z-4): `AC` si está en el
 * catálogo; si no, el primer mercado del catálogo, para que el filtro nunca
 * quede en un valor que no existe. Sin catálogo todavía, `AC`.
 */
export function mercadoPorDefecto(mercados: ReadonlyArray<{ valor: string }> = []): string {
  if (mercados.length === 0 || mercados.some((m) => m.valor === MERCADO_POR_DEFECTO)) return MERCADO_POR_DEFECTO
  return mercados[0].valor
}

/** D22 C-4: Acciones, Todos y el año actual − 1 (el ejercicio que se declara en la DJ 1949 de la temporada). */
export function filtrosPorDefecto(
  hoy: Date = new Date(),
  mercados: ReadonlyArray<{ valor: string }> = [],
): FiltrosCalificaciones {
  return { mercado: mercadoPorDefecto(mercados), origen: 'TODOS', ejercicio: hoy.getFullYear() - 1 }
}

/** Período: del año actual a 2000, del más reciente al más antiguo. */
export function ejerciciosDisponibles(hoy: Date = new Date()): number[] {
  const actual = hoy.getFullYear()
  return Array.from({ length: actual - EJERCICIO_MINIMO + 1 }, (_, i) => actual - i)
}

/** Valida la entrada antes de llamar a la base. Devuelve el mensaje para la persona, o null si está bien. */
export function validarFiltros(f: FiltrosCalificaciones, hoy: Date = new Date()): string | null {
  if (typeof f.mercado !== 'string' || !FORMATO_MERCADO.test(f.mercado)) return 'Elige un mercado de la lista.'
  if (f.origen !== 'TODOS' && !ORIGENES.includes(f.origen)) return 'Elige un origen de la lista.'
  const anio = hoy.getFullYear()
  if (!Number.isInteger(f.ejercicio) || f.ejercicio < EJERCICIO_MINIMO || f.ejercicio > anio)
    return `El período debe ser un año entre ${EJERCICIO_MINIMO} y ${anio}.`
  return null
}

/** Página 1 → [0, 49]; página 2 → [50, 99]. Lo que pide `range()` (ambos extremos incluidos). */
export function rangoDePagina(pagina: number): [number, number] {
  const p = Number.isInteger(pagina) && pagina >= 1 ? pagina : 1
  return [(p - 1) * POR_PAGINA, p * POR_PAGINA - 1]
}

/** Última página con datos para un total (al menos 1). */
export function ultimaPagina(total: number): number {
  return Math.max(1, Math.ceil(total / POR_PAGINA))
}

export interface FilaCalificacion {
  id: number
  ejercicio: number
  mercado: string
  instrumento: string
  /** DD-MM-YYYY, como lo entrega la vista (RNF-07). */
  fechaPago: string
  descripcion: string
  secuencia: number
  isfut: boolean
  origen: Origen
  /** Texto exacto del numeric (RNF-02). */
  factorActualizacion: string | null
  /** null = versión oficial de la Bolsa. */
  corredorId: number | null
  esAjusteLocal: boolean
  /** F8 a F37 en el orden de COLUMNAS_FACTOR, como texto exacto. */
  factores: (string | null)[]
}

export type ResultadoConsulta =
  | { ok: true; filas: FilaCalificacion[]; total: number; pagina: number }
  | { ok: false; motivo: 'entrada' | 'red' | 'servidor'; mensaje: string }

export type ResultadoExportacion =
  | { ok: true; filas: FilaCalificacion[]; total: number }
  | { ok: false; motivo: 'entrada' | 'limite' | 'inconsistente' | 'cancelado' | 'red' | 'servidor'; mensaje: string }

export interface OpcionesExportacion {
  hoy?: Date
  /** Aviso opcional de avance tras cada bloque leído. */
  alAvanzar?: (cargadas: number, total: number) => void
  /** Señal para cancelar la exportación si cambian los filtros o se desmonta la pantalla. */
  senal?: AbortSignal
  /** Tamaño de bloque secuencial (500 por defecto). */
  lote?: number
  /** Tope máximo de filas (TOPE_EXPORTACION = 10.000 por defecto). */
  tope?: number
}

const NOMBRE_FACTOR = (n: number) => `f${String(n).padStart(2, '0')}`
const SELECCION = [
  'id',
  'ejercicio',
  'mercado',
  'instrumento',
  'fecha_pago',
  'descripcion',
  'secuencia_evento',
  'isfut',
  'origen',
  'corredor_id',
  'es_ajuste_local',
  'factor_actualizacion::text',
  ...COLUMNAS_FACTOR.map((n) => `${NOMBRE_FACTOR(n)}::text`),
].join(',')

type FilaVista = Record<string, string | number | boolean | null>

function aFila(r: FilaVista): FilaCalificacion {
  return {
    id: Number(r.id),
    ejercicio: Number(r.ejercicio),
    mercado: String(r.mercado ?? ''),
    instrumento: String(r.instrumento ?? ''),
    fechaPago: String(r.fecha_pago ?? ''),
    descripcion: String(r.descripcion ?? ''),
    secuencia: Number(r.secuencia_evento),
    isfut: r.isfut === true,
    origen: r.origen as Origen,
    factorActualizacion: r.factor_actualizacion == null ? null : String(r.factor_actualizacion),
    corredorId: r.corredor_id == null ? null : Number(r.corredor_id),
    esAjusteLocal: r.es_ajuste_local === true,
    factores: COLUMNAS_FACTOR.map((n) => {
      const v = r[NOMBRE_FACTOR(n)]
      return v == null ? null : String(v)
    }),
  }
}

const MENSAJE_RED = 'No se pudo conectar con el servidor. Revisa tu conexión e intenta de nuevo.'
const MENSAJE_SERVIDOR = 'No se pudieron cargar las calificaciones. Intenta de nuevo en unos minutos.'
const MENSAJE_EXPORTAR_RED = 'No se pudo exportar el archivo. Revisa tu conexión e intenta de nuevo.'
const MENSAJE_EXPORTAR_SERVIDOR = 'No se pudo exportar el archivo. Intenta de nuevo en unos minutos.'
export const MENSAJE_EXPORTAR_CAMBIO = 'Los datos cambiaron mientras se exportaba. Intenta de nuevo.'

type ErrorPostgrest = { code?: string; message?: string } | null

function consultaBase(cliente: Cliente, f: FiltrosCalificaciones, conConteo: boolean) {
  let q = cliente
    .from('v_calificaciones_vigentes')
    .select(SELECCION, conConteo ? { count: 'exact' } : undefined)
    .eq('mercado', f.mercado)
    .eq('ejercicio', f.ejercicio)
  if (f.origen !== 'TODOS') q = q.eq('origen', f.origen)
  // D22 C-3 y HU-15: orden determinista terminado en la columna única `id` para evitar duplicados o saltos entre páginas.
  return q
    .order('ejercicio', { ascending: false })
    .order('mercado')
    .order('instrumento')
    .order('fecha_pago_orden')
    .order('secuencia_evento')
    .order('id')
}

function contarParaExportar(cliente: Cliente, f: FiltrosCalificaciones) {
  let q = cliente
    .from('v_calificaciones_vigentes')
    .select('id', { count: 'exact', head: true })
    .eq('mercado', f.mercado)
    .eq('ejercicio', f.ejercicio)
  if (f.origen !== 'TODOS') q = q.eq('origen', f.origen)
  return q
}

function pedirPagina(cliente: Cliente, f: FiltrosCalificaciones, pagina: number) {
  const [desde, hasta] = rangoDePagina(pagina)
  return consultaBase(cliente, f, true).range(desde, hasta)
}

function fallo(error: ErrorPostgrest, status: number): ResultadoConsulta {
  // Sin respuesta HTTP (status 0) es la red; el resto se informa sin detalle técnico.
  return status === 0 || !error?.code
    ? { ok: false, motivo: 'red', mensaje: MENSAJE_RED }
    : { ok: false, motivo: 'servidor', mensaje: MENSAJE_SERVIDOR }
}

function falloExportacion(error: ErrorPostgrest, status: number): ResultadoExportacion {
  return status === 0 || !error?.code
    ? { ok: false, motivo: 'red', mensaje: MENSAJE_EXPORTAR_RED }
    : { ok: false, motivo: 'servidor', mensaje: MENSAJE_EXPORTAR_SERVIDOR }
}

function mensajeSuperaTope(total: number, tope: number): string {
  return `El resultado tiene ${total.toLocaleString('es-CL')} filas y supera el máximo de ${tope.toLocaleString('es-CL')}; acota los filtros para exportar.`
}

/**
 * Una página de la grilla con el conteo exacto (D22 C-5).
 * Si la página pedida ya no existe (por ejemplo, otra persona eliminó filas y
 * la grilla se actualizó), devuelve la última página con datos.
 */
export async function consultarCalificaciones(
  cliente: Cliente,
  filtros: FiltrosCalificaciones,
  pagina: number,
  hoy: Date = new Date(),
): Promise<ResultadoConsulta> {
  const invalido = validarFiltros(filtros, hoy)
  if (invalido) return { ok: false, motivo: 'entrada', mensaje: invalido }

  let p = Number.isInteger(pagina) && pagina >= 1 ? pagina : 1
  let r = await pedirPagina(cliente, filtros, p)
  // PGRST103: el rango pedido pasa del total. Se vuelve a la última página.
  if (r.error?.code === 'PGRST103' && p > 1) {
    const primera = await pedirPagina(cliente, filtros, 1)
    if (primera.error) return fallo(primera.error, primera.status)
    p = ultimaPagina(primera.count ?? 0)
    r = p === 1 ? primera : await pedirPagina(cliente, filtros, p)
  }
  if (r.error) return fallo(r.error, r.status)
  const filas = ((r.data ?? []) as unknown as FilaVista[]).map(aFila)
  return { ok: true, filas, total: r.count ?? filas.length, pagina: p }
}

/**
 * HU-15 · RF-19: lee las calificaciones filtradas en bloques secuenciales de 500
 * filas (lección Z-13 y max_rows = 1000 en PostgREST), con desempate único por `id`
 * y tope configurable (`TOPE_EXPORTACION = 10.000`).
 */
export async function consultarTodasParaExportar(
  cliente: Cliente,
  filtros: FiltrosCalificaciones,
  opciones: OpcionesExportacion = {},
): Promise<ResultadoExportacion> {
  const hoy = opciones.hoy ?? new Date()
  const lote = opciones.lote && opciones.lote > 0 ? Math.floor(opciones.lote) : LOTE_EXPORTACION
  const tope = opciones.tope && opciones.tope > 0 ? Math.floor(opciones.tope) : TOPE_EXPORTACION
  const { senal, alAvanzar } = opciones

  const invalido = validarFiltros(filtros, hoy)
  if (invalido) return { ok: false, motivo: 'entrada', mensaje: invalido }
  if (senal?.aborted) return { ok: false, motivo: 'cancelado', mensaje: '' }

  // Primer bloque con count: 'exact' para validar el tope antes de iterar.
  const primera = await consultaBase(cliente, filtros, true).range(0, lote - 1)
  if (senal?.aborted) return { ok: false, motivo: 'cancelado', mensaje: '' }
  if (primera.error) return falloExportacion(primera.error, primera.status)

  const filasPrimera = ((primera.data ?? []) as unknown as FilaVista[]).map(aFila)
  const totalEstimado = primera.count ?? filasPrimera.length
  if (totalEstimado > tope) {
    return { ok: false, motivo: 'limite', mensaje: mensajeSuperaTope(totalEstimado, tope) }
  }

  const filas: FilaCalificacion[] = [...filasPrimera]
  alAvanzar?.(filas.length, totalEstimado)

  // Bloques siguientes sin repetir count: 'exact'.
  if (filasPrimera.length >= lote && filas.length < totalEstimado) {
    for (let desde = lote; desde < tope; desde += lote) {
      if (senal?.aborted) return { ok: false, motivo: 'cancelado', mensaje: '' }
      const r = await consultaBase(cliente, filtros, false).range(desde, desde + lote - 1)
      if (senal?.aborted) return { ok: false, motivo: 'cancelado', mensaje: '' }
      if (r.error) {
        if (r.error.code === 'PGRST103') break
        return falloExportacion(r.error, r.status)
      }
      const bloque = ((r.data ?? []) as unknown as FilaVista[]).map(aFila)
      if (filas.length + bloque.length > tope) {
        return { ok: false, motivo: 'limite', mensaje: mensajeSuperaTope(filas.length + bloque.length, tope) }
      }
      filas.push(...bloque)
      alAvanzar?.(filas.length, Math.max(totalEstimado, filas.length))
      if (bloque.length < lote) break
    }
  }

  // HU-15 · Lectura consistente tras leer los bloques:
  // (a) ningún id repetido por corrimiento de offset durante la paginación;
  const ids = new Set(filas.map((f) => f.id))
  if (ids.size !== filas.length) {
    return { ok: false, motivo: 'inconsistente', mensaje: MENSAJE_EXPORTAR_CAMBIO }
  }

  // (b) revalidar el conteo exacto (head: true) y compararlo con las filas leídas.
  if (senal?.aborted) return { ok: false, motivo: 'cancelado', mensaje: '' }
  const verificacion = await contarParaExportar(cliente, filtros)
  if (senal?.aborted) return { ok: false, motivo: 'cancelado', mensaje: '' }
  if (verificacion.error) return falloExportacion(verificacion.error, verificacion.status)
  if (verificacion.count !== filas.length) {
    return { ok: false, motivo: 'inconsistente', mensaje: MENSAJE_EXPORTAR_CAMBIO }
  }

  return { ok: true, filas, total: filas.length }
}

export interface Opcion {
  valor: string
  texto: string
}

export interface CatalogosGrilla {
  mercados: Opcion[]
  /** numero → nombre oficial de columnas_sii (D6). */
  columnas: Record<number, string>
  /** id → razón social (la columna Corredora del auditor). */
  corredoras: Record<number, string>
}

/** Catálogos de la pantalla: mercados (D22 C-4), nombres oficiales de F8 a F37 y corredoras. */
export async function cargarCatalogos(cliente: Cliente): Promise<CatalogosGrilla> {
  const [m, c, k] = await Promise.all([
    cliente.from('mercados').select('codigo, nombre').order('nombre'),
    cliente.from('columnas_sii').select('numero, nombre_oficial').order('numero'),
    cliente.from('corredores').select('id, razon_social').order('razon_social'),
  ])
  if (m.error) throw new Error('mercados')
  return {
    mercados: (m.data ?? []).map((x) => ({ valor: x.codigo, texto: x.nombre })),
    columnas: Object.fromEntries((c.data ?? []).map((x) => [x.numero, x.nombre_oficial])),
    corredoras: Object.fromEntries((k.data ?? []).map((x) => [x.id, x.razon_social])),
  }
}

// ---------- Aviso de cambios (adenda de D22, C-7b a C-7d) ----------------

export const TEMA_OFICIAL = 'calificaciones:oficial'
export const temaCorredora = (id: number) => `calificaciones:corredor:${id}`
export const ESPERA_AVISO_MS = 500

export type Rol = 'analista' | 'auditor' | 'administrador'

/** C-7d: analista → oficial y su corredora; administrador → oficial; auditor → oficial y cada corredora. */
export function temasDeAviso(rol: Rol, corredoraId: number | null, corredorasCatalogo: number[]): string[] {
  if (rol === 'analista') return corredoraId == null ? [TEMA_OFICIAL] : [TEMA_OFICIAL, temaCorredora(corredoraId)]
  if (rol === 'auditor') return [TEMA_OFICIAL, ...corredorasCatalogo.map(temaCorredora)]
  return [TEMA_OFICIAL]
}

/**
 * Se une a los temas privados y llama a `alCambiar` una vez por ráfaga de
 * mensajes (espera de 500 ms, C-7). El contenido del mensaje ({op, id}) no se
 * usa: la grilla vuelve a pedir la página actual, y la RLS decide qué trae.
 * Devuelve la función que cancela la suscripción (al salir o cerrar sesión).
 */
export function suscribirAvisos(
  cliente: Cliente,
  temas: string[],
  alCambiar: () => void,
  esperaMs: number = ESPERA_AVISO_MS,
  /** Estado de cada canal (SUBSCRIBED, CHANNEL_ERROR…): lo usan las pruebas contra la API real. */
  alEstado?: (tema: string, estado: string) => void,
): () => void {
  let temporizador: ReturnType<typeof setTimeout> | null = null
  let cancelado = false
  const canales: ReturnType<Cliente['channel']>[] = []

  const avisar = () => {
    if (cancelado) return
    if (temporizador) clearTimeout(temporizador)
    temporizador = setTimeout(() => {
      temporizador = null
      if (!cancelado) alCambiar()
    }, esperaMs)
  }

  // C-7d: el token del usuario va antes de unirse; sin él, Realtime rechaza los temas privados.
  void cliente.realtime.setAuth().then(() => {
    if (cancelado) return
    for (const tema of temas) {
      const canal = cliente.channel(tema, { config: { private: true } }).on('broadcast', { event: 'cambio' }, avisar)
      canal.subscribe((estado) => alEstado?.(tema, estado))
      canales.push(canal)
    }
  })

  return () => {
    cancelado = true
    if (temporizador) clearTimeout(temporizador)
    for (const canal of canales) void cliente.removeChannel(canal)
    canales.length = 0
  }
}
