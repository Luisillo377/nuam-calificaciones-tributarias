/**
 * HU-04 · Cuentas — pruebas A7 y A8 contra la API REAL (npm run test:api).
 *
 * A7: la Edge Function admin-crear-usuario rechaza sin token (401), a la
 *     analista y al auditor (403), datos inválidos del administrador (400) y
 *     un correo o RUT ya registrados (409). Ninguno de estos casos deja un
 *     usuario en Auth (los correos de prueba terminan en @nuam.test y la
 *     auditoría lo verifica con SQL después de correr).
 * A8: PATCH /rest/v1/usuarios con token de administrador es rechazado y
 *     POST /rpc/admin_desactivar_usuario con token de analista responde 42501.
 *
 * El administrador necesita segundo factor (aal2): la prueba genera el código
 * TOTP con el secreto de PRUEBA_ADMIN_TOTP_SECRETO. Sin credenciales se omite
 * (no rompe la CI). Ninguno de los casos crea una cuenta.
 */
import { createHmac } from 'node:crypto'
import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { afterAll, beforeAll, describe, expect, it } from 'vitest'

const url = process.env.VITE_SUPABASE_URL ?? ''
const clave = process.env.VITE_SUPABASE_PUBLISHABLE_KEY ?? ''
const ANALISTA = { email: process.env.PRUEBA_X_CORREO ?? '', password: process.env.PRUEBA_X_CLAVE ?? '' }
const AUDITOR = { email: process.env.PRUEBA_AUDITOR_CORREO ?? '', password: process.env.PRUEBA_AUDITOR_CLAVE ?? '' }
const ADMIN = { email: process.env.PRUEBA_ADMIN_CORREO ?? '', password: process.env.PRUEBA_ADMIN_CLAVE ?? '' }
const TOTP_SECRETO = process.env.PRUEBA_ADMIN_TOTP_SECRETO ?? ''
const hayCredenciales = Boolean(
  url && clave && ANALISTA.email && ANALISTA.password && AUDITOR.email && AUDITOR.password && ADMIN.email && ADMIN.password && TOTP_SECRETO,
)
const FUNCION = `${url}/functions/v1/admin-crear-usuario`

/** Código TOTP (RFC 6238: SHA-1, 6 dígitos, 30 s), el mismo que muestra la app autenticadora. */
function codigoTotp(secretoBase32: string, ahora = Date.now()): string {
  const alfabeto = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'
  let bits = ''
  for (const c of secretoBase32.replace(/=+$/, '').toUpperCase()) bits += alfabeto.indexOf(c).toString(2).padStart(5, '0')
  const llave = Buffer.from(bits.match(/.{8}/g)!.map((b) => parseInt(b, 2)))
  const contador = Buffer.alloc(8)
  contador.writeBigUInt64BE(BigInt(Math.floor(ahora / 30_000)))
  const h = createHmac('sha1', llave).update(contador).digest()
  const o = h[h.length - 1] & 0xf
  return String((h.readUInt32BE(o) & 0x7fffffff) % 1_000_000).padStart(6, '0')
}

async function entrar(cred: { email: string; password: string }, conTotp = false): Promise<SupabaseClient> {
  const cliente = createClient(url, clave, { auth: { persistSession: false, autoRefreshToken: false } })
  const { error } = await cliente.auth.signInWithPassword(cred)
  if (error) throw new Error(`No se pudo iniciar sesión como ${cred.email}: ${error.message}`)
  if (conTotp) {
    const { data: f, error: ef } = await cliente.auth.mfa.listFactors()
    const fallo = ef || !f.totp[0]
      ? `${cred.email} no tiene un factor TOTP verificado`
      : (await cliente.auth.mfa.challengeAndVerify({ factorId: f.totp[0].id, code: codigoTotp(TOTP_SECRETO) })).error
        // Un mismo código no se acepta dos veces: si la suite se repite dentro de los mismos 30 s, falla aquí.
        ? `El código TOTP de ${cred.email} fue rechazado (si repetiste la prueba, espera 30 s)`
        : null
    if (fallo) {
      // No dejar abierta la sesión que ya se creó con la contraseña (sesión única, D12).
      await cliente.auth.signOut({ scope: 'local' })
      throw new Error(fallo)
    }
  }
  const { data, error: e } = await cliente.rpc('registrar_actividad', { p_navegador: 'Prueba API (Vitest)', p_actividad: true })
  if (e) throw e
  const estado = (data as { estado?: string } | null)?.estado
  if (estado !== 'vigente') {
    await cliente.auth.signOut({ scope: 'local' })
    throw new Error(`La sesión de ${cred.email} no quedó vigente (${estado}). ¿Está abierta en un navegador? Ciérrala y repite.`)
  }
  return cliente
}

