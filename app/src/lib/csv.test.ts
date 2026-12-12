import { describe, expect, it } from 'vitest'
import fuente from './csv.ts?raw'
import { COLUMNAS_CSV, ENCABEZADO_EJEMPLO, leerCsv, neutralizarFormula } from './csv'

// Q7 · HU-11 · csv.ts (D27 A-2, A-3 y A-4)

const HOY = new Date(2026, 11, 2)
const ceros = (n: number) => Array.from({ length: n }, () => '').join(';')
/** Una línea con la cabecera y F8, F9 y F11; el resto de los factores vacíos. */
const linea = (cab: string[], f8 = '0,52277431', f9 = '0,17400052', f11 = '0,30322517') =>
  [...cab, f8, f9, '', f11, ceros(26)].join(';')
const OK = ['2025', 'AC', 'ADP', '02-01-2025', '100', 'DIVIDENDO']
const archivo = (...lineas: string[]) => [ENCABEZADO_EJEMPLO, ...lineas].join('\r\n')

describe('Q7 · encabezado', () => {
  it('acepta el encabezado oficial, sin distinguir mayúsculas ni espacios, con o sin BOM', () => {
    const r = leerCsv('﻿' + archivo(linea(OK)).replace('EJERCICIO;MERCADO', ' ejercicio ; Mercado'), HOY)
    expect(r.erroresArchivo).toEqual([])
    expect(r.errores).toEqual([])
    expect(r.filas[0]).toMatchObject({ fila: '2', nemo: 'ADP', factores: { '8': '0.52277431', '9': '0.17400052', '11': '0.30322517' } })
  })

  it('faltante, repetida y desconocida son errores de archivo', () => {
    expect(leerCsv(ENCABEZADO_EJEMPLO.replace(';F37', '') + '\r\n' + linea(OK), HOY).erroresArchivo).toEqual([
      'Faltan columnas en el encabezado: F37.',
    ])
    expect(leerCsv(ENCABEZADO_EJEMPLO.replace('F37', 'F8') + '\r\n' + linea(OK), HOY).erroresArchivo).toEqual([
      'Faltan columnas en el encabezado: F37.',
      'Columnas repetidas en el encabezado: F8.',
    ])
    expect(leerCsv(ENCABEZADO_EJEMPLO + ';OBS\r\n' + linea(OK), HOY).erroresArchivo).toEqual(['Columnas desconocidas en el encabezado: OBS.'])
    expect(leerCsv('', HOY).erroresArchivo).toEqual(['El archivo está vacío o no tiene encabezado.'])
    expect(leerCsv(ENCABEZADO_EJEMPLO, HOY).erroresArchivo).toEqual(['El archivo no tiene filas de datos.'])
  })

  it('las columnas pueden venir en otro orden', () => {
    const cols = [...COLUMNAS_CSV].reverse()
    const valores: Record<string, string> = { EJERCICIO: '2025', MERCADO: 'AC', NEMO: 'ADP', FEC_PAGO: '02-01-2025', SEC_EVE: '7', DESCRIPCION: 'X', F8: '1' }
    const r = leerCsv([cols.join(';'), cols.map((c) => valores[c] ?? '').join(';')].join('\n'), HOY)
    expect(r.errores).toEqual([])
    expect(r.filas[0]).toMatchObject({ sec_eve: '7', factores: { '8': '1.00000000' } })
  })
})

