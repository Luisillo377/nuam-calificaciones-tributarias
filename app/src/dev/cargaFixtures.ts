/**
 * SOLO DESARROLLO (break-ui de HU-11): fuente falsa de «Carga x Factor» para
 * /_dev/peores-casos?pantalla=carga. No escribe nada: responde como la base.
 *  · demo: la base no encuentra errores y la carga se graba.
 *  · worst: la base marca INSTRUMENTO_NO_EXISTE en la fila 3 (lo que el
 *    navegador no puede saber) y una llave que choca.
 *  · error: la red falla al validar.
 */
import type { FuenteCarga } from '../calificaciones/fuenteCarga'
import { mensajeError } from '../calificaciones/carga'

type Caso = 'demo' | 'worst' | 'one' | 'admin' | 'empty' | 'error'

const espera = (ms = 400) => new Promise((r) => setTimeout(r, ms))

export function fuenteCargaDePrueba(caso: Caso): FuenteCarga {
  return {
    miCorredora: async () => 7,
    validar: async (filas) => {
      await espera(caso === 'worst' ? 1500 : 400)
      if (caso === 'error') return { ok: false, mensaje: 'No se pudo conectar con el servidor. Revisa tu conexión e intenta de nuevo.' }
      if (caso === 'worst' && filas.length >= 2) {
        return {
          ok: true,
          errores: [{ fila: Number(filas[1].fila), columna: 'NEMO', codigo: 'INSTRUMENTO_NO_EXISTE', mensaje: mensajeError('INSTRUMENTO_NO_EXISTE', 'NEMO') }],
        }
      }
      return { ok: true, errores: [] }
    },
    subir: async (ruta) => {
      await espera()
      return { ok: true, ruta }
    },
    grabar: async (_nombre, _ruta, filas) => {
      await espera(800)
      if (caso === 'error') return { ok: false, codigo: '', mensaje: 'No se pudo completar la carga. Intenta de nuevo en unos minutos.' }
      const actualizadas = Math.min(1, filas.length)
      return { ok: true, cargaId: 1, insertadas: filas.length - actualizadas, actualizadas }
    },
  }
}
