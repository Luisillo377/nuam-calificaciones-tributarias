import { describe, expect, it } from 'vitest'
import {
  correoNormalizado,
  digitoVerificador,
  normalizarRut,
  rutCanonico,
  validarCuenta,
} from '../../../supabase/functions/_shared/cuentas.ts'
import { errorContrasena, revisarContrasena } from './contrasena'

// A9 · Validación en el cliente (y en la Edge Function, que usa el mismo módulo)

describe('A9 RUT (módulo 11)', () => {
  it('calcula el dígito verificador, incluidos 0 y K', () => {
    expect(digitoVerificador('12456789')).toBe('0')
    expect(digitoVerificador('15234567')).toBe('4')
    expect(digitoVerificador('10000013')).toBe('K')
    expect(digitoVerificador('5000001')).toBe('K')
  })

  it('acepta puntos y guion, sin puntos, sin guion, espacios y k minúscula; devuelve la forma canónica', () => {
    expect(rutCanonico('12.456.789-0')).toBe('12.456.789-0')
    expect(rutCanonico('12456789-0')).toBe('12.456.789-0')
    expect(rutCanonico('124567890')).toBe('12.456.789-0')
    expect(rutCanonico(' 10.000.013-k ')).toBe('10.000.013-K')
    expect(rutCanonico('5000001K')).toBe('5.000.001-K')
  })

  it('los RUT corregidos por la adenda de D19 son válidos y los viejos no', () => {
    for (const r of ['15.234.567-4', '16.345.678-8', '13.567.890-2', '76.000.001-9', '76.000.002-7']) {
      expect(rutCanonico(r)).toBe(r)
    }
    for (const r of ['15.234.567-8', '16.345.678-9', '13.567.890-1', '76.000.001-1', '76.000.002-2']) {
      expect(rutCanonico(r)).toBeNull()
    }
  })

  it('acepta RUT menores de 1.000.000 (revisión del Tech Lead)', () => {
    expect(digitoVerificador('999999')).toBe('K')
    expect(digitoVerificador('1000000')).toBe('9')
    expect(rutCanonico('999.999-K')).toBe('999.999-K')
    expect(rutCanonico('999999k')).toBe('999.999-K')
    expect(rutCanonico('1.000.000-9')).toBe('1.000.000-9')
    expect(rutCanonico('1.000.000-8')).toBeNull()
  })

  it('rechaza formatos que no son RUT', () => {
    for (const r of ['', '12.456.789', '01.456.789-0', '123-4', '1.000.000.000-0', '12.456.789-X', 'abc']) {
      expect(normalizarRut(r)).toBeNull()
    }
  })

  it('un cuerpo de 9 dígitos tiene forma de RUT pero no cabe en la columna varchar(12)', () => {
    expect(rutCanonico('100.000.000-7')).toBe('100.000.000-7')
    expect(validarCuenta({ nombre: 'X', rut: '100.000.000-7', correo: 'x@x.cl', rol: 'auditor', corredor_id: null })).toMatchObject({
      ok: false,
      errores: { rut: 'El RUT es demasiado largo: revisa los dígitos.' },
    })
  })
})

describe('A9 correo', () => {
  it('normaliza a minúsculas y sin espacios', () => {
    expect(correoNormalizado('  Camila.Rojas@CorredoraX.cl ')).toBe('camila.rojas@corredorax.cl')
  })
  it('rechaza correos sin dominio, con espacios o demasiado largos', () => {
    for (const c of ['', 'camila', 'camila@', 'camila@corredorax', 'cami la@x.cl', '@x.cl', 'a@b..cl']) {
      expect(correoNormalizado(c)).toBeNull()
    }
    // varchar(120): «@nuam.cl» son 8 caracteres
    expect(correoNormalizado(`${'a'.repeat(113)}@nuam.cl`)).toBeNull()
    expect(correoNormalizado(`${'a'.repeat(112)}@nuam.cl`)).not.toBeNull()
  })
})

describe('A9 cuenta completa (lo que valida la Edge Function)', () => {
  const camila = { nombre: ' Camila   Rojas ', rut: '9000008k', correo: 'Camila.Rojas@CorredoraX.cl', rol: 'analista', corredor_id: 9 }

  it('normaliza nombre, RUT y correo', () => {
    expect(validarCuenta(camila)).toEqual({
      ok: true,
      datos: { nombre: 'Camila Rojas', rut: '9.000.008-K', correo: 'camila.rojas@corredorax.cl', rol: 'analista', corredor_id: 9 },
    })
  })

  it('un analista sin corredora no es válido; auditor y administrador no llevan corredora', () => {
    expect(validarCuenta({ ...camila, corredor_id: null })).toMatchObject({ ok: false, errores: { corredor_id: expect.any(String) } })
    expect(validarCuenta({ ...camila, rol: 'auditor' })).toMatchObject({ ok: false, errores: { corredor_id: expect.any(String) } })
    expect(validarCuenta({ ...camila, rol: 'administrador', corredor_id: null })).toMatchObject({ ok: true })
  })

  it('rechaza rol desconocido, RUT con DV malo, nombre vacío o largo y entradas que no son objetos', () => {
    expect(validarCuenta({ ...camila, rol: 'superusuario' })).toMatchObject({ ok: false, errores: { rol: expect.any(String) } })
    expect(validarCuenta({ ...camila, rut: '9.000.008-1' })).toMatchObject({
      ok: false,
      errores: { rut: 'El dígito verificador no corresponde a este RUT.' },
    })
    expect(validarCuenta({ ...camila, nombre: '   ' })).toMatchObject({ ok: false, errores: { nombre: expect.any(String) } })
    expect(validarCuenta({ ...camila, nombre: 'a'.repeat(101) })).toMatchObject({ ok: false, errores: { nombre: expect.any(String) } })
    expect(validarCuenta(null)).toMatchObject({ ok: false })
    expect(validarCuenta('texto')).toMatchObject({ ok: false })
    expect(validarCuenta({ ...camila, corredor_id: 1.5 })).toMatchObject({ ok: false, errores: { corredor_id: expect.any(String) } })
  })
})

describe('A9 política de contraseña (Tabla 17)', () => {
  it('exige 12 caracteres con minúscula, mayúscula y número', () => {
    expect(revisarContrasena('Abcdefghij12')).toEqual({ largo: true, minuscula: true, mayuscula: true, numero: true })
    expect(revisarContrasena('abcdefghij12').mayuscula).toBe(false)
    expect(revisarContrasena('Abcdefghij1').largo).toBe(false)
  })

  it('indica el primer problema y en qué campo está', () => {
    expect(errorContrasena('Corta1', 'Corta1')).toMatchObject({ campo: 'clave' })
    expect(errorContrasena('sinmayusculas12', 'sinmayusculas12')).toMatchObject({ campo: 'clave' })
    expect(errorContrasena('Abcdefghij12', 'Abcdefghij13')).toEqual({ campo: 'confirmacion', mensaje: 'Las dos contraseñas no coinciden.' })
    expect(errorContrasena('Abcdefghij12', 'Abcdefghij12')).toBeNull()
  })

  it('respeta el límite de 72 bytes de Auth (las tildes ocupan dos)', () => {
    expect(errorContrasena(`Aa1${'x'.repeat(69)}`, `Aa1${'x'.repeat(69)}`)).toBeNull()
    const larga = `Aa1${'á'.repeat(35)}`
    expect(errorContrasena(larga, larga)).toMatchObject({ campo: 'clave' })
  })
})
