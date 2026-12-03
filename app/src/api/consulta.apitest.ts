/**
 * HU-05 · Consultar calificaciones — pruebas contra la API REAL (G5, G6 y G7).
 *
 * Inician sesión de verdad como María (Corredora X) y Andrés (Corredora Y) y
 * ejecutan EXACTAMENTE las funciones que usa la app (calificaciones/consulta.ts)
 * con el token de cada uno. Ejecutar con: npm run test:api
 * Sin credenciales en app/.env.test.local, se omiten y no rompen la CI.
 *
 * Bitácora: cada ejecución deja 4 registros de María, todos sobre datos de
 * prueba de la Corredora X:
 *   G7 (a) 2 UPDATE: cambia la descripción de su ajuste de ADP y la restaura.
 *   G7 (d) 1 INSERT y 1 DELETE: crea un ajuste de AIG y lo elimina.
 */
import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { afterAll, beforeAll, describe, expect, it } from 'vitest'
import {
  TEMA_OFICIAL,
  consultarCalificaciones,
  suscribirAvisos,
  temaCorredora,
  type FiltroOrigen,
  type FiltrosCalificaciones,
} from '../calificaciones/consulta.ts'
import type { Database } from '../lib/database.types.ts'

const url = process.env.VITE_SUPABASE_URL ?? ''
const clave = process.env.VITE_SUPABASE_PUBLISHABLE_KEY ?? ''
const X = { email: process.env.PRUEBA_X_CORREO ?? '', password: process.env.PRUEBA_X_CLAVE ?? '' }
const Y = { email: process.env.PRUEBA_Y_CORREO ?? '', password: process.env.PRUEBA_Y_CLAVE ?? '' }
const hayCredenciales = Boolean(url && clave && X.email && X.password && Y.email && Y.password)

type Cliente = SupabaseClient<Database>
const nuevoCliente = (): Cliente => createClient<Database>(url, clave, { auth: { persistSession: false, autoRefreshToken: false } })