describe('Q7 · numeración de Excel y códigos de celda', () => {
  it('escenario 2: el 31-02-2025 en la línea 15 se marca en la fila 15, columna FEC_PAGO', () => {
    const lineas = Array.from({ length: 14 }, (_, i) => linea(['2025', 'AC', 'ADP', '02-01-2025', String(200 + i), 'OK']))
    lineas[13] = linea(['2025', 'AC', 'ADP', '31-02-2025', '213', 'OK'])
    const r = leerCsv(archivo(...lineas), HOY)
    expect(r.errores).toEqual([{ fila: 15, columna: 'FEC_PAGO', codigo: 'CABECERA_INCOMPLETA', mensaje: 'La fecha de pago debe existir y escribirse como DD-MM-AAAA.' }])
  })

  it('una línea vacía no corre la numeración: la fila sigue siendo la de Excel', () => {
    const r = leerCsv(archivo(linea(OK), '', linea(['2025', 'AC', 'ADP', '02-01-2025', '101', ''])), HOY)
    expect(r.vista.map((v) => v.fila)).toEqual([2, 4])
    expect(r.errores).toEqual([expect.objectContaining({ fila: 4, columna: 'DESCRIPCION' })])
  })

  it('cada regla con su código y su columna (las mismas que la base)', () => {
    const r = leerCsv(
      archivo(
        linea(['1999', 'AC', 'ADP', '02-01-2025', '1', 'EJ']),
        linea(['2025', 'ac', 'ADP', '02-01-2025', '2', 'MERC']),
        linea(['2025', 'AC', 'ADP-1', '02-01-2025', '3', 'NEMO']),
        linea(['2025', 'AC', 'ADP', '2025-01-02', '4', 'FECHA']),
        linea(['2025', 'AC', 'ADP', '02-01-2025', '0', 'SEC']),
        linea(['2025', 'AC', 'ADP', '02-01-2025', '6', 'D'.repeat(201)]),
        linea(['2025', 'AC', 'ADP', '02-01-2025', '7', 'NUEVE'], '0,123456789'),
        linea(['2025', 'AC', 'ADP', '02-01-2025', '8', 'SUMA'], '0,6', '0,2', '0,25'),
        linea(['2025', 'AC', 'ADP', '02-01-2025', '9', 'CERO'], '0', '', ''),
        linea(['2025', 'AC', 'ADP', '02-01-2025', '10', 'LLAVE 1']),
        linea(['2025', 'AC', 'adp', '02-01-2025', '010', 'LLAVE 2']),
        linea(['2025', 'AC', 'ADP', '02-01-2025', '12', 'PUNTO'], '0.5', '', ''),
        linea(['2025', 'AC', 'ADP', '02-01-2025', '13', 'MAYOR'], '1,5', '', ''),
      ),
      HOY,
    )
    expect(r.errores.map((e) => `${e.fila}:${e.columna}:${e.codigo}`)).toEqual([
      '2:EJERCICIO:CABECERA_INCOMPLETA',
      '3:MERCADO:CABECERA_INCOMPLETA',
      '4:NEMO:CABECERA_INCOMPLETA',
      '5:FEC_PAGO:CABECERA_INCOMPLETA',
      '6:SEC_EVE:CABECERA_INCOMPLETA',
      '7:DESCRIPCION:CABECERA_INCOMPLETA',
      '8:F8:FACTOR_INVALIDO',
      '9:F8-F16:SUMA_FACTORES_EXCEDE',
      '10:F8-F37:FACTORES_EN_CERO',
      '12:LLAVE:LLAVE_REPETIDA',
      '13:F8:FACTOR_INVALIDO',
      '14:F8:FACTOR_INVALIDO',
    ])
    expect(r.errores.find((e) => e.codigo === 'SUMA_FACTORES_EXCEDE')?.mensaje).toBe('La suma de F8 a F16 es 1,05000000 y no puede superar 1.')
    expect(r.errores.find((e) => e.codigo === 'LLAVE_REPETIDA')?.mensaje).toBe('La misma llave ya está en la fila 11.')
  })

  it('la base informa un factor por fila; el navegador marca todas las celdas con error', () => {
    const r = leerCsv(archivo(linea(OK, 'abc', '2', '0,1234567891')), HOY)
    expect(r.errores.map((e) => e.columna)).toEqual(['F8', 'F9', 'F11'])
  })
})

