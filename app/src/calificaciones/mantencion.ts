/**
 * HU-08 · RF-07 a RF-10 «Modificar y eliminar una calificación» (D25 E-2 a E-8).
 *
 * Acceso a datos de /calificaciones/:id/modificar y del diálogo de eliminación.
 * Las páginas no llaman a Supabase (D20 G-10): usan calificaciones/fuenteMantencion.ts.
 * El cliente se recibe como parámetro para que la prueba contra la API real (K6)
 * use exactamente estas funciones con el token de cada usuario.
 *
 *   modificarPorMontos   → RPC modificar_por_montos (la base recalcula, D23 M-2)
 *   modificarPorFactores → RPC modificar_por_factores (montos en null, D24 F-3)
 *   eliminar             → RPC eliminar_calificacion (DELETE físico, P6)
 *
 * Control de concurrencia (E-3, adenda de D25 Z-3): la `version` es el texto
 * EXACTO de coalesce(modificado_en, creado_en) que entregó la base. Viaja tal
 * cual, sin pasar por Date (que la cortaría a milisegundos).
 * RNF-02: montos y factores se leen como texto (`::text`) y se comparan como texto.
 */
import type { SupabaseClient } from '@supabase/supabase-js'
import type { Database } from '../lib/database.types.ts'
import { formatearFactor, formatearMonto, montoChilenoATexto } from '../lib/formato.ts'
import { COLUMNAS_FACTOR } from './consulta.ts'
import { MENSAJE_RED, MENSAJE_SOLO_ADMIN, traducirError, type CabeceraIngreso, type ErrorIngreso } from './ingreso.ts'

type Cliente = SupabaseClient<Database>

export interface CalificacionCargada {
  id: number
  ejercicio: string
  mercado: string
  instrumento: string
  /** DD-MM-YYYY */
  fechaPago: string
  secuencia: string
  descripcion: string
  isfut: boolean
  /** Texto exacto del numeric. */
  factorActualizacion: string
  /** Oficial de la Bolsa (corredor_id null): al grabar se modifica el ajuste de la corredora. */
  esOficial: boolean
  /** Ajuste de la corredora sobre una oficial: al eliminarlo, vuelve a verse la oficial. */
  esAjuste: boolean
  /** columna → monto exacto; vacío si la fila no tiene montos (se ingresó por factores). */
  montos: Record<number, string>
  /** columna → factor exacto (8 decimales). */
  factores: Record<number, string>
  /** Texto exacto de coalesce(modificado_en, creado_en). */
  version: string
  modificadoEn: string | null
}

export type ResultadoCargar =
  | { ok: true; calificacion: CalificacionCargada }
  /** La corredora ya tiene un ajuste de esta oficial: se abre el ajuste (adenda de D25, H-1). */
  | { ok: true; ajusteId: number }
  | { ok: false; motivo: 'no_encontrada' | 'red' | 'servidor'; mensaje: string }

export type ResultadoModificar = { ok: true; id: number } | { ok: false; error: ErrorIngreso }
export type ResultadoEliminar = { ok: true } | { ok: false; error: ErrorIngreso }

// ---------- Versión y fecha de modificación --------------------------------

/** E-3: la versión es el texto que entregó la base, sin tocar. */
export function versionDe(modificadoEn: string | null | undefined, creadoEn: string): string {
  return modificadoEn ?? creadoEn
}

const FORMATO_FECHA_HORA = new Intl.DateTimeFormat('es-CL', {
  timeZone: 'America/Santiago',
  day: '2-digit',
  month: '2-digit',
  year: 'numeric',
  hour: '2-digit',
  minute: '2-digit',
  hourCycle: 'h23',
})

