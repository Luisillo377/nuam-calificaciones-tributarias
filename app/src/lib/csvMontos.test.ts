import { describe, expect, it, vi } from 'vitest'
import {
  descartarCargaPreparada,
  erroresDeLaBase,
  grabarCargaPreparada,
  MENSAJE_CARGA_NO_ENCONTRADA,
  mensajeError,
  paginaMontos,
  prepararYRevisarMontos,
  traducirErrorCarga,
  unirErrores,
  type ErrorCelda,
  type FilaMontos,
} from '../calificaciones/carga'
import fuenteCsv from './csv.ts?raw'
import { leerCsv, leerCsvMontos } from './csv'
import {
  DESCRIPCION_EJEMPLO,
  FILAS_MAXIMAS,
  FILAS_MAXIMAS_TEXTO,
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

  // Z-13 (adenda 15 de D31): las filas van por lotes a la tabla de preparación; la base devuelve el resumen
  const RESUMEN = { filas: 2_500, filas_con_error: 1, errores: 2, filas_error: [7] }
  const muchas = (n: number): FilaMontos[] => {
    const base = leerCsvMontos(textoEjemploDe(M), HOY).filas[0]
    return Array.from({ length: n }, (_, i) => ({ ...base, fila: String(i + 2) }))
  }
  type Llamada = [string, Record<string, unknown>]

  it('prepararYRevisarMontos envía lotes de 1.000 con su posición de inicio y luego pide el resumen', async () => {
    const rpc = vi.fn(async (nombre: string) =>
      nombre === 'revisar_carga_preparada' ? { data: RESUMEN, error: null, status: 200 } : { data: { recibidas: 1000, total: 1000 }, error: null, status: 200 },
    )
    const filas = muchas(2_500)
    // @ts-expect-error: un cliente mínimo con solo lo que usa la vista previa
    const r = await prepararYRevisarMontos({ rpc }, 'c-1', filas)
    const lotes = (rpc.mock.calls as unknown as Llamada[]).filter(([n]) => n === 'preparar_lote_montos').map(([, a]) => a)
    expect(lotes.map((a) => [a.p_carga, a.p_inicio, (a.p_filas as FilaMontos[]).length]).sort((x, y) => Number(x[1]) - Number(y[1]))).toEqual([
      ['c-1', 1, 1000],
      ['c-1', 1001, 1000],
      ['c-1', 2001, 500],
    ])
    expect((lotes.find((a) => a.p_inicio === 2001)?.p_filas as FilaMontos[] | undefined)?.[0]).toBe(filas[2000])
    expect(rpc.mock.calls.at(-1)).toEqual(['revisar_carga_preparada', { p_carga: 'c-1' }])
    expect(r).toEqual({ ok: true, resumen: { filas: 2_500, filasConError: 1, errores: 2, filasError: [7] } })
    expect(JSON.stringify(rpc.mock.calls)).not.toContain('factores')
  })

  it('un lote fallido detiene el envío y no pide el resumen', async () => {
    const rpc = vi.fn(async () => ({ data: null, error: { code: '42501', message: 'SOLO_ANALISTA: …' }, status: 403 }))
    // @ts-expect-error: cliente mínimo
    const r = await prepararYRevisarMontos({ rpc }, 'c-1', muchas(5_000))
    expect(r).toEqual({ ok: false, codigo: 'SOLO_ANALISTA', mensaje: 'Solo un analista de corredora puede cargar calificaciones.' })
    expect(rpc.mock.calls.length).toBeLessThanOrEqual(2) // los dos lotes que ya estaban en vuelo, nada más
    expect((rpc.mock.calls as unknown as Llamada[]).some(([n]) => n === 'revisar_carga_preparada')).toBe(false)
  })

  it('sin filas, un solo envío vacío para que la base responda su error', async () => {
    const rpc = vi.fn(async () => ({ data: null, error: { code: '22023', message: 'CARGA_INVALIDA:filas: …' }, status: 400 }))
    // @ts-expect-error: cliente mínimo
    expect(await prepararYRevisarMontos({ rpc }, 'c-1', [])).toEqual({ ok: false, codigo: 'CARGA_INVALIDA', mensaje: 'El archivo no tiene el formato esperado.' })
    expect(rpc).toHaveBeenCalledTimes(1)
    expect(rpc).toHaveBeenCalledWith('preparar_lote_montos', { p_carga: 'c-1', p_inicio: 1, p_filas: [] })
  })

  it('paginaMontos pide una página y devuelve los errores traducidos y los 30 factores por fila', async () => {
    const f30 = ['0.52277431', '0.17400052', '0.00000000', '0.30322517', ...Array.from({ length: 26 }, () => '0.00000000')]
    const rpc = vi.fn(async () => ({
      data: {
        errores: [{ fila: 3, columna: 'NEMO', codigo: 'INSTRUMENTO_NO_EXISTE', detalle: 'nemo', mensaje: 'INSTRUMENTO_NO_EXISTE:nemo: …' }],
        factores: [{ fila: 2, f: f30 }],
      },
      error: null,
      status: 200,
    }))
    // @ts-expect-error: cliente mínimo
    const r = await paginaMontos({ rpc }, 'c-1', 101, 100)
    expect(rpc).toHaveBeenCalledWith('pagina_carga_montos', { p_carga: 'c-1', p_desde: 101, p_cantidad: 100 })
    expect(r).toEqual({ ok: true, errores: [e(3, 'NEMO', 'INSTRUMENTO_NO_EXISTE')], factores: new Map([[2, f30]]) })
  })

  it('si la carga ya no existe, paginaMontos lo dice con un mensaje para volver a elegir el archivo', async () => {
    const rpc = vi.fn(async () => ({ data: null, error: { code: 'P0002', message: 'CARGA_NO_ENCONTRADA: la carga ya no está preparada; vuelve a elegir el archivo' }, status: 404 }))
    // @ts-expect-error: cliente mínimo
    expect(await paginaMontos({ rpc }, 'c-1', 1, 100)).toEqual({ ok: false, codigo: 'CARGA_NO_ENCONTRADA', mensaje: MENSAJE_CARGA_NO_ENCONTRADA })
    expect(MENSAJE_CARGA_NO_ENCONTRADA).toContain('Vuelve a elegir el archivo')
  })

  it('grabarCargaPreparada envía la carga y el total de filas, nunca filas ni factores', async () => {
    const rpc = vi.fn(async () => ({ data: { carga_id: 9, insertadas: 1, actualizadas: 0 }, error: null, status: 200 }))
    // @ts-expect-error: cliente mínimo
    expect(await grabarCargaPreparada({ rpc }, 'a.csv', '7/r_a.csv', 'c-1', 2_500)).toEqual({ ok: true, cargaId: 9, insertadas: 1, actualizadas: 0 })
    expect(rpc).toHaveBeenCalledWith('grabar_carga_preparada', { p_nombre_archivo: 'a.csv', p_ruta: '7/r_a.csv', p_carga: 'c-1', p_total: 2_500 })
  })

  it('CARGA_INCOMPLETA y CARGA_NO_ENCONTRADA al grabar: código y mensaje claro, nada grabado', async () => {
    for (const [message, codigo] of [
      ['CARGA_INCOMPLETA:1: faltan 1 de 2500 filas de la carga preparada; vuelve a elegir el archivo', 'CARGA_INCOMPLETA'],
      ['CARGA_NO_ENCONTRADA: la carga ya no está preparada; vuelve a elegir el archivo', 'CARGA_NO_ENCONTRADA'],
    ]) {
      const rpc = vi.fn(async () => ({ data: null, error: { code: '22023', message }, status: 400 }))
      // @ts-expect-error: cliente mínimo
      const r = await grabarCargaPreparada({ rpc }, 'a.csv', '7/r_a.csv', 'c-1', 2_500)
      expect(r).toEqual({ ok: false, codigo, mensaje: traducirErrorCarga({ code: '22023', message }) })
      expect(r.ok ? '' : r.mensaje).toContain('Vuelve a elegir el archivo')
    }
  })

  it('descartarCargaPreparada borra la carga en la base', async () => {
    const rpc = vi.fn(async () => ({ data: null, error: null, status: 204 }))
    // @ts-expect-error: cliente mínimo
    await descartarCargaPreparada({ rpc }, 'c-1')
    expect(rpc).toHaveBeenCalledWith('descartar_carga_preparada', { p_carga: 'c-1' })
  })

  it('erroresDeLaBase toma la fila de LLAVE_REPETIDA del texto, como en factores', () => {
    expect(erroresDeLaBase([{ fila: 4, columna: 'LLAVE', codigo: 'LLAVE_REPETIDA', detalle: 'llave', mensaje: 'LLAVE_REPETIDA:llave: la misma llave ya está en la fila 2' }])[0].mensaje).toBe(
      'La misma llave ya está en la fila 2.',
    )
  })
})

