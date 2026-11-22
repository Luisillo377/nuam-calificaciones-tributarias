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

  it('9 decimales: se muestran 8, truncados, sin redondear ni recalcular', () => {
    expect(celdaFactor('0.123456789')).toBe('0,12345678')
    expect(celdaFactor('0.999999999')).toBe('0,99999999')
    expect(celdaFactor('0.000000009')).toBe('0,00000000')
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

describe('formatearMonto (lo comparte la bitácora)', () => {
  it('separador de miles y hasta 8 decimales', () => {
    expect(formatearMonto('192770580.00000000')).toBe('192.770.580')
    expect(formatearMonto('1234.5')).toBe('1.234,5')
    expect(formatearMonto(null)).toBeNull()
  })
})
