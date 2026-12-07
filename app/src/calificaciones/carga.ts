/**
 * HU-11 · RF-11 «Carga masiva de factores por CSV» (D27 A-4, A-5 y A-7).
 *
 * Acceso a datos de la pantalla «Carga x Factor». Las páginas no llaman a
 * Supabase (D20 G-10): usan calificaciones/fuenteCarga.ts. El cliente se recibe
 * como parámetro para que las pruebas contra la API real (Q6 y la medición de
 * rendimiento) usen exactamente estas funciones con el token de cada usuario.
 *
 *   subirArchivo   → Storage `cargas-csv/{corredor}/{AAAA-MM-DD}_{uuid8}_{nombre}` (sin sobrescribir)
 *   validarEnBase  → RPC validar_carga_factores (errores por fila y columna, sin escribir)
 *   grabarCarga    → RPC grabar_carga_factores (todo o nada, en una transacción)
 *
 * RNF-02: los factores viajan como texto exacto («0.52277431»); nada pasa por Number.
 */
import type { SupabaseClient } from '@supabase/supabase-js'
import type { Database } from '../lib/database.types.ts'
import { MENSAJE_CAMPO, MENSAJE_DEMASIADAS_FILAS, MENSAJE_SUBIDA } from '../lib/formatoCsv.ts'

// HU-12 · Los límites y los textos de cada campo viven en el contrato único (formatoCsv.ts, D30 F-2)
export { FILAS_MAXIMAS, TAMANO_MAXIMO } from '../lib/formatoCsv.ts'

type Cliente = SupabaseClient<Database>

export const BUCKET_CARGAS = 'cargas-csv'

/** Una fila del archivo como la recibe la base (D27 A-4): todo como texto. */
export interface FilaCarga {
  /** Número de línea del archivo, como lo muestra Excel (el encabezado es la 1). */
  fila: string
  ejercicio: string
  mercado: string
  nemo: string
  fec_pago: string
  sec_eve: string
  descripcion: string
  /** { "8": "0.5", … } con punto decimal y texto exacto. */
  factores: Record<string, string>
}

/** HU-13 · Una fila del archivo de montos (D31 C-5): como FilaCarga, con montos en vez de factores. */
export interface FilaMontos extends Omit<FilaCarga, 'factores'> {
  /** { "8": "192770580", "25": "1234.5", … } con punto decimal y texto exacto; las celdas vacías no viajan (Z-6). */
  montos: Record<string, string>
}

/** Un error marcado en una celda (columna) o en la fila entera (columna de grupo, p. ej. «F8-F16»). */
export interface ErrorCelda {
  fila: number
  columna: string
  codigo: string
  mensaje: string
}

// ---------- Ruta en Storage (D27 A-7) ----------------------------------------

/** «Mi carga (1).CSV» → «Mi_carga_1_.csv»: solo letras, números, punto, guion y guion bajo. */
export function nombreSeguro(nombre: string): string {
  const base = nombre.normalize('NFKD').replace(/[̀-ͯ]/g, '').replace(/\.csv$/i, '')
  const limpio = base.replace(/[^A-Za-z0-9._-]+/g, '_').replace(/^[._]+/, '').replace(/_+$/, '').slice(-120)
  return `${limpio || 'carga'}.csv`
}

/** `{corredor}/{AAAA-MM-DD}_{uuid8}_{nombre}`: única, en la carpeta de la corredora. */
export function rutaUnica(corredorId: number, nombre: string, hoy: Date = new Date(), uuid: string = crypto.randomUUID()): string {
  const fecha = [hoy.getFullYear(), String(hoy.getMonth() + 1).padStart(2, '0'), String(hoy.getDate()).padStart(2, '0')].join('-')
  return `${corredorId}/${fecha}_${uuid.replace(/-/g, '').slice(0, 8)}_${nombreSeguro(nombre)}`
}

// ---------- Mensajes para la persona ------------------------------------------

const CAMPO: Record<string, string> = MENSAJE_CAMPO

