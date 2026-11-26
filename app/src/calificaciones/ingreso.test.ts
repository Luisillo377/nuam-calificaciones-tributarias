import { describe, expect, it, vi } from 'vitest'
import {
  cabeceraParaBase,
  cabeceraPorDefecto,
  calcular,
  construirFactores,
  construirMontos,
  factorAlSalir,
  factoresParaCorregir,
  fechaValida,
  firmaFormulario,
  grabar,
  grabarPorFactores,
  motivoNoGrabarFactores,
  puedeGrabar,
  puedeGrabarEnPestana,
  puedeGrabarFactores,
  secuenciaAutomatica,
  traducirError,
  validarCabecera,
  type CabeceraIngreso,
  type EstadoInstrumento,
} from './ingreso'

// I8 · HU-06 · ingreso.ts: traducción de errores, estado de Grabar y validación de la cabecera (D23).

const HOY = new Date(2026, 10, 23)
const BASE: CabeceraIngreso = {
  mercado: 'AC',
  ejercicio: '2025',
  instrumento: 'PRUEBAHU06',
  fechaPago: '02-01-2025',
  secuencia: '',
  descripcion: 'DIVIDENDO DE PRUEBA',
  isfut: false,
  factorActualizacion: '',
}
const NUEVO: EstadoInstrumento = { tipo: 'nuevo' }
const INSCRITO: EstadoInstrumento = { tipo: 'inscrito', mercado: 'AC' }

describe('I8 · traducirError: cada código de D23 M-3 a un mensaje que dice qué corregir', () => {
  const t = (message: string, code = '22023') => traducirError({ code, message })

  it('cabecera, campo por campo', () => {
    const casos: [string, string][] = [
      ['mercado', 'mercado'],
      ['ejercicio', 'ejercicio'],
      ['instrumento', 'instrumento'],
      ['fecha_pago', 'fechaPago'],
      ['secuencia_evento', 'secuencia'],
      ['descripcion', 'descripcion'],
      ['isfut', 'isfut'],
      ['factor_actualizacion', 'factorActualizacion'],
    ]
    for (const [base, campo] of casos) {
      const e = t(`CABECERA_INCOMPLETA:${base}: texto de la base`)
      expect(e.destino).toEqual({ tipo: 'cabecera', campo })
      expect(e.mensaje).not.toMatch(/CABECERA|_/)
    }
  })

  it('mercado, instrumento de otro mercado y duplicada', () => {
    expect(t('MERCADO_SIN_CALCULO: el mercado ZZ…')).toMatchObject({ destino: { tipo: 'cabecera', campo: 'mercado' }, mensaje: 'Este mercado no admite el ingreso por montos.' })
    expect(t('INSTRUMENTO_OTRO_MERCADO: …')).toMatchObject({ destino: { tipo: 'cabecera', campo: 'instrumento' } })
    expect(t('CALIFICACION_DUPLICADA: …').mensaje).toBe('Ya existe una calificación con ese ejercicio, instrumento, fecha de pago y secuencia.')
  })

  it('montos: columna inválida, negativa, en cero y factor > 1 (adenda de D23)', () => {
    expect(t('MONTO_INVALIDO:25: …')).toMatchObject({ destino: { tipo: 'monto', columna: 25 } })
    expect(t('MONTO_INVALIDO:x: …')).toMatchObject({ destino: { tipo: 'general' }, mensaje: 'Los montos solo van en las columnas 8 a 37.' })
    expect(t('MONTO_NEGATIVO: los montos no pueden ser negativos (columna 9)', '22003')).toMatchObject({ destino: { tipo: 'monto', columna: 9 } })
    expect(t('MONTOS_EN_CERO: …', '22012').mensaje).toBe('Los montos de las columnas 8 a 19 suman cero: no es posible calcular los factores.')
    expect(t('FACTOR_FUERA_DE_RANGO:25: …')).toMatchObject({
      destino: { tipo: 'monto', columna: 25 },
      mensaje: 'El monto de la columna 25 supera la suma de las columnas 8 a 19.',
    })
  })

  it('SOLO_ANALISTA (adenda de D23), red y error sin código conocido, sin detalle técnico', () => {
    expect(t('SOLO_ANALISTA: …', '42501').mensaje).toBe('Solo un analista de corredora puede ingresar calificaciones.')
    expect(traducirError({ code: '', message: 'TypeError: fetch failed' }, 0).mensaje).toMatch(/conectar/)
    const raro = traducirError({ code: 'XX000', message: 'internal error at line 42' }, 500)
    expect(raro.mensaje).not.toMatch(/XX000|line 42/)
  })
})