describe('P11-U y P13-U · un solo límite: las dos cargas admiten 3.000 filas (adenda 6 de D27, adenda 17 de D31)', () => {
  /** n filas del ejemplo de cada carga con secuencias distintas (la llave no se repite). */
  function archivo(F: typeof M, n: number): string {
    const base = F.filaEjemplo.split(SEPARADOR)
    const sec = F.columnasCsv.indexOf('SEC_EVE')
    const lineas = Array.from({ length: n }, (_, i) => {
      const celdas = [...base]
      celdas[sec] = String(700001 + i)
      return celdas.join(SEPARADOR)
    })
    return [F.encabezado, ...lineas].join('\r\n')
  }
  const archivoMontos = (n: number) => archivo(M, n)

  it('el límite, su texto, el párrafo y las reglas de «Ver formato» dicen 3.000 en las dos cargas, y ningún 10.000', () => {
    expect(FILAS_MAXIMAS).toBe(3000)
    expect(FILAS_MAXIMAS_TEXTO).toBe('3.000')
    for (const F of [M, FORMATO_CARGA_FACTORES]) {
      expect(F.parrafo).toContain('Hasta 10 MB y 3.000 filas.')
      expect(F.reglas).toContain('Hasta 10 MB y 3.000 filas de datos.')
      expect([F.parrafo, ...F.reglas].join(' ')).not.toMatch(/10\.000/)
    }
  })

  it('borde en montos: 3.000 filas se leen; 3.001 son un error de archivo', () => {
    const justo = leerCsvMontos(archivoMontos(FILAS_MAXIMAS), HOY)
    expect(justo.erroresArchivo).toEqual([])
    expect(justo.filas).toHaveLength(3000)
    expect(leerCsvMontos(archivoMontos(FILAS_MAXIMAS + 1), HOY).erroresArchivo).toEqual(['El archivo tiene 3.001 filas; el máximo es 3.000.'])
  })

  it('borde en factores: 3.000 filas se leen; 3.001 son un error de archivo', () => {
    const justo = leerCsv(archivo(FORMATO_CARGA_FACTORES, FILAS_MAXIMAS), HOY)
    expect(justo.erroresArchivo).toEqual([])
    expect(justo.filas).toHaveLength(3000)
    expect(leerCsv(archivo(FORMATO_CARGA_FACTORES, FILAS_MAXIMAS + 1), HOY).erroresArchivo).toEqual(['El archivo tiene 3.001 filas; el máximo es 3.000.'])
  })

  it('CARGA_DEMASIADO_GRANDE de la base se traduce igual en las dos cargas', () => {
    const e = { code: '22023', message: 'CARGA_DEMASIADO_GRANDE: la carga admite hasta 3.000 filas' }
    expect(traducirErrorCarga(e)).toBe('El archivo tiene más de 3.000 filas.')
  })

  it('un lote de montos rechazado por tamaño muestra el mensaje del límite en la vista previa', async () => {
    const rpc = vi.fn(() => Promise.resolve({ data: null, error: { code: '22023', message: 'CARGA_DEMASIADO_GRANDE: la carga admite hasta 3.000 filas' }, status: 400 }))
    const r = await prepararYRevisarMontos({ rpc } as never, 'c', [{ fila: '2' } as FilaMontos])
    expect(r).toMatchObject({ ok: false, codigo: 'CARGA_DEMASIADO_GRANDE', mensaje: 'El archivo tiene más de 3.000 filas.' })
  })
})
