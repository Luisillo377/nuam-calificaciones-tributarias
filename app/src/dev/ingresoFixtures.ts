/**
 * SOLO DESARROLLO (break-ui de HU-06, HU-07 y HU-14): fuente falsa del formulario de ingreso
 * para /_dev/peores-casos?pantalla=ingreso (y pantalla=oficial, que publica). NO calcula factores (D23 M-2):
 * devuelve respuestas fijas con la forma exacta de la base (texto ::text).
 */
import type { FuenteIngreso } from '../calificaciones/fuenteIngreso'
import type { FactorCalculado } from '../calificaciones/ingreso'
import { COLUMNAS_FACTOR } from '../calificaciones/consulta'

type Caso = 'demo' | 'worst' | 'one' | 'admin' | 'empty' | 'error'

// Respuesta real de calcular_factores con el ejemplo del HDU (P1).
const HDU: Record<number, [string, string]> = {
  8: ['192770580.00000000', '0.52277431'],
  9: ['64161878.00000000', '0.17400052'],
  11: ['111812860.00000000', '0.30322517'],
  25: ['71298705.00000000', '0.19335488'],
  30: ['15837333.00000000', '0.04294924'],
}
const FACTORES_HDU: FactorCalculado[] = COLUMNAS_FACTOR.map((n) => ({
  columna: n,
  monto: HDU[n]?.[0] ?? '0.00000000',
  factor: HDU[n]?.[1] ?? '0.00000000',
}))

export const NOMBRES: Record<number, string> = {
  8: 'Con crédito por IDPC generados a contar del 01.01.2017',
  9: 'Con crédito por IDPC acumulados hasta el 31.12.2016',
  10: 'Con derecho a crédito por pago de IDPC voluntario',
  11: 'Sin derecho a crédito',
  20: 'Rentas afectas · no sujetos a restitución hasta 31.12.2019 · sin derecho a devolución',
  37: 'Devolución de capital Art. 17 N°7 LIR',
}

const espera = () => new Promise((r) => setTimeout(r, 250))

export function fuenteIngresoDePrueba(caso: Caso): FuenteIngreso {
  return {
    catalogos: async () => ({
      // Peor caso: un mercado sin cálculo automático va primero (D24 F-5: se listan todos).
      mercados:
        caso === 'worst'
          ? [{ valor: 'CF', texto: 'Cuotas de Fondos de Inversión', calculo: false }, { valor: 'AC', texto: 'Acciones', calculo: true }]
          : [{ valor: 'AC', texto: 'Acciones', calculo: true }],
      columnas: NOMBRES,
    }),
    instrumento: async (nemo) => {
      await espera()
      if (nemo === 'ADP' || nemo === 'ADPCL') return { tipo: 'inscrito', mercado: 'AC' }
      if (nemo === 'TJEEP') return { tipo: 'no_inscrito', mercado: 'AC' }
      if (nemo === 'CFIMBI') return { tipo: 'inscrito', mercado: 'CF' }
      return { tipo: 'nuevo' }
    },
    calcular: async (montos) => {
      await espera()
      if (caso === 'error') return { ok: false, error: { codigo: '', destino: { tipo: 'general' }, mensaje: 'No se pudo conectar con el servidor. Revisa tu conexión e intenta de nuevo.' } }
      // Sin montos en 8 a 19: lo que responde la base (MONTOS_EN_CERO). Se mira solo si hay texto distinto de cero.
      const hay = Object.entries(montos).some(([k, v]) => Number.isInteger(+k) && +k <= 19 && /[1-9]/.test(v))
      if (!hay)
        return { ok: false, error: { codigo: 'MONTOS_EN_CERO', destino: { tipo: 'general' }, mensaje: 'Los montos de las columnas 8 a 19 suman cero: no es posible calcular los factores.' } }
      return { ok: true, factores: FACTORES_HDU }
    },
    grabar: async () => {
      await espera()
      if (caso === 'worst')
        return { ok: false, error: { codigo: 'CALIFICACION_DUPLICADA', destino: { tipo: 'general' }, mensaje: 'Ya existe una calificación con ese ejercicio, instrumento, fecha de pago y secuencia.' } }
      return { ok: true, id: 1, secuencia: '100000901' }
    },
    // La suma ya la frena la pantalla; aquí se responde como la base (SUMA_FACTORES_EXCEDE) si llega igual.
    grabarPorFactores: async (_cabecera, factores) => {
      await espera()
      if (caso === 'error') return { ok: false, error: { codigo: '', destino: { tipo: 'general' }, mensaje: 'No se pudo conectar con el servidor. Revisa tu conexión e intenta de nuevo.' } }
      if (caso === 'worst' && factores['20'])
        return { ok: false, error: { codigo: 'FACTOR_INVALIDO', destino: { tipo: 'factor', columna: 20 }, mensaje: 'El factor de la columna 20 debe estar entre 0 y 1, con hasta 8 decimales.' } }
      return { ok: true, id: 2, secuencia: '100000902' }
    },
    // HU-14 · P-4: publicar devuelve cuántas filas propias quedaron como ajuste (one = 1, worst = 27 corredoras).
    publicar: async () => {
      await espera()
      if (caso === 'error') return { ok: false, error: { codigo: '', destino: { tipo: 'general' }, mensaje: 'No se pudo conectar con el servidor. Revisa tu conexión e intenta de nuevo.' } }
      if (caso === 'worst')
        return { ok: false, error: { codigo: 'CALIFICACION_DUPLICADA', destino: { tipo: 'general' }, mensaje: 'Ya existe una calificación con ese ejercicio, instrumento, fecha de pago y secuencia.' } }
      return { ok: true, id: 3, vinculadas: caso === 'one' ? 1 : 0 }
    },
    publicarPorFactores: async () => {
      await espera()
      if (caso === 'error') return { ok: false, error: { codigo: '', destino: { tipo: 'general' }, mensaje: 'No se pudo conectar con el servidor. Revisa tu conexión e intenta de nuevo.' } }
      return { ok: true, id: 4, vinculadas: caso === 'worst' ? 27 : caso === 'one' ? 1 : 0 }
    },
  }
}
