/**
 * HU-11 · La fuente de datos de «Carga x Factor» (D20 G-10). Liga las funciones
 * de carga.ts al cliente único de la app; la ruta de desarrollo de break-ui la
 * reemplaza por datos de prueba.
 * HU-13 · La misma fuente sirve a «Carga x Monto» (D31 C-8): previsualizarMontos
 * y grabarMontos llaman a las RPC de montos; el resto se comparte.
 */
import { supabase } from '../lib/supabase'
import {
  grabarCarga,
  grabarCargaMontos,
  previsualizarMontos,
  miCorredora,
  subirArchivo,
  validarEnBase,
  type FilaCarga,
  type FilaMontos,
  type ResultadoPrevisualizar,
  type ResultadoGrabarCarga,
  type ResultadoSubir,
  type ResultadoValidar,
} from './carga'
import { leerNombresColumnas } from './ingreso'

export interface FuenteCarga {
  miCorredora: () => Promise<number | null>
  validar: (filas: ReadonlyArray<FilaCarga>) => Promise<ResultadoValidar>
  subir: (ruta: string, contenido: Blob) => Promise<ResultadoSubir>
  grabar: (nombre: string, ruta: string, filas: ReadonlyArray<FilaCarga>) => Promise<ResultadoGrabarCarga>
  /** HU-12 · Nombres oficiales de F8 a F37 para «Ver formato» (D30 F-3); {} si la lectura falla. */
  nombresFactores: () => Promise<Record<number, string>>
  /** HU-13 · Vista previa de montos en la base: errores y los 30 factores calculados. */
  previsualizarMontos: (filas: ReadonlyArray<FilaMontos>) => Promise<ResultadoPrevisualizar>
  grabarMontos: (nombre: string, ruta: string, filas: ReadonlyArray<FilaMontos>) => Promise<ResultadoGrabarCarga>
}

export const FUENTE_CARGA: FuenteCarga = {
  miCorredora: () => miCorredora(supabase),
  validar: (filas) => validarEnBase(supabase, filas),
  subir: (ruta, contenido) => subirArchivo(supabase, ruta, contenido),
  grabar: (nombre, ruta, filas) => grabarCarga(supabase, nombre, ruta, filas),
  nombresFactores: () => leerNombresColumnas(supabase),
  previsualizarMontos: (filas) => previsualizarMontos(supabase, filas),
  grabarMontos: (nombre, ruta, filas) => grabarCargaMontos(supabase, nombre, ruta, filas),
}
