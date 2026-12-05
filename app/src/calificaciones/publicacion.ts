/**
 * HU-14 · Publicar las calificaciones oficiales de la Bolsa (D29 P-2 y P-4).
 *
 * Acceso a datos de /calificaciones/oficial/nueva. La página no llama a
 * Supabase (D20 G-10): usa calificaciones/fuenteIngreso.ts. El cliente se
 * recibe como parámetro para que la prueba contra la API real (P14-C) use
 * exactamente estas funciones con el token de cada usuario.
 *
 *   publicar           → RPC publicar_por_montos (la base calcula, D23 M-2)
 *   publicarPorFactores → RPC publicar_por_factores (montos en null, D24 F-3)
 *
 * Las dos responden { id, vinculadas }: cuántas filas propias de corredoras con
 * la misma llave quedaron como ajuste de la oficial nueva (P-4).
 * RNF-02: montos y factores viajan como texto exacto; aquí solo se leen enteros (id y conteo).
 */
import type { SupabaseClient } from '@supabase/supabase-js'
import type { Database } from '../lib/database.types.ts'
import { traducirError, type ErrorIngreso, type EstadoInstrumento } from './ingreso.ts'

type Cliente = SupabaseClient<Database>

export type ResultadoPublicar = { ok: true; id: number; vinculadas: number } | { ok: false; error: ErrorIngreso }

/** P-5: /calificaciones/:id/corregir abre solo oficiales de la Bolsa. */
export const MENSAJE_SOLO_CORREGIR_OFICIAL = 'Solo se corrigen las calificaciones oficiales de la Bolsa. Vuelve a la grilla.'

const entero = (v: unknown): number => (typeof v === 'number' && Number.isSafeInteger(v) && v >= 0 ? v : 0)

/** La respuesta jsonb {id, vinculadas}; un valor que no sea un entero no negativo cuenta como 0. */
export function leerPublicacion(data: unknown): { id: number; vinculadas: number } {
  const o = data !== null && typeof data === 'object' ? (data as Record<string, unknown>) : {}
  return { id: entero(o.id), vinculadas: entero(o.vinculadas) }
}

/** P-4: «Publicada.» y, si alguna corredora ya tenía la fila, cuántas la conservan como su ajuste. */
export function textoPublicada(vinculadas: number): string {
  if (!(vinculadas > 0)) return 'Publicada.'
  if (vinculadas === 1) return 'Publicada. 1 corredora ya la tenía y la conserva como su ajuste.'
  return `Publicada. ${vinculadas.toLocaleString('es-CL')} corredoras ya la tenían y la conservan como su ajuste.`
}

/** El título del formulario (y su nombre accesible) según el modo. */
export function tituloFormulario(modificar: boolean, copiar: boolean, oficial: boolean): string {
  if (oficial) return modificar ? 'Corregir calificación oficial' : 'Publicar calificación oficial'
  return modificar ? 'Modificar calificación' : copiar ? 'Copiar calificación' : 'Ingresar calificación'
}

/** Adenda 4 de D29, W-3: al publicar el botón dice «Publicar»; al corregir y en los demás modos, «Grabar». */
export function textoBotonGrabar(publicando: boolean, enCurso: boolean): string {
  if (publicando) return enCurso ? 'Publicando…' : 'Publicar'
  return enCurso ? 'Grabando…' : 'Grabar'
}

/** HU-14 · P-2: al publicar, la ayuda del instrumento dice que solo se aceptan inscritos. */
export function ayudaInstrumentoOficial(instrumento: EstadoInstrumento): string {
  switch (instrumento.tipo) {
    case 'inscrito':
      return 'Instrumento inscrito.'
    case 'nuevo':
      return 'No está en el catálogo: solo se publican instrumentos inscritos.'
    case 'no_inscrito':
      return 'No está inscrito: solo se publican instrumentos inscritos.'
    default:
      return 'Letras y números, hasta 20. Solo instrumentos inscritos.'
  }
}

export async function publicar(
  cliente: Cliente,
  cabecera: Record<string, string | boolean>,
  montos: Record<string, string>,
): Promise<ResultadoPublicar> {
  const r = await cliente.rpc('publicar_por_montos', { p_cabecera: cabecera, p_montos: montos })
  if (r.error) return { ok: false, error: traducirError(r.error, r.status) }
  return { ok: true, ...leerPublicacion(r.data) }
}

export async function publicarPorFactores(
  cliente: Cliente,
  cabecera: Record<string, string | boolean>,
  factores: Record<string, string>,
): Promise<ResultadoPublicar> {
  const r = await cliente.rpc('publicar_por_factores', { p_cabecera: cabecera, p_factores: factores })
  if (r.error) return { ok: false, error: traducirError(r.error, r.status) }
  return { ok: true, ...leerPublicacion(r.data) }
}
