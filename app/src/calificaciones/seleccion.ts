/**
 * HU-08 · D25 E-6: selección de una fila de la grilla y el estado de los
 * botones Modificar y Eliminar. Solo el analista los ve (la base lo exige otra vez).
 * HU-10 · D28 C-2: Copiar se habilita con cualquier fila seleccionada, también una oficial.
 * HU-14 · D29 P-1: el administrador (que solo ve oficiales) selecciona una fila
 * para Corregir o Retirar; Publicar calificación no depende de la selección.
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
  copiar: EstadoBoton
}

export const NOTA_SIN_SELECCION = 'Selecciona una calificación de la grilla.'
export const NOTA_OFICIAL_MODIFICAR = 'Es oficial de la Bolsa: al grabar se creará un ajuste de tu corredora.'
export const NOTA_OFICIAL_ELIMINAR = 'Las calificaciones oficiales de la Bolsa no se eliminan.'

/** E-6: sin selección, los tres deshabilitados; con una oficial, Eliminar deshabilitado y Modificar avisa el ajuste. */
export function estadoAcciones(fila: FilaCalificacion | null): EstadoAcciones {
  if (!fila) {
    return {
      modificar: { habilitado: false, nota: NOTA_SIN_SELECCION },
      eliminar: { habilitado: false, nota: NOTA_SIN_SELECCION },
      copiar: { habilitado: false, nota: NOTA_SIN_SELECCION },
    }
  }
  const nombre = `${fila.instrumento} · ${fila.fechaPago}`
  const copiar = { habilitado: true, nota: `Copiar ${nombre} como base de una calificación nueva.` }
  if (fila.corredorId === null) {
    return {
      modificar: { habilitado: true, nota: NOTA_OFICIAL_MODIFICAR },
      eliminar: { habilitado: false, nota: NOTA_OFICIAL_ELIMINAR },
      copiar,
    }
  }
  return {
    modificar: { habilitado: true, nota: `Modificar ${nombre}.` },
    eliminar: { habilitado: true, nota: `Eliminar ${nombre}.` },
    copiar,
  }
}

export interface EstadoAccionesAdmin {
  corregir: EstadoBoton
  retirar: EstadoBoton
}

export const NOTA_PUBLICAR = 'Publica una calificación oficial nueva: la verán todas las corredoras.'
export const NOTA_SOLO_OFICIALES = 'Solo se corrigen y retiran las calificaciones oficiales de la Bolsa.'

/** HU-14 · P-1, P-5 y P-6: sin selección, los dos deshabilitados; con una oficial, los dos habilitados. */
export function estadoAccionesAdmin(fila: FilaCalificacion | null): EstadoAccionesAdmin {
  if (!fila) {
    return {
      corregir: { habilitado: false, nota: NOTA_SIN_SELECCION },
      retirar: { habilitado: false, nota: NOTA_SIN_SELECCION },
    }
  }
  // La RLS no le muestra al administrador filas de corredoras; si llegara una, no se ofrece nada.
  if (fila.corredorId !== null) {
    return {
      corregir: { habilitado: false, nota: NOTA_SOLO_OFICIALES },
      retirar: { habilitado: false, nota: NOTA_SOLO_OFICIALES },
    }
  }
  const nombre = `${fila.instrumento} · ${fila.fechaPago}`
  return {
    corregir: { habilitado: true, nota: `Corregir ${nombre} en el mismo registro. Los ajustes de las corredoras no cambian.` },
    retirar: { habilitado: true, nota: `Retirar ${nombre}. Solo se puede si ninguna corredora la ajustó.` },
  }
}

/** E-6: si la fila seleccionada ya no está (otro la eliminó y llegó el aviso), la selección se limpia. */
export function seleccionVigente(id: number | null, filas: ReadonlyArray<Pick<FilaCalificacion, 'id'>>): number | null {
  return id !== null && filas.some((f) => f.id === id) ? id : null
}
