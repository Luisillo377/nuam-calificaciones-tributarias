import { describe, expect, it } from 'vitest'
import { cuerpoError, MENSAJES_REGISTRO, mensajeRegistro } from '../../../supabase/functions/_shared/cuentas.ts'
import { resolverEstado } from '../auth/estado'
import { MENSAJES } from '../auth/errores'
import { leerEnlace, mensajeGuardarClave, mensajeVerificacion, MENSAJES_ACTIVACION } from './activacion'
import { mensajeAccion, mensajeCierre, textoCorredora, textoEstado, type Cuenta } from './administracion'

// A10 · Mensajes de error 400/403/409/500 y estado «cuenta desactivada»

describe('A10 mensajes de la Edge Function', () => {
  it.each([
    [400, 'datos_invalidos'],
    [401, 'sin_sesion'],
    [403, 'no_autorizado'],
    [409, 'duplicado'],
    [500, 'error_interno'],
  ] as const)('estado %i con su cuerpo → %s', (estado, codigo) => {
    expect(mensajeRegistro(estado, cuerpoError(codigo))).toEqual({ codigo, mensaje: MENSAJES_REGISTRO[codigo] })
  })

  it('si el cuerpo no trae un código conocido, decide el estado HTTP; sin estado, error interno', () => {
    expect(mensajeRegistro(409, '<html>')).toMatchObject({ codigo: 'duplicado' })
    expect(mensajeRegistro(502, null)).toMatchObject({ codigo: 'error_interno' })
    expect(mensajeRegistro(null, null)).toMatchObject({ codigo: 'error_interno' })
    expect(mensajeRegistro(400, { error: { codigo: 'inventado' } })).toMatchObject({ codigo: 'datos_invalidos' })
  })

  it('el 400 entrega los campos con error para marcarlos en el formulario', () => {
    expect(mensajeRegistro(400, cuerpoError('datos_invalidos', { rut: 'malo' }))).toMatchObject({ campos: { rut: 'malo' } })
  })

  it('ningún mensaje trae detalle técnico', () => {
    for (const m of Object.values(MENSAJES_REGISTRO)) expect(m).not.toMatch(/sql|jwt|token|postgres|42501|23505|stack/i)
  })
})

describe('A10 cuenta desactivada que intenta entrar', () => {
  it('la app no la deja pasar y muestra el texto del encargo', () => {
    const estado = resolverEstado({
      haySesion: true,
      sesion: { estado: 'vigente' },
      perfil: { id: 'c', nombre: 'Camila', correo: 'c@x.cl', rol: 'analista', activo: false, corredora: null, consentimientoEn: null },
      aalActual: 'aal1',
      aalSiguiente: 'aal1',
      factorTotpVerificado: null,
    })
    expect(estado).toEqual({ tipo: 'sin_acceso', motivo: 'inactivo' })
    expect(MENSAJES.inactivo).toBe('Tu cuenta está desactivada. Si crees que es un error, contacta al administrador.')
  })
})