/** El texto que se muestra en la celda o en la fila para cada código (D27 A-4). */
export function mensajeError(codigo: string, columna: string, detalle?: string | null): string {
  switch (codigo) {
    case 'CABECERA_INCOMPLETA':
      if (columna === 'MERCADO' && detalle === 'mercado') return 'El mercado no existe o no es válido.'
      return CAMPO[columna] ?? 'El dato no es válido.'
    case 'INSTRUMENTO_NO_EXISTE':
      return 'El instrumento no existe en el catálogo; la carga no crea instrumentos.'
    case 'INSTRUMENTO_OTRO_MERCADO':
      return 'El instrumento pertenece a otro mercado.'
    case 'FACTOR_INVALIDO':
      return /^F\d+$/.test(columna) ? `El factor ${columna} debe estar entre 0 y 1, con coma y hasta 8 decimales.` : 'Los factores van en las columnas F8 a F37.'
    case 'FACTORES_EN_CERO':
      return 'Todos los factores están en cero: ingresa al menos uno.'
    case 'SUMA_FACTORES_EXCEDE':
      return detalle ? `La suma de F8 a F16 es ${detalle.replace('.', ',')} y no puede superar 1.` : 'La suma de F8 a F16 no puede superar 1.'
    case 'LLAVE_REPETIDA':
      return detalle && /^\d+$/.test(detalle) ? `La misma llave ya está en la fila ${detalle}.` : 'La misma llave ya está en otra fila del archivo.'
    // HU-13 · D31 C-2 y C-5: los códigos de los montos (los mismos del navegador y de la base)
    case 'MERCADO_SIN_CALCULO':
      return 'Este mercado no calcula factores desde montos (hoy, solo AC).'
    case 'MONTO_INVALIDO':
      return /^M\d+$/.test(columna)
        ? `El monto ${columna} va en pesos, de 0 en adelante, sin puntos de miles, con coma decimal y hasta 10 enteros y 8 decimales.`
        : 'Los montos van en las columnas M8 a M37.'
    case 'MONTO_NEGATIVO':
      return /^M\d+$/.test(columna) ? `El monto ${columna} no puede ser negativo.` : 'Los montos no pueden ser negativos.'
    case 'MONTOS_EN_CERO':
      return 'Los montos de M8 a M19 suman cero: no se pueden calcular los factores.'
    case 'FACTOR_FUERA_DE_RANGO':
      return /^M\d+$/.test(columna)
        ? `El monto ${columna} supera la suma de M8 a M19: su factor pasaría de 1.`
        : 'Un monto supera la suma de M8 a M19: su factor pasaría de 1.'
  }
  return 'El dato no es válido.'
}

export const MENSAJE_RED = 'No se pudo conectar con el servidor. Revisa tu conexión e intenta de nuevo.'

/** Errores de la carga completa (no de una celda), traducidos. */
export function traducirErrorCarga(error: { code?: string; message?: string } | null, status = 400): string {
  const texto = error?.message ?? ''
  const codigo = /^([A-Z_]+)/.exec(texto)?.[1] ?? ''
  switch (codigo) {
    case 'SOLO_ANALISTA':
      return 'Solo un analista de corredora puede cargar calificaciones.'
    case 'CARGA_CON_ERRORES':
      return 'La base encontró errores en el archivo; no se grabó nada. Revisa las filas marcadas.'
    case 'ARCHIVO_NO_ENCONTRADO':
      return 'No se encontró el archivo subido en la carpeta de tu corredora. Vuelve a elegirlo.'
    case 'CARGA_INVALIDA':
      return 'El archivo no tiene el formato esperado.'
    case 'CARGA_DEMASIADO_GRANDE':
      return MENSAJE_DEMASIADAS_FILAS
  }
  if (error?.code === '57014') return 'La carga tardó demasiado y no se grabó nada. Intenta de nuevo en unos minutos.'
  return status === 0 || !error?.code ? MENSAJE_RED : 'No se pudo completar la carga. Intenta de nuevo en unos minutos.'
}

/**
 * La vista previa une los errores de las dos capas sin repetir el par
 * (fila, columna) (adenda de D27, Z-4). Si ambas marcan la misma celda, queda
 * el del navegador, que dice lo mismo con más detalle.
 */
export function unirErrores(navegador: ReadonlyArray<ErrorCelda>, base: ReadonlyArray<ErrorCelda>): ErrorCelda[] {
  const vistos = new Set(navegador.map((e) => `${e.fila}|${e.columna}`))
  const unidos = [...navegador, ...base.filter((e) => !vistos.has(`${e.fila}|${e.columna}`))]
  return unidos.sort((a, b) => a.fila - b.fila)
}

/** Grabar se habilita solo con filas, cero errores de las dos capas y la base ya consultada (A-4). */
export function puedeGrabarCarga(filas: number, errores: ReadonlyArray<ErrorCelda>, validadaEnBase: boolean): boolean {
  return filas > 0 && errores.length === 0 && validadaEnBase
}

// ---------- Llamadas a la base y a Storage ----------------------------------

export type ResultadoValidar = { ok: true; errores: ErrorCelda[] } | { ok: false; mensaje: string }
/** HU-13 · La vista previa de montos: los errores de la base y los 30 factores (F8…F37, texto exacto) de cada fila sin error. */
export type ResultadoPrevisualizar = { ok: true; errores: ErrorCelda[]; factores: Map<number, readonly string[]> } | { ok: false; mensaje: string }
export type ResultadoSubir = { ok: true; ruta: string } | { ok: false; mensaje: string }
export type ResultadoGrabarCarga =
  | { ok: true; cargaId: number; insertadas: number; actualizadas: number }
  | { ok: false; mensaje: string; codigo: string }

