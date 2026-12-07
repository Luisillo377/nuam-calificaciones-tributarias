import { describe, expect, it, vi } from 'vitest'
import { erroresDeLaBase, grabarCargaMontos, mensajeError, previsualizarMontos, unirErrores, type ErrorCelda } from '../calificaciones/carga'
import fuenteCsv from './csv.ts?raw'
import { leerCsv, leerCsvMontos } from './csv'
import {
  DESCRIPCION_EJEMPLO,
  FORMATO_CARGA_FACTORES,
  FORMATO_CARGA_MONTOS,
  mensajeOtraCarga,
  SEPARADOR,
  textoEjemplo,
  textoEjemploDe,
  type ColumnaFormato,
} from './formatoCsv'

// P13-U · HU-13 · D31 C-2, C-3, C-5 y Z-6: el contrato de montos, su lector y la vista previa de dos capas

const HOY = new Date(2026, 11, 7)
const M = FORMATO_CARGA_MONTOS
const ejemplo = M.filaEjemplo.split(SEPARADOR)

function filaCon(cambios: Record<string, string>): string {
  const celdas = [...ejemplo]
  for (const [col, valor] of Object.entries(cambios)) celdas[M.columnasCsv.indexOf(col)] = valor
  return [M.encabezado, celdas.join(SEPARADOR)].join('\r\n')
}

function columnasConError(columna: string, valor: string): string[] {
  const r = leerCsvMontos(filaCon({ [columna]: valor }), HOY)
  expect(r.erroresArchivo).toEqual([])
  return [...new Set(r.errores.map((e) => e.columna))]
}

/** Valores que rompen la regla de cada columna, armados con los datos del contrato (como P12-U b). */
function valoresQueRompen(c: ColumnaFormato): { caso: string; valor: string }[] {
  const casos: { caso: string; valor: string }[] = []
  if (c.tipo === 'Texto') casos.push({ caso: `largo ${c.largo + 1}`, valor: 'A'.repeat(c.largo + 1) })
  if (c.tipo === 'Entero') casos.push({ caso: `largo ${c.largo + 1}`, valor: '1'.repeat(c.largo + 1) })
  if (c.tipo === 'Fecha') casos.push({ caso: `largo ${c.largo + 1}`, valor: `${c.ejemplo}5` })
  if (c.tipo === 'Decimal') {
    casos.push({ caso: '11 enteros', valor: '1'.repeat(11) })
    casos.push({ caso: '9 decimales (no se redondea)', valor: '1,123456789' })
    casos.push({ caso: 'puntos de miles', valor: '192.770.580' })
    casos.push({ caso: 'punto decimal', valor: '1.5' })
    casos.push({ caso: 'negativo', valor: '-1' })
  }
  if (c.decimales === 0) casos.push({ caso: 'con decimales', valor: `${c.ejemplo},5` })
  if (c.obligatoria) casos.push({ caso: 'vacío', valor: '' })
  if (c.tipo !== 'Texto') casos.push({ caso: 'letra en un número', valor: c.ejemplo.replace(/[0-9]/, 'A') })
  return casos
}

function valorAlLimite(c: ColumnaFormato): string {
  switch (c.tipo) {
    case 'Texto':
      return c.nombre === 'MERCADO' ? c.ejemplo : 'A'.repeat(c.largo)
    case 'Entero':
      return c.nombre === 'EJERCICIO' ? c.ejemplo : '9'.repeat(c.largo)
    case 'Fecha':
      return c.ejemplo
    case 'Decimal':
      // 10 enteros y 8 decimales: el largo del contrato (19)
      return `${'9'.repeat(10)},${'9'.repeat(8)}`
  }
}

describe('P13-U (a) · el ejemplo de montos pasa el lector sin errores', () => {
  it('encabezado y fila de ejemplo: 0 errores y 1 fila con los montos del HDU como texto exacto', () => {
    const r = leerCsvMontos(textoEjemploDe(M), HOY)
    expect(r.erroresArchivo).toEqual([])
    expect(r.errores).toEqual([])
    expect(r.filas).toHaveLength(1)
    expect(r.filas[0]).toMatchObject({ ejercicio: '2025', mercado: 'AC', nemo: 'AIG', fec_pago: '30-09-2025', sec_eve: '900030', descripcion: DESCRIPCION_EJEMPLO })
    // Z-6: los 0 escritos viajan tal cual; los montos del HDU, como texto
    expect(r.filas[0].montos).toMatchObject({ '8': '192770580', '9': '64161878', '10': '0', '11': '111812860', '25': '71298705', '30': '15837333' })
    expect(Object.keys(r.filas[0].montos)).toHaveLength(30)
  })

  it('el ejemplo descargable de montos es UTF-8 con BOM, con su propio nombre', () => {
    expect(textoEjemploDe(M).charCodeAt(0)).toBe(0xfeff)
    expect(M.nombreEjemplo).toBe('ejemplo_carga_montos.csv')
    expect(M.columnas).toHaveLength(36)
    M.columnas.forEach((c, i) => expect(c.orden).toBe(i + 1))
  })
})

