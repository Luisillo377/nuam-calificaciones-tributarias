/**
 * HU-07 · Ingreso directo de factores — prueba contra la API REAL (J6).
 *
 * Inicia sesión de verdad como María (Corredora X) y Andrés (Corredora Y) y
 * usa EXACTAMENTE las funciones de la app (calificaciones/ingreso.ts) con el
 * token de cada uno. Ejecutar con: npm run test:api
 * Sin credenciales en app/.env.test.local, se omite y no rompe la CI.
 *
 * Datos y bitácora que deja cada ejecución (anotado en la auditoría):
 *  - el instrumento no inscrito TAPIHU07 queda en el catálogo (se crea la
 *    primera vez; después se reutiliza, y la secuencia la asigna la base);
 *  - la calificación de prueba se crea y se BORRA al final: 2 registros de
 *    bitácora de María (1 INSERT y 1 DELETE). Los rechazos no dejan nada.
 */
import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { afterAll, beforeAll, describe, expect, it } from 'vitest'
import { construirFactores, grabarPorFactores } from '../calificaciones/ingreso.ts'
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

/** Petición directa a PostgREST con el token de la sesión (sin pasar por supabase-js). */
async function postgrest(cliente: Cliente, ruta: string, init: RequestInit & { headers?: Record<string, string> }) {
  const { data } = await cliente.auth.getSession()
  const r = await fetch(`${url}/rest/v1/${ruta}`, {
    ...init,
    headers: { apikey: clave, Authorization: `Bearer ${data.session!.access_token}`, 'Content-Type': 'application/json', ...init.headers },
  })
  return { status: r.status, cuerpo: (await r.json()) as { code?: string; message?: string; hint?: string } }
}

const CABECERA = { mercado: 'AC', ejercicio: '2025', instrumento: 'TAPIHU07', fecha_pago: '03-01-2025', descripcion: 'PRUEBA API HU07 J6', isfut: false }

describe.skipIf(!hayCredenciales)('HU-07 por la API real (ingreso.ts con el JWT de cada usuario)', () => {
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

  it('J6 · grabar por factores (escenario 1): origen Manual, Corredora X, 30 factores con monto null', async () => {
    // Los factores pasan por la misma conversión que la pantalla (formato chileno → texto exacto)
    const { factores, sumaTexto } = construirFactores({ 8: '0,52277431', 9: '0,17400052', 11: '0,30322517' })
    expect(sumaTexto).toBe('1.00000000')
    const r = await grabarPorFactores(maria, { ...CABECERA, corredor_id: '10', secuencia_evento: '5' }, factores)
    if (!r.ok) throw new Error(r.error.mensaje)
    creada = r.id
    expect(BigInt(r.secuencia) > 10000n).toBe(true)

    const { data: u } = await maria.auth.getUser()
    const { data: perfil } = await maria.from('usuarios').select('corredor_id').eq('id', u.user!.id).single()
    const { data } = await maria.from('calificaciones').select('origen, corredor_id, instrumento').eq('id', r.id).single()
    expect(data).toEqual({ origen: 'MANUAL', corredor_id: perfil!.corredor_id, instrumento: 'TAPIHU07' })
    const fact = await maria.from('factores').select('columna, monto, factor::text').eq('calificacion_id', r.id).order('columna')
    const filas = fact.data as unknown as { columna: number; monto: string | null; factor: string }[]
    expect(filas).toHaveLength(30)
    expect(filas.every((f) => f.monto === null)).toBe(true)
    expect(Object.fromEntries(filas.filter((f) => f.factor !== '0.00000000').map((f) => [f.columna, f.factor]))).toEqual({
      8: '0.52277431',
      9: '0.17400052',
      11: '0.30322517',
    })
  })

  it('J6 · suma 1,05000000 (escenario 2): la base la rechaza con su suma y el mensaje apunta a la suma', async () => {
    const r = await grabarPorFactores(maria, { ...CABECERA, fecha_pago: '04-01-2025' }, { 8: '0.6', 9: '0.2', 11: '0.25' })
    expect(r).toMatchObject({
      ok: false,
      error: { codigo: 'SUMA_FACTORES_EXCEDE', destino: { tipo: 'suma' }, mensaje: 'La suma de los factores 8 a 16 es 1,05000000 y no puede superar 1.' },
    })
  })

  it('J6 · aislamiento: Andrés no ve la calificación de María', async () => {
    expect(creada).not.toBeNull()
    const v = await andres.from('v_calificaciones_vigentes').select('id').eq('id', creada!)
    expect(v.error).toBeNull()
    expect(v.data).toEqual([])
    const t = await andres.from('calificaciones').select('id').eq('id', creada!)
    expect(t.data).toEqual([])
  })

  it('J6 · privado no se expone: /rpc/preparar_calificacion no existe en public y el esquema privado se rechaza (adenda de D24, Z-4)', async () => {
    const enPublic = await postgrest(maria, 'rpc/preparar_calificacion', {
      method: 'POST',
      body: JSON.stringify({ p_cabecera: CABECERA, p_exige_calculo: false }),
    })
    expect(enPublic.status).toBe(404)
    expect(enPublic.cuerpo.code).toBe('PGRST202')

    const conPerfil = await postgrest(maria, 'rpc/preparar_calificacion', { method: 'GET', headers: { 'Accept-Profile': 'privado' } })
    expect(conPerfil.status).toBe(406)
    expect(conPerfil.cuerpo.code).toBe('PGRST106')
    expect(conPerfil.cuerpo.message).toBe('Invalid schema: privado')
    // La pista de PostgREST nombra los esquemas expuestos: siguen siendo solo public y graphql_public
    expect(conPerfil.cuerpo.hint).toBe('Only the following schemas are exposed: public, graphql_public')
  })

  it('J6 · María borra su calificación de prueba (RLS calif_delete) y ya no está', async () => {
    const b = await maria.from('calificaciones').delete().eq('id', creada!).select('id')
    expect(b.error).toBeNull()
    expect(b.data).toHaveLength(1)
    creada = null
  })
})
