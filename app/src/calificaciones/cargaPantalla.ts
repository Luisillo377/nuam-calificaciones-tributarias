/**
 * HU-13 · D31 Z-4 (a): la lógica de «Ver formato» que antes solo se podía
 * comprobar leyendo el código fuente como texto. Son funciones puras, sin
 * React ni DOM, que la página y el diálogo usan tal cual; formato.test.tsx
 * prueba su comportamiento.
 */

export type EstadoNombres = 'cargando' | 'listo' | 'error'

/**
 * Lee los nombres oficiales de F8 a F37 (D6). Si la lectura falla, lanza o
 * devuelve {}, el estado es 'error' y el diálogo muestra solo «F8» (P12-U e).
 */
export async function leerNombres(leer: () => Promise<Record<number, string>>): Promise<{ nombres: Record<number, string>; estado: 'listo' | 'error' }> {
  try {
    const nombres = await leer()
    return { nombres, estado: Object.keys(nombres).length > 0 ? 'listo' : 'error' }
  } catch {
    return { nombres: {}, estado: 'error' }
  }
}

/** Abre el <dialog> como modal (atrapa el foco y deja el fondo inerte) y pone el foco inicial en Cerrar. */
export function abrirModal(dialogo: Pick<HTMLDialogElement, 'open' | 'showModal'> | null, foco: Pick<HTMLElement, 'focus'> | null): void {
  if (dialogo && !dialogo.open) dialogo.showModal()
  foco?.focus()
}

/** Esc dispara «cancel»: se evita el cierre nativo y cierra la página, que así sabe devolver el foco. */
export function alCancelar(alCerrar: () => void): (e: Pick<Event, 'preventDefault'>) => void {
  return (e) => {
    e.preventDefault()
    alCerrar()
  }
}

/**
 * El foco vuelve a «Ver formato» cuando el diálogo YA se cerró: mientras está
 * abierto con showModal(), el resto de la página es inerte y focus() no hace nada.
 */
export function crearRetornoFoco() {
  let pendiente = false
  return {
    /** Al cerrar el diálogo. */
    marcar() {
      pendiente = true
    },
    /** En cada cambio de «abierto»; enfoca una sola vez, ya cerrado. */
    alCambiar(abierto: boolean, enfocar: () => void) {
      if (abierto || !pendiente) return
      pendiente = false
      enfocar()
    },
  }
}
