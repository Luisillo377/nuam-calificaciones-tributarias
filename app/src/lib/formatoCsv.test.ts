import { describe, expect, it, vi } from 'vitest'
import * as csv from './csv'
import { leerCsv } from './csv'
import { descargarArchivo } from './descarga'
import {
  blobEjemplo,
  COLUMNAS_CSV,
  DESCRIPCION_EJEMPLO,
  ENCABEZADO_EJEMPLO,
  FILA_EJEMPLO,
  FILAS_MAXIMAS,
  FILAS_MAXIMAS_TEXTO,
  FORMATO_CSV,
  mensajeDemasiadoGrande,
  NOMBRE_EJEMPLO,
  PARRAFO_ARCHIVO,
  REGLAS_ARCHIVO,
  SEPARADOR,
  TAMANO_MAXIMO,
  TAMANO_MAXIMO_TEXTO,
  textoEjemplo,
  type ColumnaFormato,
} from './formatoCsv'

// P12-U · HU-12 · D30 F-2, F-4 y F-5 (adenda 1, Z-1 a Z-5): el contrato y el lector no se pueden separar

const HOY = new Date(2026, 11, 5)
const ejemplo = FILA_EJEMPLO.split(SEPARADOR)

/** El ejemplo con una sola celda cambiada. */
function filaCon(columna: string, valor: string): string {
  const celdas = [...ejemplo]
  celdas[COLUMNAS_CSV.indexOf(columna)] = valor
  return [ENCABEZADO_EJEMPLO, celdas.join(SEPARADOR)].join('\r\n')
}

/** Las columnas con error en la fila 2 (la única de datos). */
function columnasConError(columna: string, valor: string): string[] {
  const r = leerCsv(filaCon(columna, valor), HOY)
  expect(r.erroresArchivo).toEqual([])
  return [...new Set(r.errores.map((e) => e.columna))]
}

/** Valores que rompen la regla de cada columna, armados con los datos del contrato (F-5). */
function valoresQueRompen(c: ColumnaFormato): { caso: string; valor: string }[] {
  const casos: { caso: string; valor: string }[] = []
  // largo + 1
  if (c.tipo === 'Texto') casos.push({ caso: `largo ${c.largo + 1}`, valor: 'A'.repeat(c.largo + 1) })
  if (c.tipo === 'Entero') casos.push({ caso: `largo ${c.largo + 1}`, valor: '1'.repeat(c.largo + 1) })
  if (c.tipo === 'Fecha') casos.push({ caso: `largo ${c.largo + 1}`, valor: `${c.ejemplo}5` })
  if (c.tipo === 'Decimal') casos.push({ caso: `largo ${c.largo + 1}`, valor: `0,${'1'.repeat(c.largo - 1)}` })
  // decimales + 1
  if (c.decimales === 0) casos.push({ caso: 'con decimales', valor: `${c.ejemplo},5` })
  if (c.decimales) casos.push({ caso: `${c.decimales + 1} decimales`, valor: `0,${'1'.repeat(c.decimales + 1)}` })
  // vacío si es obligatoria
  if (c.obligatoria) casos.push({ caso: 'vacío', valor: '' })
  // letra en un número
  if (c.tipo !== 'Texto') casos.push({ caso: 'letra en un número', valor: c.ejemplo.replace(/[0-9]/, 'A') })
  return casos
}

/** El valor más largo que la regla acepta: el límite del contrato tiene que pasar. */
function valorAlLimite(c: ColumnaFormato): string {
  switch (c.tipo) {
    case 'Texto':
      return c.nombre === 'MERCADO' ? c.ejemplo : 'A'.repeat(c.largo)
    case 'Entero':
      return c.nombre === 'EJERCICIO' ? c.ejemplo : '9'.repeat(c.largo)
    case 'Fecha':
      return c.ejemplo
    case 'Decimal':
      // con todos sus decimales, en 0 para que la suma de F8 a F16 siga en 1
      return `0,${'0'.repeat(c.decimales ?? 0)}`
  }
}

