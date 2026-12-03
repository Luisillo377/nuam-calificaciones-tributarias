/**
 * HU-10 · Copiar una calificación como base (D28 C-4 y C-5).
 *
 * Copiar no graba nada: decide con qué valores abre el formulario de ingreso.
 * Se copian mercado, ejercicio, instrumento, fecha de pago, descripción, ISFUT
 * y factor de actualización. La secuencia llega SIEMPRE vacía (C-5) y no se
 * copian id, origen, corredora, carga, vínculo con la oficial, versión ni fechas:
 * al grabar, la base crea una calificación nueva de la corredora (C-3).
 * Si la fila tiene algún monto, abre Montos con esos montos (y Grabar exige
 * Calcular, D23 M-5); si no, abre Factores con los 30 factores (D24).
 * RNF-02: montos y factores siguen como texto exacto.
 */
import type { CabeceraIngreso, Pestana } from './ingreso.ts'
import { cabeceraDesde, factoresDesde, montosDesde, type CalificacionCargada } from './mantencion.ts'

export interface ValoresCopia {
  cabecera: CabeceraIngreso
  pestana: Pestana
  /** Montos en formato chileno; vacío si se abre en Factores. */
  montos: Record<number, string>
  /** Factores en formato chileno; vacío si se abre en Montos. */
  factores: Record<number, string>
}

/** C-4: «algún monto no nulo». cargarCalificacion solo guarda las columnas con monto. */
export function tieneMontos(c: CalificacionCargada): boolean {
  return Object.keys(c.montos).length > 0
}

export function valoresParaCopia(c: CalificacionCargada): ValoresCopia {
  const cabecera = { ...cabeceraDesde(c), secuencia: '' }
  return tieneMontos(c)
    ? { cabecera, pestana: 'montos', montos: montosDesde(c), factores: {} }
    : { cabecera, pestana: 'factores', montos: {}, factores: factoresDesde(c) }
}

/** C-7: el texto bajo el título. */
export function textoCopiaDe(c: Pick<CalificacionCargada, 'instrumento' | 'fechaPago' | 'secuencia'>): string {
  return `Copia de ${c.instrumento} · ${c.fechaPago} · ${c.secuencia}. Se grabará como una calificación nueva de tu corredora.`
}

/** C-7: un id válido en /calificaciones/:id/copiar (entero positivo, como el de Modificar), o null para volver a la grilla. */
export function idDeRuta(texto: string | undefined): number | null {
  return texto && /^[1-9]\d{0,17}$/.test(texto) ? Number(texto) : null
}
