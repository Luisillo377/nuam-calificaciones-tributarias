import { renderToString } from 'react-dom/server'
import { describe, expect, it, vi } from 'vitest'
import { VistaPrevia } from '../paginas/CargaArchivoPage'
import { leerCsv, leerCsvMontos } from '../lib/csv'
import { FORMATO_CARGA_FACTORES, FORMATO_CARGA_MONTOS, type FormatoCarga } from '../lib/formatoCsv'
import { AVISO_POR_REVISAR, estadoFilaCarga, TEXTO_POR_REVISAR, type ErrorCelda } from './carga'

// La página importa el cliente único; aquí no se llama
vi.mock('../lib/supabase', () => ({ supabase: {} }))

/*
 * P13-U (g) · Defecto de la prueba manual de la HU-13 (10-dic): con errores de
 * formato el archivo no va a la base (revisión en dos etapas), y la fila 3
 * (mercado RF) se veía «Calculada» con los factores en «—». Una fila sin
 * errores que la base todavía no revisó dice «Por revisar», en las dos cargas.
 */

const HOY = new Date('2026-12-10')
const CERO = Array.from({ length: 30 }, () => '0').join(';')
const MONTOS_HDU = FORMATO_CARGA_MONTOS.filaEjemplo.split(';').slice(6).join(';')
const MAL = MONTOS_HDU.replace('192770580', '192.770.580')

const montos = (filas: string[]) => leerCsvMontos([FORMATO_CARGA_MONTOS.encabezado, ...filas].join('\r\n'), HOY)
const factores = (filas: string[]) => leerCsv([FORMATO_CARGA_FACTORES.encabezado, ...filas].join('\r\n'), HOY)

/** Las filas de PRUEBAHU13_M_errores.csv y PRUEBAHU13_M_mercado.csv juntas: 2 y 4 con error de formato, 3 sin él. */
const CON_ERRORES = [
  `2024;AC;ADP;12-01-2024;913101;PRUEBAHU13_MANUAL montos en cero;${CERO}`,
  `2024;RF;ADP;12-01-2024;913102;PRUEBAHU13_MANUAL mercado sin calculo;${MONTOS_HDU}`,
  `2024;AC;ADP;12-01-2024;913103;PRUEBAHU13_MANUAL monto mal escrito;${MAL}`,
]
const VALIDA = `2024;AC;ADP;12-01-2024;913110;PRUEBAHU13_MANUAL valida;${MONTOS_HDU}`

function vista(formato: FormatoCarga, lectura: ReturnType<typeof montos> | ReturnType<typeof factores>, revisadaEnBase: boolean): string {
  const errores: ErrorCelda[] = lectura.errores
  const porCelda = new Map(errores.map((e) => [`${e.fila}|${e.columna}`, e.mensaje]))
  const porFila = new Map<number, ErrorCelda[]>()
  for (const e of errores) porFila.set(e.fila, [...(porFila.get(e.fila) ?? []), e])
  return renderToString(
    <VistaPrevia
      formato={formato}
      lectura={lectura}
      errores={errores}
      porCelda={porCelda}
      porFila={porFila}
      filasConError={porFila.size}
      totalErrores={errores.length}
      revisadaEnBase={revisadaEnBase}
      erroresDeFormato={lectura.errores.length > 0}
      filasError={null}
      bloques={null}
      alVer={() => {}}
      factores={new Map()}
      nombres={{}}
      destino={null}
      onIr={() => {}}
    />,
  )
}

/** El texto de la celda «Estado» de cada fila del cuerpo, por número de fila. */
function estados(h: string): Record<string, string> {
  const r: Record<string, string> = {}
  for (const m of h.matchAll(/<tr[^>]*aria-rowindex="\d+"[^>]*>([\s\S]*?)<\/tr>/g)) {
    const celdas = [...m[1].matchAll(/<t[hd][^>]*>([\s\S]*?)<\/t[hd]>/g)].map((c) => c[1].replace(/<[^>]+>/g, ' ').replace(/<!-- -->/g, '').replace(/\s+/g, ' ').trim())
    if (/^\d+$/.test(celdas[0])) r[celdas[0]] = celdas[1].split(':')[0].trim()
  }
  return r
}

describe('P13-U (g) · estado de la fila: «Por revisar» hasta que la base revisa', () => {
  it('la regla: error manda; sin error, «revisada» solo si la base ya revisó', () => {
    expect(estadoFilaCarga(true, false)).toBe('con-error')
    expect(estadoFilaCarga(true, true)).toBe('con-error')
    expect(estadoFilaCarga(false, false)).toBe('por-revisar')
    expect(estadoFilaCarga(false, true)).toBe('revisada')
  })

  it('montos con errores de formato: la fila RF dice «Por revisar», no «Calculada», y aparece el aviso', () => {
    const l = montos(CON_ERRORES)
    expect(l.errores.map((e) => e.fila)).toEqual([2, 4])
    const h = vista(FORMATO_CARGA_MONTOS, l, false)
    expect(estados(h)).toEqual({ '2': 'Con error', '3': TEXTO_POR_REVISAR, '4': 'Con error' })
    expect(h).not.toContain('Calculada')
    expect(h).toContain(AVISO_POR_REVISAR)
  })

  it('montos con todas las filas con error de formato (PRUEBAHU13_M_errores.csv): sin «Por revisar» ni aviso', () => {
    const h = vista(FORMATO_CARGA_MONTOS, montos([CON_ERRORES[0], CON_ERRORES[2]]), false)
    expect(estados(h)).toEqual({ '2': 'Con error', '3': 'Con error' })
    expect(h).not.toContain(AVISO_POR_REVISAR)
  })

  it('montos sin errores y ya revisados por la base: «Calculada», sin aviso', () => {
    const h = vista(FORMATO_CARGA_MONTOS, montos([VALIDA]), true)
    expect(estados(h)).toEqual({ '2': 'Calculada' })
    expect(h).not.toContain(TEXTO_POR_REVISAR)
    expect(h).not.toContain(AVISO_POR_REVISAR)
  })

  it('montos sin errores mientras la base revisa: «Por revisar», sin el aviso de corregir', () => {
    const h = vista(FORMATO_CARGA_MONTOS, montos([VALIDA]), false)
    expect(estados(h)).toEqual({ '2': TEXTO_POR_REVISAR })
    expect(h).not.toContain(AVISO_POR_REVISAR)
  })

  it('factores con un error de formato: la otra fila dice «Por revisar», no «Lista», y aparece el aviso', () => {
    const ejemplo = FORMATO_CARGA_FACTORES.filaEjemplo
    const malo = ejemplo.replace(/\d{2}-\d{2}-\d{4}/, '31-02-2025')
    const l = factores([malo, ejemplo])
    expect(l.errores.map((e) => e.fila)).toEqual([2])
    const h = vista(FORMATO_CARGA_FACTORES, l, false)
    expect(estados(h)).toEqual({ '2': 'Con error', '3': TEXTO_POR_REVISAR })
    expect(h).not.toContain('>Lista<')
    expect(h).toContain(AVISO_POR_REVISAR)
  })

  it('factores sin errores y ya revisados por la base: «Lista», sin aviso', () => {
    const h = vista(FORMATO_CARGA_FACTORES, factores([FORMATO_CARGA_FACTORES.filaEjemplo]), true)
    expect(estados(h)).toEqual({ '2': 'Lista' })
    expect(h).not.toContain(AVISO_POR_REVISAR)
  })
})