describe('I8 · estado de Grabar (D23 M-5)', () => {
  const montos = { 8: '192.770.580', 9: '64.161.878', 11: '111.812.860' }

  it('deshabilitado hasta un Calcular exitoso', () => {
    const f = firmaFormulario(BASE, montos)
    expect(puedeGrabar(null, f, true)).toBe(false)
    expect(puedeGrabar(f, f, true)).toBe(true)
  })

  it('cualquier cambio en la cabecera o en un monto lo vuelve a deshabilitar', () => {
    const calculada = firmaFormulario(BASE, montos)
    expect(puedeGrabar(calculada, firmaFormulario({ ...BASE, descripcion: 'OTRA' }, montos), true)).toBe(false)
    expect(puedeGrabar(calculada, firmaFormulario({ ...BASE, isfut: true }, montos), true)).toBe(false)
    expect(puedeGrabar(calculada, firmaFormulario(BASE, { ...montos, 25: '1' }), true)).toBe(false)
    expect(puedeGrabar(calculada, firmaFormulario(BASE, { ...montos, 8: '192.770.581' }), true)).toBe(false)
    // espacios de más no cuentan como cambio
    expect(puedeGrabar(calculada, firmaFormulario(BASE, { ...montos, 8: ' 192.770.580 ' }), true)).toBe(true)
  })

  it('con errores en la cabecera no se graba aunque se haya calculado', () => {
    const f = firmaFormulario(BASE, montos)
    expect(puedeGrabar(f, f, false)).toBe(false)
  })
})

describe('I8 · validación en vivo de la cabecera', () => {
  it('la cabecera por defecto: AC, año actual − 1 y nada más', () => {
    expect(cabeceraPorDefecto(HOY)).toMatchObject({ mercado: 'AC', ejercicio: '2025', instrumento: '', isfut: false })
  })

  it('una cabecera completa con instrumento nuevo no tiene errores (la secuencia la pone la base)', () => {
    expect(validarCabecera(BASE, NUEVO, HOY)).toEqual({})
    expect(secuenciaAutomatica(NUEVO)).toBe(true)
    expect(secuenciaAutomatica({ tipo: 'no_inscrito', mercado: 'AC' })).toBe(true)
    expect(secuenciaAutomatica(INSCRITO)).toBe(false)
  })

  it('indica el campo faltante', () => {
    const vacia = { ...cabeceraPorDefecto(HOY), mercado: '', ejercicio: '' }
    expect(Object.keys(validarCabecera(vacia, NUEVO, HOY)).sort()).toEqual(['descripcion', 'ejercicio', 'fechaPago', 'instrumento', 'mercado'])
    expect(validarCabecera({ ...BASE, instrumento: '' }, NUEVO, HOY).instrumento).toBe('Indica el instrumento.')
  })

  it('valores inválidos', () => {
    expect(validarCabecera({ ...BASE, ejercicio: '1999' }, NUEVO, HOY).ejercicio).toBeTruthy()
    expect(validarCabecera({ ...BASE, ejercicio: '2027' }, NUEVO, HOY).ejercicio).toBeTruthy()
    expect(validarCabecera({ ...BASE, instrumento: 'AB-C' }, NUEVO, HOY).instrumento).toBeTruthy()
    expect(validarCabecera({ ...BASE, fechaPago: '31-02-2025' }, NUEVO, HOY).fechaPago).toBeTruthy()
    expect(validarCabecera({ ...BASE, fechaPago: '2025-01-02' }, NUEVO, HOY).fechaPago).toBeTruthy()
    expect(validarCabecera({ ...BASE, descripcion: 'x'.repeat(201) }, NUEVO, HOY).descripcion).toBeTruthy()
    expect(validarCabecera({ ...BASE, factorActualizacion: '-1' }, NUEVO, HOY).factorActualizacion).toBeTruthy()
    expect(validarCabecera({ ...BASE, factorActualizacion: '1,02345678' }, NUEVO, HOY).factorActualizacion).toBeUndefined()
  })

  it('instrumento inscrito: exige la secuencia (entero > 0) y el mismo mercado', () => {
    expect(validarCabecera(BASE, INSCRITO, HOY).secuencia).toBe('Indica la secuencia del evento.')
    expect(validarCabecera({ ...BASE, secuencia: '0' }, INSCRITO, HOY).secuencia).toBeTruthy()
    expect(validarCabecera({ ...BASE, secuencia: '133947' }, INSCRITO, HOY).secuencia).toBeUndefined()
    expect(validarCabecera({ ...BASE, secuencia: '1' }, { tipo: 'inscrito', mercado: 'CF' }, HOY).instrumento).toMatch(/mercado CF/)
  })

  it('fechas: bisiestos y días que no existen', () => {
    expect(fechaValida('29-02-2024')).toBe(true)
    expect(fechaValida('29-02-2025')).toBe(false)
    expect(fechaValida('31-04-2025')).toBe(false)
    expect(fechaValida('00-01-2025')).toBe(false)
  })
})