/** E-7: «Última modificación: DD-MM-AAAA HH:MM» en hora de Chile, o «Sin modificaciones». Solo para mostrar. */
export function textoUltimaModificacion(modificadoEn: string | null): string {
  if (!modificadoEn) return 'Sin modificaciones'
  const fecha = new Date(modificadoEn)
  if (Number.isNaN(fecha.getTime())) return 'Sin modificaciones'
  const p = Object.fromEntries(FORMATO_FECHA_HORA.formatToParts(fecha).map((x) => [x.type, x.value]))
  return `Última modificación: ${p.day}-${p.month}-${p.year} ${p.hour}:${p.minute}`
}

/** «2025-01-02» → «02-01-2025», con texto (sin Date). */
export function fechaBaseAChilena(iso: string): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(iso)
  return m ? `${m[3]}-${m[2]}-${m[1]}` : iso
}

// ---------- Formulario en modo modificación ---------------------------------

/** La cabecera del formulario a partir de la fila (la llave queda solo para mostrar). */
export function cabeceraDesde(c: CalificacionCargada): CabeceraIngreso {
  const fa = formatearMonto(c.factorActualizacion)
  return {
    mercado: c.mercado,
    ejercicio: c.ejercicio,
    instrumento: c.instrumento,
    fechaPago: c.fechaPago,
    secuencia: c.secuencia,
    descripcion: c.descripcion,
    isfut: c.isfut,
    factorActualizacion: fa === null || fa === '0' ? '' : fa,
  }
}

/** Montos guardados en formato chileno para la pestaña Montos (vacía si no hay). */
export function montosDesde(c: CalificacionCargada): Record<number, string> {
  return Object.fromEntries(
    Object.entries(c.montos)
      .map(([k, v]) => [Number(k), formatearMonto(v) ?? ''] as const)
      .filter(([, v]) => v !== '' && v !== '0'),
  )
}

/** Factores guardados en formato chileno (8 decimales) para la pestaña Factores. */
export function factoresDesde(c: CalificacionCargada): Record<number, string> {
  return Object.fromEntries(Object.entries(c.factores).map(([k, v]) => [Number(k), formatearFactor(v) ?? '']))
}

/** Un decimal en texto comparable: sin ceros a la derecha ni punto final; vacío = 0. Sin Number. */
export function normalizarDecimal(texto: string | null | undefined): string {
  const t = (texto ?? '').trim()
  if (t === '') return '0'
  const [entero, decimales = ''] = t.split('.')
  const e = entero.replace(/^0+(?=\d)/, '')
  const d = decimales.replace(/0+$/, '')
  return d ? `${e}.${d}` : e
}

/**
 * E-3: solo los campos de la cabecera que cambiaron, más la versión.
 * `null` si un campo editable no es válido (la pantalla ya lo marca).
 */
export function cambiosCabecera(original: CalificacionCargada, actual: CabeceraIngreso): Record<string, string | boolean> | null {
  const cambios: Record<string, string | boolean> = { version: original.version }
  const desc = actual.descripcion.trim()
  // break-ui HU-08: una descripción guardada con espacios al borde (p. ej. de una carga) no cuenta como cambio.
  if (desc !== original.descripcion.trim()) cambios.descripcion = desc
  if (actual.isfut !== original.isfut) cambios.isfut = actual.isfut
  const fa = montoChilenoATexto(actual.factorActualizacion)
  if (!fa.ok) return null
  if (normalizarDecimal(fa.texto) !== normalizarDecimal(original.factorActualizacion)) cambios.factor_actualizacion = fa.texto ?? '0'
  return cambios
}

export function hayCambiosCabecera(cambios: Record<string, unknown> | null): boolean {
  return cambios !== null && Object.keys(cambios).some((k) => k !== 'version')
}

/** ¿Los montos escritos ({ "8": "100", … }) difieren de los guardados? */
export function montosCambiaron(original: CalificacionCargada, montos: Record<string, string>): boolean {
  return COLUMNAS_FACTOR.some((n) => normalizarDecimal(montos[String(n)]) !== normalizarDecimal(original.montos[n]))
}

