import { describe, expect, it } from 'vitest'
import {
  INACTIVIDAD_MS,
  LATIDO_MS,
  debeCerrarPorInactividad,
  debeEnviarLatido,
  describirNavegador,
  leerResultadoSesion,
  mensajeOtraSesion,
} from './sesionUnica'

describe('D12 · sesión única e inactividad', () => {
  it('el límite es de 30 minutos (igual que limite_inactividad() en la base)', () => {
    expect(INACTIVIDAD_MS).toBe(30 * 60 * 1000)
  })

  it('cierra exactamente a los 30 minutos sin actividad, no antes', () => {
    const t0 = 1_000_000
    expect(debeCerrarPorInactividad(t0, t0 + INACTIVIDAD_MS - 1)).toBe(false)
    expect(debeCerrarPorInactividad(t0, t0 + INACTIVIDAD_MS)).toBe(true)
  })

  it('informa actividad a la base como máximo una vez por minuto', () => {
    expect(debeEnviarLatido(0, LATIDO_MS - 1)).toBe(false)
    expect(debeEnviarLatido(0, LATIDO_MS)).toBe(true)
  })

  it('interpreta las respuestas de registrar_actividad', () => {
    expect(leerResultadoSesion({ estado: 'vigente' })).toEqual({ estado: 'vigente' })
    expect(leerResultadoSesion({ estado: 'inactiva' })).toEqual({ estado: 'inactiva' })
    expect(leerResultadoSesion({ estado: 'otra_sesion', desde: '2026-11-13T13:15:00Z', navegador: 'Chrome en Windows' })).toEqual({
      estado: 'otra_sesion',
      desde: '2026-11-13T13:15:00Z',
      navegador: 'Chrome en Windows',
    })
  })

  it('una respuesta desconocida o vacía nunca se interpreta como vigente', () => {
    expect(leerResultadoSesion(null).estado).toBe('sin_sesion')
    expect(leerResultadoSesion('vigente').estado).toBe('sin_sesion')
    expect(leerResultadoSesion({ estado: 'otra cosa' }).estado).toBe('sin_sesion')
    expect(leerResultadoSesion({ estado: 'otra_sesion', navegador: '  ' })).toEqual({ estado: 'otra_sesion', desde: null, navegador: null })
  })

  it('describe el navegador para el aviso', () => {
    const chromeWin = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/157.0.0.0 Safari/537.36'
    const edgeWin = `${chromeWin} Edg/157.0.0.0`
    const safariIphone =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 19_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/19.0 Mobile/15E148 Safari/604.1'
    const firefoxLinux = 'Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0'
    expect(describirNavegador(chromeWin)).toBe('Chrome en Windows')
    expect(describirNavegador(edgeWin)).toBe('Edge en Windows')
    expect(describirNavegador(safariIphone)).toBe('Safari en iPhone')
    expect(describirNavegador(firefoxLinux)).toBe('Firefox en Linux')
    expect(describirNavegador('')).toBe('otro navegador')
  })

  it('el aviso de otra sesión dice dónde y cómo resolverlo', () => {
    const m = mensajeOtraSesion('Chrome en Windows', '2026-11-13T13:15:00Z')
    expect(m).toMatch(/en Chrome en Windows desde las \d{2}:\d{2}/)
    expect(m).toMatch(/una sesión a la vez/)
    expect(m).toMatch(/30 minutos sin actividad/)
    expect(mensajeOtraSesion(null, null)).toMatch(/en otro navegador\./)
  })

  it('la hora va en 24 horas y sin doble punto (hallazgo de la prueba manual)', () => {
    const m = mensajeOtraSesion('Chrome en Windows', '2026-11-13T22:44:00Z')
    expect(m).not.toMatch(/p\.\s?m\.|a\.\s?m\./i)
    expect(m).not.toMatch(/\.\./)
    expect(m).toMatch(/desde las ([01]\d|2[0-3]):[0-5]\d\./)
  })
})

describe('D12 · varias pestañas del mismo navegador', () => {
  it('usa la actividad más reciente entre pestañas', async () => {
    const { actividadMasReciente } = await import('./sesionUnica')
    expect(actividadMasReciente(1000, '5000')).toBe(5000)
    expect(actividadMasReciente(9000, '5000')).toBe(9000)
  })

  it('ignora valores guardados inválidos', async () => {
    const { actividadMasReciente } = await import('./sesionUnica')
    expect(actividadMasReciente(1000, null)).toBe(1000)
    expect(actividadMasReciente(1000, 'abc')).toBe(1000)
  })
})
