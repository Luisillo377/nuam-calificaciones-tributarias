import { describe, expect, it, vi } from 'vitest'
import {
  armarEnlace,
  crearManejador,
  type ClienteDelAdmin,
  type ClienteSecreto,
  type ErrorSupabase,
} from '../../../supabase/functions/admin-crear-usuario/manejador.ts'
import { ORIGENES_APP } from '../../../supabase/functions/admin-crear-usuario/origenes.ts'

/**
 * Lógica de la Edge Function admin-crear-usuario con dobles de Supabase (sin red).
 * La misma función contra la API real es A7 (app/src/api/cuentas.apitest.ts).
 */

const APP = 'http://localhost:5173'
const CAMILA = { nombre: 'Camila Rojas', rut: '9.000.008-K', correo: 'camila.rojas@corredorax.cl', rol: 'analista', corredor_id: 9 }

interface Escenario {
  esAdmin?: { data: unknown; error: ErrorSupabase | null }
  invitar?: Awaited<ReturnType<ClienteSecreto['invitar']>>
  insertar?: { error: ErrorSupabase | null }
}

function armar(e: Escenario = {}, origenes: readonly string[] = [APP]) {
  const delAdmin: ClienteDelAdmin = {
    esAdmin: vi.fn(async () => e.esAdmin ?? { data: true, error: null }),
    insertarUsuario: vi.fn(async () => e.insertar ?? { error: null }),
  }
  const secreto: ClienteSecreto = {
    invitar: vi.fn(async () => e.invitar ?? { id: 'u-1', tokenHash: 'a1b2c3d4e5f6a7b8c9d0' }),
    borrarUsuario: vi.fn(async () => ({ error: null })),
  }
  const manejador = crearManejador({
    origenes,
    clienteDelAdmin: vi.fn(() => delAdmin),
    clienteSecreto: secreto,
    registrar: vi.fn(),
  })
  return { manejador, delAdmin, secreto }
}

function solicitud(cuerpo: unknown = CAMILA, cabeceras: Record<string, string> = { Authorization: 'Bearer token-admin', Origin: APP }, metodo = 'POST') {
  return new Request('https://x.supabase.co/functions/v1/admin-crear-usuario', {
    method: metodo,
    headers: { 'Content-Type': 'application/json', ...cabeceras },
    body: metodo === 'POST' ? (typeof cuerpo === 'string' ? cuerpo : JSON.stringify(cuerpo)) : undefined,
  })
}

