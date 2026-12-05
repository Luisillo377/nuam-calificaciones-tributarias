/**
 * HU-06 · RF-04 y RF-05 «Ingresar por montos y calcular factores» (D23).
 * HU-07 · RF-06 «Ingresar o corregir factores directamente» (D24).
 *
 * Acceso a datos del formulario /calificaciones/nueva. Las páginas no llaman
 * a Supabase (D20 G-10): usan calificaciones/fuenteIngreso.ts. El cliente se
 * recibe como parámetro para que la prueba contra la API real (I6) use
 * exactamente estas funciones con el token de cada usuario.
 *
 * D23 M-2: el cálculo vive SOLO en la base. Aquí no se calcula ningún factor:
 *   calcular → RPC calcular_factores (vista previa de los 30 factores)
 *   grabar   → RPC ingresar_por_montos (vuelve a calcular en la misma transacción)
 *   grabarPorFactores → RPC ingresar_por_factores (D24 F-3; la base valida la suma)
 * D23 M-6 / RNF-02: los montos viajan como texto decimal exacto y los
 * factores vuelven como texto (`::text`); ningún monto ni factor pasa por Number.
 */
import type { SupabaseClient } from '@supabase/supabase-js'
import type { Database } from '../lib/database.types.ts'
import { escaladoATexto, factorChilenoATexto, formatearFactor, montoChilenoATexto, sumarFactores, UNO_ESCALADO } from '../lib/formato.ts'
import { COLUMNAS_FACTOR, EJERCICIO_MINIMO, MERCADO_POR_DEFECTO } from './consulta.ts'

type Cliente = SupabaseClient<Database>

// ---------- Formulario ---------------------------------------------------

export interface CabeceraIngreso {
  mercado: string
  /** Año como texto (lo que tiene el <select>). */
  ejercicio: string
  instrumento: string
  /** DD-MM-YYYY */
  fechaPago: string
  /** Solo cuenta si el instrumento está inscrito; si no, la asigna la base. */
  secuencia: string
  descripcion: string
  isfut: boolean
  /** Formato chileno, opcional. */
  factorActualizacion: string
}

/** Lo que se sabe del instrumento escrito (consulta a `instrumentos`). */
export type EstadoInstrumento =
  | { tipo: 'desconocido' }
  | { tipo: 'nuevo' }
  | { tipo: 'no_inscrito'; mercado: string }
  | { tipo: 'inscrito'; mercado: string }

export type CampoCabecera =
  | 'mercado'
  | 'ejercicio'
  | 'instrumento'
  | 'fechaPago'
  | 'secuencia'
  | 'descripcion'
  | 'isfut'
  | 'factorActualizacion'

export type ErroresCabecera = Partial<Record<CampoCabecera, string>>

export function cabeceraPorDefecto(hoy: Date = new Date()): CabeceraIngreso {
  return {
    mercado: MERCADO_POR_DEFECTO,
    ejercicio: String(hoy.getFullYear() - 1),
    instrumento: '',
    fechaPago: '',
    secuencia: '',
    descripcion: '',
    isfut: false,
    factorActualizacion: '',
  }
}

/** ¿La base asignará la secuencia? (D23 M-4: todo instrumento no inscrito, nuevo o ya registrado) */
export function secuenciaAutomatica(estado: EstadoInstrumento): boolean {
  return estado.tipo === 'nuevo' || estado.tipo === 'no_inscrito'
}

const INSTRUMENTO = /^[A-Z0-9]{1,20}$/
const FECHA = /^(\d{2})-(\d{2})-(\d{4})$/

/** DD-MM-YYYY que existe en el calendario (31-02-2025 no). */
export function fechaValida(texto: string): boolean {
  const m = FECHA.exec(texto.trim())
  if (!m) return false
  const [d, mes, a] = [m[1], m[2], m[3]].map((x) => parseInt(x, 10))
  if (mes < 1 || mes > 12 || d < 1) return false
  const bisiesto = (a % 4 === 0 && a % 100 !== 0) || a % 400 === 0
  const dias = [31, bisiesto ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][mes - 1]
  return d <= dias
}

/**
 * Validación en vivo de la cabecera (escenario 2 del informe EV2: «indica el
 * campo faltante»). La base valida lo mismo; esto solo adelanta el mensaje.
 */