describe('P13-U (b) · por cada columna, un valor que rompe su regla da error en esa misma columna', () => {
  it.each(M.columnas.map((c) => [c.nombre, c] as const))('%s', (nombre, c) => {
    for (const { caso, valor } of valoresQueRompen(c)) {
      expect(columnasConError(nombre, valor), `${nombre} · ${caso} («${valor}»)`).toEqual([nombre])
    }
    expect(columnasConError(nombre, valorAlLimite(c)), `${nombre} al límite`).toEqual([])
  })

  it('un negativo da MONTO_NEGATIVO; un texto, MONTO_INVALIDO; los dos con su mensaje', () => {
    const r = leerCsvMontos(filaCon({ M9: '-5', M25: 'abc' }), HOY)
    expect(r.errores.map((e) => [e.columna, e.codigo, e.mensaje])).toEqual([
      ['M9', 'MONTO_NEGATIVO', 'El monto M9 no puede ser negativo.'],
      ['M25', 'MONTO_INVALIDO', mensajeError('MONTO_INVALIDO', 'M25')],
    ])
  })

  it('M8 a M19 en cero (escritos o vacíos) marcan la fila con MONTOS_EN_CERO en M8-M19; un monto de 20 a 37 no cuenta', () => {
    const ceros = Object.fromEntries(M.columnasValor.filter((c) => Number(c.slice(1)) <= 19).map((c) => [c, '0,00']))
    const r = leerCsvMontos(filaCon({ ...ceros, M8: '', M20: '5' }), HOY)
    expect(r.errores.map((e) => [e.fila, e.columna, e.codigo])).toEqual([[2, 'M8-M19', 'MONTOS_EN_CERO']])
    expect(r.errores[0].mensaje).toBe('Los montos de M8 a M19 suman cero: no se pueden calcular los factores.')
    // basta un decimal distinto de cero para que la suma no sea cero
    expect(leerCsvMontos(filaCon({ ...ceros, M19: '0,00000001' }), HOY).errores).toEqual([])
  })

  it('las llaves repetidas dentro del archivo se marcan igual que en factores', () => {
    const r = leerCsvMontos([M.encabezado, M.filaEjemplo, M.filaEjemplo].join('\n'), HOY)
    expect(r.errores.map((e) => [e.fila, e.columna, e.mensaje])).toEqual([[3, 'LLAVE', 'La misma llave ya está en la fila 2.']])
  })
})

describe('P13-U (d) · un archivo de la otra carga da error de archivo con el mensaje de la carga correcta', () => {
  it('factores en «Carga x Monto»', () => {
    expect(leerCsvMontos(textoEjemplo(), HOY).erroresArchivo).toEqual([mensajeOtraCarga(M)])
    expect(mensajeOtraCarga(M)).toContain('usa «Carga x Factor»')
  })

  it('montos en «Carga x Factor»', () => {
    expect(leerCsv(textoEjemploDe(M), HOY).erroresArchivo).toEqual([mensajeOtraCarga(FORMATO_CARGA_FACTORES)])
    expect(mensajeOtraCarga(FORMATO_CARGA_FACTORES)).toContain('usa «Carga x Monto»')
  })

  it('nunca se leen factores como montos: no hay filas, solo el error de archivo', () => {
    expect(leerCsvMontos(textoEjemplo(), HOY)).toMatchObject({ filas: [], vista: [], errores: [] })
  })
})

