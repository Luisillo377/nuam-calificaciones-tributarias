/**
 * SOLO DESARROLLO (break-ui de HU-05): datos de la grilla para la ruta
 * /_dev/peores-casos?pantalla=calificaciones. Mismo formato que entrega
 * consultarCalificaciones(). Los límites salen del esquema: instrumento 20,
 * descripción 200, secuencia integer (> 0), factores NUMERIC(18,8) entre 0 y 1,
 * factor de actualización NUMERIC(18,8) sin rango, razón social 120.
 * HU-14: con `soloOficiales` (pantalla=oficial) la grilla es la del administrador:
 * solo oficiales de la Bolsa (origen Sistema), también en el peor caso.
 */
import {
  COLUMNAS_FACTOR,
  LOTE_EXPORTACION,
  POR_PAGINA,
  TOPE_EXPORTACION,
  rangoDePagina,
  ultimaPagina,
  type CatalogosGrilla,
  type FilaCalificacion,
  type FiltrosCalificaciones,
  type ResultadoConsulta,
  type ResultadoExportacion,
} from '../calificaciones/consulta'
import type { FuenteCalificaciones } from '../calificaciones/fuente'

type Caso = 'demo' | 'worst' | 'one' | 'admin' | 'empty' | 'error'

const ceros = () => COLUMNAS_FACTOR.map(() => '0.00000000') as (string | null)[]
const factores = (f8: string, f11: string) => {
  const v = ceros()
  v[0] = f8
  v[3] = f11
  return v
}

const fila = (f: Partial<FilaCalificacion> & Pick<FilaCalificacion, 'id' | 'instrumento'>): FilaCalificacion => ({
  ejercicio: 2025,
  mercado: 'AC',
  fechaPago: '01-04-2025',
  descripcion: 'DIVIDENDO US$ 1,54',
  secuencia: 133947,
  isfut: false,
  origen: 'SISTEMA',
  factorActualizacion: '0.00000000',
  corredorId: null,
  esAjusteLocal: false,
  factores: ceros(),
  ...f,
})

// Lo que ve María (Corredora X) en la nube: sus dos ajustes y las dos oficiales restantes.
const DEMO: FilaCalificacion[] = [
  fila({ id: 170, instrumento: 'ADP', origen: 'MANUAL', corredorId: 1, esAjusteLocal: true, factores: factores('0.60000000', '0.40000000') }),
  fila({ id: 432, instrumento: 'ADPCL', descripcion: 'Ajuste de prueba M2 (HU-04)', secuencia: 133948, origen: 'MANUAL', corredorId: 1, esAjusteLocal: true }),
  fila({ id: 43, instrumento: 'AGG', fechaPago: '06-03-2025', descripcion: 'DIVIDENDO US$ 0,304188', secuencia: 135010 }),
  fila({ id: 44, instrumento: 'AIG', fechaPago: '31-03-2025', descripcion: 'DIVIDENDO US$ 0,4', secuencia: 134636 }),
]

// Peor caso realista: textos al límite de la base, nulos, un factor fuera de rango y 10.004 filas.
const DESC_200 =
  'DIVIDENDO PROVISORIO CON CARGO A UTILIDADES ACUMULADAS AL 31-12-2024 ACORDADO EN JUNTA EXTRAORDINARIA DE ACCIONISTAS, PAGADERO EN PESOS SEGÚN DÓLAR OBSERVADO DEL QUINTO DÍA HÁBIL ANTERIOR AL PAGO US$ 0,0'
const WORST_PRIMERAS: FilaCalificacion[] = [
  fila({
    id: 900001,
    instrumento: 'CFIMBIDEUDALATAMCLP2',
    descripcion: DESC_200.slice(0, 200),
    secuencia: 2147483647,
    isfut: true,
    origen: 'ARCHIVO',
    corredorId: 7,
    esAjusteLocal: false,
    factorActualizacion: '1234567890.12345678',
    factores: factores('0.99999999', '0.00000001'),
  }),
  fila({ id: 900002, instrumento: 'A', descripcion: 'X', secuencia: 1, origen: 'MANUAL', corredorId: 8, factorActualizacion: null, factores: COLUMNAS_FACTOR.map(() => null) }),
  fila({ id: 900003, instrumento: 'ADPCL', origen: 'MANUAL', corredorId: 7, esAjusteLocal: true, factores: factores('-0.25000000', '1.25000000') }),
  fila({ id: 900004, instrumento: 'SQM-B', descripcion: 'DIVIDENDO EVENTUAL US$ 1,234567 (AJUSTE ÑANDÚ & CÍA. "ESPECIAL")', corredorId: null }),
  // HU-11: un ajuste que llegó por la carga CSV (Archivo + Ajuste en la misma celda)
  fila({ id: 900005, instrumento: 'PRUEBAHU06', descripcion: 'AJUSTE CARGADO POR CSV', secuencia: 100000897, origen: 'ARCHIVO', corredorId: 7, esAjusteLocal: true }),
]