export function validarCabecera(
  c: CabeceraIngreso,
  instrumento: EstadoInstrumento,
  hoy: Date = new Date(),
  /** HU-14 · D29 P-2: al publicar una oficial, solo se aceptan instrumentos inscritos. */
  oficial = false,
): ErroresCabecera {
  const e: ErroresCabecera = {}
  const anio = hoy.getFullYear()
  if (!/^[A-Z]{2}$/.test(c.mercado)) e.mercado = 'Elige el mercado.'
  const ej = /^\d{4}$/.test(c.ejercicio) ? parseInt(c.ejercicio, 10) : NaN
  if (!(ej >= EJERCICIO_MINIMO && ej <= anio)) e.ejercicio = `Elige un ejercicio entre ${EJERCICIO_MINIMO} y ${anio}.`
  const nemo = c.instrumento.trim()
  if (nemo === '') e.instrumento = 'Indica el instrumento.'
  else if (!INSTRUMENTO.test(nemo)) e.instrumento = 'El instrumento lleva solo letras y números, hasta 20.'
  else if ((instrumento.tipo === 'inscrito' || instrumento.tipo === 'no_inscrito') && instrumento.mercado !== c.mercado)
    e.instrumento = `Este instrumento pertenece al mercado ${instrumento.mercado}.`
  else if (oficial && (instrumento.tipo === 'nuevo' || instrumento.tipo === 'no_inscrito')) e.instrumento = MENSAJE_SOLO_INSCRITOS
  if (c.fechaPago.trim() === '') e.fechaPago = 'Indica la fecha de pago.'
  else if (!fechaValida(c.fechaPago)) e.fechaPago = 'La fecha de pago debe existir y escribirse como DD-MM-AAAA.'
  if (instrumento.tipo === 'inscrito') {
    const s = c.secuencia.trim()
    if (s === '') e.secuencia = 'Indica la secuencia del evento.'
    else if (!/^\d{1,9}$/.test(s) || /^0+$/.test(s)) e.secuencia = 'La secuencia es un número entero mayor que 0.'
  }
  const desc = c.descripcion.trim()
  if (desc === '') e.descripcion = 'Indica la descripción.'
  else if (desc.length > 200) e.descripcion = 'La descripción admite hasta 200 caracteres.'
  if (c.factorActualizacion.trim() !== '') {
    const f = montoChilenoATexto(c.factorActualizacion)
    if (!f.ok) e.factorActualizacion = 'El factor de actualización es un número mayor o igual a 0, con coma decimal y hasta 8 decimales.'
  }
  return e
}

/** Montos del formulario (formato chileno) → { "8": "192770580", … } solo con los escritos. */
export function construirMontos(entradas: Record<number, string>): { montos: Record<string, string>; errores: Record<number, string> } {
  const montos: Record<string, string> = {}
  const errores: Record<number, string> = {}
  for (const n of COLUMNAS_FACTOR) {
    const r = montoChilenoATexto(entradas[n])
    if (!r.ok) errores[n] = r.error
    else if (r.texto !== null) montos[String(n)] = r.texto
  }
  return { montos, errores }
}

/**
 * Cabecera para la base: texto exacto, instrumento en mayúsculas y secuencia solo si es inscrito.
 * HU-14: al publicar una oficial la secuencia viaja siempre (la base no la asigna a una oficial).
 */
export function cabeceraParaBase(c: CabeceraIngreso, instrumento: EstadoInstrumento, oficial = false): Record<string, string | boolean> {
  const fa = montoChilenoATexto(c.factorActualizacion)
  const cab: Record<string, string | boolean> = {
    mercado: c.mercado,
    ejercicio: c.ejercicio,
    instrumento: c.instrumento.trim().toUpperCase(),
    fecha_pago: c.fechaPago.trim(),
    descripcion: c.descripcion.trim(),
    isfut: c.isfut,
  }
  if (fa.ok && fa.texto !== null) cab.factor_actualizacion = fa.texto
  if (oficial || !secuenciaAutomatica(instrumento)) cab.secuencia_evento = c.secuencia.trim()
  return cab
}