describe('admin-crear-usuario (manejador)', () => {
  it('201: crea en Auth con redirect a /activar-cuenta, inserta con el cliente del administrador y devuelve el enlace', async () => {
    const { manejador, delAdmin, secreto } = armar()
    const r = await manejador(solicitud())
    expect(r.status).toBe(201)
    expect(await r.json()).toEqual({ id: 'u-1', enlace: `${APP}/activar-cuenta?token_hash=a1b2c3d4e5f6a7b8c9d0&type=invite` })
    expect(secreto.invitar).toHaveBeenCalledWith('camila.rojas@corredorax.cl')
    expect(delAdmin.insertarUsuario).toHaveBeenCalledWith({ id: 'u-1', ...CAMILA })
    expect(r.headers.get('Access-Control-Allow-Origin')).toBe(APP)
  })

  it('401 sin token y 401 con token vencido; nunca toca Auth', async () => {
    const sinToken = armar()
    expect((await sinToken.manejador(solicitud(CAMILA, { Origin: APP }))).status).toBe(401)
    const vencido = armar({ esAdmin: { data: null, error: { code: 'PGRST303', status: 401 } } })
    expect((await vencido.manejador(solicitud())).status).toBe(401)
    expect(sinToken.secreto.invitar).not.toHaveBeenCalled()
    expect(vencido.secreto.invitar).not.toHaveBeenCalled()
  })

  it('403 si es_admin() no es true (analista, auditor o administrador sin aal2); nunca toca Auth', async () => {
    const { manejador, secreto } = armar({ esAdmin: { data: false, error: null } })
    const r = await manejador(solicitud())
    expect(r.status).toBe(403)
    expect(await r.json()).toMatchObject({ error: { codigo: 'no_autorizado' } })
    expect(secreto.invitar).not.toHaveBeenCalled()
  })

  it('400 con los campos marcados (RUT malo, analista sin corredora, JSON roto); nunca toca Auth', async () => {
    const { manejador, secreto } = armar()
    const r = await manejador(solicitud({ ...CAMILA, rut: '9.000.008-1', corredor_id: null }))
    expect(r.status).toBe(400)
    expect(await r.json()).toMatchObject({ error: { codigo: 'datos_invalidos', campos: { rut: expect.any(String), corredor_id: expect.any(String) } } })
    expect((await manejador(solicitud('{no es json'))).status).toBe(400)
    expect(secreto.invitar).not.toHaveBeenCalled()
  })

  it('409 si el correo ya existe en Auth; no inserta', async () => {
    const { manejador, delAdmin } = armar({ invitar: { error: { code: 'email_exists', status: 422 } } })
    expect((await manejador(solicitud())).status).toBe(409)
    expect(delAdmin.insertarUsuario).not.toHaveBeenCalled()
  })

  it('409 si el RUT ya existe: el INSERT falla y se borra el usuario recién creado en Auth', async () => {
    const { manejador, secreto } = armar({ insertar: { error: { code: '23505' } } })
    const r = await manejador(solicitud())
    expect(r.status).toBe(409)
    expect(secreto.borrarUsuario).toHaveBeenCalledWith('u-1')
  })

  it('si la RLS rechaza el INSERT (42501) también se borra el usuario de Auth y responde 500 sin detalle', async () => {
    const { manejador, secreto } = armar({ insertar: { error: { code: '42501' } } })
    const r = await manejador(solicitud())
    expect(r.status).toBe(500)
    expect(JSON.stringify(await r.json())).not.toMatch(/42501|policy|row-level/i)
    expect(secreto.borrarUsuario).toHaveBeenCalledWith('u-1')
  })

  it('CORS: preflight de la app con 204; otro origen recibe 403 sin permiso CORS', async () => {
    const { manejador } = armar()
    const pre = await manejador(solicitud(null, { Origin: APP }, 'OPTIONS'))
    expect(pre.status).toBe(204)
    expect(pre.headers.get('Access-Control-Allow-Origin')).toBe(APP)
    const ajeno = await manejador(solicitud(CAMILA, { Authorization: 'Bearer t', Origin: 'https://evil.example' }))
    expect(ajeno.status).toBe(403)
    expect(ajeno.headers.get('Access-Control-Allow-Origin')).toBeNull()
  })

  it('con cabecera Origin de la app usa ese origen para el enlace', async () => {
    const { manejador } = armar()
    const r = await manejador(solicitud(CAMILA, { Authorization: 'Bearer token-admin', Origin: APP }))
    expect(((await r.json()) as { enlace: string }).enlace.startsWith(`${APP}/activar-cuenta?`)).toBe(true)
  })

  it('armarEnlace (adenda Z-5): apunta a la app con token_hash y type=invite, codificado', () => {
    expect(armarEnlace('http://localhost:5173', 'abc123')).toBe('http://localhost:5173/activar-cuenta?token_hash=abc123&type=invite')
    expect(armarEnlace('https://nuam.example', 'a+b/c=')).toBe('https://nuam.example/activar-cuenta?token_hash=a%2Bb%2Fc%3D&type=invite')
    // Nunca el action_link de Auth, que se consume al abrirse
    expect(armarEnlace('http://localhost:5173', 'x')).not.toMatch(/auth\/v1\/verify/)
  })
})

