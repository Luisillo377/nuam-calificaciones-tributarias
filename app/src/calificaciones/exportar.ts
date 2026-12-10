/**
 * HU-15 · RF-19 «Exportar calificaciones» y OWASP A03-c (NUAM-35 / NUAM-67).
 *
 * Genera el archivo CSV UTF-8 con BOM, separador «;» y saltos «\r\n» listo
 * para abrir directamente en Microsoft Excel (español de Chile), con las 41
 * columnas de la grilla del auditor (Ajuste local aparte), 8 decimales exactos
 * sin separador de miles desde ::text y fórmulas neutralizadas con Código 6 EV2.
 */
import { neutralizarFormula } from '../lib/csv.ts'
import { formatearFactor } from '../lib/formato.ts'
import { SEPARADOR } from '../lib/formatoCsv.ts'
import {
  COLUMNAS_FACTOR,
  ETIQUETA_ORIGEN,
  LOTE_EXPORTACION,
  TOPE_EXPORTACION,
  type FilaCalificacion,
  type FiltrosCalificaciones,
  type OpcionesExportacion,
  type ResultadoExportacion,
} from './consulta.ts'

export { LOTE_EXPORTACION, TOPE_EXPORTACION }

export const BOM_UTF8 = '\uFEFF'
export const SALTO_LINEA_CSV = '\r\n'

/** 41 columnas en el mismo orden de la grilla del auditor, con Ajuste local aparte. */
export const ENCABEZADOS_EXPORTACION: readonly string[] = [
  'Corredora',
  'Ejercicio',
  'Mercado',
  'Instrumento',
  'Fecha de pago',
  'Descripción',
  'Secuencia',
  'ISFUT',
  'Origen',
  'Ajuste local',
  'Factor de actualización',
  ...COLUMNAS_FACTOR.map((n) => `F${n}`),
]

