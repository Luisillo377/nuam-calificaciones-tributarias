/**
 * HU-03 · Convierte valor_anterior / valor_nuevo de la bitácora en una lista
 * de cambios legibles (campo, antes, después).
 *
 * RNF-02: factores y montos son NUMERIC(18,8). La vista v_bitacora los entrega
 * como TEXTO JSON y aquí se leen sin convertirlos nunca a número de JavaScript
 * (sin parseFloat): cada número se conserva como el texto exacto de la base.
 *
 * Formas que llegan desde los triggers (`20261113202950_logica.sql`):
 *  - INSERT / DELETE: foto completa de la calificación, con `factores: {"8": 0.6, …}`.
 *  - UPDATE de cabecera: solo las llaves que cambiaron.
 *  - UPDATE de factor: {"columna": 8, "monto": …, "factor": …}.
 */

/** Número conservado como texto exacto. */
export interface Numero {
  numero: string
}
export type ValorJson = string | boolean | null | Numero | ValorJson[] | { [clave: string]: ValorJson }

export interface Cambio {
  campo: string
  antes: string | null
  despues: string | null
}

// Postgres no admite \u0000 en jsonb, así que sirve de marca sin ambigüedad.
const MARCA = '\u0000#'

/** JSON.parse que deja cada número como {numero: "<texto exacto>"}. */
export function leerJsonExacto(texto: string | null | undefined): ValorJson | null {
  if (texto == null || texto === '') return null
  let salida = ''
  let enCadena = false
  let escape = false
  for (let i = 0; i < texto.length; i++) {
    const ch = texto[i]
    if (enCadena) {
      salida += ch
      if (escape) escape = false
      else if (ch === '\\') escape = true
      else if (ch === '"') enCadena = false
      continue
    }
    if (ch === '"') {
      enCadena = true
      salida += ch
      continue
    }
    if (ch === '-' || (ch >= '0' && ch <= '9')) {
      let j = i
      while (j < texto.length && /[-+0-9.eE]/.test(texto[j])) j++
      // Se escribe la marca escapada (\u0000 crudo no es válido dentro de una cadena JSON).
      salida += `"\\u0000#${texto.slice(i, j)}"`
      i = j - 1
      continue
    }
    salida += ch
  }
  return JSON.parse(salida, (_clave, valor: unknown) =>
    typeof valor === 'string' && valor.startsWith(MARCA) ? { numero: valor.slice(MARCA.length) } : valor,
  ) as ValorJson
}

function esNumero(v: ValorJson | undefined): v is Numero {
  return typeof v === 'object' && v !== null && !Array.isArray(v) && Object.keys(v).length === 1 && 'numero' in v
}

function textoNumero(v: ValorJson | undefined): string | null {
  if (v == null) return null
  if (esNumero(v)) return v.numero
  if (typeof v === 'string') return v
  return null
}

/** «0.6» → «0,60000000» (8 decimales, coma decimal). Solo manipula el texto. */
export function formatearFactor(texto: string | null): string | null {
  if (texto == null || texto === '') return null
  const negativo = texto.startsWith('-')
  const [entero, decimales = ''] = (negativo ? texto.slice(1) : texto).split('.')
  const d = (decimales + '00000000').slice(0, 8)
  return `${negativo ? '-' : ''}${entero || '0'},${d}`
}

/** «192770580.00000000» → «192.770.580» · «1234.5» → «1.234,5». Solo manipula el texto. */
export function formatearMonto(texto: string | null): string | null {
  if (texto == null || texto === '') return null
  const negativo = texto.startsWith('-')
  const [entero, decimales = ''] = (negativo ? texto.slice(1) : texto).split('.')
  const miles = (entero || '0').replace(/\B(?=(\d{3})+(?!\d))/g, '.')
  const d = decimales.replace(/0+$/, '')
  return `${negativo ? '-' : ''}${miles}${d ? `,${d}` : ''}`
}

const ORIGENES: Record<string, string> = { SISTEMA: 'Sistema', MANUAL: 'Manual', ARCHIVO: 'Archivo' }

/** Etiqueta «Factor-08» como en el prototipo y la grilla del HDU. */
export function etiquetaColumna(columna: string): string {
  return columna.padStart(2, '0')
}

type Formateador = (v: ValorJson | undefined) => string | null

