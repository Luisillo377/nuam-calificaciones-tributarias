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
 * HU-13 · «Carga x Monto» por lotes (Z-13, adenda 15 de D31): nunca un JSON de ~10 MB.
 *   prepararYRevisarMontos → RPC preparar_lote_montos (lotes de 1.000, de a 2) y revisar_carga_preparada (resumen)
 *   paginaMontos           → RPC pagina_carga_montos (errores y factores de 100 filas)
 *   grabarCargaPreparada   → RPC grabar_carga_preparada (todo o nada; la base vuelve a validar y a calcular)
 *   descartarCargaPreparada→ RPC descartar_carga_preparada
 *
 * RNF-02: los factores viajan como texto exacto («0.52277431»); nada pasa por Number.
 */
import type { SupabaseClient } from '@supabase/supabase-js'
import type { Database, Json } from '../lib/database.types.ts'
import { MENSAJE_CAMPO, MENSAJE_DEMASIADAS_FILAS, MENSAJE_DEMASIADAS_FILAS_MONTOS, MENSAJE_SUBIDA, type TipoCarga } from '../lib/formatoCsv.ts'

// HU-12 · Los límites y los textos de cada campo viven en el contrato único (formatoCsv.ts, D30 F-2)
export { FILAS_MAXIMAS, FILAS_MAXIMAS_MONTOS, TAMANO_MAXIMO } from '../lib/formatoCsv.ts'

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

/** HU-13 · La carga preparada ya no existe (otra pestaña empezó otra carga, o pasó mucho tiempo). */
export const MENSAJE_CARGA_NO_ENCONTRADA =
  'La revisión de este archivo ya no está disponible (por ejemplo, empezaste otra carga en otra pestaña). Vuelve a elegir el archivo.'

export const MENSAJE_RED = 'No se pudo conectar con el servidor. Revisa tu conexión e intenta de nuevo.'

/** El código de negocio con que empieza el mensaje de la base (SOLO_ANALISTA, CARGA_NO_ENCONTRADA…). */
const codigoDe = (error: { message?: string } | null) => /^([A-Z_]+)/.exec(error?.message ?? '')?.[1] ?? ''

