import { beforeEach, describe, expect, it, vi } from 'vitest'
import { MENSAJES_ACTIVACION } from './activacion'

// D20 G-10: verifyOtp, updateUser y signOut de la activación viven en cuentas/api.ts.

const verifyOtp = vi.fn()
const updateUser = vi.fn()
const signOut = vi.fn()
vi.mock('../lib/supabase', () => ({ supabase: { auth: { verifyOtp, updateUser, signOut } } }))

const { activarInvitacion, definirContrasena } = await import('./api')

beforeEach(() => {
  vi.clearAllMocks()
  signOut.mockResolvedValue({ error: null })
})

describe('G-10 · activación de la cuenta desde el módulo de datos', () => {
  it('activarInvitacion hace una sola llamada a verifyOtp con el token_hash y type invite', async () => {
    verifyOtp.mockResolvedValue({ data: { user: { email: 'camila@x.cl' } }, error: null })
    expect(await activarInvitacion('abcdefgh12')).toEqual({ tipo: 'formulario', correo: 'camila@x.cl' })
    expect(verifyOtp).toHaveBeenCalledTimes(1)
    expect(verifyOtp).toHaveBeenCalledWith({ token_hash: 'abcdefgh12', type: 'invite' })
  })

  it('definirContrasena guarda la clave y cierra la sesión de la activación', async () => {
    updateUser.mockResolvedValue({ data: {}, error: null })
    expect(await definirContrasena('Clave-Segura-2026')).toEqual({ ok: true, valor: null })
    expect(updateUser).toHaveBeenCalledWith({ password: 'Clave-Segura-2026' })
    expect(signOut).toHaveBeenCalledTimes(1)
  })

  it('si updateUser falla, devuelve el mensaje para la persona y no cierra la sesión', async () => {
    updateUser.mockResolvedValue({ data: {}, error: { code: 'weak_password', status: 422, name: 'AuthApiError', message: 'x' } })
    expect(await definirContrasena('corta')).toEqual({ ok: false, mensaje: MENSAJES_ACTIVACION.claveDebil })
    expect(signOut).not.toHaveBeenCalled()
  })
})
