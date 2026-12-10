/**
 * SOLO DESARROLLO (break-ui de HU-11): fuente falsa de «Carga x Factor» para
 * /_dev/peores-casos?pantalla=carga. No escribe nada: responde como la base.
 *  · demo: la base no encuentra errores y la carga se graba.
 *  · worst: la base marca INSTRUMENTO_NO_EXISTE en la fila 3 (lo que el
 *    navegador no puede saber) y una llave que choca.
 *  · error: la red falla al validar.
 * HU-12 · Nombres de F8 a F37 para «Ver formato»: los de la HU-07 en demo; en
 * worst, los 30 con el nombre más largo del SII; en error, la lectura falla y el
 * diálogo muestra solo «F8».
 * HU-13 · «Carga x Monto» (/_dev/peores-casos?pantalla=carga-montos): la base
 * falsa calcula los factores con BigInt (monto × 10⁸ ÷ suma de M8 a M19, sin
 * mayor resto: solo para ver la pantalla). En worst marca
 * INSTRUMENTO_NO_EXISTE en la fila 3 y MERCADO_SIN_CALCULO en la fila 4.
 */
import type { FuenteCarga } from '../calificaciones/fuenteCarga'
import { MENSAJE_CARGA_NO_ENCONTRADA, mensajeError, type ErrorCelda, type FilaMontos } from '../calificaciones/carga'
import { NOMBRES } from './ingresoFixtures'

const NOMBRE_LARGO = 'Rentas afectas · no sujetos a restitución desde 01.01.2020 · con derecho a devolución'

type Caso = 'demo' | 'worst' | 'one' | 'admin' | 'empty' | 'error'

/** «192770580» o «1234.5» → unidades de 10⁻⁸, como BigInt (texto, sin Number). */
function escalado(texto: string | undefined): bigint {
  if (!texto) return 0n
  const [e, d = ''] = texto.split('.')
  return BigInt(e) * 100_000_000n + BigInt((d + '00000000').slice(0, 8))
}

function factoresFalsos(f: FilaMontos): string[] | null {
  const total = Array.from({ length: 12 }, (_, i) => escalado(f.montos[String(i + 8)])).reduce((a, b) => a + b, 0n)
  if (total === 0n) return null
  return Array.from({ length: 30 }, (_, i) => {
    const u = (escalado(f.montos[String(i + 8)]) * 100_000_000n) / total
    return `${u / 100_000_000n}.${String(u % 100_000_000n).padStart(8, '0')}`
  })
}

const espera = (ms = 400) => new Promise((r) => setTimeout(r, ms))

export function fuenteCargaDePrueba(caso: Caso): FuenteCarga {
  const preparadas = new Map<string, { filas: ReadonlyArray<FilaMontos>; errores: ErrorCelda[] }>()
  return {
    miCorredora: async () => 7,
    nombresFactores: async () => {
      await espera(caso === 'worst' ? 1200 : 300)
      if (caso === 'error') throw new Error('red')
      if (caso === 'worst') return Object.fromEntries(Array.from({ length: 30 }, (_, i) => [i + 8, NOMBRE_LARGO]))
      return NOMBRES
    },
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
    // Z-13: la «base» de prueba guarda las filas preparadas en memoria, como la tabla de preparación
    prepararMontos: async (carga, filas) => {
      await espera(caso === 'worst' ? 1500 : 400)
      if (caso === 'error') return { ok: false, codigo: '', mensaje: 'No se pudo conectar con el servidor. Revisa tu conexión e intenta de nuevo.' }
      const errores: ErrorCelda[] = []
      if (caso === 'worst' && filas.length >= 3) {
        errores.push({ fila: Number(filas[1].fila), columna: 'NEMO', codigo: 'INSTRUMENTO_NO_EXISTE', mensaje: mensajeError('INSTRUMENTO_NO_EXISTE', 'NEMO') })
        errores.push({ fila: Number(filas[2].fila), columna: 'MERCADO', codigo: 'MERCADO_SIN_CALCULO', mensaje: mensajeError('MERCADO_SIN_CALCULO', 'MERCADO') })
      }
      preparadas.set(carga, { filas, errores })
      const filasError = [...new Set(errores.map((e) => e.fila))]
      return { ok: true, resumen: { filas: filas.length, filasConError: filasError.length, errores: errores.length, filasError } }
    },
    paginaMontos: async (carga, desde, cantidad) => {
      await espera(caso === 'worst' ? 600 : 150)
      const p = preparadas.get(carga)
      if (!p) return { ok: false, codigo: 'CARGA_NO_ENCONTRADA', mensaje: MENSAJE_CARGA_NO_ENCONTRADA }
      const tramo = p.filas.slice(desde - 1, desde - 1 + cantidad)
      const enTramo = new Set(tramo.map((f) => Number(f.fila)))
      const errores = p.errores.filter((e) => enTramo.has(e.fila))
      const conError = new Set(errores.map((e) => e.fila))
      const factores = new Map<number, readonly string[]>()
      for (const f of tramo) {
        const calc = conError.has(Number(f.fila)) ? null : factoresFalsos(f)
        if (calc) factores.set(Number(f.fila), calc)
      }
      return { ok: true, errores, factores }
    },
    grabarMontos: async (_nombre, _ruta, carga, total) => {
      await espera(800)
      if (caso === 'error') return { ok: false, codigo: '', mensaje: 'No se pudo completar la carga. Intenta de nuevo en unos minutos.' }
      if (!preparadas.delete(carga)) return { ok: false, codigo: 'CARGA_NO_ENCONTRADA', mensaje: MENSAJE_CARGA_NO_ENCONTRADA }
      const actualizadas = Math.min(1, total)
      return { ok: true, cargaId: 2, insertadas: total - actualizadas, actualizadas }
    },
    descartarMontos: async (carga) => {
      preparadas.delete(carga)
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