async function token(c: SupabaseClient): Promise<string> {
  const { data } = await c.auth.getSession()
  return data.session!.access_token
}

async function llamar(cuerpo: unknown, autorizacion?: string) {
  const r = await fetch(FUNCION, {
    method: 'POST',
    headers: {
      apikey: clave,
      'Content-Type': 'application/json',
      Origin: 'http://localhost:5173',
      ...(autorizacion ? { Authorization: `Bearer ${autorizacion}` } : {}),
    },
    body: JSON.stringify(cuerpo),
  })
  return { estado: r.status, cuerpo: (await r.json().catch(() => null)) as { error?: { codigo?: string; campos?: object } } | null }
}

// Datos válidos de una cuenta que NUNCA se crea: cada caso rompe una sola cosa.
const BASE = { nombre: 'Prueba A7', rut: '9.000.008-K', correo: 'a7.base@nuam.test', rol: 'auditor', corredor_id: null }

describe.skipIf(!hayCredenciales)('A7 y A8 · HU-04 cuentas por la API real', () => {
  let analista: SupabaseClient
  let auditor: SupabaseClient
  let admin: SupabaseClient
  let idAnalista: string
  let rutAnalista: string

  beforeAll(async () => {
    analista = await entrar(ANALISTA)
    auditor = await entrar(AUDITOR)
    admin = await entrar(ADMIN, true)
    const { data } = await analista.from('usuarios').select('id, rut').single()
    idAnalista = data!.id
    rutAnalista = data!.rut
  })

  afterAll(async () => {
    await analista?.auth.signOut({ scope: 'local' })
    await auditor?.auth.signOut({ scope: 'local' })
    await admin?.auth.signOut({ scope: 'local' })
  })

  it('A7 sin token → 401', async () => {
    const r = await llamar(BASE)
    expect(r.estado).toBe(401)
    expect(r.cuerpo?.error?.codigo).toBe('sin_sesion')
  })

  it('A7 con token de analista o de auditor → 403', async () => {
    for (const c of [analista, auditor]) {
      const r = await llamar(BASE, await token(c))
      expect(r.estado).toBe(403)
      expect(r.cuerpo?.error?.codigo).toBe('no_autorizado')
    }
  })

  it('A7 administrador con datos inválidos (RUT malo, analista sin corredora) → 400 con los campos', async () => {
    const t = await token(admin)
    const rutMalo = await llamar({ ...BASE, correo: 'a7.rut-malo@nuam.test', rut: '9.000.008-1' }, t)
    expect(rutMalo.estado).toBe(400)
    expect(rutMalo.cuerpo?.error?.campos).toHaveProperty('rut')
    const sinCorredora = await llamar({ ...BASE, correo: 'a7.sin-corredora@nuam.test', rol: 'analista', corredor_id: null }, t)
    expect(sinCorredora.estado).toBe(400)
    expect(sinCorredora.cuerpo?.error?.campos).toHaveProperty('corredor_id')
  })

  it('A7 correo ya registrado en Auth → 409 (no crea nada)', async () => {
    const r = await llamar({ ...BASE, correo: ANALISTA.email }, await token(admin))
    expect(r.estado).toBe(409)
    expect(r.cuerpo?.error?.codigo).toBe('duplicado')
  })

  it('A7 RUT ya registrado → 409 y el usuario recién creado en Auth se borra', async () => {
    const r = await llamar({ ...BASE, correo: 'a7.rut-repetido@nuam.test', rut: rutAnalista }, await token(admin))
    expect(r.estado).toBe(409)
    expect(r.cuerpo?.error?.codigo).toBe('duplicado')
  })

  it('A8 PATCH /rest/v1/usuarios con token de administrador (aal2) es rechazado', async () => {
    const r = await fetch(`${url}/rest/v1/usuarios?id=eq.${idAnalista}`, {
      method: 'PATCH',
      headers: { apikey: clave, Authorization: `Bearer ${await token(admin)}`, 'Content-Type': 'application/json', Prefer: 'return=representation' },
      body: JSON.stringify({ activo: false }),
    })
    expect([401, 403]).toContain(r.status)
    expect(((await r.json()) as { code?: string }).code).toBe('42501')
    const { data } = await admin.from('usuarios').select('activo').eq('id', idAnalista).single()
    expect(data?.activo).toBe(true)
  })

  it('A8 POST /rpc/admin_desactivar_usuario con token de analista → 403 / 42501', async () => {
    const r = await fetch(`${url}/rest/v1/rpc/admin_desactivar_usuario`, {
      method: 'POST',
      headers: { apikey: clave, Authorization: `Bearer ${await token(analista)}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ p_usuario: idAnalista }),
    })
    expect(r.status).toBe(403)
    expect(((await r.json()) as { code?: string }).code).toBe('42501')
  })

  // ---------- D20 G-2 · OWASP A03: inyección SQL por la API real ------------
  // Cargas dentro del largo de cada campo: demuestran la parametrización, no un rechazo por largo.
  const NOMBRE_INYECTADO = "Robert'); DROP TABLE usuarios;-- ' OR '1'='1"

  it('G-2 Edge Function: un nombre con inyección SQL llega al INSERT como dato (409 por el RUT repetido) y no altera nada', async () => {
    const contar = async () => (await admin.from('usuarios').select('id', { count: 'exact', head: true })).count
    const antes = await contar()
    expect(antes).toBeGreaterThan(0)
    // Pasa la validación (≤ 100 caracteres) y llega al INSERT de PostgREST; el RUT repetido hace que
    // la base lo rechace con 23505 (dato evaluado), así que no queda ninguna cuenta creada.
    const r = await llamar({ ...BASE, nombre: NOMBRE_INYECTADO, correo: 'a7.inyeccion@nuam.test', rut: rutAnalista }, await token(admin))
    expect(r.estado).toBe(409)
    expect(r.cuerpo?.error?.codigo).toBe('duplicado')
    expect(await contar()).toBe(antes)
    // Se revisa sin poner la carga en la URL: el cortafuegos de Supabase (Cloudflare) corta con 403
    // cualquier URL que contenga «DROP TABLE» antes de que llegue a PostgREST (ver plan T05, X-7).
    const { data, error } = await admin.from('usuarios').select('nombre')
    expect(error).toBeNull()
    expect((data ?? []).map((u) => u.nombre)).not.toContain(NOMBRE_INYECTADO)
  })

  it('G-2 PostgREST: filtros con inyección SQL se comparan como valor y no filtran filas de más', async () => {
    const visibles = (await analista.from('calificaciones').select('id', { count: 'exact', head: true })).count
    expect(visibles).toBeGreaterThan(0)
    // Cargas que llegan a PostgREST por la URL (las que contienen «DROP TABLE» las corta antes el cortafuegos;
    // esas se prueban en el cuerpo del POST de arriba y en la base, I1–I3 de pruebas_nube.sql).
    for (const carga of ["' OR '1'='1", "'--", 'ADP),id.gt.0,(x', 'ADP" OR "1"="1', "O'Brien'; SELECT 1;--"]) {
      const porInstrumento = await analista.from('calificaciones').select('id').eq('instrumento', carga)
      expect(porInstrumento.error).toBeNull()
      expect(porInstrumento.data).toEqual([])
      const porDescripcion = await analista.from('calificaciones').select('id').eq('descripcion', carga)
      expect(porDescripcion.error).toBeNull()
      expect(porDescripcion.data).toEqual([])
    }
    // Nada se borró ni cambió: la analista sigue viendo las mismas filas
    expect((await analista.from('calificaciones').select('id', { count: 'exact', head: true })).count).toBe(visibles)
  })
})