describe('A10 acciones del administrador', () => {
  it('elige el mensaje por el HINT de la función, no por el texto', () => {
    expect(mensajeAccion('desactivar', { hint: 'propia_cuenta' })).toBe('No puedes desactivar tu propia cuenta.')
    expect(mensajeAccion('cerrar_sesiones', { hint: 'propia_cuenta' })).toMatch(/Cerrar sesión/)
    expect(mensajeAccion('desactivar', { hint: 'ultimo_administrador' })).toMatch(/último administrador/)
    expect(mensajeAccion('desactivar', { hint: 'ya_inactiva' })).toMatch(/ya estaba desactivada/)
    expect(mensajeAccion('desactivar', { hint: 'no_existe' })).toMatch(/ya no existe/)
  })

  it('sin permiso (42501 o token vencido) pide volver a entrar con segundo factor', () => {
    expect(mensajeAccion('desactivar', { code: '42501' })).toMatch(/segundo factor/)
    expect(mensajeAccion('cerrar_sesiones', { code: 'PGRST303' })).toMatch(/segundo factor/)
  })

  it('cualquier otro error da un mensaje genérico por acción', () => {
    expect(mensajeAccion('desactivar', { code: 'XX000', message: 'detalle interno' })).toBe(
      'No pudimos desactivar la cuenta. Inténtalo de nuevo en unos minutos.',
    )
  })

  it('«Se cerraron N sesiones de …» con singular y cero', () => {
    expect(mensajeCierre(2, 'Andrés Soto')).toBe('Se cerraron 2 sesiones de Andrés Soto.')
    expect(mensajeCierre(1, 'Andrés Soto')).toBe('Se cerró 1 sesión de Andrés Soto.')
    expect(mensajeCierre(0, 'Andrés Soto')).toBe('Andrés Soto no tenía sesiones abiertas.')
  })

  it('tabla: «Bolsa» sin corredora y la fecha de desactivación en hora de Chile', () => {
    const c: Cuenta = {
      id: '1', nombre: 'Jorge', rut: '12.456.789-0', correo: 'j@nuam.cl', rol: 'auditor',
      corredora: null, activo: false, desactivadoEn: '2026-11-16T02:30:00Z',
    }
    expect(textoCorredora(c)).toBe('Bolsa')
    expect(textoEstado(c)).toBe('Desactivada el 15-11-2026')
    expect(textoEstado({ ...c, activo: true, desactivadoEn: null })).toBe('Activa')
  })
})

describe('A10 enlace de activación', () => {
  const HASH = '8f0c2b5e9d1a4f7c3b6e0d9a2c5f8b1e4d7a0c3f6b9e2d5a8c1f4b7e'

  it('lee el token_hash de una invitación sin llamar a Supabase', () => {
    expect(leerEnlace(`?token_hash=${HASH}&type=invite`)).toEqual({ tipo: 'invitacion', tokenHash: HASH })
  })

  it('un enlace sin token, de otro tipo o recortado es inválido', () => {
    expect(leerEnlace('')).toEqual({ tipo: 'invalido' })
    expect(leerEnlace(`?token_hash=${HASH}`)).toEqual({ tipo: 'invalido' })
    expect(leerEnlace(`?token_hash=${HASH}&type=recovery`)).toEqual({ tipo: 'invalido' })
    expect(leerEnlace('?token_hash=8f0c&type=invite')).toEqual({ tipo: 'invalido' })
    expect(leerEnlace('?token_hash=<script>&type=invite')).toEqual({ tipo: 'invalido' })
  })

  it('verifyOtp: vencido o ya usado (otp_expired) e inválido tienen su mensaje; sin red se puede reintentar', () => {
    expect(mensajeVerificacion({ code: 'otp_expired', status: 403 })).toBe(MENSAJES_ACTIVACION.vencido)
    expect(mensajeVerificacion({ code: 'validation_failed', status: 400 })).toBe(MENSAJES_ACTIVACION.invalido)
    expect(mensajeVerificacion({ status: 403 })).toBe(MENSAJES_ACTIVACION.invalido)
    expect(mensajeVerificacion({ name: 'AuthRetryableFetchError' })).toBe(MENSAJES_ACTIVACION.sinConexion)
    expect(mensajeVerificacion({ status: 500 })).toBe(MENSAJES_ACTIVACION.generico)
  })

  it('traduce los errores de updateUser', () => {
    expect(mensajeGuardarClave({ code: 'weak_password' })).toBe(MENSAJES_ACTIVACION.claveDebil)
    expect(mensajeGuardarClave({ code: 'session_not_found' })).toBe(MENSAJES_ACTIVACION.vencido)
    expect(mensajeGuardarClave({ name: 'AuthRetryableFetchError' })).toBe(MENSAJES_ACTIVACION.sinConexion)
    expect(mensajeGuardarClave({ code: 'unexpected_failure', status: 500 })).toBe(MENSAJES_ACTIVACION.generico)
  })
})
