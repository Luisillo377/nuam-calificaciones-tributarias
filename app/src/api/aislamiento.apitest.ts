/**
 * HU-02 · Aislar la información de cada corredor — prueba contra la API REAL.
 *
 * El escenario 2 del informe dice «cuando intenta consultar A TRAVÉS DE LA API
 * un registro de la corredora X». Esta prueba inicia sesión de verdad como un
 * analista de X y otro de Y (Supabase Auth emite sus JWT) y consulta PostgREST
 * igual que la app. Ejecutar con: npm run test:api
 *
 * Deja a propósito un ajuste de Corredora X sobre la oficial ADP (dato de
 * demostración de HU-02). Volver a ejecutarla solo actualiza ese mismo ajuste.
 */
import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { afterAll, beforeAll, describe, expect, it } from 'vitest'

const url = process.env.VITE_SUPABASE_URL ?? ''
const clave = process.env.VITE_SUPABASE_PUBLISHABLE_KEY ?? ''
const X = { email: process.env.PRUEBA_X_CORREO ?? '', password: process.env.PRUEBA_X_CLAVE ?? '' }
const Y = { email: process.env.PRUEBA_Y_CORREO ?? '', password: process.env.PRUEBA_Y_CLAVE ?? '' }
const hayCredenciales = Boolean(url && clave && X.email && X.password && Y.email && Y.password)

type Fila = { id: number; instrumento: string; origen: string; corredor_id: number | null; f08: number | null; es_ajuste_local: boolean }

async function entrar(cred: { email: string; password: string }): Promise<SupabaseClient> {
  const cliente = createClient(url, clave, { auth: { persistSession: false, autoRefreshToken: false } })
  const { error } = await cliente.auth.signInWithPassword(cred)
  if (error) throw new Error(`No se pudo iniciar sesión como ${cred.email}: ${error.message}`)
  // D12: la sesión debe registrarse como la única vigente del usuario.
  const { data, error: e } = await cliente.rpc('registrar_actividad', { p_navegador: 'Prueba API (Vitest)', p_actividad: true })
  if (e) throw e
  const estado = (data as { estado?: string } | null)?.estado
  if (estado !== 'vigente') {
    await cliente.auth.signOut({ scope: 'local' })
    throw new Error(`La sesión de ${cred.email} no quedó vigente (${estado}). ¿Está abierta en un navegador? Ciérrala y repite.`)
  }
  return cliente
}

describe.skipIf(!hayCredenciales)('HU-02 por la API real (JWT de Supabase + RLS)', () => {
  let x: SupabaseClient
  let y: SupabaseClient
  let oficialAdp: number
  let ajusteX: number

  beforeAll(async () => {
    x = await entrar(X)
    y = await entrar(Y)
  })

  afterAll(async () => {
    await x?.auth.signOut({ scope: 'local' })
    await y?.auth.signOut({ scope: 'local' })
  })

  it('Escenario 1: la Corredora X ajusta la oficial ADP y ve su propia versión con origen Manual', async () => {
    const { data: oficial, error } = await x
      .from('calificaciones')
      .select('id')
      .eq('instrumento', 'ADP')
      .is('corredor_id', null)
      .single()
    expect(error).toBeNull()
    oficialAdp = (oficial as { id: number }).id

    const ajuste = await x.rpc('ajustar_calificacion_oficial', {
      p_oficial_id: oficialAdp,
      p_factores: { '8': 0.6, '11': 0.4 },
    })
    expect(ajuste.error).toBeNull()
    ajusteX = ajuste.data as number

    const { data, error: e } = await x.from('v_calificaciones_vigentes').select('*').eq('instrumento', 'ADP')
    expect(e).toBeNull()
    const filas = data as Fila[]
    expect(filas).toHaveLength(1)
    expect(filas[0]).toMatchObject({ id: ajusteX, origen: 'MANUAL', es_ajuste_local: true })
    expect(Number(filas[0].f08)).toBe(0.6)
  })

  it('Escenario 1: la Corredora Y sigue viendo la versión de la Bolsa', async () => {
    const { data, error } = await y.from('v_calificaciones_vigentes').select('*').eq('instrumento', 'ADP')
    expect(error).toBeNull()
    const filas = data as Fila[]
    expect(filas).toHaveLength(1)
    expect(filas[0]).toMatchObject({ id: oficialAdp, origen: 'SISTEMA', corredor_id: null, es_ajuste_local: false })
  })

  it('Escenario 2: Y consulta por la API el registro de X y no recibe ningún registro', async () => {
    const tabla = await y.from('calificaciones').select('*').eq('id', ajusteX)
    expect(tabla.error).toBeNull()
    expect(tabla.status).toBe(200)
    expect(tabla.data).toEqual([])

    const vista = await y.from('v_calificaciones_vigentes').select('*').eq('id', ajusteX)
    expect(vista.data).toEqual([])

    const factores = await y.from('factores').select('*').eq('calificacion_id', ajusteX)
    expect(factores.data).toEqual([])
  })

  it('Escenario 2: Y intenta modificar el registro de X y la base no cambia nada', async () => {
    const intento = await y.from('factores').update({ factor: 0 }).eq('calificacion_id', ajusteX).select()
    expect(intento.data ?? []).toEqual([])

    const { data } = await x.from('v_calificaciones_vigentes').select('f08').eq('id', ajusteX).single()
    expect(Number((data as { f08: number }).f08)).toBe(0.6)
  })
})
