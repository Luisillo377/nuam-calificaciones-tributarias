import { describe, expect, it } from 'vitest'
import {
  celdaFactor,
  celdaFactorActualizacion,
  escaladoATexto,
  factorChilenoATexto,
  factorFueraDeRango,
  formatearFactor,
  formatearMonto,
  montoChilenoATexto,
  sumarFactores,
  textoAEscalado,
} from './formato'

// G8 · HU-05 · formato chileno de factores (RNF-07) desde el texto exacto (RNF-02).

describe('G8 · formatearFactor y celdaFactor', () => {
  it('8 decimales con coma, desde el texto exacto', () => {
    expect(celdaFactor('0.52277431')).toBe('0,52277431')
    expect(celdaFactor('0.7')).toBe('0,70000000')
    expect(celdaFactor('1')).toBe('1,00000000')
    expect(celdaFactor('0.00000001')).toBe('0,00000001')
  })

  it('cero', () => {
    expect(celdaFactor('0')).toBe('0,00000000')
    expect(celdaFactor('0.00000000')).toBe('0,00000000')
  })

  it('nulo o vacío: la celda muestra «—» y el formateador devuelve null', () => {
    expect(celdaFactor(null)).toBe('—')
    expect(celdaFactor(undefined)).toBe('—')
    expect(celdaFactor('')).toBe('—')
    expect(formatearFactor(null)).toBeNull()
  })

  it('9 decimales: se redondean a 8 (halfExpand, D1 y Z-3)', () => {
    expect(celdaFactor('0.123456784')).toBe('0,12345678')
    expect(celdaFactor('0.123456785')).toBe('0,12345679')
    expect(celdaFactor('0.123456789')).toBe('0,12345679')
    expect(celdaFactor('0.999999995')).toBe('1,00000000')
    expect(celdaFactor('0.000000004')).toBe('0,00000000')
    expect(celdaFactor('0.000000005')).toBe('0,00000001')
    // el aviso de rango mira el valor guardado, no el redondeado
    expect(factorFueraDeRango('0.999999995')).toBe(false)
  })

  it('no pasa por punto flotante: 0,1 + 0,2 no aparece como 0,30000000000000004', () => {
    expect(celdaFactor('0.30000000')).toBe('0,30000000')
    expect(celdaFactor('0.69999999')).toBe('0,69999999')
  })

  it('un texto que no es número no se muestra como número', () => {
    expect(celdaFactor('abc')).toBe('—')
    expect(celdaFactor('1e-9')).toBe('—')
  })
})

describe('G8 · factorFueraDeRango (CHECK factor BETWEEN 0 AND 1)', () => {
  it('dentro del rango', () => {
    for (const t of ['0', '0.00000000', '0.5', '1', '1.00000000', '-0', '-0.00000000']) expect(factorFueraDeRango(t)).toBe(false)
    expect(factorFueraDeRango(null)).toBe(false)
  })

  it('negativos y mayores que 1 quedan señalados', () => {
    for (const t of ['-0.00000001', '-1', '1.00000001', '2', '10.5', 'abc']) expect(factorFueraDeRango(t)).toBe(true)
  })

  it('un negativo se formatea igual (no se esconde) para que la grilla lo señale', () => {
    expect(celdaFactor('-0.25')).toBe('-0,25000000')
  })
})

describe('G8 · celdaFactorActualizacion (NUMERIC(18,8) sin rango)', () => {
  it('8 decimales, coma decimal y punto de miles', () => {
    expect(celdaFactorActualizacion('0')).toBe('0,00000000')
    expect(celdaFactorActualizacion('1.0234')).toBe('1,02340000')
    expect(celdaFactorActualizacion('1234567890.12345678')).toBe('1.234.567.890,12345678')
    expect(celdaFactorActualizacion(null)).toBe('—')
  })
})

