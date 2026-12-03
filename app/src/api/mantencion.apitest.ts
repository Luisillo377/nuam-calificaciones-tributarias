/**
 * HU-08 · Modificar y eliminar — prueba contra la API REAL (K6).
 *
 * Inicia sesión de verdad como María (Corredora X) y Andrés (Corredora Y) y
 * usa EXACTAMENTE las funciones de la app (calificaciones/ingreso.ts y
 * calificaciones/mantencion.ts) con el token de cada uno. Ejecutar con: npm run test:api
 * Sin credenciales en app/.env.test.local, se omite y no rompe la CI.
 *
 * Datos y bitácora que deja cada ejecución (anotado en la auditoría):
 *  - el instrumento no inscrito TAPIHU08 queda en el catálogo (se crea la primera vez);
 *  - TAPIHU08 se ingresa, se modifica por montos y por factores y se BORRA:
 *    1 INSERT, 3 UPDATE por montos (columnas 8 y 9 y la descripción), 30 UPDATE
 *    por factores (en cada columna el monto pasa a null; en la 8, la 9 y la 11
 *    cambia también el factor) y 1 DELETE = 35 registros de María;
 *  - carrera de H-1 sobre la oficial AIG (44): se crea el ajuste de Corredora X
 *    (1 INSERT y 1 UPDATE de la columna que ganó) y se BORRA (1 DELETE) = 3 registros.
 *  Total de K6: 38 registros de bitácora por ejecución (verificado el 30-nov). La oficial AIG no cambia.
 */
import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { afterAll, beforeAll, describe, expect, it } from 'vitest'
import { grabar } from '../calificaciones/ingreso.ts'
import { cargarCalificacion, eliminar, modificarPorFactores, modificarPorMontos, type CalificacionCargada } from '../calificaciones/mantencion.ts'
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

async function cargada(cliente: Cliente, id: number): Promise<CalificacionCargada> {
  const r = await cargarCalificacion(cliente, id)
  if (!r.ok || !('calificacion' in r)) throw new Error(`No se pudo cargar ${id}: ${JSON.stringify(r)}`)
  return r.calificacion
}

async function andresVe(andres: Cliente, id: number): Promise<number> {
  const v = await andres.from('v_calificaciones_vigentes').select('id').eq('id', id)
  const t = await andres.from('calificaciones').select('id').eq('id', id)
  expect(v.error).toBeNull()
  return (v.data?.length ?? 0) + (t.data?.length ?? 0)
}

const OFICIAL_AIG = 44

