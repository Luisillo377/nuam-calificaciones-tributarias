import { describe, expect, it } from 'vitest'
import { BLOQUEO_MS, formatearRestante, restanteBloqueo } from './bloqueoLogin'

describe('D13 · bloqueo del formulario tras un 429', () => {
  const ahora = 1_000_000

  it('dura 5 minutos', () => {
    expect(BLOQUEO_MS).toBe(5 * 60 * 1000)
  })

  it('calcula lo que falta del bloqueo guardado', () => {
    expect(restanteBloqueo(String(ahora + 60_000), ahora)).toBe(60_000)
  })

  it('un bloqueo vencido no bloquea', () => {
    expect(restanteBloqueo(String(ahora - 1), ahora)).toBe(0)
  })

  it('sin valor o con un valor inválido no bloquea', () => {
    expect(restanteBloqueo(null, ahora)).toBe(0)
    expect(restanteBloqueo('abc', ahora)).toBe(0)
  })

  it('un valor manipulado nunca bloquea más de 5 minutos', () => {
    expect(restanteBloqueo(String(ahora + 10 * 24 * 3600 * 1000), ahora)).toBe(BLOQUEO_MS)
  })

  it('formatea la cuenta regresiva', () => {
    expect(formatearRestante(BLOQUEO_MS)).toBe('5:00')
    expect(formatearRestante(299_001)).toBe('5:00')
    expect(formatearRestante(298_000)).toBe('4:58')
    expect(formatearRestante(5_000)).toBe('0:05')
    expect(formatearRestante(1)).toBe('0:01')
  })
})
