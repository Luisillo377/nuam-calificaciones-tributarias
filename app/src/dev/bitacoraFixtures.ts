/**
 * SOLO DESARROLLO (break-ui de HU-03): datos de la bitácora para la ruta
 * /_dev/peores-casos?pantalla=bitacora. Mismo formato que entrega v_bitacora.
 * Los límites salen del esquema: nombre 100, razón social 120, instrumento 20,
 * descripción 200, secuencia integer, montos NUMERIC(18,8).
 */
import type { FilaBitacora, ResultadoBitacora } from '../bitacora/consulta'
import type { Json } from '../lib/database.types'
import type { FuenteBitacora, Opcion } from '../paginas/BitacoraPage'

// Cada número llega como string exacto (json_numeros_exactos, D17).
const FOTO_ADP = {
  id: '170', isfut: false, origen: 'MANUAL', mercado: 'AC', carga_id: null,
  factores: { '8': '0.60000000', '11': '0.40000000' },
  ejercicio: '2025', creado_por: 'u', fecha_pago: '2025-04-01', corredor_id: '1',
  descripcion: 'DIVIDENDO US$ 1,54', instrumento: 'ADP', secuencia_evento: '133947',
  factor_actualizacion: '0.00000000', calificacion_oficial_id: '41',
} satisfies Json

const base = (f: Partial<FilaBitacora> & Pick<FilaBitacora, 'id' | 'accion'>): FilaBitacora => ({
  fecha_hora: '2026-11-14T02:18:45Z',
  origen: 'MANUAL',
  calificacion_id: 170,
  usuario_id: 'u1',
  usuario_nombre: 'María Pérez',
  corredor_id: 1,
  corredor_nombre: 'Corredora X',
  instrumento: 'ADP',
  mercado: 'AC',
  ejercicio: 2025,
  secuencia_evento: 133947,
  valor_anterior: null,
  valor_nuevo: null,
  ...f,
})

const DEMO: FilaBitacora[] = [
  base({ id: 4, accion: 'UPDATE', fecha_hora: '2026-11-14T02:30:10Z', valor_anterior: { monto: null, factor: '0.60000000', columna: '8' }, valor_nuevo: { monto: null, factor: '0.42000000', columna: '8' } }),
  base({ id: 3, accion: 'INSERT', valor_nuevo: FOTO_ADP }),
  base({ id: 2, accion: 'INSERT', fecha_hora: '2026-11-13T21:01:00Z', origen: 'SISTEMA', calificacion_id: 41, usuario_nombre: 'Paula Díaz', corredor_id: null, corredor_nombre: null, valor_nuevo: { ...FOTO_ADP, origen: 'SISTEMA' } }),
]

const NOMBRE_LARGO = 'María de los Ángeles Wiśniewska-Kowalczyk Errázuriz del Solar y Larraín-Valdés Ossandón' // 89
const CORREDORA_LARGA = 'Larraín Vial S.A. Corredora de Bolsa y Administradora General de Fondos de Inversión Limitada' // 97
const DESCRIPCION_200 = 'DIVIDENDO DEFINITIVO N°45 CON CARGO A UTILIDADES DEL EJERCICIO 2024 ACORDADO EN JUNTA ORDINARIA DE ACCIONISTAS CELEBRADA EL 28 DE ABRIL DE 2025, PAGADERO EN PESOS SEGÚN TIPO DE CAMBIO OBSERVADO DEL DÍA ANTERIOR'.slice(0, 200)
const TODOS_LOS_FACTORES = Object.fromEntries(Array.from({ length: 30 }, (_, i) => [String(i + 8), '0.03333333']))
const FOTO_GRANDE: Json = {
  id: '2147483000',
  instrumento: 'CFIBTGPACT-SERIE-AA2',
  mercado: 'AC',
  ejercicio: '2025',
  fecha_pago: '2025-12-31',
  secuencia_evento: '2147483647',
  descripcion: DESCRIPCION_200,
  origen: 'ARCHIVO',
  isfut: true,
  carga_id: '98765',
  calificacion_oficial_id: null,
  factor_actualizacion: '1.02345678',
  factores: TODOS_LOS_FACTORES,
}