describe('admin-crear-usuario · origen de producción (la lista real de origenes.ts)', () => {
  const PRODUCCION = 'https://nuam-calificaciones-tributarias.vercel.app'
  const enlaceDe = async (r: Response) => ((await r.json()) as { enlace: string }).enlace

  it('la lista es exactamente localhost y el dominio de producción, sin comodines', () => {
    expect(ORIGENES_APP).toEqual([APP, PRODUCCION])
    expect(ORIGENES_APP.join(' ')).not.toMatch(/\*/)
  })

  it('el origen de producción se acepta: preflight 204 y creación 201 con su permiso CORS', async () => {
    const { manejador } = armar({}, ORIGENES_APP)
    const pre = await manejador(solicitud(null, { Origin: PRODUCCION }, 'OPTIONS'))
    expect(pre.status).toBe(204)
    expect(pre.headers.get('Access-Control-Allow-Origin')).toBe(PRODUCCION)
    const r = await manejador(solicitud(CAMILA, { Authorization: 'Bearer token-admin', Origin: PRODUCCION }))
    expect(r.status).toBe(201)
    expect(r.headers.get('Access-Control-Allow-Origin')).toBe(PRODUCCION)
  })

  it('el enlace de activación sale del origen de la petición: producción en producción, localhost en desarrollo', async () => {
    const { manejador } = armar({}, ORIGENES_APP)
    expect(await enlaceDe(await manejador(solicitud(CAMILA, { Authorization: 'Bearer token-admin', Origin: PRODUCCION })))).toBe(
      `${PRODUCCION}/activar-cuenta?token_hash=a1b2c3d4e5f6a7b8c9d0&type=invite`,
    )
    expect(await enlaceDe(await manejador(solicitud(CAMILA, { Authorization: 'Bearer token-admin', Origin: APP })))).toBe(
      `${APP}/activar-cuenta?token_hash=a1b2c3d4e5f6a7b8c9d0&type=invite`,
    )
  })

  it('POST sin cabecera Origin se rechaza (403, sin CORS y sin crear nada)', async () => {
    const { manejador, secreto, delAdmin } = armar({}, ORIGENES_APP)
    const r = await manejador(solicitud(CAMILA, { Authorization: 'Bearer token-admin' }))
    expect(r.status).toBe(403)
    expect(r.headers.get('Access-Control-Allow-Origin')).toBeNull()
    expect(secreto.invitar).not.toHaveBeenCalled()
    expect(delAdmin.insertarUsuario).not.toHaveBeenCalled()
  })

  it('OPTIONS sin cabecera Origin y OPTIONS desde un origen ajeno se rechazan (403, sin CORS)', async () => {
    const { manejador } = armar({}, ORIGENES_APP)
    const sinOrigen = await manejador(solicitud(null, {}, 'OPTIONS'))
    expect(sinOrigen.status).toBe(403)
    expect(sinOrigen.headers.get('Access-Control-Allow-Origin')).toBeNull()
    const ajeno = await manejador(solicitud(null, { Origin: 'https://evil.example' }, 'OPTIONS'))
    expect(ajeno.status).toBe(403)
    expect(ajeno.headers.get('Access-Control-Allow-Origin')).toBeNull()
  })

  it.each([
    'https://evil.example',
    'https://nuam-calificaciones-tributarias-git-main-luis.vercel.app', // vista previa de Vercel
    'https://otra-app.vercel.app',
    'http://nuam-calificaciones-tributarias.vercel.app', // sin https
    'https://nuam-calificaciones-tributarias.vercel.app.evil.example',
    'https://nuam-calificaciones-tributarias.vercel.app/', // barra final: la comparación es exacta
    'null',
  ])('un origen ajeno se rechaza (403, sin CORS y sin crear nada): %s', async (ajeno) => {
    const { manejador, secreto, delAdmin } = armar({}, ORIGENES_APP)
    const r = await manejador(solicitud(CAMILA, { Authorization: 'Bearer token-admin', Origin: ajeno }))
    expect(r.status).toBe(403)
    expect(r.headers.get('Access-Control-Allow-Origin')).toBeNull()
    expect(secreto.invitar).not.toHaveBeenCalled()
    expect(delAdmin.insertarUsuario).not.toHaveBeenCalled()
  })
})