describe('P13-U (e) · ningún monto pasa por Number ni por parseFloat', () => {
  it('el lector no usa Number( ni parseFloat (la prueba Q7 de la HU-11 lo exige al mismo archivo)', () => {
    expect(fuenteCsv).not.toMatch(/parseFloat|Number\(/)
  })

  it('montos que un double no representa llegan exactos, con la coma cambiada por punto', () => {
    const r = leerCsvMontos(filaCon({ M8: '9999999999,99999999', M9: '0,10000001', M11: '1234567890,12345678' }), HOY)
    expect(r.errores).toEqual([])
    expect(r.filas[0].montos).toMatchObject({ '8': '9999999999.99999999', '9': '0.10000001', '11': '1234567890.12345678' })
  })

  it('Z-6: una celda vacía no viaja; un 0 escrito, sí', () => {
    const r = leerCsvMontos(filaCon({ M10: '', M12: '0' }), HOY)
    expect(r.filas[0].montos['10']).toBeUndefined()
    expect(r.filas[0].montos['12']).toBe('0')
  })
})

const e = (fila: number, columna: string, codigo: string): ErrorCelda => ({ fila, columna, codigo, mensaje: mensajeError(codigo, columna) })

describe('P13-U (f) · la vista previa une los errores de las dos capas y muestra los factores de la base', () => {
  it('sin repetir el par (fila, columna): queda el del navegador', () => {
    const unidos = unirErrores([e(3, 'M8-M19', 'MONTOS_EN_CERO'), e(4, 'M9', 'MONTO_NEGATIVO')], [
      e(3, 'M8-M19', 'MONTOS_EN_CERO'),
      e(4, 'M9', 'MONTO_NEGATIVO'),
      e(5, 'MERCADO', 'MERCADO_SIN_CALCULO'),
      e(6, 'M25', 'FACTOR_FUERA_DE_RANGO'),
    ])
    expect(unidos.map((x) => `${x.fila}:${x.columna}:${x.codigo}`)).toEqual(['3:M8-M19:MONTOS_EN_CERO', '4:M9:MONTO_NEGATIVO', '5:MERCADO:MERCADO_SIN_CALCULO', '6:M25:FACTOR_FUERA_DE_RANGO'])
    expect(new Set(unidos.map((x) => `${x.fila}|${x.columna}`)).size).toBe(unidos.length)
  })

  it('los códigos de la base para montos tienen su texto, no el genérico', () => {
    expect(mensajeError('MERCADO_SIN_CALCULO', 'MERCADO')).toBe('Este mercado no calcula factores desde montos (hoy, solo AC).')
    expect(mensajeError('FACTOR_FUERA_DE_RANGO', 'M25')).toBe('El monto M25 supera la suma de M8 a M19: su factor pasaría de 1.')
    expect(mensajeError('MONTO_INVALIDO', 'MONTOS')).toBe('Los montos van en las columnas M8 a M37.')
    for (const c of ['MERCADO_SIN_CALCULO', 'MONTO_INVALIDO', 'MONTO_NEGATIVO', 'MONTOS_EN_CERO', 'FACTOR_FUERA_DE_RANGO']) {
      expect(mensajeError(c, 'M8')).not.toBe('El dato no es válido.')
    }
  })

  it('previsualizarMontos llama a la RPC con las filas tal cual y devuelve errores y los 30 factores por fila', async () => {
    const f30 = ['0.52277431', '0.17400052', '0.00000000', '0.30322517', ...Array.from({ length: 26 }, () => '0.00000000')]
    const rpc = vi.fn(async () => ({
      data: {
        errores: [{ fila: 3, columna: 'NEMO', codigo: 'INSTRUMENTO_NO_EXISTE', detalle: 'nemo', mensaje: 'INSTRUMENTO_NO_EXISTE:nemo: …' }],
        factores: [{ fila: 2, f: f30 }],
      },
      error: null,
      status: 200,
    }))
    const filas = leerCsvMontos(textoEjemploDe(M), HOY).filas
    // @ts-expect-error: un cliente mínimo con solo lo que usa la vista previa
    const r = await previsualizarMontos({ rpc }, filas)
    expect(rpc).toHaveBeenCalledWith('previsualizar_carga_montos', { p_filas: filas })
    expect(r).toEqual({ ok: true, errores: [e(3, 'NEMO', 'INSTRUMENTO_NO_EXISTE')], factores: new Map([[2, f30]]) })
  })

  it('si la RPC falla, un mensaje traducido y sin factores', async () => {
    const rpc = vi.fn(async () => ({ data: null, error: { code: '42501', message: 'SOLO_ANALISTA: …' }, status: 403 }))
    // @ts-expect-error: cliente mínimo
    expect(await previsualizarMontos({ rpc }, [])).toEqual({ ok: false, mensaje: 'Solo un analista de corredora puede cargar calificaciones.' })
  })

  it('grabarCargaMontos envía montos, nunca factores, y devuelve el resultado de la base', async () => {
    const rpc = vi.fn(async () => ({ data: { carga_id: 9, insertadas: 1, actualizadas: 0 }, error: null, status: 200 }))
    const filas = leerCsvMontos(textoEjemploDe(M), HOY).filas
    // @ts-expect-error: cliente mínimo
    expect(await grabarCargaMontos({ rpc }, 'a.csv', '7/r_a.csv', filas)).toEqual({ ok: true, cargaId: 9, insertadas: 1, actualizadas: 0 })
    expect(rpc).toHaveBeenCalledWith('grabar_carga_montos', { p_nombre_archivo: 'a.csv', p_ruta: '7/r_a.csv', p_filas: filas })
    expect(JSON.stringify(filas)).not.toContain('factores')
  })

  it('erroresDeLaBase toma la fila de LLAVE_REPETIDA del texto, como en factores', () => {
    expect(erroresDeLaBase([{ fila: 4, columna: 'LLAVE', codigo: 'LLAVE_REPETIDA', detalle: 'llave', mensaje: 'LLAVE_REPETIDA:llave: la misma llave ya está en la fila 2' }])[0].mensaje).toBe(
      'La misma llave ya está en la fila 2.',
    )
  })
})
