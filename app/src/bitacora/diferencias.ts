/**
 * HU-03 · Convierte valor_anterior / valor_nuevo de la bitácora en una lista
 * de cambios legibles (campo, antes, después).
 *
 * RNF-02: factores y montos son NUMERIC(18,8). La vista v_bitacora los entrega
 * dentro de un JSON estándar con cada número ya convertido en string con su
 * texto exacto (función json_numeros_exactos, D17): {"factor": "0.60000000"}.
 * Aquí se formatean desde ese string con Intl.NumberFormat, que acepta
 * decimales en texto sin pasar por punto flotante. Nunca se usa parseFloat
 * ni Number() sobre un factor o un monto.
 *
 * Formas que llegan desde los triggers (`20261113202950_logica.sql`):
 *  - INSERT / DELETE: foto completa de la calificación, con `factores: {"8": "0.60000000", …}`.
 *  - UPDATE de cabecera: solo las llaves que cambiaron.
 *  - UPDATE de factor: {"columna": "8", "monto": …, "factor": …}.
 */
import type { Json } from '../lib/database.types'

export interface Cambio {
  campo: string
  antes: string | null
  despues: string | null
}

type Objeto = { [clave: string]: Json | undefined }

// Intl.NumberFormat.format(string) trata el texto como decimal exacto (ES2023).
const FORMATO_FACTOR = new Intl.NumberFormat('es-CL', { minimumFractionDigits: 8, maximumFractionDigits: 8, useGrouping: false })
const FORMATO_MONTO = new Intl.NumberFormat('es-CL', { minimumFractionDigits: 0, maximumFractionDigits: 8, useGrouping: 'always' })

/** «0.6» → «0,60000000» (8 decimales, coma decimal), desde el texto exacto. */
export function formatearFactor(texto: string | null): string | null {
  if (texto == null || texto === '') return null
  return FORMATO_FACTOR.format(texto as Intl.StringNumericLiteral)
}

/** «192770580.00000000» → «192.770.580» · «1234.5» → «1.234,5», desde el texto exacto. */
export function formatearMonto(texto: string | null): string | null {
  if (texto == null || texto === '') return null
  return FORMATO_MONTO.format(texto as Intl.StringNumericLiteral)
}

/** Valor escalar como texto: los números ya llegan como string desde la vista. */
function textoDe(v: Json | undefined): string | null {
  return typeof v === 'string' ? v : null
}

const ORIGENES: Record<string, string> = { SISTEMA: 'Sistema', MANUAL: 'Manual', ARCHIVO: 'Archivo' }

/** Etiqueta «Factor-08» como en el prototipo y la grilla del HDU. */
export function etiquetaColumna(columna: string): string {
  return columna.padStart(2, '0')
}

type Formateador = (v: Json | undefined) => string | null

const texto: Formateador = (v) => (v == null ? null : typeof v === 'string' ? v : JSON.stringify(v))
const fecha: Formateador = (v) => {
  const t = textoDe(v)
  const m = t?.match(/^(\d{4})-(\d{2})-(\d{2})/)
  return m ? `${m[3]}-${m[2]}-${m[1]}` : t
}
const booleano: Formateador = (v) => (v === true ? 'Sí' : v === false ? 'No' : null)
const origen: Formateador = (v) => {
  const t = textoDe(v)
  return t ? (ORIGENES[t] ?? t) : null
}
const factor: Formateador = (v) => formatearFactor(textoDe(v))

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

function esObjeto(v: Json | undefined): v is Objeto {
  return typeof v === 'object' && v !== null && !Array.isArray(v)
}

function cambiosDeFactores(antes: Json | undefined, despues: Json | undefined): Cambio[] {
  const a = esObjeto(antes) ? antes : {}
  const d = esObjeto(despues) ? despues : {}
  const columnas = [...new Set([...Object.keys(a), ...Object.keys(d)])].sort((x, y) => x.localeCompare(y, 'es', { numeric: true }))
  return columnas
    .map((c) => ({
      campo: `Factor-${etiquetaColumna(c)}`,
      antes: formatearFactor(textoDe(a[c])),
      despues: formatearFactor(textoDe(d[c])),
    }))
    .filter((c) => c.antes !== c.despues)
}

/**
 * Lista de cambios de un registro de la bitácora.
 * @param anterior valor_anterior de v_bitacora · @param nuevo valor_nuevo de v_bitacora
 */
export function diferencias(anterior: Json | null, nuevo: Json | null): Cambio[] {
  const a = esObjeto(anterior) ? anterior : null
  const d = esObjeto(nuevo) ? nuevo : null
  if (!a && !d) return []

  // UPDATE de un factor: {columna, monto, factor}
  const columna = textoDe((d ?? a)?.columna)
  if (columna != null && ('factor' in (d ?? {}) || 'factor' in (a ?? {}))) {
    const etiqueta = etiquetaColumna(columna)
    const lista: Cambio[] = [
      { campo: `Factor-${etiqueta}`, antes: formatearFactor(textoDe(a?.factor)), despues: formatearFactor(textoDe(d?.factor)) },
    ]
    const montoAntes = formatearMonto(textoDe(a?.monto))
    const montoDespues = formatearMonto(textoDe(d?.monto))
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