describe('P12-U (a) · el ejemplo pasa leerCsv sin errores', () => {
  it('encabezado y fila de ejemplo: 0 errores de archivo, 0 errores de celda y 1 fila', () => {
    const r = leerCsv(textoEjemplo(), HOY)
    expect(r.erroresArchivo).toEqual([])
    expect(r.errores).toEqual([])
    expect(r.filas).toHaveLength(1)
  })

  it('Z-5: AC · AIG · 2025 · 30-09-2025 · 900030, la descripción marcada y F8 + F9 + F11 = 1', () => {
    const [f] = leerCsv(textoEjemplo(), HOY).filas
    expect(f).toMatchObject({ ejercicio: '2025', mercado: 'AC', nemo: 'AIG', fec_pago: '30-09-2025', sec_eve: '900030', descripcion: DESCRIPCION_EJEMPLO })
    expect(DESCRIPCION_EJEMPLO).toBe('EJEMPLO, reemplazar por la descripción real')
    // los factores viajan como texto exacto con punto (RNF-02); los demás valen 0 y no viajan
    expect(f.factores).toEqual({ '8': '0.52277431', '9': '0.17400052', '11': '0.30322517' })
  })
})

describe('P12-U (b) · por cada columna, un valor que rompe su regla da error en esa misma columna', () => {
  it.each(FORMATO_CSV.map((c) => [c.nombre, c] as const))('%s', (nombre, c) => {
    const casos = valoresQueRompen(c)
    expect(casos.length).toBeGreaterThan(0)
    for (const { caso, valor } of casos) {
      expect(columnasConError(nombre, valor), `${nombre} · ${caso} («${valor}»)`).toEqual([nombre])
    }
    // y el límite que dice el contrato sí pasa
    expect(columnasConError(nombre, valorAlLimite(c)), `${nombre} al límite`).toEqual([])
  })

  it('Z-2: SEC_EVE acepta ceros a la izquierda dentro de sus 9 dígitos; 0 no es mayor que 0', () => {
    expect(columnasConError('SEC_EVE', '000900030')).toEqual([])
    expect(columnasConError('SEC_EVE', '000000000')).toEqual(['SEC_EVE'])
  })

  it('Z-3: MERCADO va en mayúsculas («ac» no pasa); el NEMO no distingue mayúsculas', () => {
    expect(columnasConError('MERCADO', 'ac')).toEqual(['MERCADO'])
    expect(columnasConError('NEMO', 'aig')).toEqual([])
  })

  it('EJERCICIO entre 2000 y el año actual; FEC_PAGO tiene que existir; un factor no pasa de 1', () => {
    expect(columnasConError('EJERCICIO', '1999')).toEqual(['EJERCICIO'])
    expect(columnasConError('EJERCICIO', String(HOY.getFullYear() + 1))).toEqual(['EJERCICIO'])
    expect(columnasConError('FEC_PAGO', '31-02-2025')).toEqual(['FEC_PAGO'])
    expect(columnasConError('F8', '1,00000001')).toEqual(['F8'])
  })

  it('cada columna tiene los 8 datos de F-2', () => {
    expect(FORMATO_CSV).toHaveLength(36)
    FORMATO_CSV.forEach((c, i) => {
      expect(c.orden).toBe(i + 1)
      expect(c.nombre).toMatch(/^[A-Z_0-9]+$/)
      expect(['Entero', 'Texto', 'Fecha', 'Decimal']).toContain(c.tipo)
      expect(c.largo).toBeGreaterThan(0)
      expect(typeof c.obligatoria).toBe('boolean')
      expect(c.ejemplo).not.toBe('')
      expect(c.regla.length).toBeGreaterThan(10)
    })
  })
})