describe('I8 · montos y cabecera hacia la base', () => {
  it('construirMontos: texto exacto, solo las columnas escritas, y errores por columna', () => {
    const r = construirMontos({ 8: '192.770.580', 9: '64.161.878', 10: '', 11: '111.812.860', 25: 'abc' })
    expect(r.montos).toEqual({ 8: '192770580', 9: '64161878', 11: '111812860' })
    expect(Object.keys(r.errores)).toEqual(['25'])
  })

  it('cabeceraParaBase: mayúsculas, sin secuencia para no inscritos y con secuencia para inscritos', () => {
    expect(cabeceraParaBase({ ...BASE, instrumento: ' pruebahu06 ', secuencia: '99' }, NUEVO)).toEqual({
      mercado: 'AC', ejercicio: '2025', instrumento: 'PRUEBAHU06', fecha_pago: '02-01-2025', descripcion: 'DIVIDENDO DE PRUEBA', isfut: false,
    })
    expect(cabeceraParaBase({ ...BASE, secuencia: '133947', factorActualizacion: '1,5' }, INSCRITO)).toMatchObject({
      secuencia_evento: '133947', factor_actualizacion: '1.5',
    })
  })
})

describe('I8 · llamadas a la base (cliente simulado)', () => {
  it('calcular pide los factores como texto exacto (::text) a calcular_factores', async () => {
    const select = vi.fn(() => Promise.resolve({ data: [{ columna: 8, monto: '192770580.00000000', factor: '0.52277431' }], error: null, status: 200 }))
    const rpc = vi.fn(() => ({ select }))
    const r = await calcular({ rpc } as never, { 8: '192770580' })
    expect(rpc).toHaveBeenCalledWith('calcular_factores', { p_montos: { 8: '192770580' } })
    expect(select).toHaveBeenCalledWith('columna, monto::text, factor::text')
    expect(r).toEqual({ ok: true, factores: [{ columna: 8, monto: '192770580.00000000', factor: '0.52277431' }] })
  })

  it('calcular con montos en cero devuelve el mensaje y no factores', async () => {
    const rpc = vi.fn(() => ({ select: () => Promise.resolve({ data: null, error: { code: '22012', message: 'MONTOS_EN_CERO: …' }, status: 400 }) }))
    const r = await calcular({ rpc } as never, { 8: '0' })
    expect(r.ok).toBe(false)
  })

  it('grabar llama a ingresar_por_montos y lee la secuencia que asignó la base', async () => {
    const rpc = vi.fn(() => Promise.resolve({ data: 4321, error: null, status: 200 }))
    const single = vi.fn(() => Promise.resolve({ data: { secuencia_evento: '100000900' }, error: null }))
    const from = vi.fn(() => ({ select: () => ({ eq: () => ({ single }) }) }))
    const r = await grabar({ rpc, from } as never, { instrumento: 'PRUEBAHU06' }, { 8: '1' })
    expect(rpc).toHaveBeenCalledWith('ingresar_por_montos', { p_cabecera: { instrumento: 'PRUEBAHU06' }, p_montos: { 8: '1' } })
    expect(r).toEqual({ ok: true, id: 4321, secuencia: '100000900' })
  })
})

