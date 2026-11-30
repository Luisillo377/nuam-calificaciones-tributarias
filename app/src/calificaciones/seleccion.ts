/**
 * HU-08 · D25 E-6: selección de una fila de la grilla y el estado de los
 * botones Modificar y Eliminar. Solo el analista los ve (la base lo exige otra vez).
 */
import type { FilaCalificacion } from './consulta'

export interface EstadoBoton {
  habilitado: boolean
  /** Qué hará el botón o por qué está deshabilitado (se anuncia con aria-describedby). */
  nota: string
}

export interface EstadoAcciones {
  modificar: EstadoBoton
  eliminar: EstadoBoton
}

export const NOTA_SIN_SELECCION = 'Selecciona una calificación de la grilla.'
export const NOTA_OFICIAL_MODIFICAR = 'Es oficial de la Bolsa: al grabar se creará un ajuste de tu corredora.'
export const NOTA_OFICIAL_ELIMINAR = 'Las calificaciones oficiales de la Bolsa no se eliminan.'

/** E-6: sin selección, ambos deshabilitados; con una oficial, Eliminar deshabilitado y Modificar avisa el ajuste. */
export function estadoAcciones(fila: FilaCalificacion | null): EstadoAcciones {
  if (!fila) {
    return {
      modificar: { habilitado: false, nota: NOTA_SIN_SELECCION },
      eliminar: { habilitado: false, nota: NOTA_SIN_SELECCION },
    }
  }
  const nombre = `${fila.instrumento} · ${fila.fechaPago}`
  if (fila.corredorId === null) {
    return {
      modificar: { habilitado: true, nota: NOTA_OFICIAL_MODIFICAR },
      eliminar: { habilitado: false, nota: NOTA_OFICIAL_ELIMINAR },
    }
  }
  return {
    modificar: { habilitado: true, nota: `Modificar ${nombre}.` },
    eliminar: { habilitado: true, nota: `Eliminar ${nombre}.` },
  }
}

/** E-6: si la fila seleccionada ya no está (otro la eliminó y llegó el aviso), la selección se limpia. */
export function seleccionVigente(id: number | null, filas: ReadonlyArray<Pick<FilaCalificacion, 'id'>>): number | null {
  return id !== null && filas.some((f) => f.id === id) ? id : null
}
