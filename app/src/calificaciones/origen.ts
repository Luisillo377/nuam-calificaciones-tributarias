/**
 * HU-09 · Ver el origen de cada calificación (D26 O-3 y O-4).
 *
 * Cada fila muestra su origen con texto (no solo color, WCAG 1.4.1). Un ajuste
 * de la corredora sobre la oficial es «Manual» y además «Ajuste». La leyenda
 * explica los cuatro significados una sola vez, sobre la grilla, para no poner
 * una ayuda por fila (sin paradas de tabulación de más: Z-7 de D23).
 */
import { ETIQUETA_ORIGEN, type FilaCalificacion, type Origen, type Rol } from './consulta'

export type ClaveEtiqueta = 'sistema' | 'manual' | 'archivo' | 'ajuste'

export interface EtiquetaOrigen {
  clave: ClaveEtiqueta
  texto: string
}

export const TEXTO_AJUSTE = 'Ajuste'

/** O-3: «Sistema», «Manual» o «Archivo»; un ajuste agrega «Ajuste» junto a «Manual». */
export function etiquetasOrigen(fila: Pick<FilaCalificacion, 'origen' | 'esAjusteLocal'>): EtiquetaOrigen[] {
  const base: EtiquetaOrigen = { clave: fila.origen.toLowerCase() as ClaveEtiqueta, texto: ETIQUETA_ORIGEN[fila.origen as Origen] ?? fila.origen }
  return fila.esAjusteLocal ? [base, { clave: 'ajuste', texto: TEXTO_AJUSTE }] : [base]
}

export interface EntradaLeyenda {
  clave: ClaveEtiqueta
  termino: string
  definicion: string
}

/**
 * O-4: los cuatro significados. «Manual» cambia para quien no tiene corredora
 * (el auditor ve las de todas). «Ajuste» se adapta igual para el auditor
 * (Z-2 de la HU-09: lo decide el Tech Lead).
 */
export function leyendaOrigen(rol: Rol): EntradaLeyenda[] {
  const conCorredora = rol === 'analista'
  return [
    { clave: 'sistema', termino: 'Sistema', definicion: 'Versión oficial publicada por la Bolsa.' },
    {
      clave: 'manual',
      termino: 'Manual',
      definicion: conCorredora ? 'Ingresada por tu corredora.' : 'Ingresada por una corredora.',
    },
    {
      clave: 'ajuste',
      termino: TEXTO_AJUSTE,
      definicion: conCorredora
        ? 'Cambio de tu corredora sobre la versión oficial; solo lo ve tu corredora y la oficial no cambia.'
        : 'Cambio de una corredora sobre la versión oficial; solo lo ve esa corredora y la oficial no cambia.',
    },
    { clave: 'archivo', termino: 'Archivo', definicion: 'Cargada desde un archivo CSV.' },
  ]
}

// ---------- Preferencia de la leyenda (solo en el navegador, O-4) ----------

export const CLAVE_LEYENDA = 'nuam.grilla.leyendaOrigen'

type Almacen = Pick<Storage, 'getItem' | 'setItem'>

function almacenDelNavegador(): Almacen | null {
  try {
    return typeof window !== 'undefined' ? window.localStorage : null
  } catch {
    return null
  }
}

/** Visible por defecto. Si el almacenamiento falla (modo privado, bloqueado), también visible. */
export function leerLeyendaVisible(almacen: Almacen | null = almacenDelNavegador()): boolean {
  try {
    return almacen?.getItem(CLAVE_LEYENDA) !== 'oculta'
  } catch {
    return true
  }
}

/** Guarda la preferencia; si no se puede, la pantalla sigue igual (solo no se recuerda). */
export function guardarLeyendaVisible(visible: boolean, almacen: Almacen | null = almacenDelNavegador()): boolean {
  try {
    almacen?.setItem(CLAVE_LEYENDA, visible ? 'visible' : 'oculta')
    return almacen !== null
  } catch {
    return false
  }
}
