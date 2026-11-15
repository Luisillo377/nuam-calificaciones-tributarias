import { renderToString } from 'react-dom/server'
import { MemoryRouter, Route, Routes } from 'react-router'
import { describe, expect, it, vi } from 'vitest'
import { MENSAJES_ACTIVACION, verificarInvitacion, type Verificar } from './activacion'

// Adenda Z-5 de D19: abrir el enlace no consume la invitación.

const verifyOtp = vi.fn()
vi.mock('../lib/supabase', () => ({ supabase: { auth: { verifyOtp, updateUser: vi.fn(), signOut: vi.fn() } } }))

const HASH = '8f0c2b5e9d1a4f7c3b6e0d9a2c5f8b1e4d7a0c3f6b9e2d5a8c1f4b7e'

async function pintar(url: string) {
  const { default: ActivarCuentaPage } = await import('../paginas/ActivarCuentaPage')
  return renderToString(
    <MemoryRouter initialEntries={[url]}>
      <Routes>
        <Route path="/activar-cuenta" element={<ActivarCuentaPage />} />
      </Routes>
    </MemoryRouter>,
  )
}

describe('/activar-cuenta no consume el token al cargar', () => {
  it('con un enlace válido muestra «Activar mi cuenta» y no llama a verifyOtp', async () => {
    const html = await pintar(`/activar-cuenta?token_hash=${HASH}&type=invite`)
    expect(html).toContain('Activar mi cuenta')
    expect(html).not.toContain('Contraseña nueva')
    expect(verifyOtp).not.toHaveBeenCalled()
  })

  it('con un enlace inválido lo dice sin llamar a Supabase', async () => {
    const html = await pintar('/activar-cuenta?type=invite')
    expect(html).toContain(MENSAJES_ACTIVACION.invalido)
    expect(verifyOtp).not.toHaveBeenCalled()
  })
})

describe('«Activar mi cuenta» verifica una sola vez', () => {
  const con = (respuesta: Awaited<ReturnType<Verificar>>) => vi.fn<Verificar>(async () => respuesta)

  it('éxito: una llamada con token_hash y type invite, y pasa al formulario de contraseña', async () => {
    const verificar = con({ data: { user: { email: 'camila.reyes@corredorax.cl' } }, error: null })
    expect(await verificarInvitacion(HASH, verificar)).toEqual({ tipo: 'formulario', correo: 'camila.reyes@corredorax.cl' })
    expect(verificar).toHaveBeenCalledTimes(1)
    expect(verificar).toHaveBeenCalledWith({ token_hash: HASH, type: 'invite' })
  })

  it('vencido y ya usado (Auth responde otp_expired a los dos): error definitivo', async () => {
    const r = await verificarInvitacion(HASH, con({ data: { user: null }, error: { code: 'otp_expired', status: 403 } }))
    expect(r).toEqual({ tipo: 'error', mensaje: MENSAJES_ACTIVACION.vencido })
  })

  it('inválido (token que Auth no reconoce): error definitivo', async () => {
    const r = await verificarInvitacion(HASH, con({ data: { user: null }, error: { code: 'validation_failed', status: 400 } }))
    expect(r).toEqual({ tipo: 'error', mensaje: MENSAJES_ACTIVACION.invalido })
  })

  it('sin red: se puede volver a pulsar', async () => {
    const r = await verificarInvitacion(HASH, con({ data: { user: null }, error: { name: 'AuthRetryableFetchError' } }))
    expect(r).toEqual({ tipo: 'reintentar', mensaje: MENSAJES_ACTIVACION.sinConexion })
  })
})