describe('Z-3 · la bitácora (HU-03) se ve igual que antes de HU-05', () => {
  // Copia literal del formato de bitacora/diferencias.ts en b81de11 (antes de HU-05).
  const FACTOR_ANTES = new Intl.NumberFormat('es-CL', { minimumFractionDigits: 8, maximumFractionDigits: 8, useGrouping: false })
  const MONTO_ANTES = new Intl.NumberFormat('es-CL', { minimumFractionDigits: 0, maximumFractionDigits: 8, useGrouping: 'always' })
  const factorAntes = (t: string | null) => (t == null || t === '' ? null : FACTOR_ANTES.format(t as Intl.StringNumericLiteral))
  const montoAntes = (t: string | null) => (t == null || t === '' ? null : MONTO_ANTES.format(t as Intl.StringNumericLiteral))

  // Textos con la forma que entrega la base (NUMERIC(18,8), json_numeros_exactos) y casos de borde.
  const textos = [
    null, '', '0', '0.00000000', '0.6', '0.60000000', '0.52277431', '1', '1.00000000', '1.02345678', '0.00000001',
    '0.123456789', '0.999999995', '192770580.00000000', '1234.5', '999', '9999999999.99999999', '12345678901.12345678',
    '-0.00000001', '-1234.5',
  ]

  it('factores: mismo texto que antes para cada valor', () => {
    for (const t of textos) expect(formatearFactor(t)).toBe(factorAntes(t))
  })

  it('montos: mismo texto que antes para cada valor', () => {
    for (const t of textos) expect(formatearMonto(t)).toBe(montoAntes(t))
  })
})

describe('formatearMonto (lo comparte la bitácora)', () => {
  it('separador de miles y hasta 8 decimales', () => {
    expect(formatearMonto('192770580.00000000')).toBe('192.770.580')
    expect(formatearMonto('1234.5')).toBe('1.234,5')
    expect(formatearMonto(null)).toBeNull()
  })
})

// I7 · HU-06 · montos chilenos a texto exacto, sin Number (D23 M-6)