/**
 * D23 M-5: Grabar se habilita solo después de un Calcular exitoso y se
 * deshabilita si cambia cualquier campo. La «firma» resume todo el formulario;
 * Grabar exige que la del último cálculo sea igual a la actual.
 */
export function firmaFormulario(c: CabeceraIngreso, entradas: Record<number, string>): string {
  return JSON.stringify([c, COLUMNAS_FACTOR.map((n) => (entradas[n] ?? '').trim())])
}

export function puedeGrabar(firmaCalculada: string | null, firmaActual: string, sinErrores: boolean): boolean {
  return sinErrores && firmaCalculada !== null && firmaCalculada === firmaActual
}

// ---------- Pestaña Factores (HU-07, D24 F-5 y F-6) -------------------------

export type Pestana = 'montos' | 'factores'

/** Columnas cuya suma no puede superar 1 (D1, RF-06). La base usa columnas_sii.en_suma_validacion. */
export const COLUMNAS_SUMA: readonly number[] = [8, 9, 10, 11, 12, 13, 14, 15, 16]

export interface EstadoFactores {
  /** { "8": "0.52277431", … } solo con los escritos, en texto exacto de 8 decimales. */
  factores: Record<string, string>
  errores: Record<number, string>
  /** Suma exacta de 8 a 16 (× 10⁸, BigInt) con los factores válidos. */
  suma: bigint
  /** «1.05000000» */
  sumaTexto: string
  excede: boolean
  todosCero: boolean
}

/** Factores del formulario (formato chileno) → texto exacto, errores por columna y la suma 8 a 16 con BigInt (F-6). */
export function construirFactores(entradas: Record<number, string>): EstadoFactores {
  const factores: Record<string, string> = {}
  const errores: Record<number, string> = {}
  for (const n of COLUMNAS_FACTOR) {
    const r = factorChilenoATexto(entradas[n])
    if (!r.ok) errores[n] = r.error
    else if (r.texto !== null) factores[String(n)] = r.texto
  }
  const suma = sumarFactores(COLUMNAS_SUMA.map((n) => factores[String(n)]))
  const todosCero = Object.values(factores).every((t) => /^0\.0+$/.test(t))
  return { factores, errores, suma, sumaTexto: escaladoATexto(suma), excede: suma > UNO_ESCALADO, todosCero }
}

/** El valor que muestra el campo al salir: redondeado a 8 decimales con coma (escenario 3). Si no es válido, queda como está. */
export function factorAlSalir(entrada: string): string {
  const r = factorChilenoATexto(entrada)
  return r.ok && r.texto !== null ? r.texto.replace('.', ',') : entrada
}

/** F-5: en Factores, Grabar se habilita con la cabecera válida, factores válidos, no todos en cero y suma ≤ 1. */
export function puedeGrabarFactores(cabeceraSinErrores: boolean, estado: EstadoFactores): boolean {
  return cabeceraSinErrores && Object.keys(estado.errores).length === 0 && !estado.todosCero && !estado.excede
}

/**
 * Por qué Grabar sigue deshabilitado en Factores (la nota junto al botón), o null si se puede grabar.
 * HU-14 (break-ui de W-3): al publicar, la nota dice «publicar», igual que el botón.
 */
export function motivoNoGrabarFactores(
  cabeceraSinErrores: boolean,
  estado: EstadoFactores,
  verbo: 'grabar' | 'publicar' = 'grabar',
): string | null {
  if (!cabeceraSinErrores) return `Completa la cabecera para ${verbo}.`
  if (Object.keys(estado.errores).length > 0) return `Corrige los factores marcados para ${verbo}.`
  if (estado.excede) return `La suma de los factores 8 a 16 supera 1: corrígela para ${verbo}.`
  if (estado.todosCero) return `Ingresa al menos un factor para ${verbo}.`
  return null
}

/** F-5: Grabar sigue a la pestaña activa (Montos → ingresar_por_montos; Factores → ingresar_por_factores). */
export function puedeGrabarEnPestana(pestana: Pestana, montos: boolean, factores: boolean): boolean {
  return pestana === 'montos' ? montos : factores
}

