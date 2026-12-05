/**
 * HU-11 · La fuente de datos de «Carga x Factor» (D20 G-10). Liga las funciones
 * de carga.ts al cliente único de la app; la ruta de desarrollo de break-ui la
 * reemplaza por datos de prueba.
 */
import { supabase } from '../lib/supabase'
import {
  grabarCarga,
  miCorredora,
  subirArchivo,
  validarEnBase,
  type FilaCarga,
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
}

export const FUENTE_CARGA: FuenteCarga = {
  miCorredora: () => miCorredora(supabase),
  validar: (filas) => validarEnBase(supabase, filas),
  subir: (ruta, contenido) => subirArchivo(supabase, ruta, contenido),
  grabar: (nombre, ruta, filas) => grabarCarga(supabase, nombre, ruta, filas),
  nombresFactores: () => leerNombresColumnas(supabase),
}