// J8 · HU-07 · ingreso.ts: códigos nuevos, Grabar en la pestaña Factores, «Corregir factores» (D24 F-4 y F-5).

describe('J8 · traducirError: los códigos de D24 F-4, separados en el primer «: »', () => {
  const t = (message: string, code = '22023') => traducirError({ code, message })

  it('FACTOR_INVALIDO apunta a su columna; una columna inexistente es general', () => {
    expect(t('FACTOR_INVALIDO:25: entre 0 y 1, con hasta 8 decimales')).toEqual({
      codigo: 'FACTOR_INVALIDO',
      destino: { tipo: 'factor', columna: 25 },
      mensaje: 'El factor de la columna 25 debe estar entre 0 y 1, con hasta 8 decimales.',
    })
    expect(t('FACTOR_INVALIDO:38: la columna no existe (8 a 37)')).toMatchObject({ destino: { tipo: 'general' }, mensaje: 'Los factores solo van en las columnas 8 a 37.' })
    expect(t('FACTOR_INVALIDO:08: la columna no existe (8 a 37)').destino).toEqual({ tipo: 'general' })
    expect(t('FACTOR_INVALIDO:factores: se espera un objeto').destino).toEqual({ tipo: 'general' })
  })

  it('SUMA_FACTORES_EXCEDE: la suma completa (no se corta en el punto) y el mensaje dice cuánto suma', () => {
    expect(t('SUMA_FACTORES_EXCEDE:1.05000000: la suma de los factores 8 a 16 supera 1')).toEqual({
      codigo: 'SUMA_FACTORES_EXCEDE',
      destino: { tipo: 'suma' },
      mensaje: 'La suma de los factores 8 a 16 es 1,05000000 y no puede superar 1.',
    })
  })

  it('FACTORES_EN_CERO y CABECERA_INCOMPLETA:mercado (adenda de D24, Z-3)', () => {
    expect(t('FACTORES_EN_CERO: todos los factores están en cero').mensaje).toBe('Todos los factores están en cero: ingresa al menos uno.')
    expect(t('CABECERA_INCOMPLETA:mercado: el mercado QQ no existe').destino).toEqual({ tipo: 'cabecera', campo: 'mercado' })
  })

  it('los códigos de la HU-06 siguen igual con el corte en «: »', () => {
    expect(t('MONTO_INVALIDO:25: hasta 10 dígitos').destino).toEqual({ tipo: 'monto', columna: 25 })
    expect(t('MONTO_NEGATIVO: los montos no pueden ser negativos (columna 9)', '22003').destino).toEqual({ tipo: 'monto', columna: 9 })
    expect(t('CALIFICACION_DUPLICADA: ya existe esa calificación').codigo).toBe('CALIFICACION_DUPLICADA')
    // Sin «: » no hay detalle que cortar; un mensaje técnico no es un código
    expect(t('SOLO_ANALISTA', '42501').codigo).toBe('SOLO_ANALISTA')
    expect(traducirError({ code: 'XX000', message: 'internal error: at line 42' }, 500).codigo).toBe('')
  })
})