/** «Corregir factores» (F-5): los 30 factores calculados pasan a la pestaña Factores en formato chileno. */
export function factoresParaCorregir(calculados: ReadonlyArray<FactorCalculado>): Record<number, string> {
  return Object.fromEntries(calculados.map((f) => [f.columna, f.factor.replace('.', ',')]))
}

// ---------- Errores de la base → mensajes para la persona ------------------

export type DestinoError =
  | { tipo: 'cabecera'; campo: CampoCabecera }
  | { tipo: 'monto'; columna: number }
  | { tipo: 'factor'; columna: number }
  | { tipo: 'suma' }
  | { tipo: 'general' }
export interface ErrorIngreso {
  codigo: string
  destino: DestinoError
  mensaje: string
}

const CAMPO_BASE: Record<string, CampoCabecera> = {
  mercado: 'mercado',
  ejercicio: 'ejercicio',
  instrumento: 'instrumento',
  fecha_pago: 'fechaPago',
  secuencia_evento: 'secuencia',
  descripcion: 'descripcion',
  isfut: 'isfut',
  factor_actualizacion: 'factorActualizacion',
}

const MENSAJE_CAMPO: Record<CampoCabecera, string> = {
  mercado: 'Elige el mercado.',
  ejercicio: 'El ejercicio debe ser un año entre 2000 y el actual.',
  instrumento: 'El instrumento lleva solo letras y números, hasta 20.',
  fechaPago: 'La fecha de pago debe existir y escribirse como DD-MM-AAAA.',
  secuencia: 'La secuencia es un número entero mayor que 0.',
  descripcion: 'Indica la descripción (hasta 200 caracteres).',
  isfut: 'ISFUT debe ser sí o no.',
  factorActualizacion: 'El factor de actualización es un número mayor o igual a 0, con hasta 8 decimales.',
}

/** La columna 8 a 37 que nombra el detalle, sin ceros a la izquierda («08» no existe en la base). */
function columnaDe(detalle: string | undefined): number | null {
  if (!detalle || !/^[1-9]\d?$/.test(detalle)) return null
  const col = parseInt(detalle, 10)
  return COLUMNAS_FACTOR.includes(col) ? col : null
}

export const MENSAJE_RED = 'No se pudo conectar con el servidor. Revisa tu conexión e intenta de nuevo.'
export const MENSAJE_SERVIDOR = 'No se pudo completar la operación. Intenta de nuevo en unos minutos.'
/** HU-14 · D29 P-2: solo se publican calificaciones de instrumentos inscritos. */
export const MENSAJE_SOLO_INSCRITOS = 'Solo se publican calificaciones de instrumentos inscritos.'
/** HU-14 · D29 P-1: SOLO_ADMIN (42501). */
export const MENSAJE_SOLO_ADMIN =
  'Solo el administrador de la Bolsa, con segundo factor, puede publicar, corregir o retirar calificaciones oficiales.'
/** D28 C-6, texto exacto. */
export const MENSAJE_OFICIAL_EXISTE =
  'Ya existe una calificación oficial de la Bolsa con ese ejercicio, instrumento, fecha de pago y secuencia. Para ajustarla, selecciónala en la grilla y usa Modificar.'

/**
 * Traduce el error de la base a un mensaje que dice qué corregir. El mensaje
 * es «CODIGO[:detalle]: texto»: el código se separa en el PRIMER «: » y no en
 * un punto, porque el detalle puede ser una suma como 1.05000000 (adenda de D24, Z-6).
 */