/** Escapado RFC 4180 para separador «;»: encierra entre comillas si hay ;, ", CR o LF. */
export function escaparCeldaCsv(valor: string): string {
  if (/[;"\r\n]/.test(valor)) {
    return `"${valor.replace(/"/g, '""')}"`
  }
  return valor
}

/** Aplica neutralización de fórmulas (A03-c) y luego escapado RFC 4180 a una celda de texto. */
export function celdaTextoCsv(valor: string): string {
  return escaparCeldaCsv(neutralizarFormula(valor))
}

/** Etiqueta visible de corredora, idéntica a la grilla del auditor. */
export function nombreCorredora(corredorId: number | null, corredoras: Record<number, string> = {}): string {
  return corredorId == null ? 'Bolsa' : (corredoras[corredorId] ?? `Corredora #${corredorId}`)
}

/** Convierte una fila de la grilla en sus 41 celdas serializadas para CSV. */
export function filaACeldasCsv(fila: FilaCalificacion, corredoras: Record<number, string> = {}): string[] {
  return [
    celdaTextoCsv(nombreCorredora(fila.corredorId, corredoras)),
    String(fila.ejercicio),
    celdaTextoCsv(fila.mercado),
    celdaTextoCsv(fila.instrumento),
    escaparCeldaCsv(fila.fechaPago),
    celdaTextoCsv(fila.descripcion),
    String(fila.secuencia),
    fila.isfut ? 'Sí' : 'No',
    ETIQUETA_ORIGEN[fila.origen] ?? fila.origen,
    fila.esAjusteLocal ? 'Sí' : 'No',
    formatearFactor(fila.factorActualizacion) ?? '',
    ...COLUMNAS_FACTOR.map((_, i) => formatearFactor(fila.factores[i]) ?? ''),
  ]
}

/** Construye el contenido completo del CSV (BOM UTF-8, separador «;», CRLF). */
export function generarCsvCalificaciones(
  filas: ReadonlyArray<FilaCalificacion>,
  corredoras: Record<number, string> = {},
): string {
  const encabezado = ENCABEZADOS_EXPORTACION.map(escaparCeldaCsv).join(SEPARADOR)
  const cuerpo = filas.map((f) => filaACeldasCsv(f, corredoras).join(SEPARADOR))
  return `${BOM_UTF8}${[encabezado, ...cuerpo].join(SALTO_LINEA_CSV)}`
}

/** Empaqueta el CSV generado como Blob UTF-8 listo para descargarArchivo(). */
export function blobCsvCalificaciones(
  filas: ReadonlyArray<FilaCalificacion>,
  corredoras: Record<number, string> = {},
): Blob {
  return new Blob([generarCsvCalificaciones(filas, corredoras)], { type: 'text/csv;charset=utf-8' })
}

/** Nombre determinista con filtros aplicados y fecha local YYYY-MM-DD. */
export function nombreArchivoExportacion(filtros: FiltrosCalificaciones, hoy: Date = new Date()): string {
  const anio = hoy.getFullYear()
  const mes = String(hoy.getMonth() + 1).padStart(2, '0')
  const dia = String(hoy.getDate()).padStart(2, '0')
  const mercado = filtros.mercado.trim().toUpperCase().replace(/[^A-Z0-9]/g, '') || 'MERCADO'
  const origen = filtros.origen.toLowerCase()
  return `calificaciones_${mercado}_${filtros.ejercicio}_${origen}_${anio}-${mes}-${dia}.csv`
}

// ---------- Estado del botón y flujo de descarga del auditor -------------

export interface ProgresoExportacion {
  cargadas: number
  total: number
}

export interface EstadoBotonExportar {
  habilitado: boolean
  textoBoton: string
  nota: string
}

const numero = (n: number) => n.toLocaleString('es-CL')

/** Estado accesible del botón «Exportar CSV» y su nota explicativa (solo auditor). */
export function estadoBotonExportar(
  estadoGrilla: 'cargando' | 'error' | 'listo',
  total: number,
  exportando: ProgresoExportacion | null,
  tope: number = TOPE_EXPORTACION,
): EstadoBotonExportar {
  if (exportando) {
    const avance = exportando.total > 0 ? ` (${numero(exportando.cargadas)} de ${numero(exportando.total)})` : ''
    return {
      habilitado: false,
      textoBoton: `Exportando…${avance}`,
      nota: 'Generando archivo CSV, espera un momento.',
    }
  }
  if (estadoGrilla !== 'listo' || total <= 0) {
    return {
      habilitado: false,
      textoBoton: 'Exportar CSV',
      nota: 'No hay registros para exportar con los filtros actuales.',
    }
  }
  if (total > tope) {
    return {
      habilitado: false,
      textoBoton: 'Exportar CSV',
      nota: `El resultado supera ${numero(tope)} filas; acota los filtros para exportar.`,
    }
  }
  return {
    habilitado: true,
    textoBoton: 'Exportar CSV',
    nota:
      total === 1
        ? 'Exporta la 1 calificación de los filtros aplicados (CSV para Excel).'
        : `Exporta las ${numero(total)} calificaciones de los filtros aplicados (CSV para Excel).`,
  }
}

export function textoExportado(cantidad: number): string {
  return cantidad === 1 ? 'Archivo exportado · 1 calificación.' : `Archivo exportado · ${numero(cantidad)} calificaciones.`
}

export type ResultadoEjecucionExportacion =
  | { ok: true; total: number; nombre: string }
  | { ok: false; cancelado: boolean; mensaje: string }

/**
 * Ejecuta la lectura paginada y dispara la descarga solo si la consulta
 * completa sin errores, sin cancelación y con al menos una fila.
 */
export async function ejecutarExportacion(
  filtros: FiltrosCalificaciones,
  corredoras: Record<number, string>,
  exportarFuente: (filtros: FiltrosCalificaciones, opciones?: OpcionesExportacion) => Promise<ResultadoExportacion>,
  descargar: (blob: Blob, nombre: string) => void,
  opciones: OpcionesExportacion = {},
): Promise<ResultadoEjecucionExportacion> {
  const r = await exportarFuente(filtros, opciones)
  if (!r.ok) {
    return { ok: false, cancelado: r.motivo === 'cancelado', mensaje: r.mensaje }
  }
  if (opciones.senal?.aborted) {
    return { ok: false, cancelado: true, mensaje: '' }
  }
  if (r.filas.length === 0) {
    return { ok: false, cancelado: false, mensaje: 'No hay registros para exportar con los filtros actuales.' }
  }
  const nombre = nombreArchivoExportacion(filtros, opciones.hoy)
  descargar(blobCsvCalificaciones(r.filas, corredoras), nombre)
  return { ok: true, total: r.filas.length, nombre }
}