describe('I7 · montoChilenoATexto', () => {
  const ok = (e: string, t: string | null) => expect(montoChilenoATexto(e)).toEqual({ ok: true, texto: t })
  const mal = (e: string) => expect(montoChilenoATexto(e).ok).toBe(false)

  it('miles con punto y decimales con coma (el ejemplo del HDU)', () => {
    ok('192.770.580', '192770580')
    ok('64.161.878', '64161878')
    ok('111.812.860', '111812860')
    ok('1.234,5', '1234.5')
    ok('1234,5', '1234.5')
    ok('0,25', '0.25')
  })

  it('cero, ceros a la izquierda, ceros decimales de más y espacios', () => {
    ok('0', '0')
    ok('0,00000000', '0')
    ok('007', '7')
    ok('  15  ', '15')
    ok('1,50000000', '1.5')
  })

  it('vacío = sin monto', () => {
    ok('', null)
    ok('   ', null)
    expect(montoChilenoATexto(null)).toEqual({ ok: true, texto: null })
  })

  it('el máximo de NUMERIC(18,8) sin perder un dígito (Number lo redondearía)', () => {
    ok('9.999.999.999,99999999', '9999999999.99999999')
    ok('1234567890,12345678', '1234567890.12345678')
  })

  it('rechaza letras, 9 decimales, negativos, más de 10 enteros y grupos de miles mal puestos', () => {
    for (const e of ['abc', '12a', '1e5', '0,123456789', '-5', '−5', '12.345.678.901', '12345678901', '1.23', '1.2345', '1,2,3', ',5', '1.234.5', '1 234']) mal(e)
    expect(montoChilenoATexto('0,123456789')).toEqual({ ok: false, error: 'El monto admite hasta 8 decimales.' })
    expect(montoChilenoATexto('-5')).toEqual({ ok: false, error: 'Los montos no pueden ser negativos.' })
  })

  it('no usa Number ni parseFloat', async () => {
    const fuente = (await import('./formato.ts?raw')).default
    const cuerpo = fuente.slice(fuente.indexOf('export function montoChilenoATexto'))
    expect(cuerpo).not.toMatch(/\bNumber\(|parseFloat|parseInt|\+t\b/)
  })
})

// J7 · HU-07 · factores chilenos a texto exacto de 8 decimales y suma con BigInt, sin Number (D24 F-6)

describe('J7 · factorChilenoATexto', () => {
  const ok = (e: string, t: string | null) => expect(factorChilenoATexto(e)).toEqual({ ok: true, texto: t })
  const mal = (e: string) => expect(factorChilenoATexto(e).ok).toBe(false)

  it('escenario 3: 9 decimales se redondean a 8 con halfExpand', () => {
    ok('0,123456789', '0.12345679')
    ok('0,123456784', '0.12345678')
    ok('0,123456785', '0.12345679')
    ok('0,000000005', '0.00000001')
    ok('0,000000004999', '0.00000000')
    ok('0,999999995', '1.00000000')
    ok('0,99999999499999', '0.99999999')
  })

  it('siempre 8 decimales, con coma decimal y sin ceros de más', () => {
    ok('0,52277431', '0.52277431')
    ok('0,5', '0.50000000')
    ok('1', '1.00000000')
    ok('0', '0.00000000')
    ok('00,25', '0.25000000')
    ok('  0,3  ', '0.30000000')
  })

  it('el tope es 1 después de redondear: 1,000000001 pasa y 1,00000001 no', () => {
    ok('1,000000001', '1.00000000')
    ok('1,000000004', '1.00000000')
    mal('1,000000005')
    mal('1,00000001')
    mal('2')
    expect(factorChilenoATexto('1,00000001')).toEqual({ ok: false, error: 'El factor debe estar entre 0 y 1.' })
  })

  it('vacío = sin factor', () => {
    ok('', null)
    ok('   ', null)
    expect(factorChilenoATexto(null)).toEqual({ ok: true, texto: null })
  })

  it('rechaza letras, negativos, punto decimal y miles', () => {
    for (const e of ['abc', '0,5a', '1e-8', '-0,1', '−0,1', '0.5', '0,5,1', ',5', '1.000', '0 ,5']) mal(e)
    expect(factorChilenoATexto('-0,1')).toEqual({ ok: false, error: 'Los factores no pueden ser negativos.' })
    expect(factorChilenoATexto('abc')).toEqual({ ok: false, error: 'Escribe el factor con coma decimal, por ejemplo 0,52277431.' })
  })
})

describe('J7 · suma exacta con BigInt', () => {
  it('el ejemplo del HDU suma exactamente 1,00000000 (en punto flotante daría 0,99999999…)', () => {
    const s = sumarFactores(['0.52277431', '0.17400052', '0.30322517'])
    expect(s).toBe(100_000_000n)
    expect(escaladoATexto(s)).toBe('1.00000000')
  })

  it('1,05 supera 1; los nulos valen 0; textos cortos se escalan bien', () => {
    expect(escaladoATexto(sumarFactores(['0.6', '0.2', '0.25']))).toBe('1.05000000')
    expect(sumarFactores([null, undefined, '0.00000001'])).toBe(1n)
    expect(textoAEscalado('0.5')).toBe(50_000_000n)
    expect(textoAEscalado('1')).toBe(100_000_000n)
    expect(escaladoATexto(0n)).toBe('0.00000000')
    expect(escaladoATexto(900_000_001n)).toBe('9.00000001')
  })

  it('no usa Number ni parseFloat', async () => {
    const fuente = (await import('./formato.ts?raw')).default
    const cuerpo = fuente.slice(fuente.indexOf('export type FactorConvertido'))
    expect(cuerpo).toContain('BigInt(')
    expect(cuerpo).not.toMatch(/\bNumber\(|parseFloat|parseInt|\+t\b|Math\./)
  })
})
