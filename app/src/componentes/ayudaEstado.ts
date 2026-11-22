/**
 * Estado de la ayuda emergente (Z-9): abierta o cerrada según el evento.
 * Va aparte del componente para probarla sin navegador y para que oxlint
 * (only-export-components) no lo marque.
 */

export type Puntero = 'mouse' | 'touch' | 'pen' | string

export type EventoAyuda =
  | { tipo: 'entrar'; puntero: Puntero }
  | { tipo: 'salir'; puntero: Puntero }
  | { tipo: 'tocar'; puntero: Puntero }
  | { tipo: 'foco' }
  | { tipo: 'desenfoque' }
  | { tipo: 'activar' }
  | { tipo: 'escape' }
  | { tipo: 'fuera' }
  | { tipo: 'desplazar' }

/** Abierta o cerrada después de un evento. Sin estados intermedios: siempre se puede volver a abrir. */
export function siguienteAyuda(abierta: boolean, e: EventoAyuda): boolean {
  switch (e.tipo) {
    case 'entrar':
      return e.puntero === 'mouse' ? true : abierta
    case 'salir':
      // En pantallas táctiles el navegador emite pointerleave al levantar el dedo: no cierra.
      return e.puntero === 'mouse' ? false : abierta
    case 'tocar':
      // Un toque alterna; con el mouse ya la abrió «entrar».
      return e.puntero === 'mouse' ? abierta : !abierta
    case 'foco':
    case 'activar':
      return true
    case 'desenfoque':
    case 'escape':
    case 'fuera':
    case 'desplazar':
      return false
  }
}