const CATALOGOS: CatalogosGrilla = {
  mercados: [{ valor: 'AC', texto: 'Acciones' }],
  columnas: {
    8: 'Con crédito por IDPC generados a contar del 01.01.2017',
    9: 'Con crédito por IDPC acumulados hasta el 31.12.2016',
    11: 'Sin derecho a crédito',
    37: 'Devolución de capital Art. 17 N°7 LIR',
  },
  corredoras: {
    1: 'Corredora X',
    7: 'Larraín Vial S.A. Corredora de Bolsa y Administradora General de Fondos de Inversión',
    8: 'BCI',
  },
}

const comoOficial = (f: FilaCalificacion): FilaCalificacion => ({ ...f, corredorId: null, origen: 'SISTEMA', esAjusteLocal: false })

function datos(
  caso: Caso,
  f: FiltrosCalificaciones,
  soloOficiales: boolean,
): { filas: (desde: number, hasta: number) => FilaCalificacion[]; total: number } {
  if (soloOficiales) {
    const d = datos(caso, { ...f, origen: 'TODOS' }, false)
    if (f.origen !== 'TODOS' && f.origen !== 'SISTEMA') return { filas: () => [], total: 0 }
    if (caso !== 'worst') {
      const oficiales = d.filas(0, d.total).filter((x) => x.corredorId == null)
      return { filas: () => oficiales, total: oficiales.length }
    }
    return { total: d.total, filas: (desde, hasta) => d.filas(desde, hasta).map(comoOficial) }
  }
  if (caso === 'empty' || f.origen === 'ARCHIVO' && caso !== 'worst') return { filas: () => [], total: 0 }
  if (caso === 'one') return { filas: () => DEMO.slice(2, 3), total: 1 }
  if (caso === 'worst') {
    const total = 10004
    return {
      total,
      filas: (desde, hasta) =>
        Array.from({ length: Math.max(0, Math.min(hasta, total - 1) - desde + 1) }, (_, i) => {
          const n = desde + i
          return n < WORST_PRIMERAS.length
            ? WORST_PRIMERAS[n]
            : fila({ id: 1000000 + n, instrumento: `TR${1 + (n % 50)}`, descripcion: `CARGA DE PRUEBA R4 ${n}`, secuencia: 300000 + n, origen: n % 3 === 0 ? 'ARCHIVO' : 'MANUAL', corredorId: 7 })
        }),
    }
  }
  const visibles = caso === 'admin' ? DEMO.filter((x) => x.corredorId == null) : DEMO
  const porOrigen = f.origen === 'TODOS' ? visibles : visibles.filter((x) => x.origen === f.origen)
  return { filas: () => porOrigen, total: porOrigen.length }
}

export function fuenteCalificacionesDePrueba(caso: Caso, soloOficiales = false): FuenteCalificaciones {
  return {
    consultar: async (f, pagina): Promise<ResultadoConsulta> => {
      await new Promise((r) => setTimeout(r, 250))
      if (caso === 'error') return { ok: false, motivo: 'red', mensaje: 'No se pudo conectar con el servidor. Revisa tu conexión e intenta de nuevo.' }
      const d = datos(caso, f, soloOficiales)
      const p = Math.min(pagina, ultimaPagina(d.total))
      const [desde, hasta] = rangoDePagina(p)
      return { ok: true, filas: d.filas(desde, hasta).slice(0, POR_PAGINA), total: d.total, pagina: p }
    },
    exportar: async (f, opciones = {}): Promise<ResultadoExportacion> => {
      const lote = opciones.lote ?? LOTE_EXPORTACION
      const tope = opciones.tope ?? TOPE_EXPORTACION
      await new Promise((r) => setTimeout(r, 200))
      if (opciones.senal?.aborted) return { ok: false, motivo: 'cancelado', mensaje: '' }
      if (caso === 'error') return { ok: false, motivo: 'red', mensaje: 'No se pudo exportar el archivo. Revisa tu conexión e intenta de nuevo.' }
      const d = datos(caso, f, soloOficiales)
      if (d.total > tope) {
        return {
          ok: false,
          motivo: 'limite',
          mensaje: `El resultado tiene ${d.total.toLocaleString('es-CL')} filas y supera el máximo de ${tope.toLocaleString('es-CL')}; acota los filtros para exportar.`,
        }
      }
      const acumuladas: FilaCalificacion[] = []
      for (let desde = 0; desde < d.total; desde += lote) {
        if (opciones.senal?.aborted) return { ok: false, motivo: 'cancelado', mensaje: '' }
        const bloque = d.filas(desde, Math.min(desde + lote - 1, d.total - 1))
        acumuladas.push(...bloque)
        opciones.alAvanzar?.(acumuladas.length, d.total)
        if (bloque.length < lote) break
      }
      return { ok: true, filas: acumuladas, total: acumuladas.length }
    },
    catalogos: async () => CATALOGOS,
    suscribir: () => () => {},
  }
}