const texto: Formateador = (v) => (v == null ? null : typeof v === 'string' ? v : textoNumero(v) ?? JSON.stringify(v))
const fecha: Formateador = (v) => {
  const t = textoNumero(v)
  const m = t?.match(/^(\d{4})-(\d{2})-(\d{2})/)
  return m ? `${m[3]}-${m[2]}-${m[1]}` : t
}
const booleano: Formateador = (v) => (v === true ? 'Sí' : v === false ? 'No' : null)
const origen: Formateador = (v) => {
  const t = textoNumero(v)
  return t ? (ORIGENES[t] ?? t) : null
}
const factor: Formateador = (v) => formatearFactor(textoNumero(v))

/** Campos de la cabecera en el orden de la grilla. Los no listados se muestran al final, tal cual. */
const CAMPOS: Array<[clave: string, etiqueta: string, formato: Formateador]> = [
  ['ejercicio', 'Ejercicio', texto],
  ['mercado', 'Mercado', texto],
  ['instrumento', 'Instrumento', texto],
  ['fecha_pago', 'Fecha de pago', fecha],
  ['secuencia_evento', 'Secuencia del evento', texto],
  ['descripcion', 'Descripción', texto],
  ['origen', 'Origen', origen],
  ['isfut', 'ISFUT', booleano],
  ['factor_actualizacion', 'Factor de actualización', factor],
  ['corredor_id', 'Corredora (id)', texto],
  ['calificacion_oficial_id', 'Ajuste de la calificación oficial', texto],
  ['carga_id', 'Carga masiva', texto],
]
/** Datos técnicos de la foto que no aportan a una fiscalización. */
const OMITIR = new Set(['id', 'creado_por', 'factores'])

function esObjeto(v: ValorJson | null | undefined): v is { [clave: string]: ValorJson } {
  return typeof v === 'object' && v !== null && !Array.isArray(v) && !esNumero(v)
}

function cambiosDeFactores(antes: ValorJson | undefined, despues: ValorJson | undefined): Cambio[] {
  const a = esObjeto(antes) ? antes : {}
  const d = esObjeto(despues) ? despues : {}
  const columnas = [...new Set([...Object.keys(a), ...Object.keys(d)])].sort((x, y) => Number(x) - Number(y))
  return columnas
    .map((c) => ({
      campo: `Factor-${etiquetaColumna(c)}`,
      antes: formatearFactor(textoNumero(a[c])),
      despues: formatearFactor(textoNumero(d[c])),
    }))
    .filter((c) => c.antes !== c.despues)
}

/**
 * Lista de cambios de un registro de la bitácora.
 * @param anteriorTexto valor_anterior (texto JSON) · @param nuevoTexto valor_nuevo (texto JSON)
 */
export function diferencias(anteriorTexto: string | null, nuevoTexto: string | null): Cambio[] {
  const antes = leerJsonExacto(anteriorTexto)
  const despues = leerJsonExacto(nuevoTexto)
  const a = esObjeto(antes) ? antes : null
  const d = esObjeto(despues) ? despues : null
  if (!a && !d) return []

  // UPDATE de un factor: {columna, monto, factor}
  const columna = textoNumero((d ?? a)?.columna)
  if (columna != null && ('factor' in (d ?? {}) || 'factor' in (a ?? {}))) {
    const etiqueta = etiquetaColumna(columna)
    const lista: Cambio[] = [
      { campo: `Factor-${etiqueta}`, antes: formatearFactor(textoNumero(a?.factor)), despues: formatearFactor(textoNumero(d?.factor)) },
    ]
    const montoAntes = formatearMonto(textoNumero(a?.monto))
    const montoDespues = formatearMonto(textoNumero(d?.monto))
    if (montoAntes !== montoDespues) lista.push({ campo: `Monto-${etiqueta}`, antes: montoAntes, despues: montoDespues })
    return lista
  }

  // INSERT / DELETE (foto completa) o UPDATE de cabecera (solo lo que cambió)
  const claves = new Set([...Object.keys(a ?? {}), ...Object.keys(d ?? {})])
  const lista: Cambio[] = []
  for (const [clave, etiqueta, formato] of CAMPOS) {
    if (!claves.has(clave)) continue
    const cambio = { campo: etiqueta, antes: formato(a?.[clave]), despues: formato(d?.[clave]) }
    if (cambio.antes !== null || cambio.despues !== null) lista.push(cambio)
  }
  for (const clave of claves) {
    if (OMITIR.has(clave) || CAMPOS.some(([c]) => c === clave)) continue
    lista.push({ campo: clave, antes: texto(a?.[clave]), despues: texto(d?.[clave]) })
  }
  if (claves.has('factores')) lista.push(...cambiosDeFactores(a?.factores, d?.factores))
  return lista
}
