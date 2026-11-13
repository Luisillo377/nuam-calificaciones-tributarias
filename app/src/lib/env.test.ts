import { describe, expect, it } from 'vitest'
import { ErrorDeConfiguracion, leerEnv } from './env'

const URL_OK = 'https://abcdefghijklmnop.supabase.co'

function jwtConRol(rol: string): string {
  const b64 = (o: object) => btoa(JSON.stringify(o)).replace(/=+$/, '')
  return `${b64({ alg: 'HS256', typ: 'JWT' })}.${b64({ role: rol, iss: 'supabase' })}.firma`
}

describe('leerEnv', () => {
  it('acepta una clave publicable', () => {
    const env = leerEnv({ VITE_SUPABASE_URL: URL_OK, VITE_SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_abc' })
    expect(env).toEqual({ supabaseUrl: URL_OK, supabaseKey: 'sb_publishable_abc' })
  })

  it('acepta la clave anon legada', () => {
    const anon = jwtConRol('anon')
    expect(leerEnv({ VITE_SUPABASE_URL: URL_OK, VITE_SUPABASE_PUBLISHABLE_KEY: anon }).supabaseKey).toBe(anon)
  })

  it('normaliza la URL y quita la barra final', () => {
    const env = leerEnv({ VITE_SUPABASE_URL: `${URL_OK}/ `, VITE_SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_abc' })
    expect(env.supabaseUrl).toBe(URL_OK)
  })

  it('falla si falta la URL', () => {
    expect(() => leerEnv({ VITE_SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_abc' })).toThrow(/VITE_SUPABASE_URL/)
  })

  it('falla si falta la clave', () => {
    expect(() => leerEnv({ VITE_SUPABASE_URL: URL_OK })).toThrow(/VITE_SUPABASE_PUBLISHABLE_KEY/)
  })

  it('rechaza http sin TLS', () => {
    expect(() =>
      leerEnv({ VITE_SUPABASE_URL: 'http://abc.supabase.co', VITE_SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_abc' }),
    ).toThrow(/https/)
  })

  it('rechaza una secret key nueva', () => {
    expect(() =>
      leerEnv({ VITE_SUPABASE_URL: URL_OK, VITE_SUPABASE_PUBLISHABLE_KEY: 'sb_secret_xyz' }),
    ).toThrow(ErrorDeConfiguracion)
  })

  it('rechaza la service_role legada', () => {
    expect(() =>
      leerEnv({ VITE_SUPABASE_URL: URL_OK, VITE_SUPABASE_PUBLISHABLE_KEY: jwtConRol('service_role') }),
    ).toThrow(/service_role/)
  })
})
