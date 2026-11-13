import { describe, expect, it } from 'vitest'
import { descripcionPerfil, navPorRol, puedeVer } from './navegacion'

const rutas = (rol: Parameters<typeof navPorRol>[0]) => navPorRol(rol).map((i) => i.ruta)

describe('menú por rol · HU-01 / RF-01', () => {
  it('el analista no ve las opciones de administración ni la bitácora', () => {
    expect(rutas('analista')).toEqual(['/calificaciones'])
    expect(puedeVer('analista', '/usuarios')).toBe(false)
    expect(puedeVer('analista', '/bitacora')).toBe(false)
  })

  it('el auditor ve calificaciones y bitácora, no usuarios', () => {
    expect(rutas('auditor')).toEqual(['/calificaciones', '/bitacora'])
    expect(puedeVer('auditor', '/usuarios')).toBe(false)
  })

  it('el administrador ve todo', () => {
    expect(rutas('administrador')).toEqual(['/calificaciones', '/bitacora', '/usuarios'])
  })

  it('las subrutas heredan el permiso, pero no los prefijos parecidos', () => {
    expect(puedeVer('administrador', '/usuarios/123')).toBe(true)
    expect(puedeVer('auditor', '/bitacora-x')).toBe(false)
  })

  it('describe el perfil sin inferir género', () => {
    expect(descripcionPerfil({ rol: 'analista', corredora: { id: 1, razonSocial: 'Corredora X' } })).toBe(
      'Análisis tributario · Corredora X',
    )
    expect(descripcionPerfil({ rol: 'administrador', corredora: null })).toBe('Administración · Bolsa (nuam)')
    expect(descripcionPerfil({ rol: 'auditor', corredora: null })).toBe('Auditoría · Cumplimiento')
  })
})