describe('J8 · Grabar en la pestaña Factores (D24 F-5)', () => {
  const HDU = { 8: '0,52277431', 9: '0,17400052', 11: '0,30322517' }

  it('construirFactores: texto exacto, suma 8 a 16 con BigInt y errores por columna', () => {
    const e = construirFactores({ ...HDU, 20: '0,5', 21: 'abc' })
    expect(e.factores).toEqual({ 8: '0.52277431', 9: '0.17400052', 11: '0.30322517', 20: '0.50000000' })
    expect(e.sumaTexto).toBe('1.00000000')
    expect(e.excede).toBe(false)
    expect(Object.keys(e.errores)).toEqual(['21'])
  })

  it('suma 1,00000000 con la cabecera válida: se puede grabar', () => {
    const e = construirFactores(HDU)
    expect(puedeGrabarFactores(true, e)).toBe(true)
    expect(motivoNoGrabarFactores(true, e)).toBeNull()
  })

  it('suma > 1 (escenario 2): no se graba; la columna 17 en adelante no cuenta en la suma', () => {
    const e = construirFactores({ 8: '0,6', 9: '0,2', 11: '0,25' })
    expect(e.sumaTexto).toBe('1.05000000')
    expect(e.excede).toBe(true)
    expect(puedeGrabarFactores(true, e)).toBe(false)
    expect(motivoNoGrabarFactores(true, e)).toMatch(/supera 1/)
    expect(puedeGrabarFactores(true, construirFactores({ 8: '1', 17: '1', 37: '1' }))).toBe(true)
  })

  it('todo en cero, factor inválido o cabecera inválida: no se graba', () => {
    const cero = construirFactores({ 8: '0', 9: '0,00000000' })
    expect(cero.todosCero).toBe(true)
    expect(puedeGrabarFactores(true, cero)).toBe(false)
    expect(puedeGrabarFactores(true, construirFactores({}))).toBe(false)
    expect(motivoNoGrabarFactores(true, cero)).toMatch(/al menos un factor/)
    const invalido = construirFactores({ ...HDU, 12: '1,5' })
    expect(puedeGrabarFactores(true, invalido)).toBe(false)
    expect(motivoNoGrabarFactores(true, invalido)).toMatch(/Corrige/)
    expect(puedeGrabarFactores(false, construirFactores(HDU))).toBe(false)
    expect(motivoNoGrabarFactores(false, construirFactores(HDU))).toMatch(/cabecera/)
  })

  it('al salir del campo se muestra el valor redondeado (escenario 3); uno inválido queda como está', () => {
    expect(factorAlSalir('0,123456789')).toBe('0,12345679')
    expect(factorAlSalir('0,5')).toBe('0,50000000')
    expect(factorAlSalir('abc')).toBe('abc')
  })

  it('«Corregir factores» copia los 30 calculados en formato chileno', () => {
    const calculados = Array.from({ length: 30 }, (_, i) => ({
      columna: i + 8,
      monto: '0.00000000',
      factor: i === 0 ? '0.52277431' : '0.00000000',
    }))
    const copia = factoresParaCorregir(calculados)
    expect(Object.keys(copia)).toHaveLength(30)
    expect(copia[8]).toBe('0,52277431')
    expect(copia[37]).toBe('0,00000000')
    expect(construirFactores(copia).factores[8]).toBe('0.52277431')
  })

  it('Grabar sigue a la pestaña activa', () => {
    expect(puedeGrabarEnPestana('montos', true, false)).toBe(true)
    expect(puedeGrabarEnPestana('montos', false, true)).toBe(false)
    expect(puedeGrabarEnPestana('factores', false, true)).toBe(true)
    expect(puedeGrabarEnPestana('factores', true, false)).toBe(false)
  })

  it('grabarPorFactores llama a ingresar_por_factores y lee la secuencia que asignó la base', async () => {
    const rpc = vi.fn(() => Promise.resolve({ data: 77, error: null, status: 200 }))
    const single = vi.fn(() => Promise.resolve({ data: { secuencia_evento: '100000950' }, error: null }))
    const from = vi.fn(() => ({ select: () => ({ eq: () => ({ single }) }) }))
    const r = await grabarPorFactores({ rpc, from } as never, { instrumento: 'PRUEBAHU07' }, { 8: '1.00000000' })
    expect(rpc).toHaveBeenCalledWith('ingresar_por_factores', { p_cabecera: { instrumento: 'PRUEBAHU07' }, p_factores: { 8: '1.00000000' } })
    expect(r).toEqual({ ok: true, id: 77, secuencia: '100000950' })
  })

  it('grabarPorFactores traduce el rechazo de la suma', async () => {
    const rpc = vi.fn(() =>
      Promise.resolve({ data: null, error: { code: '22023', message: 'SUMA_FACTORES_EXCEDE:1.05000000: la suma supera 1' }, status: 400 }),
    )
    const r = await grabarPorFactores({ rpc } as never, {}, { 8: '0.6', 9: '0.45' })
    expect(r).toMatchObject({ ok: false, error: { destino: { tipo: 'suma' } } })
  })

  it('la página no calcula ni suma con Number (lo hace construirFactores con BigInt)', async () => {
    const pagina = (await import('../paginas/IngresoCalificacionPage.tsx?raw')).default
    expect(pagina).toContain('construirFactores(')
    expect(pagina).not.toMatch(/\bNumber\(|parseFloat/)
  })
})
