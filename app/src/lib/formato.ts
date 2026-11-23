/**
 * Formato chileno de números (RNF-07) para factores y montos NUMERIC(18,8).
 *
 * RNF-02: los valores llegan como TEXTO exacto (la grilla los pide con
 * `::text` y la bitácora con json_numeros_exactos, D17). Se formatean con
 * Intl.NumberFormat, que acepta decimales en texto sin pasar por punto
 * flotante (ES2023). Nunca se usa parseFloat ni Number() sobre un factor.
 *
 * Un valor con más de 8 decimales (no puede venir de la base, que guarda 8)
 * se REDONDEA a 8 (halfExpand, el modo por omisión de Intl), como D1 y el plan
 * de pruebas, y como hacía la bitácora antes de HU-05 (D22, adenda noche, Z-3).
 */

const FORMATO_DECIMAL8 = new Intl.NumberFormat('es-CL', {
  minimumFractionDigits: 8,
  maximumFractionDigits: 8,
  roundingMode: 'halfExpand',
  useGrouping: false,
})
const FORMATO_DECIMAL8_MILES = new Intl.NumberFormat('es-CL', {
  minimumFractionDigits: 8,
  maximumFractionDigits: 8,
  roundingMode: 'halfExpand',
  useGrouping: 'always',
})
const FORMATO_MONTO = new Intl.NumberFormat('es-CL', {
  minimumFractionDigits: 0,
  maximumFractionDigits: 8,
  roundingMode: 'halfExpand',
  useGrouping: 'always',
})

const NUMERO = /^-?\d+(\.\d+)?$/

/** Texto numérico válido (lo que entrega Postgres para un numeric). */
function esNumero(texto: string): boolean {
  return NUMERO.test(texto)
}

/** «0.6» → «0,60000000» (8 decimales, coma decimal), desde el texto exacto. Nulo o vacío → null. */
export function formatearFactor(texto: string | null | undefined): string | null {
  if (texto == null || texto.trim() === '') return null
  const t = texto.trim()
  if (!esNumero(t)) return null
  return FORMATO_DECIMAL8.format(t as Intl.StringNumericLiteral)
}

/** «192770580.00000000» → «192.770.580» · «1234.5» → «1.234,5», desde el texto exacto. */
export function formatearMonto(texto: string | null | undefined): string | null {
  if (texto == null || texto.trim() === '') return null
  const t = texto.trim()
  if (!esNumero(t)) return null
  return FORMATO_MONTO.format(t as Intl.StringNumericLiteral)
}

/** Lo que muestra una celda de la grilla: el factor con 8 decimales o «—» si es nulo. */
export function celdaFactor(texto: string | null | undefined): string {
  return formatearFactor(texto) ?? '—'
}

/**
 * Factor de actualización: NUMERIC(18,8) sin rango en la base, así que puede
 * pasar de 1.000. 8 decimales y separador de miles (RNF-07): «1.234,50000000».
 */
export function celdaFactorActualizacion(texto: string | null | undefined): string {
  if (texto == null || texto.trim() === '' || !esNumero(texto.trim())) return '—'
  return FORMATO_DECIMAL8_MILES.format(texto.trim() as Intl.StringNumericLiteral)
}

/**
 * Rango de la base para un factor: CHECK (factor BETWEEN 0 AND 1).
 * Devuelve true si el texto cae fuera (negativo o mayor que 1): la grilla
 * lo señala en vez de mostrarlo como si fuera válido. Nulo no está fuera.
 */
export function factorFueraDeRango(texto: string | null | undefined): boolean {
  if (texto == null || texto.trim() === '') return false
  const t = texto.trim()
  if (!esNumero(t)) return true
  const negativo = t.startsWith('-')
  const [entero, fraccion = ''] = t.replace(/^-/, '').split('.')
  const enteroLimpio = entero.replace(/^0+(?=\d)/, '')
  const esCero = /^0+$/.test(entero) && /^0*$/.test(fraccion)
  if (negativo) return !esCero
  if (enteroLimpio === '0') return false
  if (enteroLimpio === '1') return /[1-9]/.test(fraccion)
  return true
}

/**
 * HU-06 · D23 M-6: un monto escrito en formato chileno («192.770.580»,
 * «1.234,5», «0,25») pasa a texto decimal exacto («192770580», «1234.5»,
 * «0.25») SOLO con operaciones de texto: nunca por Number ni parseFloat,
 * para no perder precisión (RNF-02).
 *
 * Reglas: dígitos, puntos de miles en grupos de 3 y una coma decimal.
 * Sin signo (no hay montos negativos), hasta 10 dígitos enteros y 8
 * decimales (NUMERIC(18,8)). Vacío = sin monto (la columna vale 0).
 */
export type MontoConvertido = { ok: true; texto: string | null } | { ok: false; error: string }

const MONTO_CHILENO = /^(\d{1,3}(?:\.\d{3})+|\d+)(?:,(\d+))?$/

export function montoChilenoATexto(entrada: string | null | undefined): MontoConvertido {
  const t = (entrada ?? '').trim()
  if (t === '') return { ok: true, texto: null }
  if (/^[-−]/.test(t)) return { ok: false, error: 'Los montos no pueden ser negativos.' }
  const m = MONTO_CHILENO.exec(t)
  if (!m) return { ok: false, error: 'Escribe el monto con números, puntos de miles y coma decimal (p. ej. 1.234,5).' }
  const entero = m[1].replace(/\./g, '').replace(/^0+(?=\d)/, '')
  const decimales = (m[2] ?? '').replace(/0+$/, '')
  if (entero.length > 10) return { ok: false, error: 'El monto admite hasta 10 dígitos enteros.' }
  if ((m[2] ?? '').length > 8) return { ok: false, error: 'El monto admite hasta 8 decimales.' }
  return { ok: true, texto: decimales ? `${entero}.${decimales}` : entero }
}