const PEOR: FilaBitacora[] = [
  // Cambio hecho fuera de la app (SQL Editor): sin usuario
  base({ id: 99999, accion: 'UPDATE', usuario_id: null, usuario_nombre: null, corredor_id: null, corredor_nombre: null, origen: 'SISTEMA',
    instrumento: 'CFIBTGPACT-SERIE-AA2', secuencia_evento: 2147483647,
    valor_anterior: { descripcion: DESCRIPCION_200.slice(0, 120) }, valor_nuevo: { descripcion: DESCRIPCION_200 } }),
  // Nombre y corredora en el límite realista
  base({ id: 99998, accion: 'UPDATE', usuario_nombre: NOMBRE_LARGO, corredor_id: 7, corredor_nombre: CORREDORA_LARGA,
    valor_anterior: { monto: '12345678901.12345678', factor: '0.52277431', columna: '8' },
    valor_nuevo: { monto: '9999999999.99999999', factor: '1.00000000', columna: '8' } }),
  // Carga masiva con los 30 factores
  base({ id: 99997, accion: 'INSERT', origen: 'ARCHIVO', instrumento: 'CFIBTGPACT-SERIE-AA2', secuencia_evento: 2147483647, valor_nuevo: FOTO_GRANDE }),
  // Calificación eliminada (la foto queda en «antes»)
  base({ id: 99996, accion: 'DELETE', instrumento: 'JEEP', secuencia_evento: 100000809, valor_anterior: { ...FOTO_ADP, instrumento: 'JEEP' } }),
  // Registro sin instrumento (bitácora anterior a la foto): se ve el id
  base({ id: 99995, accion: 'UPDATE', instrumento: null, secuencia_evento: null, calificacion_id: 123456789, valor_anterior: null, valor_nuevo: null }),
  // Una letra
  base({ id: 99994, accion: 'INSERT', usuario_nombre: 'Jo', corredor_nombre: 'BCI', instrumento: 'A', secuencia_evento: 1, valor_nuevo: { instrumento: 'A' } }),
]

const OPCIONES_DEMO = {
  corredoras: [{ valor: '1', texto: 'Corredora X' }, { valor: '2', texto: 'Corredora Y' }],
  usuarios: [{ valor: 'u1', texto: 'María Pérez' }, { valor: 'u4', texto: 'Paula Díaz' }],
}
const OPCIONES_PEOR: { corredoras: Opcion[]; usuarios: Opcion[] } = {
  corredoras: [{ valor: '7', texto: CORREDORA_LARGA }, ...OPCIONES_DEMO.corredoras],
  usuarios: [{ valor: 'u9', texto: NOMBRE_LARGO }, ...OPCIONES_DEMO.usuarios],
}

const resultado = (filas: FilaBitacora[], total = filas.length): Promise<ResultadoBitacora> =>
  new Promise((r) => setTimeout(() => r({ filas, total }), 150))

export type CasoBitacora = 'demo' | 'worst' | 'one' | 'empty' | 'error' | 'admin'

export function fuenteDePrueba(caso: CasoBitacora): FuenteBitacora {
  switch (caso) {
    case 'worst':
      return { cargar: () => resultado(PEOR, 12_345), cargarOpciones: async () => OPCIONES_PEOR }
    case 'one':
      return { cargar: () => resultado(DEMO.slice(0, 1), 1), cargarOpciones: async () => OPCIONES_DEMO }
    case 'empty':
      return { cargar: () => resultado([], 0), cargarOpciones: async () => OPCIONES_DEMO }
    case 'error':
      return { cargar: () => Promise.reject(new Error('demo')), cargarOpciones: async () => OPCIONES_DEMO }
    default:
      return { cargar: () => resultado(DEMO), cargarOpciones: async () => OPCIONES_DEMO }
  }
}