describe('P12-U (c) · el encabezado del diálogo es el que exige leerCsv', () => {
  it('csv.ts usa las columnas del contrato, no una lista propia', () => {
    expect(csv.COLUMNAS_CSV).toBe(COLUMNAS_CSV)
    expect(csv.ENCABEZADO_EJEMPLO).toBe(ENCABEZADO_EJEMPLO)
  })

  it('el encabezado armado con las filas del diálogo se lee; sin una columna, no', () => {
    const encabezado = FORMATO_CSV.map((c) => c.nombre).join(SEPARADOR)
    expect(encabezado).toBe(ENCABEZADO_EJEMPLO)
    expect(leerCsv(`${encabezado}\r\n${FILA_EJEMPLO}`, HOY).erroresArchivo).toEqual([])
    for (const c of FORMATO_CSV) {
      const sin = FORMATO_CSV.filter((x) => x !== c)
      const texto = `${sin.map((x) => x.nombre).join(SEPARADOR)}\r\n${sin.map((x) => x.ejemplo).join(SEPARADOR)}`
      expect(leerCsv(texto, HOY).erroresArchivo).toEqual([`Faltan columnas en el encabezado: ${c.nombre}.`])
    }
  })

  it('Z-1: las columnas se reconocen por su nombre y pueden ir en otro orden', () => {
    const al_reves = [...FORMATO_CSV].reverse()
    const texto = `${al_reves.map((c) => c.nombre.toLowerCase()).join(SEPARADOR)}\r\n${al_reves.map((c) => c.ejemplo).join(SEPARADOR)}`
    const r = leerCsv(texto, HOY)
    expect(r.erroresArchivo).toEqual([])
    expect(r.errores).toEqual([])
    expect(REGLAS_ARCHIVO).toContain('Las columnas se reconocen por su nombre y pueden ir en otro orden.')
  })

  it('Z-4: los límites se muestran derivados del código («10 MB» y «3.000»), y leerCsv usa el mismo', () => {
    expect(TAMANO_MAXIMO).toBe(10 * 1024 * 1024)
    expect(TAMANO_MAXIMO_TEXTO).toBe('10 MB')
    expect(FILAS_MAXIMAS_TEXTO).toBe('3.000')
    expect(PARRAFO_ARCHIVO).toContain('Hasta 10 MB y 3.000 filas.')
    expect(REGLAS_ARCHIVO).toContain('Hasta 10 MB y 3.000 filas de datos.')
    expect(mensajeDemasiadoGrande(TAMANO_MAXIMO + 1)).toBe('El archivo pesa 10,1 MB y el máximo es 10 MB.')
    const filas = Array.from({ length: FILAS_MAXIMAS + 1 }, () => FILA_EJEMPLO)
    expect(leerCsv([ENCABEZADO_EJEMPLO, ...filas].join('\n'), HOY).erroresArchivo).toEqual(['El archivo tiene 3.001 filas; el máximo es 3.000.'])
    // borde: exactamente el máximo no es un error de archivo (la llave repetida es error de fila, no de archivo)
    expect(leerCsv([ENCABEZADO_EJEMPLO, ...filas.slice(1)].join('\n'), HOY).erroresArchivo).toEqual([])
  })
})

describe('P12-U (g) · el archivo descargado es igual al ejemplo de (a)', () => {
  it('UTF-8 con BOM (EF BB BF), separador «;», y sus bytes son los del texto que pasa leerCsv', async () => {
    const bytes = new Uint8Array(await blobEjemplo().arrayBuffer())
    expect([...bytes.slice(0, 3)]).toEqual([0xef, 0xbb, 0xbf])
    expect(bytes).toEqual(new TextEncoder().encode(textoEjemplo()))
    expect(blobEjemplo().type).toBe('text/csv;charset=utf-8')
    const r = leerCsv(new TextDecoder('utf-8', { ignoreBOM: true }).decode(bytes), HOY)
    expect(r.erroresArchivo).toEqual([])
    expect(r.errores).toEqual([])
  })

  it('descargarArchivo entrega ese mismo Blob con el nombre del ejemplo, sin red, y libera la URL', () => {
    vi.useFakeTimers()
    const a = { href: '', download: '', rel: '', click: vi.fn(), remove: vi.fn() }
    const append = vi.fn()
    vi.stubGlobal('document', { createElement: vi.fn(() => a), body: { append } })
    const crear = vi.spyOn(URL, 'createObjectURL').mockReturnValue('blob:ejemplo')
    const liberar = vi.spyOn(URL, 'revokeObjectURL').mockImplementation(() => {})
    const blob = blobEjemplo()
    descargarArchivo(blob, NOMBRE_EJEMPLO)
    expect(crear).toHaveBeenCalledWith(blob)
    expect(a).toMatchObject({ href: 'blob:ejemplo', download: 'ejemplo_carga_factores.csv' })
    expect(append).toHaveBeenCalledWith(a)
    expect(a.click).toHaveBeenCalledOnce()
    expect(a.remove).toHaveBeenCalledOnce()
    vi.runAllTimers()
    expect(liberar).toHaveBeenCalledWith('blob:ejemplo')
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
    vi.useRealTimers()
  })
})
