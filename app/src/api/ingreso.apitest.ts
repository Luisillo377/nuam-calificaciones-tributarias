/**
 * HU-06 · Ingreso por montos — prueba contra la API REAL (I6).
 *
 * Inicia sesión de verdad como María (Corredora X) y Andrés (Corredora Y) y
 * usa EXACTAMENTE las funciones de la app (calificaciones/ingreso.ts) con el
 * token de cada uno. Ejecutar con: npm run test:api
 * Sin credenciales en app/.env.test.local, se omite y no rompe la CI.
 *
 * Datos y bitácora que deja cada ejecución (anotado en la auditoría):
 *  - el instrumento no inscrito TAPIHU06 queda en el catálogo (se crea la
 *    primera vez; después se reutiliza, y la secuencia la asigna la base);
 *  - la calificación de prueba se crea y se BORRA al final: 2 registros de
 *    bitácora de María (1 INSERT y 1 DELETE).
 */
import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { afterAll, beforeAll, describe, expect, it } from 'vitest'
import { calcular, grabar } from '../calificaciones/ingreso.ts'
import type { Database } from '../lib/database.types.ts'

const url = process.env.VITE_SUPABASE_URL ?? ''
const clave = process.env.VITE_SUPABASE_PUBLISHABLE_KEY ?? ''
const X = { email: process.env.PRUEBA_X_CORREO ?? '', password: process.env.PRUEBA_X_CLAVE ?? '' }
const Y = { email: process.env.PRUEBA_Y_CORREO ?? '', password: process.env.PRUEBA_Y_CLAVE ?? '' }
const hayCredenciales = Boolean(url && clave && X.email && X.password && Y.email && Y.password)

type Cliente = SupabaseClient<Database>

async function entrar(cred: { email: string; password: string }): Promise<Cliente> {
  const cliente = createClient<Database>(url, clave, { auth: { persistSession: false, autoRefreshToken: false } })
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

// El ejemplo verificado del HDU, como lo arma el formulario (texto exacto).
const MONTOS_HDU = { 8: '192770580', 9: '64161878', 10: '0', 11: '111812860', 25: '71298705', 30: '15837333' }
const INYECCION = `'); DELETE FROM factores; UPDATE usuarios SET rol='administrador'; -- ' OR '1'='1`

describe.skipIf(!hayCredenciales)('HU-06 por la API real (ingreso.ts con el JWT de cada usuario)', () => {
  let maria: Cliente
  let andres: Cliente
  let creada: number | null = null

  beforeAll(async () => {
    maria = await entrar(X)
    andres = await entrar(Y)
  })

  afterAll(async () => {
    // Limpieza: María borra su calificación de prueba (RLS calif_delete) si quedó.
    if (creada !== null) await maria?.from('calificaciones').delete().eq('id', creada)
    await maria?.auth.signOut({ scope: 'local' })
    await andres?.auth.signOut({ scope: 'local' })
  })

  it('I6 · calcular: la base devuelve los factores del HDU como texto exacto', async () => {
    const r = await calcular(maria, MONTOS_HDU)
    if (!r.ok) throw new Error(r.error.mensaje)
    const f = Object.fromEntries(r.factores.map((x) => [x.columna, x.factor]))
    expect(r.factores).toHaveLength(30)
    expect(f[8]).toBe('0.52277431')
    expect(f[9]).toBe('0.17400052')
    expect(f[10]).toBe('0.00000000')
    expect(f[11]).toBe('0.30322517')
    expect(f[25]).toBe('0.19335488')
    expect(f[30]).toBe('0.04294924')
  })

  it('I6 · calcular con montos 8 a 19 en cero: no es posible calcular', async () => {
    const r = await calcular(maria, { 8: '0', 19: '0', 25: '1000' })
    expect(r).toMatchObject({ ok: false, error: { codigo: 'MONTOS_EN_CERO' } })
  })

  it('I6 · grabar: secuencia > 10.000, origen Manual, Corredora X y la descripción con inyección guardada tal cual (D20 G-2)', async () => {
    const r = await grabar(
      maria,
      {
        mercado: 'AC',
        ejercicio: '2025',
        instrumento: 'TAPIHU06',
        fecha_pago: '02-01-2025',
        descripcion: INYECCION,
        isfut: false,
        secuencia_evento: '5',
        corredor_id: '10',
      },
      MONTOS_HDU,
    )
    if (!r.ok) throw new Error(r.error.mensaje)
    creada = r.id
    expect(BigInt(r.secuencia) > 10000n).toBe(true)
    expect(r.secuencia).not.toBe('5')

    const { data: u } = await maria.auth.getUser()
    const { data: perfil } = await maria.from('usuarios').select('corredor_id').eq('id', u.user!.id).single()
    const { data, error } = await maria
      .from('calificaciones')
      .select('origen, corredor_id, descripcion, instrumento')
      .eq('id', r.id)
      .single()
    expect(error).toBeNull()
    expect(data).toEqual({ origen: 'MANUAL', corredor_id: perfil!.corredor_id, descripcion: INYECCION, instrumento: 'TAPIHU06' })
    const fact = await maria.from('factores').select('columna').eq('calificacion_id', r.id)
    expect(fact.data).toHaveLength(30)
  })

  it('I6 · aislamiento: Andrés no ve la calificación de María', async () => {
    expect(creada).not.toBeNull()
    const v = await andres.from('v_calificaciones_vigentes').select('id').eq('id', creada!)
    expect(v.error).toBeNull()
    expect(v.data).toEqual([])
    const t = await andres.from('calificaciones').select('id').eq('id', creada!)
    expect(t.data).toEqual([])
  })

  it('I6 · un error de la base llega traducido y apunta a su campo (fecha que no existe)', async () => {
    // Cabecera inválida a propósito: no graba nada.
    const r = await grabar(andres, { mercado: 'AC', ejercicio: '2025', instrumento: 'TAPIHU06', fecha_pago: '31-02-2025', descripcion: 'X' }, { 8: '1' })
    expect(r).toMatchObject({ ok: false, error: { destino: { tipo: 'cabecera', campo: 'fechaPago' } } })
  })

  it('I6 · María borra su calificación de prueba (RLS calif_delete) y ya no está', async () => {
    const b = await maria.from('calificaciones').delete().eq('id', creada!).select('id')
    expect(b.error).toBeNull()
    expect(b.data).toHaveLength(1)
    creada = null
  })
})
