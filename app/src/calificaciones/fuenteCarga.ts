/**
 * HU-11 · La fuente de datos de «Carga x Factor» (D20 G-10). Liga las funciones
 * de carga.ts al cliente único de la app; la ruta de desarrollo de break-ui la
 * reemplaza por datos de prueba.
 * HU-13 · La misma fuente sirve a «Carga x Monto» (D31 C-8). Por la Z-13
 * (adenda 15) los montos van por lotes a la tabla de preparación: prepararMontos,
 * paginaMontos, grabarMontos y descartarMontos; el resto se comparte.
 */
import { supabase } from '../lib/supabase'
import {
  descartarCargaPreparada,
  grabarCarga,
  grabarCargaPreparada,
  miCorredora,
  paginaMontos,
  prepararYRevisarMontos,
  subirArchivo,
  validarEnBase,
  type FilaCarga,
  type FilaMontos,
  type ResultadoGrabarCarga,
  type ResultadoPagina,
  type ResultadoRevision,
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
  /** HU-13 · Envía las filas por lotes a la carga `carga` y la revisa en la base: solo el resumen. */
  prepararMontos: (carga: string, filas: ReadonlyArray<FilaMontos>) => Promise<ResultadoRevision>
  /** HU-13 · Errores y factores calculados de las filas desde la posición `desde` (1 = primera fila). */
  paginaMontos: (carga: string, desde: number, cantidad: number) => Promise<ResultadoPagina>
  /** HU-13 · Graba la carga preparada: la base vuelve a validar y a calcular. */
  grabarMontos: (nombre: string, ruta: string, carga: string, total: number) => Promise<ResultadoGrabarCarga>
  descartarMontos: (carga: string) => Promise<void>
}

export const FUENTE_CARGA: FuenteCarga = {
  miCorredora: () => miCorredora(supabase),
  validar: (filas) => validarEnBase(supabase, filas),
  subir: (ruta, contenido) => subirArchivo(supabase, ruta, contenido),
  grabar: (nombre, ruta, filas) => grabarCarga(supabase, nombre, ruta, filas),
  nombresFactores: () => leerNombresColumnas(supabase),
  prepararMontos: (carga, filas) => prepararYRevisarMontos(supabase, carga, filas),
  paginaMontos: (carga, desde, cantidad) => paginaMontos(supabase, carga, desde, cantidad),
  grabarMontos: (nombre, ruta, carga, total) => grabarCargaPreparada(supabase, nombre, ruta, carga, total),
  descartarMontos: (carga) => descartarCargaPreparada(supabase, carga),
}