export function traducirError(error: { code?: string; message?: string } | null, status = 400): ErrorIngreso {
  const texto = error?.message ?? ''
  const corte = texto.indexOf(': ')
  const m = /^([A-Z_]+)(?::(.+))?$/.exec(corte >= 0 ? texto.slice(0, corte) : texto)
  const codigo = m?.[1] ?? ''
  const detalle = m?.[2]
  const general = (mensaje: string): ErrorIngreso => ({ codigo, destino: { tipo: 'general' }, mensaje })
  switch (codigo) {
    case 'CABECERA_INCOMPLETA': {
      const campo = detalle ? CAMPO_BASE[detalle] : undefined
      return campo ? { codigo, destino: { tipo: 'cabecera', campo }, mensaje: MENSAJE_CAMPO[campo] } : general('Revisa los datos de la cabecera.')
    }
    case 'MERCADO_SIN_CALCULO':
      return { codigo, destino: { tipo: 'cabecera', campo: 'mercado' }, mensaje: 'Este mercado no admite el ingreso por montos.' }
    case 'INSTRUMENTO_OTRO_MERCADO':
      return { codigo, destino: { tipo: 'cabecera', campo: 'instrumento' }, mensaje: 'Este instrumento pertenece a otro mercado.' }
    case 'CALIFICACION_DUPLICADA':
      return general('Ya existe una calificación con ese ejercicio, instrumento, fecha de pago y secuencia.')
    // HU-10 · D28 C-6: general, como CALIFICACION_DUPLICADA (la llave son cinco campos, no solo la secuencia)
    case 'CALIFICACION_OFICIAL_EXISTE':
      return general(MENSAJE_OFICIAL_EXISTE)
    case 'MONTO_INVALIDO': {
      const col = columnaDe(detalle)
      return col !== null
        ? { codigo, destino: { tipo: 'monto', columna: col }, mensaje: `El monto de la columna ${col} no es válido: hasta 10 dígitos enteros y 8 decimales.` }
        : general('Los montos solo van en las columnas 8 a 37.')
    }
    case 'MONTO_NEGATIVO': {
      const col = /columna (\d+)/.exec(texto)?.[1]
      return col
        ? { codigo, destino: { tipo: 'monto', columna: parseInt(col, 10) }, mensaje: `El monto de la columna ${col} no puede ser negativo.` }
        : general('Los montos no pueden ser negativos.')
    }
    case 'MONTOS_EN_CERO':
      return general('Los montos de las columnas 8 a 19 suman cero: no es posible calcular los factores.')
    case 'FACTOR_FUERA_DE_RANGO': {
      const col = detalle ? parseInt(detalle, 10) : NaN
      return Number.isInteger(col)
        ? { codigo, destino: { tipo: 'monto', columna: col }, mensaje: `El monto de la columna ${col} supera la suma de las columnas 8 a 19.` }
        : general('Un monto supera la suma de las columnas 8 a 19.')
    }
    case 'FACTOR_INVALIDO': {
      const col = columnaDe(detalle)
      return col !== null
        ? { codigo, destino: { tipo: 'factor', columna: col }, mensaje: `El factor de la columna ${col} debe estar entre 0 y 1, con hasta 8 decimales.` }
        : general('Los factores solo van en las columnas 8 a 37.')
    }
    case 'FACTORES_EN_CERO':
      return general('Todos los factores están en cero: ingresa al menos uno.')
    case 'SUMA_FACTORES_EXCEDE': {
      const suma = formatearFactor(detalle)
      return {
        codigo,
        destino: { tipo: 'suma' },
        mensaje: suma ? `La suma de los factores 8 a 16 es ${suma} y no puede superar 1.` : 'La suma de los factores 8 a 16 no puede superar 1.',
      }
    }
    case 'SOLO_ANALISTA':
      return general('Solo un analista de corredora puede ingresar calificaciones.')
    // HU-14 · D29 P-1 y P-2
    case 'SOLO_ADMIN':
      return general(MENSAJE_SOLO_ADMIN)
    case 'INSTRUMENTO_NO_INSCRITO':
      return { codigo, destino: { tipo: 'cabecera', campo: 'instrumento' }, mensaje: MENSAJE_SOLO_INSCRITOS }
  }
  if (error?.code === '42501') return { codigo: 'SOLO_ANALISTA', destino: { tipo: 'general' }, mensaje: 'Solo un analista de corredora puede ingresar calificaciones.' }
  return status === 0 || !error?.code ? general(MENSAJE_RED) : general(MENSAJE_SERVIDOR)
}

// ---------- Llamadas a la base -----------------------------------------------

export interface FactorCalculado {
  columna: number
  /** Texto exacto del numeric (RNF-02). */
  monto: string
  factor: string
}

export type ResultadoCalculo = { ok: true; factores: FactorCalculado[] } | { ok: false; error: ErrorIngreso }
export type ResultadoGrabar = { ok: true; id: number; secuencia: string } | { ok: false; error: ErrorIngreso }