/** Errores de la carga completa (no de una celda), traducidos. `tipo` elige el máximo de filas del mensaje (adenda 17). */
export function traducirErrorCarga(error: { code?: string; message?: string } | null, status = 400, tipo: TipoCarga = 'factores'): string {
  const codigo = codigoDe(error)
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
      return tipo === 'montos' ? MENSAJE_DEMASIADAS_FILAS_MONTOS : MENSAJE_DEMASIADAS_FILAS
    case 'CARGA_NO_ENCONTRADA':
      return MENSAJE_CARGA_NO_ENCONTRADA
    case 'CARGA_INCOMPLETA':
      return 'No llegaron a la base todas las filas del archivo; no se grabó nada. Vuelve a elegir el archivo.'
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

/**
 * Estado de una fila en la vista previa. La revisión va en dos etapas: con un
 * error de formato en el navegador, el archivo no se manda a la base, así que
 * las demás filas quedan «Por revisar» (ni «Lista» ni «Calculada»: sus reglas de
 * base, como MERCADO_SIN_CALCULO, aún no se miraron). Defecto de la prueba
 * manual de la HU-13, 10-dic.
 */
export type EstadoFilaCarga = 'con-error' | 'por-revisar' | 'revisada'

export function estadoFilaCarga(conError: boolean, revisadaEnBase: boolean): EstadoFilaCarga {
  if (conError) return 'con-error'
  return revisadaEnBase ? 'revisada' : 'por-revisar'
}

export const TEXTO_POR_REVISAR = 'Por revisar'
/** Bajo el resumen, cuando hay errores de formato y la base todavía no revisó el archivo. */
export const AVISO_POR_REVISAR = 'La base revisa las demás filas cuando corrijas estas.'

// ---------- Llamadas a la base y a Storage ----------------------------------

export type ResultadoValidar = { ok: true; errores: ErrorCelda[] } | { ok: false; mensaje: string }
/** HU-13 · Resumen de la revisión de una carga preparada: filas, filas con error, errores y los números de línea con error. */
export interface ResumenRevision {
  filas: number
  filasConError: number
  errores: number
  filasError: number[]
}
export type ResultadoRevision = { ok: true; resumen: ResumenRevision } | { ok: false; mensaje: string; codigo: string }
/** HU-13 · Una página de la vista previa: los errores de la base y los 30 factores (F8…F37, texto exacto) de cada fila sin error. */
export type ResultadoPagina =
  | { ok: true; errores: ErrorCelda[]; factores: Map<number, readonly string[]> }
  | { ok: false; mensaje: string; codigo: string }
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

/**
 * HU-13 · Z-13: filas por lote, lotes enviados a la vez y filas por página de la vista previa (adenda 15 de D31).
 * LOTES_A_LA_VEZ = 2 se midió por la API el 10-dic (adenda 16, 10.000 filas, lotes de 0,92 MB, instancia Nano):
 * 1 a la vez 13,9 s · 2 → 8,4 s · 3 → 14,5 s · 4 → 9,5 s con revisar 5,4 s · 6 → 20,5 s. Desde 3 la base se
 * satura (lotes de 10 s y revisar más lento), así que 2 es el máximo que conviene.
 */
export const FILAS_POR_LOTE = 1000
export const LOTES_A_LA_VEZ = 2
export const FILAS_POR_PAGINA = 100

/**
 * HU-13 · Z-13 (opción 1): envía las filas en lotes de hasta 1.000 a la tabla de
 * preparación (de a LOTES_A_LA_VEZ) y pide la revisión de toda la carga. La base
 * no escribe calificaciones; la respuesta es solo el resumen (opción 2).
 */
export async function prepararYRevisarMontos(
  cliente: Cliente,
  carga: string,
  filas: ReadonlyArray<FilaMontos>,
  lote = FILAS_POR_LOTE,
  aLaVez = LOTES_A_LA_VEZ,
): Promise<ResultadoRevision> {
  const inicios = Array.from({ length: Math.ceil(filas.length / lote) }, (_, i) => i * lote)
  // Sin filas, un solo envío vacío: la base responde el mismo error que con cualquier carga vacía
  if (inicios.length === 0) inicios.push(0)
  let siguiente = 0
  const corte: { error: { message?: string; code?: string } | null; estado: number } = { error: null, estado: 400 }
  await Promise.all(
    Array.from({ length: Math.min(aLaVez, inicios.length) }, async () => {
      // Un lote fallido detiene a los demás: no tiene sentido seguir enviando
      while (!corte.error && siguiente < inicios.length) {
        const i = inicios[siguiente++]
        const r = await cliente.rpc('preparar_lote_montos', {
          p_carga: carga,
          p_inicio: i + 1,
          p_filas: filas.slice(i, i + lote) as unknown as Json,
        })
        if (r.error && !corte.error) {
          corte.error = r.error
          corte.estado = r.status
        }
      }
    }),
  )
  if (corte.error) return { ok: false, mensaje: traducirErrorCarga(corte.error, corte.estado, 'montos'), codigo: codigoDe(corte.error) }
  const r = await cliente.rpc('revisar_carga_preparada', { p_carga: carga })
  if (r.error) return { ok: false, mensaje: traducirErrorCarga(r.error, r.status, 'montos'), codigo: codigoDe(r.error) }
  const d = (r.data ?? {}) as unknown as { filas: number; filas_con_error: number; errores: number; filas_error: number[] }
  return {
    ok: true,
    resumen: { filas: Number(d.filas), filasConError: Number(d.filas_con_error), errores: Number(d.errores), filasError: (d.filas_error ?? []).map(Number) },
  }
}

/** HU-13 · Z-13 (opción 2): errores y los 30 factores (F8…F37, texto exacto) de las filas desde la posición `desde`. */
export async function paginaMontos(cliente: Cliente, carga: string, desde: number, cantidad = FILAS_POR_PAGINA): Promise<ResultadoPagina> {
  const r = await cliente.rpc('pagina_carga_montos', { p_carga: carga, p_desde: desde, p_cantidad: cantidad })
  if (r.error) return { ok: false, mensaje: traducirErrorCarga(r.error, r.status, 'montos'), codigo: codigoDe(r.error) }
  const d = (r.data ?? {}) as unknown as { errores?: ErrorBase[]; factores?: { fila: number; f: string[] }[] }
  return {
    ok: true,
    errores: erroresDeLaBase(d.errores ?? []),
    factores: new Map((d.factores ?? []).map((x) => [Number(x.fila), x.f] as const)),
  }
}

/** HU-13 · Descarta una carga preparada que no se va a grabar (otro archivo o salir de la página). */
export async function descartarCargaPreparada(cliente: Cliente, carga: string): Promise<void> {
  await cliente.rpc('descartar_carga_preparada', { p_carga: carga })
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
  if (r.error) return { ok: false, mensaje: traducirErrorCarga(r.error, r.status), codigo: codigoDe(r.error) }
  const d = r.data as unknown as { carga_id: number; insertadas: number; actualizadas: number }
  return { ok: true, cargaId: d.carga_id, insertadas: d.insertadas, actualizadas: d.actualizadas }
}

/**
 * HU-13 · D31 C-6: graba la carga preparada en una sola llamada. La base vuelve a
 * validar y a calcular los factores desde lo preparado (nunca recibe factores) y
 * exige las filas 1..total: un lote perdido da CARGA_INCOMPLETA y no graba nada.
 */
export async function grabarCargaPreparada(cliente: Cliente, nombre: string, ruta: string, carga: string, total: number): Promise<ResultadoGrabarCarga> {
  const r = await cliente.rpc('grabar_carga_preparada', { p_nombre_archivo: nombre, p_ruta: ruta, p_carga: carga, p_total: total })
  if (r.error) return { ok: false, mensaje: traducirErrorCarga(r.error, r.status, 'montos'), codigo: codigoDe(r.error) }
  const d = r.data as unknown as { carga_id: number; insertadas: number; actualizadas: number }
  return { ok: true, cargaId: d.carga_id, insertadas: d.insertadas, actualizadas: d.actualizadas }
}

/** La corredora de la sesión (para la carpeta de Storage). */
export async function miCorredora(cliente: Cliente): Promise<number | null> {
  const r = await cliente.rpc('mi_corredor')
  return r.error || r.data == null ? null : Number(r.data)
}