export type ErrorBase = { fila: number; columna: string; codigo: string; detalle: string | null; mensaje: string }

/** Los errores de la base, con el texto de la pantalla para cada código. */
export function erroresDeLaBase(lista: ReadonlyArray<ErrorBase>): ErrorCelda[] {
  return lista.map((e) => ({
    fila: Number(e.fila),
    columna: e.columna,
    codigo: e.codigo,
    // LLAVE_REPETIDA trae la primera fila en el texto («… en la fila 20»)
    mensaje: mensajeError(e.codigo, e.columna, e.codigo === 'LLAVE_REPETIDA' ? (/fila (\d+)/.exec(e.mensaje)?.[1] ?? null) : e.detalle),
  }))
}

export async function validarEnBase(cliente: Cliente, filas: ReadonlyArray<FilaCarga>): Promise<ResultadoValidar> {
  const r = await cliente.rpc('validar_carga_factores', { p_filas: filas as unknown as Database['public']['Functions']['validar_carga_factores']['Args']['p_filas'] })
  if (r.error) return { ok: false, mensaje: traducirErrorCarga(r.error, r.status) }
  return { ok: true, errores: erroresDeLaBase((r.data ?? []) as unknown as ErrorBase[]) }
}

/** HU-13 · D31 C-5: la base revisa las filas y calcula los factores, sin escribir nada. */
export async function previsualizarMontos(cliente: Cliente, filas: ReadonlyArray<FilaMontos>): Promise<ResultadoPrevisualizar> {
  const r = await cliente.rpc('previsualizar_carga_montos', {
    p_filas: filas as unknown as Database['public']['Functions']['previsualizar_carga_montos']['Args']['p_filas'],
  })
  if (r.error) return { ok: false, mensaje: traducirErrorCarga(r.error, r.status) }
  const d = (r.data ?? {}) as unknown as { errores?: ErrorBase[]; factores?: { fila: number; f: string[] }[] }
  return {
    ok: true,
    errores: erroresDeLaBase(d.errores ?? []),
    factores: new Map((d.factores ?? []).map((x) => [Number(x.fila), x.f] as const)),
  }
}

export async function subirArchivo(cliente: Cliente, ruta: string, contenido: Blob): Promise<ResultadoSubir> {
  const r = await cliente.storage.from(BUCKET_CARGAS).upload(ruta, contenido, { contentType: 'text/csv', upsert: false })
  if (r.error) return { ok: false, mensaje: MENSAJE_SUBIDA }
  return { ok: true, ruta }
}

export async function grabarCarga(cliente: Cliente, nombre: string, ruta: string, filas: ReadonlyArray<FilaCarga>): Promise<ResultadoGrabarCarga> {
  const r = await cliente.rpc('grabar_carga_factores', {
    p_nombre_archivo: nombre,
    p_ruta: ruta,
    p_filas: filas as unknown as Database['public']['Functions']['grabar_carga_factores']['Args']['p_filas'],
  })
  if (r.error) return { ok: false, mensaje: traducirErrorCarga(r.error, r.status), codigo: /^([A-Z_]+)/.exec(r.error.message ?? '')?.[1] ?? '' }
  const d = r.data as unknown as { carga_id: number; insertadas: number; actualizadas: number }
  return { ok: true, cargaId: d.carga_id, insertadas: d.insertadas, actualizadas: d.actualizadas }
}

/** HU-13 · D31 C-6: la base vuelve a validar y a calcular los factores; nunca recibe factores del cliente. */
export async function grabarCargaMontos(cliente: Cliente, nombre: string, ruta: string, filas: ReadonlyArray<FilaMontos>): Promise<ResultadoGrabarCarga> {
  const r = await cliente.rpc('grabar_carga_montos', {
    p_nombre_archivo: nombre,
    p_ruta: ruta,
    p_filas: filas as unknown as Database['public']['Functions']['grabar_carga_montos']['Args']['p_filas'],
  })
  if (r.error) return { ok: false, mensaje: traducirErrorCarga(r.error, r.status), codigo: /^([A-Z_]+)/.exec(r.error.message ?? '')?.[1] ?? '' }
  const d = r.data as unknown as { carga_id: number; insertadas: number; actualizadas: number }
  return { ok: true, cargaId: d.carga_id, insertadas: d.insertadas, actualizadas: d.actualizadas }
}

/** La corredora de la sesión (para la carpeta de Storage). */
export async function miCorredora(cliente: Cliente): Promise<number | null> {
  const r = await cliente.rpc('mi_corredor')
  return r.error || r.data == null ? null : Number(r.data)
}