/** D23 M-2: vista previa de los 30 factores, calculada por la base. */
export async function calcular(cliente: Cliente, montos: Record<string, string>): Promise<ResultadoCalculo> {
  const r = await cliente.rpc('calcular_factores', { p_montos: montos }).select('columna, monto::text, factor::text')
  if (r.error) return { ok: false, error: traducirError(r.error, r.status) }
  const filas = (r.data ?? []) as unknown as { columna: number; monto: string; factor: string }[]
  return { ok: true, factores: filas.map((f) => ({ columna: f.columna, monto: String(f.monto), factor: String(f.factor) })) }
}

/** Graba (la base vuelve a calcular) y devuelve el id y la secuencia que quedó (RF-04). */
export async function grabar(
  cliente: Cliente,
  cabecera: Record<string, string | boolean>,
  montos: Record<string, string>,
): Promise<ResultadoGrabar> {
  const r = await cliente.rpc('ingresar_por_montos', { p_cabecera: cabecera, p_montos: montos })
  if (r.error) return { ok: false, error: traducirError(r.error, r.status) }
  return { ok: true, id: r.data as number, secuencia: await leerSecuencia(cliente, r.data as number) }
}

/** HU-07 · D24 F-3: graba los factores escritos (origen Manual, montos en null). La base valida la suma otra vez. */
export async function grabarPorFactores(
  cliente: Cliente,
  cabecera: Record<string, string | boolean>,
  factores: Record<string, string>,
): Promise<ResultadoGrabar> {
  const r = await cliente.rpc('ingresar_por_factores', { p_cabecera: cabecera, p_factores: factores })
  if (r.error) return { ok: false, error: traducirError(r.error, r.status) }
  return { ok: true, id: r.data as number, secuencia: await leerSecuencia(cliente, r.data as number) }
}

/** La secuencia la pudo asignar la base (no inscrito): se lee la fila recién creada (la RLS la deja ver). */
async function leerSecuencia(cliente: Cliente, id: number): Promise<string> {
  const s = await cliente.from('calificaciones').select('secuencia_evento::text').eq('id', id).single()
  return s.error ? '' : String((s.data as unknown as { secuencia_evento: string }).secuencia_evento)
}

/** ¿El instrumento existe y está inscrito? (para el campo secuencia, D23 M-5) */
export async function consultarInstrumento(cliente: Cliente, nemo: string): Promise<EstadoInstrumento> {
  const n = nemo.trim().toUpperCase()
  if (!INSTRUMENTO.test(n)) return { tipo: 'desconocido' }
  const r = await cliente.from('instrumentos').select('mercado, inscrito').eq('nemo', n).maybeSingle()
  if (r.error) return { tipo: 'desconocido' }
  if (!r.data) return { tipo: 'nuevo' }
  return r.data.inscrito ? { tipo: 'inscrito', mercado: r.data.mercado } : { tipo: 'no_inscrito', mercado: r.data.mercado }
}

export interface CatalogosIngreso {
  /** Todos los mercados (D24 F-5); `calculo` dice si admiten el ingreso por montos. */
  mercados: { valor: string; texto: string; calculo: boolean }[]
  columnas: Record<number, string>
}

/**
 * numero → nombre oficial de columnas_sii (D6). Si la lectura falla devuelve {}
 * y quien la usa muestra solo «F8» (HU-07; HU-12 la reutiliza en «Ver formato»).
 */
export async function leerNombresColumnas(cliente: Cliente): Promise<Record<number, string>> {
  const c = await cliente.from('columnas_sii').select('numero, nombre_oficial').order('numero')
  return Object.fromEntries((c.data ?? []).map((x) => [x.numero, x.nombre_oficial]))
}

export async function cargarCatalogosIngreso(cliente: Cliente): Promise<CatalogosIngreso> {
  const [m, columnas] = await Promise.all([
    cliente.from('mercados').select('codigo, nombre, calculo_automatico').order('nombre'),
    leerNombresColumnas(cliente),
  ])
  if (m.error) throw new Error('mercados')
  return {
    mercados: (m.data ?? []).map((x) => ({ valor: x.codigo, texto: x.nombre, calculo: x.calculo_automatico })),
    columnas,
  }
}
