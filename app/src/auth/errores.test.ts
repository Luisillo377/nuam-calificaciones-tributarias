import { describe, expect, it } from 'vitest'
import { MENSAJES, mensajeAuth } from './errores'

describe('mensajeAuth', () => {
  it('credenciales incorrectas: mensaje genérico, sin decir qué campo falló', () => {
    const m = mensajeAuth({ code: 'invalid_credentials', status: 400, message: 'Invalid login credentials' })
    expect(m).toBe(MENSAJES.credenciales)
    expect(m).not.toMatch(/no existe|correo no|contraseña no/i)
  })

  it('un correo inexistente recibe el mismo mensaje que una contraseña mala', () => {
    expect(mensajeAuth({ code: 'user_not_found' })).toBe(mensajeAuth({ code: 'invalid_credentials' }))
  })

  it('HU-01 esc. 2: superar el límite de intentos bloquea por un tiempo', () => {
    expect(mensajeAuth({ code: 'over_request_rate_limit', status: 429 })).toBe(MENSAJES.bloqueado)
    expect(mensajeAuth({ status: 429 })).toBe(MENSAJES.bloqueado)
  })

  it('con el formulario bloqueado, el aviso da la hora exacta sin repetir la idea', () => {
    const m = MENSAJES.bloqueadoHasta('23:03')
    expect(m).toMatch(/por seguridad/i)
    expect(m).toMatch(/a las 23:03\.$/)
    expect(m).not.toMatch(/espera unos minutos/i)
  })

  it('el aviso de bloqueo dice que es por seguridad y cuánto esperar', () => {
    expect(MENSAJES.bloqueado).toMatch(/por seguridad/i)
    expect(MENSAJES.bloqueado).toMatch(/bloqueamos/i)
    expect(MENSAJES.bloqueado).toMatch(/espera unos minutos/i)
  })

  it('cuenta bloqueada en Auth', () => {
    expect(mensajeAuth({ code: 'user_banned' })).toBe(MENSAJES.desactivada)
  })

  it('contraseña que ya no cumple la política', () => {
    expect(mensajeAuth({ code: 'weak_password' })).toBe(MENSAJES.claveDebil)
  })

  it('código TOTP incorrecto o expirado', () => {
    expect(mensajeAuth({ code: 'mfa_verification_failed' })).toBe(MENSAJES.codigoInvalido)
    expect(mensajeAuth({ code: 'mfa_challenge_expired' })).toBe(MENSAJES.codigoExpirado)
  })

  it('sin conexión', () => {
    expect(mensajeAuth({ name: 'AuthRetryableFetchError', status: 0 })).toBe(MENSAJES.sinConexion)
  })

  it('error desconocido o nulo → mensaje genérico', () => {
    expect(mensajeAuth({ code: 'algo_raro', status: 500 })).toBe(MENSAJES.generico)
    expect(mensajeAuth(null)).toBe(MENSAJES.generico)
  })
})