async function entrar(cred: { email: string; password: string }): Promise<Cliente> {
  const cliente = nuevoCliente()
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

async function miCorredora(c: Cliente): Promise<number> {
  const { data: u } = await c.auth.getUser()
  const { data, error } = await c.from('usuarios').select('corredor_id').eq('id', u.user!.id).single()
  if (error || data?.corredor_id == null) throw new Error('El usuario de prueba no tiene corredora')
  return data.corredor_id
}

const ANIO = 2025
const BASE: FiltrosCalificaciones = { mercado: 'AC', origen: 'TODOS', ejercicio: ANIO }
/**
 * Llave completa (instrumento + fecha de pago + secuencia) de las oficiales que usan G5 y G7.
 * Desde M3 de HU-11 la Corredora X tiene además una AIG y una ADP cargadas por CSV con otra
 * fecha y secuencia (D27 adenda 5, Z-13): buscar solo por instrumento ya no identifica la fila.
 * fechaPago va como la entrega la vista (texto DD-MM-AAAA); la tabla la guarda como date.
 */
const LLAVE = {
  ADP: { instrumento: 'ADP', fechaPago: '01-04-2025', secuencia: 133947 },
  ADPCL: { instrumento: 'ADPCL', fechaPago: '01-04-2025', secuencia: 133948 },
  AIG: { instrumento: 'AIG', fechaPago: '31-03-2025', secuencia: 134636 },
} as const
const FECHA_ADP_TABLA = '2025-04-01'
type LlaveFila = { instrumento: string; fechaPago: string; secuencia: number }
const llave = (f: LlaveFila) => `${f.instrumento}|${f.fechaPago}|${f.secuencia}`
const esperar = (ms: number) => new Promise((r) => setTimeout(r, ms))

/** Espera a que cada tema llegue a un estado final (SUBSCRIBED, CHANNEL_ERROR, TIMED_OUT o CLOSED). */
function escuchar(c: Cliente, temas: string[]) {
  const estados: Record<string, string> = {}
  const avisos = { n: 0 }
  const cancelar = suscribirAvisos(c, temas, () => avisos.n++, 300, (t, e) => (estados[t] = e))
  const listo = async () => {
    for (let i = 0; i < 100 && temas.some((t) => !estados[t]); i++) await esperar(100)
    return estados
  }
  return { avisos, estados, listo, cancelar }
}

describe.skipIf(!hayCredenciales)('HU-05 por la API real (consulta.ts con el JWT de cada usuario)', () => {
  let maria: Cliente
  let andres: Cliente
  let cx: number
  let cy: number

  beforeAll(async () => {
    maria = await entrar(X)
    andres = await entrar(Y)
    cx = await miCorredora(maria)
    cy = await miCorredora(andres)
  })

  afterAll(async () => {
    await maria?.removeAllChannels()
    await andres?.removeAllChannels()
    await maria?.auth.signOut({ scope: 'local' })
    await andres?.auth.signOut({ scope: 'local' })
  })

  // ---------- G5 · Escenarios 1 y 2 con la consulta de la app ----------
  it('G5 · Escenario 1: María ve sus ajustes de ADP y ADPCL y las oficiales AGG y AIG, con F8 a F37 y el origen', async () => {
    const r = await consultarCalificaciones(maria, BASE, 1)
    if (!r.ok) throw new Error(r.mensaje)
    const porLlave = Object.fromEntries(r.filas.map((f) => [llave(f), f]))
    expect(porLlave[llave(LLAVE.ADP)]).toMatchObject({ origen: 'MANUAL', corredorId: cx, esAjusteLocal: true })
    expect(porLlave[llave(LLAVE.ADPCL)]).toMatchObject({ origen: 'MANUAL', corredorId: cx, esAjusteLocal: true })
    // AGG: desde M2 de la HU-08 (D25 E-9) María tiene su ajuste; lo comprueba N2 (HU-09, Z-3).
    expect(porLlave[llave(LLAVE.AIG)]).toMatchObject({ origen: 'SISTEMA', corredorId: null })
    for (const f of r.filas) expect(f.factores).toHaveLength(30)
    // Escenario 2: la ADP oficial aparece una sola vez, su versión local, nunca la oficial.
    expect(r.filas.filter((f) => llave(f) === llave(LLAVE.ADP))).toHaveLength(1)
    expect(r.total).toBe(r.filas.length)
  })

  it('G5 · Escenario 2: Andrés no recibe ninguna fila de la Corredora X con ningún filtro', async () => {
    const origenes: FiltroOrigen[] = ['TODOS', 'SISTEMA', 'MANUAL', 'ARCHIVO']
    for (const ejercicio of [ANIO, ANIO - 1, 2000]) {
      for (const origen of origenes) {
        const r = await consultarCalificaciones(andres, { mercado: 'AC', origen, ejercicio }, 1)
        if (!r.ok) throw new Error(r.mensaje)
        expect(r.filas.filter((f) => f.corredorId === cx)).toEqual([])
      }
    }
    const r = await consultarCalificaciones(andres, BASE, 1)
    if (!r.ok) throw new Error(r.mensaje)
    expect(r.filas.find((f) => f.instrumento === 'ADP')).toMatchObject({ corredorId: null, origen: 'SISTEMA' })
  })

  // ---------- N2 · HU-09: el origen y el ajuste con la consulta de la app (D26 O-3) ----------
  it('N2 · María ve AGG como su ajuste (Manual + es_ajuste_local) y Andrés ve AGG como oficial (Sistema, sin ajuste)', async () => {
    const m = await consultarCalificaciones(maria, BASE, 1)
    if (!m.ok) throw new Error(m.mensaje)
    const deMaria = m.filas.filter((f) => f.instrumento === 'AGG')
    expect(deMaria).toHaveLength(1)
    expect(deMaria[0]).toMatchObject({ origen: 'MANUAL', corredorId: cx, esAjusteLocal: true })

    const a = await consultarCalificaciones(andres, BASE, 1)
    if (!a.ok) throw new Error(a.mensaje)
    const deAndres = a.filas.filter((f) => f.instrumento === 'AGG')
    expect(deAndres).toHaveLength(1)
    expect(deAndres[0]).toMatchObject({ origen: 'SISTEMA', corredorId: null, esAjusteLocal: false })
    // ninguna fila de Andrés es un ajuste de otra corredora
    expect(a.filas.filter((f) => f.esAjusteLocal && f.corredorId !== cy)).toEqual([])
  })

  it('G5 · Escenario 3: origen Archivo sin datos devuelve 0 filas, sin error', async () => {
    // Desde M3 de HU-11 María sí tiene filas de origen Archivo (carga 47, D27 adenda 5, Z-13);
    // Andrés (Corredora Y) no tiene ninguna, así que es él quien consulta el caso «sin datos».
    const r = await consultarCalificaciones(andres, { ...BASE, origen: 'ARCHIVO' }, 1)
    expect(r).toEqual({ ok: true, filas: [], total: 0, pagina: 1 })
  })

  // ---------- G6 · Entrada maliciosa dentro del largo permitido (A03, D20 G-2) ----------
  it('G6 · consulta.ts rechaza la entrada maliciosa antes de llamar a la base', async () => {
    for (const mercado of ["AC' OR '1'='1", "'-", 'A;'])
      expect(await consultarCalificaciones(andres, { ...BASE, mercado }, 1)).toMatchObject({ ok: false, motivo: 'entrada' })
  })

  it('G6 · directo a la API: 0 filas o un 4xx controlado, nunca un 500 ni filas de otra corredora', async () => {
    const intentos = [
      andres.from('v_calificaciones_vigentes').select('id, corredor_id').eq('mercado', "'-"),
      andres.from('v_calificaciones_vigentes').select('id, corredor_id').eq('mercado', "AC' OR '1'='1"),
      andres.from('v_calificaciones_vigentes').select('id, corredor_id').eq('mercado', 'AC),corredor_id.eq.(' + cx),
      andres.from('v_calificaciones_vigentes').select('id, corredor_id').eq('origen', "SISTEMA' OR 1=1--" as never),
      andres.from('v_calificaciones_vigentes').select('id, corredor_id').eq('ejercicio', '2025 OR 1=1' as never),
    ]
    for (const r of await Promise.all(intentos)) {
      expect(r.status).toBeLessThan(500)
      if (r.error) expect(r.status).toBeGreaterThanOrEqual(400)
      else expect((r.data ?? []).filter((f) => f.corredor_id === cx)).toEqual([])
      if (!r.error) expect(r.data).toEqual([])
    }
  })

  // ---------- G7 · Realtime privado (adenda de D22) ----------
  it('G7 (a) · María cambia la descripción de su ajuste y la restaura: María recibe el aviso y Andrés ninguno', async () => {
    const m = escuchar(maria, [TEMA_OFICIAL, temaCorredora(cx)])
    const a = escuchar(andres, [TEMA_OFICIAL, temaCorredora(cy)])
    expect(Object.values(await m.listo())).toEqual(['SUBSCRIBED', 'SUBSCRIBED'])
    expect(Object.values(await a.listo())).toEqual(['SUBSCRIBED', 'SUBSCRIBED'])

    const { data: ajuste, error } = await maria
      .from('calificaciones')
      .select('id, descripcion')
      .eq('instrumento', LLAVE.ADP.instrumento)
      .eq('fecha_pago', FECHA_ADP_TABLA)
      .eq('secuencia_evento', LLAVE.ADP.secuencia)
      .eq('corredor_id', cx)
      .single()
    expect(error).toBeNull()
    const original = ajuste!.descripcion
    const u1 = await maria.from('calificaciones').update({ descripcion: `${original} (G7)` }).eq('id', ajuste!.id)
    const u2 = await maria.from('calificaciones').update({ descripcion: original }).eq('id', ajuste!.id)
    expect(u1.error).toBeNull()
    expect(u2.error).toBeNull()
    await esperar(3000)

    expect(m.avisos.n).toBeGreaterThanOrEqual(1)
    expect(a.avisos.n).toBe(0)
    m.cancelar()
    a.cancelar()
  })

  it('G7 (b) · Andrés no puede unirse al tema de la Corredora X', async () => {
    const a = escuchar(andres, [temaCorredora(cx)])
    const estados = await a.listo()
    a.cancelar()
    expect(estados[temaCorredora(cx)]).not.toBe('SUBSCRIBED')
  })

  it('G7 (c) · sin sesión (solo la clave publicable) no se une a ningún tema privado', async () => {
    const anonimo = nuevoCliente()
    const n = escuchar(anonimo, [TEMA_OFICIAL, temaCorredora(cx), temaCorredora(cy)])
    const estados = await n.listo()
    n.cancelar()
    await anonimo.removeAllChannels()
    expect(Object.values(estados).filter((e) => e === 'SUBSCRIBED')).toEqual([])
  })

  it('G7 (d) · María crea un ajuste y lo elimina: Andrés no recibe el DELETE (ni el INSERT)', async () => {
    const m = escuchar(maria, [TEMA_OFICIAL, temaCorredora(cx)])
    const a = escuchar(andres, [TEMA_OFICIAL, temaCorredora(cy)])
    await m.listo()
    expect(Object.values(await a.listo())).toEqual(['SUBSCRIBED', 'SUBSCRIBED'])

    const { data: oficial } = await maria.from('calificaciones').select('id').eq('instrumento', 'AIG').is('corredor_id', null).single()
    const creado = await maria.rpc('ajustar_calificacion_oficial', { p_oficial_id: oficial!.id, p_factores: {}, p_descripcion: 'Ajuste temporal G7 (HU-05)' })
    expect(creado.error).toBeNull()
    await esperar(1500)
    const avisosTrasCrear = m.avisos.n
    const borrado = await maria.from('calificaciones').delete().eq('id', creado.data as number).select('id')
    expect(borrado.error).toBeNull()
    expect(borrado.data).toHaveLength(1)
    await esperar(3000)

    expect(avisosTrasCrear).toBeGreaterThanOrEqual(1)
    expect(m.avisos.n).toBeGreaterThan(avisosTrasCrear)
    expect(a.avisos.n).toBe(0)
    m.cancelar()
    a.cancelar()
  })
})
