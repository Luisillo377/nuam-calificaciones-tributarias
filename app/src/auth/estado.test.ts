import { describe, expect, it } from 'vitest'
import { resolverEstado, rutaDeEstado, type DatosSesion, type Perfil } from './estado'

const analista: Perfil = {
  id: 'u1',
  nombre: 'María Pérez',
  correo: 'maria.perez@corredorax.cl',
  rol: 'analista',
  activo: true,
  corredora: { id: 1, razonSocial: 'Corredora X' },
  consentimientoEn: '2026-11-13T12:00:00Z',
}
const admin: Perfil = { ...analista, id: 'u4', nombre: 'Paula Díaz', rol: 'administrador', corredora: null }
const auditor: Perfil = { ...analista, id: 'u3', nombre: 'Jorge Silva', rol: 'auditor', corredora: null }

const base: DatosSesion = {
  haySesion: true,
  sesion: { estado: 'vigente' },
  perfil: analista,
  aalActual: 'aal1',
  aalSiguiente: 'aal1',
  factorTotpVerificado: null,
}

describe('resolverEstado · HU-01', () => {
  it('sin sesión → anónimo y va al login', () => {
    const e = resolverEstado({ ...base, haySesion: false })
    expect(e).toEqual({ tipo: 'anonimo' })
    expect(rutaDeEstado(e)).toBe('/login')
  })

  it('RF-01: usuario autenticado sin fila en usuarios no entra', () => {
    const e = resolverEstado({ ...base, perfil: null })
    expect(e).toEqual({ tipo: 'sin_acceso', motivo: 'sin_rol' })
    expect(rutaDeEstado(e)).toBe('/login')
  })

  it('HU-04: cuenta desactivada no entra', () => {
    expect(resolverEstado({ ...base, perfil: { ...analista, activo: false } })).toEqual({
      tipo: 'sin_acceso',
      motivo: 'inactivo',
    })
  })

  it('analista con credenciales correctas entra sin segundo factor', () => {
    const e = resolverEstado(base)
    expect(e).toEqual({ tipo: 'listo', perfil: analista, aal: 'aal1' })
    expect(rutaDeEstado(e)).toBeNull()
  })

  it('auditor entra sin segundo factor', () => {
    expect(resolverEstado({ ...base, perfil: auditor }).tipo).toBe('listo')
  })

  it('RNF-01: administrador sin factor enrolado debe enrolarlo', () => {
    const e = resolverEstado({ ...base, perfil: admin })
    expect(e).toEqual({ tipo: 'mfa_enrolar', perfil: admin })
    expect(rutaDeEstado(e)).toBe('/verificacion')
  })

  it('RNF-01: administrador con factor verificado pero en aal1 debe verificarlo', () => {
    const e = resolverEstado({ ...base, perfil: admin, aalSiguiente: 'aal2', factorTotpVerificado: 'f1' })
    expect(e).toEqual({ tipo: 'mfa_verificar', perfil: admin, factorId: 'f1' })
  })

  it('administrador en aal2 entra', () => {
    const e = resolverEstado({ ...base, perfil: admin, aalActual: 'aal2', aalSiguiente: 'aal2', factorTotpVerificado: 'f1' })
    expect(e).toEqual({ tipo: 'listo', perfil: admin, aal: 'aal2' })
  })

  it('un analista que activó un factor también debe usarlo', () => {
    const e = resolverEstado({ ...base, aalSiguiente: 'aal2', factorTotpVerificado: 'f9' })
    expect(e).toEqual({ tipo: 'mfa_verificar', perfil: analista, factorId: 'f9' })
  })

  it('sin nivel AAL informado se asume aal1 (nunca aal2 por defecto)', () => {
    expect(resolverEstado({ ...base, perfil: admin, aalActual: null }).tipo).toBe('mfa_enrolar')
  })

  it('primer ingreso: sin consentimiento va a la pantalla 04', () => {
    const e = resolverEstado({ ...base, perfil: { ...analista, consentimientoEn: null } })
    expect(e.tipo).toBe('consentimiento')
    expect(rutaDeEstado(e)).toBe('/consentimiento')
  })

  it('el administrador sin consentimiento primero pasa el segundo factor', () => {
    const sinConsentir = { ...admin, consentimientoEn: null }
    expect(resolverEstado({ ...base, perfil: sinConsentir }).tipo).toBe('mfa_enrolar')
    expect(
      resolverEstado({ ...base, perfil: sinConsentir, aalActual: 'aal2', aalSiguiente: 'aal2', factorTotpVerificado: 'f1' }).tipo,
    ).toBe('consentimiento')
  })

  it('D12: con otra sesión abierta no entra y se informa dónde', () => {
    const e = resolverEstado({ ...base, sesion: { estado: 'otra_sesion', navegador: 'Chrome en Windows', desde: '2026-11-13T13:15:00Z' } })
    expect(e).toEqual({
      tipo: 'sin_acceso',
      motivo: 'otra_sesion',
      otraSesion: { navegador: 'Chrome en Windows', desde: '2026-11-13T13:15:00Z' },
    })
    expect(rutaDeEstado(e)).toBe('/login')
  })

  it('D12: sesión inactiva 30 minutos no entra', () => {
    expect(resolverEstado({ ...base, sesion: { estado: 'inactiva' } })).toEqual({ tipo: 'sin_acceso', motivo: 'inactividad' })
  })

  it('RF-02: sesión revocada no entra aunque el perfil exista', () => {
    expect(resolverEstado({ ...base, sesion: { estado: 'sin_sesion' } })).toEqual({ tipo: 'sin_acceso', motivo: 'revocada' })
  })

  it('D12 se revisa antes que el rol y el segundo factor', () => {
    expect(resolverEstado({ ...base, perfil: admin, sesion: { estado: 'inactiva' } }).tipo).toBe('sin_acceso')
  })

  it('la desactivación se revisa antes que el segundo factor', () => {
    expect(resolverEstado({ ...base, perfil: { ...admin, activo: false } }).tipo).toBe('sin_acceso')
  })
})
