/**
 * HU-15 · RF-18/RF-19 «Consultar y exportar calificaciones (auditor)» — pruebas contra la API REAL.
 *
 * SOLO LECTURA: no inserta, modifica ni elimina ningún registro en la nube.
 * Inicia sesión como Jorge (auditor) y María (analista, Corredora X) y ejecuta
 * `consultarTodasParaExportar` y `consultarCalificaciones` con el JWT real de cada uno.
 * Ejecutar con: npm run test:api
 * Sin credenciales en app/.env.test.local, se omite y no rompe la CI.
 *
 * Nota sobre aislamiento del analista: el aislamiento completo por corredora
 * (María vs. Andrés, todos los filtros y orígenes) ya está cubierto en HU-05
 * (`app/src/api/consulta.apitest.ts`, pruebas G5 Escenarios 1–2 y N2). Aquí se
 * confirma además que `consultarTodasParaExportar` respeta la misma RLS para María.
 */
import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { afterAll, beforeAll, describe, expect, it } from 'vitest'
import {
  POR_PAGINA,
  consultarCalificaciones,
  consultarTodasParaExportar,
  ultimaPagina,
  type FilaCalificacion,
  type FiltrosCalificaciones,
} from '../calificaciones/consulta.ts'
import type { Database } from '../lib/database.types.ts'

const url = process.env.VITE_SUPABASE_URL ?? ''
const clave = process.env.VITE_SUPABASE_PUBLISHABLE_KEY ?? ''
const AUDITOR = { email: process.env.PRUEBA_AUDITOR_CORREO ?? '', password: process.env.PRUEBA_AUDITOR_CLAVE ?? '' }
const ANALISTA = { email: process.env.PRUEBA_X_CORREO ?? '', password: process.env.PRUEBA_X_CLAVE ?? '' }
const hayCredenciales = Boolean(url && clave && AUDITOR.email && AUDITOR.password && ANALISTA.email && ANALISTA.password)

type Cliente = SupabaseClient<Database>

async function entrar(cred: { email: string; password: string }): Promise<Cliente> {
  const cliente = createClient<Database>(url, clave, { auth: { persistSession: false, autoRefreshToken: false } })
  const { error } = await cliente.auth.signInWithPassword(cred)
  if (error) throw new Error(`No se pudo iniciar sesión como ${cred.email}: ${error.message}`)
  // D12: la sesión debe quedar registrada como la única vigente del usuario.
  const { data, error: e } = await cliente.rpc('registrar_actividad', { p_navegador: 'Prueba API HU-15 (Vitest)', p_actividad: true })
  if (e) throw e
  const estado = (data as { estado?: string } | null)?.estado
  if (estado !== 'vigente') {
    await cliente.auth.signOut({ scope: 'local' })
    throw new Error(`La sesión de ${cred.email} no quedó vigente (${estado}). ¿Está abierta en un navegador? Ciérrala y repite.`)
  }
  return cliente
}

async function miCorredora(c: Cliente): Promise<number> {
  const { data: u } = await c.auth.getUser()
  const { data, error } = await c.from('usuarios').select('corredor_id').eq('id', u.user!.id).single()
  if (error || data?.corredor_id == null) throw new Error('El analista de prueba no tiene corredora')
  return data.corredor_id
}

async function todasLasPaginasGrilla(c: Cliente, filtros: FiltrosCalificaciones): Promise<{ filas: FilaCalificacion[]; total: number }> {
  const primera = await consultarCalificaciones(c, filtros, 1)
  if (!primera.ok) throw new Error(primera.mensaje)
  const filas = [...primera.filas]
  const totalPaginas = ultimaPagina(primera.total)
  for (let p = 2; p <= totalPaginas; p++) {
    const siguiente = await consultarCalificaciones(c, filtros, p)
    if (!siguiente.ok) throw new Error(siguiente.mensaje)
    filas.push(...siguiente.filas)
  }
  return { filas, total: primera.total }
}

const BASE: FiltrosCalificaciones = { mercado: 'AC', origen: 'TODOS', ejercicio: 2025 }

describe.skipIf(!hayCredenciales)('HU-15 por la API real (exportación paginada de solo lectura)', () => {
  let jorge: Cliente
  let maria: Cliente
  let cx: number

  beforeAll(async () => {
    jorge = await entrar(AUDITOR)
    maria = await entrar(ANALISTA)
    cx = await miCorredora(maria)
  })

  afterAll(async () => {
    await jorge?.auth.signOut({ scope: 'local' })
    await maria?.auth.signOut({ scope: 'local' })
  })

  it('auditor (Jorge): consultarTodasParaExportar con lote = 3 da el mismo total que consultarCalificaciones, con ids únicos y en el orden de la grilla', async () => {
    const grilla = await todasLasPaginasGrilla(jorge, BASE)
    expect(grilla.total).toBeGreaterThan(3) // garantiza al menos 2 bloques con lote = 3

    const exp = await consultarTodasParaExportar(jorge, BASE, { lote: 3 })
    if (!exp.ok) throw new Error(`${exp.motivo}: ${exp.mensaje}`)

    expect(exp.total).toBe(grilla.total)
    expect(exp.filas).toHaveLength(grilla.total)

    const idsExportados = exp.filas.map((f) => f.id)
    const idsGrilla = grilla.filas.map((f) => f.id)
    expect(new Set(idsExportados).size).toBe(idsExportados.length)
    expect(idsExportados).toEqual(idsGrilla)

    // RF-18: el auditor ve oficiales (corredorId === null) y calificaciones de corredoras
    expect(exp.filas.some((f) => f.corredorId === null)).toBe(true)
    expect(exp.filas.some((f) => f.corredorId !== null)).toBe(true)
    expect(POR_PAGINA).toBeGreaterThan(3)
  })

  it('auditor (Jorge): con tope = 2 responde motivo «limite» antes de iterar', async () => {
    const r = await consultarTodasParaExportar(jorge, BASE, { lote: 3, tope: 2 })
    expect(r).toMatchObject({ ok: false, motivo: 'limite' })
  })

  it('analista (María): consultarTodasParaExportar solo trae oficiales o filas de su corredora (complementa G5/N2 de consulta.apitest.ts)', async () => {
    const grilla = await todasLasPaginasGrilla(maria, BASE)
    const exp = await consultarTodasParaExportar(maria, BASE, { lote: 3 })
    if (!exp.ok) throw new Error(`${exp.motivo}: ${exp.mensaje}`)

    expect(exp.total).toBe(grilla.total)
    expect(exp.filas.map((f) => f.id)).toEqual(grilla.filas.map((f) => f.id))
    // Ninguna fila pertenece a otra corredora distinta de cx
    expect(exp.filas.filter((f) => f.corredorId !== null && f.corredorId !== cx)).toEqual([])
  })
})
