/**
 * HU-03 · Bitácora — prueba B4 contra la API REAL (npm run test:api).
 * Con el JWT del auditor, PATCH y DELETE sobre /rest/v1/bitacora son
 * rechazados; con el de la analista, /rest/v1/v_bitacora devuelve 0 filas.
 * Sin credenciales en app/.env.test.local se omite (no rompe la CI).
 */
import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { afterAll, beforeAll, describe, expect, it } from 'vitest'

const url = process.env.VITE_SUPABASE_URL ?? ''
const clave = process.env.VITE_SUPABASE_PUBLISHABLE_KEY ?? ''
const AUDITOR = { email: process.env.PRUEBA_AUDITOR_CORREO ?? '', password: process.env.PRUEBA_AUDITOR_CLAVE ?? '' }
const ANALISTA = { email: process.env.PRUEBA_X_CORREO ?? '', password: process.env.PRUEBA_X_CLAVE ?? '' }
const hayCredenciales = Boolean(url && clave && AUDITOR.email && AUDITOR.password && ANALISTA.email && ANALISTA.password)

async function entrar(cred: { email: string; password: string }): Promise<SupabaseClient> {
  const cliente = createClient(url, clave, { auth: { persistSession: false, autoRefreshToken: false } })
  const { error } = await cliente.auth.signInWithPassword(cred)
  if (error) throw new Error(`No se pudo iniciar sesión como ${cred.email}: ${error.message}`)
  const { data, error: e } = await cliente.rpc('registrar_actividad', { p_navegador: 'Prueba API (Vitest)', p_actividad: true })
  if (e) throw e
  const estado = (data as { estado?: string } | null)?.estado
  if (estado !== 'vigente') {
    await cliente.auth.signOut({ scope: 'local' })
    throw new Error(`La sesión de ${cred.email} no quedó vigente (${estado}). ¿Está abierta en un navegador? Ciérrala y repite.`)
  }
  return cliente
}

describe.skipIf(!hayCredenciales)('B4 · HU-03 bitácora por la API real', () => {
  let auditor: SupabaseClient
  let analista: SupabaseClient
  let idRegistro: number

  beforeAll(async () => {
    auditor = await entrar(AUDITOR)
    analista = await entrar(ANALISTA)
  })

  afterAll(async () => {
    await auditor?.auth.signOut({ scope: 'local' })
    await analista?.auth.signOut({ scope: 'local' })
  })

  it('el auditor lee v_bitacora con instrumento y nombres (incluye el ajuste de HU-02 sobre ADP)', async () => {
    const { data, error } = await auditor
      .from('v_bitacora')
      .select('id, accion, instrumento, usuario_nombre, corredor_nombre, valor_nuevo')
      .eq('instrumento', 'ADP')
      .eq('accion', 'INSERT')
      .not('corredor_id', 'is', null)
      // El primero por id es el ajuste de HU-02 (14-nov). Sin orden explícito, filas[0] dependía del
      // plan: hay miles de INSERT de ADP por las cargas de la Z-13 y otro plan devuelve otro primero.
      .order('id', { ascending: true })
      .limit(1)
    expect(error).toBeNull()
    const filas = data ?? []
    expect(filas.length).toBeGreaterThan(0)
    expect(filas[0].usuario_nombre).toBe('María Pérez')
    expect(filas[0].corredor_nombre).toBe('Corredora X')
    // valor_nuevo es JSON estándar con cada número como string exacto (RNF-02, D17)
    expect(filas[0].valor_nuevo).toMatchObject({ factores: { '8': '0.60000000' } })
    idRegistro = filas[0].id
  })

  it('la paginación por cursor continúa después de la última fila, sin repetir ni saltar', async () => {
    // Página explícita: con más filas que el máximo de PostgREST (1.000), las dos consultas se cortarían
    // en lugares distintos y la comparación fallaría sin que el cursor estuviera mal (HU-11 dejó 60.000).
    const PAGINA = 200
    const todas = await auditor
      .from('v_bitacora')
      .select('id, fecha_hora')
      .order('fecha_hora', { ascending: false })
      .order('id', { ascending: false })
      .limit(PAGINA)
    expect(todas.error).toBeNull()
    const filas = todas.data ?? []
    expect(filas.length).toBeGreaterThan(1)
    const corte = filas[0]
    // Mismo formato que arma parametrosConsulta (verificado en B6): aquí se prueba contra PostgREST real.
    const f = `"${corte.fecha_hora}"`
    const resto = await auditor
      .from('v_bitacora')
      .select('id')
      .or(`fecha_hora.lt.${f},and(fecha_hora.eq.${f},id.lt.${corte.id})`)
      .order('fecha_hora', { ascending: false })
      .order('id', { ascending: false })
      .limit(PAGINA - 1)
    expect(resto.error).toBeNull()
    expect((resto.data ?? []).map((f) => f.id)).toEqual(filas.slice(1).map((f) => f.id))
  })

  it('PATCH sobre /bitacora con el token del auditor es rechazado', async () => {
    const r = await auditor.from('bitacora').update({ accion: 'DELETE' }).eq('id', idRegistro).select()
    expect(r.error).not.toBeNull()
    expect(r.data ?? []).toEqual([])
  })

  it('DELETE sobre /bitacora con el token del auditor es rechazado', async () => {
    const r = await auditor.from('bitacora').delete().eq('id', idRegistro).select()
    expect(r.error).not.toBeNull()
    expect(r.data ?? []).toEqual([])
  })

  it('el registro sigue intacto después de los intentos', async () => {
    const { data } = await auditor.from('v_bitacora').select('id, accion').eq('id', idRegistro).single()
    expect(data).toEqual({ id: idRegistro, accion: 'INSERT' })
  })

  it('con el token de la analista, GET /v_bitacora y /bitacora devuelven 0 filas', async () => {
    const vista = await analista.from('v_bitacora').select('id')
    expect(vista.error).toBeNull()
    expect(vista.data).toEqual([])
    const tabla = await analista.from('bitacora').select('id')
    expect(tabla.error).toBeNull()
    expect(tabla.data).toEqual([])
  })
})