/** ¿Los factores escritos difieren de los guardados? */
export function factoresCambiaron(original: CalificacionCargada, factores: Record<string, string>): boolean {
  return COLUMNAS_FACTOR.some((n) => normalizarDecimal(factores[String(n)]) !== normalizarDecimal(original.factores[n]))
}

/** Adenda de D25, Z-5: por factores la pantalla envía las 30 columnas (las vacías valen 0). */
export function factoresCompletos(factores: Record<string, string>): Record<string, string> {
  return Object.fromEntries(COLUMNAS_FACTOR.map((n) => [String(n), factores[String(n)] ?? '0.00000000']))
}

/** E-7: Grabar se habilita solo si hay un cambio válido (por montos, además, con un Calcular vigente: D23 M-5). */
export function puedeGrabarModificacion(valido: boolean, hayCambio: boolean): boolean {
  return valido && hayCambio
}

// ---------- Errores nuevos de la HU-08 ---------------------------------------

/** HU-14 · D29 P-6, texto exacto. */
export const MENSAJE_OFICIAL_CON_AJUSTES = 'No se puede retirar: hay corredoras que la ajustaron.'

export const MENSAJE_DESACTUALIZADA =
  'Otra persona cambió esta calificación después de que la abriste. Tus cambios no se grabaron: recárgala para ver los datos actuales.'

/**
 * Traduce los códigos de D25 (y adenda) a mensajes para la persona; el resto
 * (cabecera, montos, factores, suma) los traduce traducirError de la HU-06 y HU-07.
 */
export function traducirErrorMantencion(error: { code?: string; message?: string } | null, status = 400): ErrorIngreso {
  // El código va antes del primer «: » (adenda de D24, Z-6). Se lee aquí porque
  // OFICIAL_NO_SE_ELIMINA usa 42501, que traducirError tomaría por SOLO_ANALISTA.
  const texto = error?.message ?? ''
  const corte = texto.indexOf(': ')
  const codigo = /^([A-Z_]+)(?::.+)?$/.exec(corte >= 0 ? texto.slice(0, corte) : texto)?.[1] ?? ''
  const general = (mensaje: string): ErrorIngreso => ({ codigo, destino: { tipo: 'general' }, mensaje })
  switch (codigo) {
    case 'CALIFICACION_DESACTUALIZADA':
      return general(MENSAJE_DESACTUALIZADA)
    case 'CALIFICACION_NO_ENCONTRADA':
      return general('La calificación ya no existe o no la puedes ver. Vuelve a la grilla.')
    case 'CAMPO_NO_EDITABLE':
      return general('Ese dato no se puede modificar. Para cambiar la llave, elimina la calificación e ingrésala de nuevo.')
    case 'OFICIAL_NO_SE_ELIMINA':
      return general('Las calificaciones oficiales de la Bolsa no se eliminan.')
    case 'CALIFICACION_DUPLICADA':
      return general('Tu corredora ya tiene una calificación propia con la misma llave que esta oficial.')
    case 'SOLO_ANALISTA':
      return general('Solo un analista de corredora puede modificar o eliminar calificaciones.')
    // HU-14 · D29 P-1 y P-6 (el administrador corrige o retira una oficial)
    case 'SOLO_ADMIN':
      return general(MENSAJE_SOLO_ADMIN)
    case 'OFICIAL_CON_AJUSTES':
      return general(MENSAJE_OFICIAL_CON_AJUSTES)
  }
  const base = traducirError(error, status)
  return base.codigo === 'SOLO_ANALISTA' ? general('Solo un analista de corredora puede modificar o eliminar calificaciones.') : base
}

// ---------- Llamadas a la base -----------------------------------------------

type FilaTabla = {
  id: number
  ejercicio: number
  mercado: string
  instrumento: string
  fecha_pago: string
  secuencia_evento: number
  descripcion: string
  isfut: boolean
  factor_actualizacion: string
  corredor_id: number | null
  calificacion_oficial_id: number | null
  creado_en: string
  modificado_en: string | null
}

