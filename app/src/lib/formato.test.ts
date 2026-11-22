import { describe, expect, it } from 'vitest'
import { celdaFactor, celdaFactorActualizacion, factorFueraDeRango, formatearFactor, formatearMonto } from './formato'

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
