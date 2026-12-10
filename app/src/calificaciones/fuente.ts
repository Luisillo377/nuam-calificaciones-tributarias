/**
 * HU-05 · La fuente de datos que usa la página de calificaciones (D20 G-10).
 * Liga las funciones de consulta.ts al cliente único de la app. La ruta de
 * desarrollo de break-ui la reemplaza por datos de prueba.
 */
import { supabase } from '../lib/supabase'
import {
  cargarCatalogos,
  consultarCalificaciones,
  consultarTodasParaExportar,
  suscribirAvisos,
  type CatalogosGrilla,
  type FiltrosCalificaciones,
  type OpcionesExportacion,
  type ResultadoConsulta,
  type ResultadoExportacion,
} from './consulta'

export interface FuenteCalificaciones {
  consultar: (filtros: FiltrosCalificaciones, pagina: number) => Promise<ResultadoConsulta>
  exportar: (filtros: FiltrosCalificaciones, opciones?: OpcionesExportacion) => Promise<ResultadoExportacion>
  catalogos: () => Promise<CatalogosGrilla>
  /** Devuelve la función que cancela la suscripción. */
  suscribir: (temas: string[], alCambiar: () => void) => () => void
}

export const FUENTE_CALIFICACIONES: FuenteCalificaciones = {
  consultar: (filtros, pagina) => consultarCalificaciones(supabase, filtros, pagina),
  exportar: (filtros, opciones) => consultarTodasParaExportar(supabase, filtros, opciones),
  catalogos: () => cargarCatalogos(supabase),
  suscribir: (temas, alCambiar) => suscribirAvisos(supabase, temas, alCambiar),
}
