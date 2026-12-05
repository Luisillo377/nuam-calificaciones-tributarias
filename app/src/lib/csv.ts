/**
 * HU-11 · Lectura del CSV de factores en el navegador (D27 A-2, A-3 y A-4).
 *
 *  · PapaParse (versión exacta 5.7.1), separador «;», UTF-8 con o sin BOM.
 *  · Todo se lee como TEXTO: sin dynamicTyping y sin evaluar nada. Una celda que
 *    empieza con =, +, - o @ queda tal cual (y no pasa las reglas de su columna).
 *  · Encabezado con EJERCICIO;MERCADO;NEMO;FEC_PAGO;SEC_EVE;DESCRIPCION;F8…F37,
 *    sin distinguir mayúsculas ni espacios. Faltantes, repetidas o desconocidas:
 *    error de archivo.
 *  · «Fila N» es la fila de Excel: el encabezado es la fila 1 (A-3).
 *  · Las mismas reglas que la base (D23 M-3 y D24 F-4), con los mismos códigos y
 *    columnas, para que la vista previa una las dos capas sin repetir (Z-4).
 *  · Factores con coma decimal, de 0 a 1 y hasta 8 decimales; 9 decimales son un
 *    error: no se redondea (A-2). La suma F8–F16 se hace con BigInt (RNF-02).
 * HU-12 · Las columnas, los largos y los límites salen del contrato único
 * (formatoCsv.ts, D30 F-2); aquí solo quedan las expresiones que los aplican.
 */
import Papa from 'papaparse'
import { COLUMNAS_SUMA } from '../calificaciones/ingreso.ts'
import { mensajeError, type ErrorCelda, type FilaCarga } from '../calificaciones/carga.ts'
import { escaladoATexto, factorChilenoATexto, sumarFactores, UNO_ESCALADO } from './formato.ts'
import {
  COLUMNAS_CABECERA,
  COLUMNAS_CSV,
  COLUMNAS_FACTORES,
  DECIMALES_FACTOR,
  EJERCICIO_MINIMO,
  FILAS_MAXIMAS,
  LARGO_DESCRIPCION,
  LARGO_MERCADO,
  LARGO_NEMO,
  LARGO_SECUENCIA,
  mensajeFilasDeMas,
  SEPARADOR,
} from './formatoCsv.ts'

export { COLUMNAS_CABECERA, COLUMNAS_CSV, COLUMNAS_FACTORES, ENCABEZADO_EJEMPLO } from './formatoCsv.ts'

/** Una fila tal como viene en el archivo, para la vista previa. */
export interface FilaVista {
  fila: number
  celdas: Record<string, string>
}

export interface ResultadoCsv {
  /** Errores que impiden leer el archivo (encabezado, vacío, demasiadas filas). */
  erroresArchivo: string[]
  vista: FilaVista[]
  /** Lo que se envía a la base: solo factores distintos de cero, como texto exacto. */
  filas: FilaCarga[]
  errores: ErrorCelda[]
}

const FECHA = /^(\d{2})-(\d{2})-(\d{4})$/
const MERCADO = new RegExp(`^[A-Z]{${LARGO_MERCADO}}$`)
const NEMO = new RegExp(`^[A-Z0-9]{1,${LARGO_NEMO}}$`)
const SECUENCIA = new RegExp(`^[0-9]{1,${LARGO_SECUENCIA}}$`)

function fechaExiste(texto: string): boolean {
  const m = FECHA.exec(texto)
  if (!m) return false
  const [d, mes, a] = [m[1], m[2], m[3]].map((x) => parseInt(x, 10))
  if (a < 1 || mes < 1 || mes > 12 || d < 1) return false
  const bisiesto = (a % 4 === 0 && a % 100 !== 0) || a % 400 === 0
  return d <= [31, bisiesto ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][mes - 1]
}

/** Las reglas de la cabecera de D23 M-3 (las mismas que los validadores de la base). */
function errorCabecera(columna: string, valor: string, hoy: Date): { codigo: string; detalle: string } | null {
  const v = valor.trim()
  switch (columna) {
    case 'EJERCICIO':
      return /^\d{4}$/.test(v) && Number.parseInt(v, 10) >= EJERCICIO_MINIMO && Number.parseInt(v, 10) <= hoy.getFullYear()
        ? null
        : { codigo: 'CABECERA_INCOMPLETA', detalle: 'ejercicio' }
    case 'MERCADO':
      return MERCADO.test(v) ? null : { codigo: 'CABECERA_INCOMPLETA', detalle: 'mercado' }
    case 'NEMO':
      return NEMO.test(v.toUpperCase()) ? null : { codigo: 'CABECERA_INCOMPLETA', detalle: 'instrumento' }
    case 'FEC_PAGO':
      return fechaExiste(v) ? null : { codigo: 'CABECERA_INCOMPLETA', detalle: 'fecha_pago' }
    case 'SEC_EVE':
      return SECUENCIA.test(v) && !/^0+$/.test(v) ? null : { codigo: 'CABECERA_INCOMPLETA', detalle: 'secuencia_evento' }
    case 'DESCRIPCION': {
      // la base cuenta caracteres, no unidades UTF-16 (un emoji es uno)
      const largo = [...v].length
      return largo > 0 && largo <= LARGO_DESCRIPCION ? null : { codigo: 'CABECERA_INCOMPLETA', detalle: 'descripcion' }
    }
  }
  return null
}

const FACTOR_CSV = new RegExp(`^[0-9]+(?:,[0-9]{1,${DECIMALES_FACTOR}})?$`)

function error(fila: number, columna: string, codigo: string, detalle: string | null = null): ErrorCelda {
  return { fila, columna, codigo, mensaje: mensajeError(codigo, columna, detalle) }
}