describe.skipIf(!hayCredenciales)('HU-08 por la API real (mantencion.ts con el JWT de cada usuario)', () => {
  let maria: Cliente
  let andres: Cliente
  let creada: number | null = null
  let ajuste: number | null = null

  beforeAll(async () => {
    maria = await entrar(X)
    andres = await entrar(Y)
  })

  afterAll(async () => {
    // Limpieza si una prueba falló a medio camino (RLS calif_delete).
    if (creada !== null) await maria?.from('calificaciones').delete().eq('id', creada)
    if (ajuste !== null) await maria?.from('calificaciones').delete().eq('id', ajuste)
    await maria?.auth.signOut({ scope: 'local' })
    await andres?.auth.signOut({ scope: 'local' })
  })

  it('K6 · María ingresa TAPIHU08 y Andrés no la ve', async () => {
    const r = await grabar(
      maria,
      { mercado: 'AC', ejercicio: '2025', instrumento: 'TAPIHU08', fecha_pago: '05-01-2025', descripcion: 'PRUEBA API HU08 K6', isfut: false },
      { 8: '100', 9: '100' },
    )
    if (!r.ok) throw new Error(r.error.mensaje)
    creada = r.id
    expect(await andresVe(andres, creada)).toBe(0)
  })

  it('K6 · modificar por montos (criterio 1): recalcula, fija modificado_en y cambia la versión', async () => {
    const antes = await cargada(maria, creada!)
    expect(antes.modificadoEn).toBeNull()
    const r = await modificarPorMontos(maria, creada!, { version: antes.version, descripcion: 'PRUEBA API HU08 K6 modificada' }, { 8: '100', 9: '300' })
    expect(r).toEqual({ ok: true, id: creada })
    const despues = await cargada(maria, creada!)
    expect(despues.factores[8]).toBe('0.25000000')
    expect(despues.factores[9]).toBe('0.75000000')
    expect(despues.montos[9]).toBe('300.00000000')
    expect(despues.descripcion).toBe('PRUEBA API HU08 K6 modificada')
    expect(despues.modificadoEn).not.toBeNull()
    expect(despues.version).not.toBe(antes.version)
    // la versión vieja ya no sirve (concurrencia real entre dos transacciones, adenda Z-6)
    const vieja = await modificarPorMontos(maria, creada!, { version: antes.version }, { 8: '100', 9: '100' })
    expect(vieja).toMatchObject({ ok: false, error: { codigo: 'CALIFICACION_DESACTUALIZADA' } })
    expect(await andresVe(andres, creada!)).toBe(0)
  })

  it('K6 · modificar por factores: los montos quedan en null; Andrés no puede modificar ni eliminar', async () => {
    const antes = await cargada(maria, creada!)
    const deAndres = await modificarPorFactores(andres, creada!, { version: antes.version }, { 8: '1' })
    expect(deAndres).toMatchObject({ ok: false, error: { codigo: 'CALIFICACION_NO_ENCONTRADA' } })
    const borrarAndres = await eliminar(andres, creada!, antes.version)
    expect(borrarAndres).toMatchObject({ ok: false, error: { codigo: 'CALIFICACION_NO_ENCONTRADA' } })

    const r = await modificarPorFactores(maria, creada!, { version: antes.version }, { 8: '0.4', 9: '0.5', 11: '0.1' })
    expect(r).toEqual({ ok: true, id: creada })
    const despues = await cargada(maria, creada!)
    expect(despues.montos).toEqual({})
    expect([despues.factores[8], despues.factores[9], despues.factores[11]]).toEqual(['0.40000000', '0.50000000', '0.10000000'])
    expect(await andresVe(andres, creada!)).toBe(0)
  })

  it('K6 · eliminar (criterio 2): desaparece solo esa fila; con versión vieja no se elimina', async () => {
    const actual = await cargada(maria, creada!)
    const vieja = await eliminar(maria, creada!, '2000-01-01T00:00:00+00:00')
    expect(vieja).toMatchObject({ ok: false, error: { codigo: 'CALIFICACION_DESACTUALIZADA' } })
    expect(await eliminar(maria, creada!, actual.version)).toEqual({ ok: true })
    const ya = await cargarCalificacion(maria, creada!)
    expect(ya).toMatchObject({ ok: false, motivo: 'no_encontrada' })
    creada = null
  })

  it('K6 · la oficial no se elimina y la carrera de H-1 no pisa un ajuste: de dos grabados a la vez, uno gana y el otro recibe CALIFICACION_DESACTUALIZADA', async () => {
    const oficial = await cargada(maria, OFICIAL_AIG)
    expect(oficial.esOficial).toBe(true)
    expect(await eliminar(maria, OFICIAL_AIG, oficial.version)).toMatchObject({ ok: false, error: { codigo: 'OFICIAL_NO_SE_ELIMINA' } })

    // Dos pantallas abiertas sobre la misma oficial (misma versión) graban al mismo tiempo.
    const [a, b] = await Promise.all([
      modificarPorFactores(maria, OFICIAL_AIG, { version: oficial.version }, { 8: '1' }),
      modificarPorFactores(maria, OFICIAL_AIG, { version: oficial.version }, { 11: '1' }),
    ])
    const ganadores = [a, b].filter((x) => x.ok)
    const perdedores = [a, b].filter((x) => !x.ok)
    expect(ganadores).toHaveLength(1)
    expect(perdedores).toHaveLength(1)
    expect(perdedores[0]).toMatchObject({ ok: false, error: { codigo: 'CALIFICACION_DESACTUALIZADA' } })
    ajuste = (ganadores[0] as { ok: true; id: number }).id
    expect(ajuste).not.toBe(OFICIAL_AIG)

    // El ajuste tiene solo el cambio del ganador; la oficial sigue intacta y Andrés la ve igual.
    const delAjuste = await cargada(maria, ajuste)
    const unos = [delAjuste.factores[8], delAjuste.factores[11]].filter((f) => f === '1.00000000')
    expect(unos).toHaveLength(1)
    const v = await andres.from('v_calificaciones_vigentes').select('id, f08::text, f11::text').eq('id', OFICIAL_AIG)
    expect(v.data).toEqual([{ id: OFICIAL_AIG, f08: '0.00000000', f11: '0.00000000' }])

    // Volver a abrir la oficial lleva al ajuste (la grilla muestra el ajuste).
    expect(await cargarCalificacion(maria, OFICIAL_AIG)).toEqual({ ok: true, ajusteId: ajuste })

    // Limpieza: María elimina su ajuste y vuelve a ver la oficial.
    expect(await eliminar(maria, ajuste, delAjuste.version)).toEqual({ ok: true })
    ajuste = null
    // Llave completa de la oficial AIG: María tiene además la AIG 800001 cargada en M3 de HU-11 (D27 adenda 5, Z-13).
    const vuelve = await maria
      .from('v_calificaciones_vigentes')
      .select('id')
      .eq('instrumento', 'AIG')
      .eq('fecha_pago', '31-03-2025') // la vista entrega la fecha como texto DD-MM-AAAA
      .eq('secuencia_evento', 134636)
    expect(vuelve.data).toEqual([{ id: OFICIAL_AIG }])
  })
})