/** E-7: cabecera, montos y factores como texto exacto, y la versión. */
export async function cargarCalificacion(cliente: Cliente, id: number): Promise<ResultadoCargar> {
  const fallo = (status: number, code?: string): ResultadoCargar =>
    status === 0 || !code
      ? { ok: false, motivo: 'red', mensaje: MENSAJE_RED }
      : { ok: false, motivo: 'servidor', mensaje: 'No se pudo cargar la calificación. Intenta de nuevo en unos minutos.' }
  const c = await cliente
    .from('calificaciones')
    .select(
      'id, ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, descripcion, isfut, factor_actualizacion::text, corredor_id, calificacion_oficial_id, creado_en, modificado_en',
    )
    .eq('id', id)
    .maybeSingle()
  if (c.error) return fallo(c.status, c.error.code)
  const fila = c.data as unknown as FilaTabla | null
  if (!fila) return { ok: false, motivo: 'no_encontrada', mensaje: 'La calificación ya no existe o no la puedes ver.' }

  // Adenda de D25, H-1: si la corredora ya tiene su ajuste de esta oficial, se modifica el ajuste.
  if (fila.corredor_id === null) {
    const a = await cliente.from('calificaciones').select('id').eq('calificacion_oficial_id', id).maybeSingle()
    if (a.error) return fallo(a.status, a.error.code)
    if (a.data) return { ok: true, ajusteId: a.data.id }
  }

  const f = await cliente.from('factores').select('columna, monto::text, factor::text').eq('calificacion_id', id).order('columna')
  if (f.error) return fallo(f.status, f.error.code)
  const filas = (f.data ?? []) as unknown as { columna: number; monto: string | null; factor: string }[]
  const montos: Record<number, string> = {}
  const factores: Record<number, string> = {}
  for (const x of filas) {
    if (x.monto !== null) montos[x.columna] = String(x.monto)
    factores[x.columna] = String(x.factor)
  }
  return {
    ok: true,
    calificacion: {
      id: fila.id,
      ejercicio: String(fila.ejercicio),
      mercado: fila.mercado,
      instrumento: fila.instrumento,
      fechaPago: fechaBaseAChilena(fila.fecha_pago),
      secuencia: String(fila.secuencia_evento),
      descripcion: fila.descripcion,
      isfut: fila.isfut,
      factorActualizacion: String(fila.factor_actualizacion ?? '0'),
      esOficial: fila.corredor_id === null,
      esAjuste: fila.calificacion_oficial_id !== null,
      montos,
      factores,
      version: versionDe(fila.modificado_en, fila.creado_en),
      modificadoEn: fila.modificado_en,
    },
  }
}

export async function modificarPorMontos(
  cliente: Cliente,
  id: number,
  cambios: Record<string, string | boolean>,
  montos: Record<string, string>,
): Promise<ResultadoModificar> {
  const r = await cliente.rpc('modificar_por_montos', { p_id: id, p_cambios: cambios, p_montos: montos })
  if (r.error) return { ok: false, error: traducirErrorMantencion(r.error, r.status) }
  return { ok: true, id: r.data as number }
}

export async function modificarPorFactores(
  cliente: Cliente,
  id: number,
  cambios: Record<string, string | boolean>,
  factores: Record<string, string>,
): Promise<ResultadoModificar> {
  const r = await cliente.rpc('modificar_por_factores', { p_id: id, p_cambios: cambios, p_factores: factores })
  if (r.error) return { ok: false, error: traducirErrorMantencion(r.error, r.status) }
  return { ok: true, id: r.data as number }
}

export async function eliminar(cliente: Cliente, id: number, version: string): Promise<ResultadoEliminar> {
  const r = await cliente.rpc('eliminar_calificacion', { p_id: id, p_version: version })
  if (r.error) return { ok: false, error: traducirErrorMantencion(r.error, r.status) }
  return { ok: true }
}
