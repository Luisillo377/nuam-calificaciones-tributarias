/**
 * HU-08 · La fuente de datos para modificar y eliminar (D20 G-10). Liga las
 * funciones de mantencion.ts al cliente único de la app; la ruta de desarrollo
 * de break-ui la reemplaza por datos de prueba.
 */
import { supabase } from '../lib/supabase'
import {
  cargarCalificacion,
  eliminar,
  modificarPorFactores,
  modificarPorMontos,
  type ResultadoCargar,
  type ResultadoEliminar,
  type ResultadoModificar,
} from './mantencion'

export interface FuenteMantencion {
  cargar: (id: number) => Promise<ResultadoCargar>
  modificarPorMontos: (id: number, cambios: Record<string, string | boolean>, montos: Record<string, string>) => Promise<ResultadoModificar>
  modificarPorFactores: (id: number, cambios: Record<string, string | boolean>, factores: Record<string, string>) => Promise<ResultadoModificar>
  eliminar: (id: number, version: string) => Promise<ResultadoEliminar>
}

export const FUENTE_MANTENCION: FuenteMantencion = {
  cargar: (id) => cargarCalificacion(supabase, id),
  modificarPorMontos: (id, cambios, montos) => modificarPorMontos(supabase, id, cambios, montos),
  modificarPorFactores: (id, cambios, factores) => modificarPorFactores(supabase, id, cambios, factores),
  eliminar: (id, version) => eliminar(supabase, id, version),
}
