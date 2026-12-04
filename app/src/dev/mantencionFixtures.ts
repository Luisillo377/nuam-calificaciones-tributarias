/**
 * SOLO DESARROLLO (break-ui de HU-08): fuente falsa de modificar y eliminar
 * para /_dev/peores-casos?pantalla=modificar. NO calcula nada: devuelve filas
 * con la forma exacta de cargarCalificacion() (texto ::text y la versión tal cual).
 * HU-14: con `soloOficiales` (pantalla=oficial) toda fila es una oficial de la Bolsa,
 * como la ve el administrador, y en el peor caso retirar responde OFICIAL_CON_AJUSTES.
 */
import type { FuenteMantencion } from '../calificaciones/fuenteMantencion'
import { MENSAJE_DESACTUALIZADA, MENSAJE_OFICIAL_CON_AJUSTES, type CalificacionCargada } from '../calificaciones/mantencion'
import { COLUMNAS_FACTOR } from '../calificaciones/consulta'

type Caso = 'demo' | 'worst' | 'one' | 'admin' | 'empty' | 'error'

const factores = (v: Record<number, string>) => Object.fromEntries(COLUMNAS_FACTOR.map((n) => [n, v[n] ?? '0.00000000']))

const BASE: CalificacionCargada = {
  id: 70876,
  ejercicio: '2025',
  mercado: 'AC',
  instrumento: 'PRUEBAHU06',
  fechaPago: '02-01-2025',
  secuencia: '100000897',
  descripcion: 'Prueba manual HU-06 (M1 a M3)',
  isfut: false,
  factorActualizacion: '0.00000000',
  esOficial: false,
  esAjuste: false,
  montos: Object.fromEntries(
    COLUMNAS_FACTOR.map((n) => [n, { 8: '192770580.00000000', 9: '64161878.00000000', 11: '111812860.00000000' }[n] ?? '0.00000000']),
  ),
  factores: factores({ 8: '0.52277431', 9: '0.17400052', 11: '0.30322517' }),
  version: '2026-11-23T21:14:05.123456+00:00',
  modificadoEn: null,
}

const DESC_200 =
  'DIVIDENDO PROVISORIO CON CARGO A UTILIDADES ACUMULADAS AL 31-12-2024 ACORDADO EN JUNTA EXTRAORDINARIA DE ACCIONISTAS, PAGADERO EN PESOS SEGÚN DÓLAR OBSERVADO DEL QUINTO DÍA HÁBIL ANTERIOR AL PAGO US$ 0,0'.slice(0, 200)

/** Lo que devuelve cargar(id) en cada caso. */
function fila(caso: Caso, id: number): CalificacionCargada {
  // Oficial de la Bolsa (AGG, 43 y 900004): sin montos, sin factores distintos de cero.
  if (id === 43 || id === 900004)
    return { ...BASE, id, instrumento: id === 43 ? 'AGG' : 'SQM-B', fechaPago: '06-03-2025', secuencia: '135010', descripcion: 'DIVIDENDO US$ 0,304188', esOficial: true, montos: {}, factores: factores({}) }
  // Ajuste de la corredora (ADP, 170): solo factores.
  if (id === 432) return { ...BASE, id, instrumento: 'ADPCL', fechaPago: '01-04-2025', secuencia: '133948', esAjuste: true, montos: {}, factores: factores({}) }
  if (id === 170) return { ...BASE, id, instrumento: 'ADP', fechaPago: '01-04-2025', secuencia: '133947', esAjuste: true, montos: {}, factores: factores({ 8: '0.60000000', 11: '0.40000000' }), modificadoEn: '2026-11-14T03:12:44.5+00:00' }
  if (caso === 'worst') {
    // Peor caso: llave al límite, descripción de 200, montos de 10 dígitos con 8 decimales y factor de actualización enorme.
    return {
      ...BASE,
      id,
      instrumento: 'CFIMBIDEUDALATAMCLP2',
      secuencia: '2147483647',
      descripcion: DESC_200,
      isfut: true,
      factorActualizacion: '1234567890.12345678',
      montos: Object.fromEntries(COLUMNAS_FACTOR.map((n) => [n, n === 8 ? '9999999999.99999999' : n === 37 ? '0.00000001' : '0.00000000'])),
      factores: factores({ 8: '0.99999999', 37: '0.00000001' }),
      version: '2026-11-30T23:59:59.999999+00:00',
      modificadoEn: '2026-11-30T23:59:59.999999+00:00',
    }
  }
  return { ...BASE, id }
}

const espera = () => new Promise((r) => setTimeout(r, 250))
const red = { codigo: '', destino: { tipo: 'general' as const }, mensaje: 'No se pudo conectar con el servidor. Revisa tu conexión e intenta de nuevo.' }
const desactualizada = { codigo: 'CALIFICACION_DESACTUALIZADA', destino: { tipo: 'general' as const }, mensaje: MENSAJE_DESACTUALIZADA }

const conAjustes = { codigo: 'OFICIAL_CON_AJUSTES', destino: { tipo: 'general' as const }, mensaje: MENSAJE_OFICIAL_CON_AJUSTES }

export function fuenteMantencionDePrueba(caso: Caso, soloOficiales = false): FuenteMantencion {
  return {
    cargar: async (id) => {
      await espera()
      if (caso === 'error') return { ok: false, motivo: 'red', mensaje: red.mensaje }
      if (caso === 'empty') return { ok: false, motivo: 'no_encontrada', mensaje: 'La calificación ya no existe o no la puedes ver.' }
      const f = fila(caso, id)
      return { ok: true, calificacion: soloOficiales ? { ...f, esOficial: true, esAjuste: false } : f }
    },
    // En el peor caso otra persona la cambió entre medio: la pantalla ofrece recargar.
    modificarPorMontos: async (id) => {
      await espera()
      return caso === 'worst' ? { ok: false, error: desactualizada } : { ok: true, id }
    },
    modificarPorFactores: async (id) => {
      await espera()
      return caso === 'worst' ? { ok: false, error: desactualizada } : { ok: true, id }
    },
    eliminar: async () => {
      await espera()
      if (caso === 'error') return { ok: false, error: red }
      if (caso === 'worst') return { ok: false, error: soloOficiales ? conAjustes : desactualizada }
      return { ok: true }
    },
  }
}