/** Quita el BOM de UTF-8 si está. */
export function sinBom(texto: string): string {
  return texto.charCodeAt(0) === 0xfeff ? texto.slice(1) : texto
}

/** Lee y valida el texto del CSV. No toca la red. */
export function leerCsv(texto: string, hoy: Date = new Date()): ResultadoCsv {
  const r = Papa.parse<string[]>(sinBom(texto), { delimiter: SEPARADOR, header: false, dynamicTyping: false, skipEmptyLines: false })
  const registros = r.data
  const vacio: ResultadoCsv = { erroresArchivo: [], vista: [], filas: [], errores: [] }
  if (registros.length === 0 || registros[0].every((c) => c.trim() === '')) {
    return { ...vacio, erroresArchivo: ['El archivo está vacío o no tiene encabezado.'] }
  }

  // ---- Encabezado (fila 1) ----
  const encabezado = registros[0].map((c) => c.trim().toUpperCase())
  const erroresArchivo: string[] = []
  const repetidas = encabezado.filter((c, i) => c !== '' && encabezado.indexOf(c) !== i)
  const desconocidas = encabezado.filter((c) => c !== '' && !COLUMNAS_CSV.includes(c))
  const faltantes = COLUMNAS_CSV.filter((c) => !encabezado.includes(c))
  if (faltantes.length) erroresArchivo.push(`Faltan columnas en el encabezado: ${faltantes.join(', ')}.`)
  if (repetidas.length) erroresArchivo.push(`Columnas repetidas en el encabezado: ${[...new Set(repetidas)].join(', ')}.`)
  if (desconocidas.length) erroresArchivo.push(`Columnas desconocidas en el encabezado: ${[...new Set(desconocidas)].join(', ')}.`)
  if (erroresArchivo.length) return { ...vacio, erroresArchivo }
  const indice = Object.fromEntries(COLUMNAS_CSV.map((c) => [c, encabezado.indexOf(c)]))

  // ---- Filas de datos: la fila de Excel es la posición + 1; las líneas vacías no cuentan como datos ----
  const datos: { fila: number; celdas: string[] }[] = []
  for (let i = 1; i < registros.length; i++) {
    const c = registros[i]
    if (c.every((x) => x.trim() === '')) continue
    datos.push({ fila: i + 1, celdas: c })
  }
  if (datos.length === 0) return { ...vacio, erroresArchivo: ['El archivo no tiene filas de datos.'] }
  if (datos.length > FILAS_MAXIMAS) {
    return { ...vacio, erroresArchivo: [mensajeFilasDeMas(datos.length)] }
  }

  const vista: FilaVista[] = []
  const filas: FilaCarga[] = []
  const errores: ErrorCelda[] = []
  const llaves = new Map<string, number>()

  for (const d of datos) {
    const celdas: Record<string, string> = {}
    for (const col of COLUMNAS_CSV) celdas[col] = d.celdas[indice[col]] ?? ''
    vista.push({ fila: d.fila, celdas })

    let llaveValida = true
    for (const col of COLUMNAS_CABECERA) {
      const e = errorCabecera(col, celdas[col], hoy)
      if (e) {
        errores.push(error(d.fila, col, e.codigo, e.detalle))
        if (col !== 'DESCRIPCION') llaveValida = false
      }
    }

    // Factores: todas las celdas con error se marcan (la base informa una por fila)
    const factores: Record<string, string> = {}
    let factoresValidos = true
    for (const col of COLUMNAS_FACTORES) {
      const t = celdas[col].trim()
      if (t === '') continue
      const conv = FACTOR_CSV.test(t) ? factorChilenoATexto(t) : null
      if (!conv || !conv.ok) {
        errores.push(error(d.fila, col, 'FACTOR_INVALIDO', col.slice(1)))
        factoresValidos = false
        continue
      }
      if (conv.texto && conv.texto !== '0.00000000') factores[col.slice(1)] = conv.texto
    }
    if (factoresValidos) {
      if (Object.keys(factores).length === 0) {
        errores.push(error(d.fila, 'F8-F37', 'FACTORES_EN_CERO'))
      } else {
        const suma = sumarFactores(COLUMNAS_SUMA.map((n) => factores[String(n)]))
        if (suma > UNO_ESCALADO) errores.push(error(d.fila, 'F8-F16', 'SUMA_FACTORES_EXCEDE', escaladoATexto(suma)))
      }
    }

    // Llaves repetidas dentro del archivo (A-4), solo entre llaves bien escritas
    if (llaveValida) {
      const llave = [
        celdas.EJERCICIO.trim(),
        celdas.MERCADO.trim(),
        celdas.NEMO.trim().toUpperCase(),
        celdas.FEC_PAGO.trim(),
        celdas.SEC_EVE.trim().replace(/^0+(?=\d)/, ''),
      ].join('|')
      const primera = llaves.get(llave)
      if (primera === undefined) llaves.set(llave, d.fila)
      else errores.push(error(d.fila, 'LLAVE', 'LLAVE_REPETIDA', String(primera)))
    }

    filas.push({
      fila: String(d.fila),
      ejercicio: celdas.EJERCICIO.trim(),
      mercado: celdas.MERCADO.trim(),
      nemo: celdas.NEMO.trim(),
      fec_pago: celdas.FEC_PAGO.trim(),
      sec_eve: celdas.SEC_EVE.trim(),
      descripcion: celdas.DESCRIPCION.trim(),
      factores,
    })
  }
  return { erroresArchivo: [], vista, filas, errores }
}

/** Lee un File del navegador como texto UTF-8 (con o sin BOM). */
export async function leerArchivo(archivo: Blob, hoy: Date = new Date()): Promise<ResultadoCsv> {
  return leerCsv(await archivo.text(), hoy)
}
