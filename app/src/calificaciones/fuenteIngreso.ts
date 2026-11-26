/**
 * HU-06 y HU-07 · La fuente de datos del formulario de ingreso (D20 G-10). Liga las
 * funciones de ingreso.ts al cliente único de la app; la ruta de desarrollo
 * de break-ui la reemplaza por datos de prueba.
 */
import { supabase } from '../lib/supabase'
import {
  calcular,
  cargarCatalogosIngreso,
  consultarInstrumento,
  grabar,
  grabarPorFactores,
  type CatalogosIngreso,
  type EstadoInstrumento,
  type ResultadoCalculo,
  type ResultadoGrabar,
} from './ingreso'

export interface FuenteIngreso {
  catalogos: () => Promise<CatalogosIngreso>
  instrumento: (nemo: string) => Promise<EstadoInstrumento>
  calcular: (montos: Record<string, string>) => Promise<ResultadoCalculo>
  grabar: (cabecera: Record<string, string | boolean>, montos: Record<string, string>) => Promise<ResultadoGrabar>
  /** HU-07 · D24 F-3 */
  grabarPorFactores: (cabecera: Record<string, string | boolean>, factores: Record<string, string>) => Promise<ResultadoGrabar>
}

export const FUENTE_INGRESO: FuenteIngreso = {
  catalogos: () => cargarCatalogosIngreso(supabase),
  instrumento: (nemo) => consultarInstrumento(supabase, nemo),
  calcular: (montos) => calcular(supabase, montos),
  grabar: (cabecera, montos) => grabar(supabase, cabecera, montos),
  grabarPorFactores: (cabecera, factores) => grabarPorFactores(supabase, cabecera, factores),
}