describe('Q7 · texto, fórmulas y BigInt', () => {
  it('las fórmulas =, +, - y @ se leen como texto y no se evalúan', () => {
    const r = leerCsv(
      archivo(
        linea(['2025', 'AC', 'ADP', '02-01-2025', '1', '=1+1']),
        linea(['2025', 'AC', 'ADP', '02-01-2025', '2', '+SUMA(A1)']),
        linea(['2025', 'AC', 'ADP', '02-01-2025', '3', '-2+3']),
        linea(['2025', 'AC', 'ADP', '02-01-2025', '4', '@HIPERVINCULO("x")']),
        linea(['2025', 'AC', 'ADP', '02-01-2025', '5', 'OK'], '=1', '', ''),
      ),
      HOY,
    )
    expect(r.filas.slice(0, 4).map((f) => f.descripcion)).toEqual(['=1+1', '+SUMA(A1)', '-2+3', '@HIPERVINCULO("x")'])
    expect(r.vista[4].celdas.F8).toBe('=1')
    expect(r.errores).toEqual([expect.objectContaining({ fila: 6, columna: 'F8', codigo: 'FACTOR_INVALIDO' })])
    // sin tipado dinámico: lo que parece número sigue siendo texto
    expect(fuente).toContain('dynamicTyping: false')
  })

  it('la suma 1,00000000 exacta pasa (BigInt) y 1,00000001 no; ningún factor pasa por Number', () => {
    expect(leerCsv(archivo(linea(OK, '0,33333333', '0,33333333', '0,33333334')), HOY).errores).toEqual([])
    expect(leerCsv(archivo(linea(OK, '0,33333333', '0,33333334', '0,33333334')), HOY).errores[0]).toMatchObject({
      codigo: 'SUMA_FACTORES_EXCEDE',
      mensaje: 'La suma de F8 a F16 es 1,00000001 y no puede superar 1.',
    })
    expect(fuente).not.toMatch(/parseFloat|Number\(/)
  })

  it('a la base van solo los factores distintos de cero, como texto exacto', () => {
    const r = leerCsv(archivo(linea(OK, '0,5', '0', '0,50000000')), HOY)
    expect(r.filas[0].factores).toEqual({ '8': '0.50000000', '11': '0.50000000' })
  })
})

describe('Q7 · límites y rendimiento (D7; 3.000 filas desde la adenda 6 de D27)', () => {
  const tresMil = () =>
    archivo(
      ...Array.from({ length: 3_000 }, (_, i) =>
        linea(['2025', 'AC', `INS${i % 50}`, `${String((i % 28) + 1).padStart(2, '0')}-01-2025`, String(100000 + i), `DIVIDENDO DE PRUEBA ${i}`]),
      ),
    )

  it('vista previa de 3.000 filas (el máximo) en menos de 3 s', () => {
    const texto = tresMil()
    const t0 = performance.now()
    const r = leerCsv(texto, HOY)
    const ms = performance.now() - t0
    expect(r.filas).toHaveLength(3_000)
    expect(r.errores).toEqual([])
    expect(r.vista[2_999].fila).toBe(3_001)
    expect(ms).toBeLessThan(3_000)
  })

  it('más de 3.000 filas es un error de archivo', () => {
    const r = leerCsv(tresMil() + '\r\n' + linea(['2025', 'AC', 'ADP', '02-01-2025', '999999', 'UNA MÁS']), HOY)
    expect(r.erroresArchivo).toEqual(['El archivo tiene 3.001 filas; el máximo es 3.000.'])
  })
})

describe('HU-15 · A03-c neutralizarFormula (Código 6 EV2)', () => {
  it.each([
    ["=CMD|' /C calc'!A0", "'=CMD|' /C calc'!A0"],
    ['=HYPERLINK("http://evil.example","clic")', '\'=HYPERLINK("http://evil.example","clic")'],
    ['+1+1', "'+1+1"],
    ['-2+3', "'-2+3"],
    ['@SUM(1+1)', "'@SUM(1+1)"],
    ['\t=1+1', "'\t=1+1"],
    ['\r=1+1', "'\r=1+1"],
  ])('neutraliza prefijo peligroso: %j', (entrada, esperado) => {
    expect(neutralizarFormula(entrada)).toBe(esperado)
  })

  it.each([
    ['DIVIDENDO US$ 1,54', 'DIVIDENDO US$ 1,54'],
    ['DIVIDENDO; INF "A"', 'DIVIDENDO; INF "A"'],
    ['', ''],
    ['DIVIDENDO A-B = 10', 'DIVIDENDO A-B = 10'],
    [' =1+1', ' =1+1'],
    ['\n=1+1', '\n=1+1'],
  ])('deja intactos valores fuera del Código 6: %j', (entrada, esperado) => {
    expect(neutralizarFormula(entrada)).toBe(esperado)
  })
})
