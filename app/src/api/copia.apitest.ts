/**
 * HU-10 · Copiar una calificación como base — prueba contra la API REAL (C2).
 *
 * Inicia sesión de verdad como María (Corredora X) y Andrés (Corredora Y) y
 * recorre el mismo camino que la pantalla, con las funciones de la app:
 * cargarCalificacion → valoresParaCopia → cabeceraParaBase / construirFactores →
 * grabarPorFactores, y al final eliminar. Ejecutar con: npm run test:api.
 * Sin credenciales en app/.env.test.local, se omite y no rompe la CI.
 *
 * Busca siempre por id o por la llave completa, nunca solo por instrumento
 * (Z-13 de D27). Lo que deja cada ejecución (anotado en la auditoría): la copia
 * de AIG con la secuencia 900010 se crea y se BORRA, así que la bitácora suma
 * 1 INSERT y 1 DELETE de María. La oficial AIG (44) no cambia.
 */
import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { afterAll, beforeAll, describe, expect, it } from 'vitest'
import { valoresParaCopia } from '../calificaciones/copia.ts'
import {
  cabeceraParaBase,
  construirFactores,
  consultarInstrumento,
  grabarPorFactores,
  MENSAJE_OFICIAL_EXISTE,
} from '../calificaciones/ingreso.ts'
import { cargarCalificacion, eliminar, type CalificacionCargada } from '../calificaciones/mantencion.ts'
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

// La oficial AIG de la nube, por id y por su llave completa.
const OFICIAL_AIG = 44
const LLAVE_AIG = { ejercicio: 2025, mercado: 'AC', instrumento: 'AIG', fecha_pago: '2025-03-31', secuencia_evento: 134636 }
const SECUENCIA_COPIA = '900010'

describe.skipIf(!hayCredenciales)('HU-10 por la API real (copia con las funciones de la pantalla y el JWT de cada usuario)', () => {
  let maria: Cliente
  let andres: Cliente
  let oficialAntes: CalificacionCargada
  let copia: number | null = null

  beforeAll(async () => {
    maria = await entrar(X)
    andres = await entrar(Y)
  })

  afterAll(async () => {
    // Limpieza si una prueba falló a medio camino (RLS calif_delete, por id).
    if (copia !== null) await maria?.from('calificaciones').delete().eq('id', copia)
    await maria?.auth.signOut({ scope: 'local' })
    await andres?.auth.signOut({ scope: 'local' })
  })

  /** Cabecera y factores tal como los enviaría el formulario en modo copia. */
  async function envioDeCopia(secuencia: string, escritos: Record<number, string> = {}) {
    const v = valoresParaCopia(oficialAntes)
    const instrumento = await consultarInstrumento(maria, v.cabecera.instrumento)
    expect(instrumento).toEqual({ tipo: 'inscrito', mercado: 'AC' })
    return {
      pestana: v.pestana,
      // Lo que el formulario trae de la oficial, tal cual (texto exacto, RNF-02).
      deLaOficial: construirFactores(v.factores).factores,
      cabecera: cabeceraParaBase({ ...v.cabecera, secuencia }, instrumento),
      // Lo que María escribe encima antes de grabar (adenda 3 de D28, Z-4 (a)).
      factores: construirFactores({ ...v.factores, ...escritos }).factores,
    }
  }

  it('(a) María copia la oficial AIG, escribe F8 = 1 y la secuencia 900010: fila nueva de Corredora X, MANUAL y sin vínculo; la oficial no cambia', async () => {
    oficialAntes = await cargada(maria, OFICIAL_AIG)
    expect(oficialAntes).toMatchObject({ instrumento: 'AIG', fechaPago: '31-03-2025', secuencia: '134636', esOficial: true })
    expect(Object.keys(oficialAntes.factores)).toHaveLength(30)

    const envio = await envioDeCopia(SECUENCIA_COPIA, { 8: '1' })
    expect(envio.pestana).toBe('factores') // la oficial no tiene montos (D28 C-4)

    // El formulario llega con los 30 factores de la oficial: se comparan con lo
    // que hay en la base para la fila 44, no con un valor fijo (hoy son ceros, Z-4b).
    const enBase = await maria.from('factores').select('columna, factor::text').eq('calificacion_id', OFICIAL_AIG).order('columna')
    expect(enBase.error).toBeNull()
    const factoresEnBase = Object.fromEntries((enBase.data ?? []).map((f) => [f.columna, f.factor]))
    expect(Object.keys(factoresEnBase)).toHaveLength(30)
    expect(envio.deLaOficial).toEqual(factoresEnBase)
    // Lo enviado es lo de la oficial con F8 = 1 escrito por María.
    expect(envio.factores).toEqual({ ...factoresEnBase, 8: '1.00000000' })
    const r = await grabarPorFactores(maria, envio.cabecera, envio.factores)
    if (!r.ok) throw new Error(`La copia no se grabó: ${JSON.stringify(r.error)}`)
    expect(r.secuencia).toBe(SECUENCIA_COPIA)
    copia = r.id

    const { data: yo } = await maria.auth.getUser()
    const perfil = await maria.from('usuarios').select('corredor_id').eq('id', yo.user?.id ?? '').single()
    expect(perfil.error).toBeNull()
    const fila = await maria
      .from('calificaciones')
      .select('ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, origen, calificacion_oficial_id, carga_id, descripcion')
      .eq('id', copia)
      .single()
    expect(fila.error).toBeNull()
    expect(fila.data).toEqual({
      ...LLAVE_AIG,
      secuencia_evento: 900010,
      corredor_id: perfil.data?.corredor_id,
      origen: 'MANUAL',
      calificacion_oficial_id: null,
      carga_id: null,
      descripcion: oficialAntes.descripcion,
    })
    expect(perfil.data?.corredor_id).not.toBeNull()

    // Los 30 factores de la copia son los de la oficial, salvo F8 = 1 que escribió María.
    const nueva = await cargada(maria, copia)
    expect(nueva.factores).toEqual({ ...oficialAntes.factores, 8: '1.00000000' })
    expect(nueva.montos).toEqual({})

    // La oficial sigue igual: los mismos 30 factores y la misma versión.
    const oficialDespues = await cargada(maria, OFICIAL_AIG)
    expect(oficialDespues.factores).toEqual(oficialAntes.factores)
    expect(oficialDespues.version).toBe(oficialAntes.version)
  })

  it('(b) Andrés (Corredora Y) no ve la copia, ni en la vista ni en la tabla', async () => {
    expect(copia).not.toBeNull()
    const v = await andres.from('v_calificaciones_vigentes').select('id').eq('id', copia!)
    const t = await andres.from('calificaciones').select('id').eq('id', copia!)
    expect(v.error).toBeNull()
    expect(t.error).toBeNull()
    expect([...(v.data ?? []), ...(t.data ?? [])]).toEqual([])
  })

  it('(c) con la llave de la oficial, la copia responde el mensaje de C-6 y no graba nada', async () => {
    const envio = await envioDeCopia('134636')
    const r = await grabarPorFactores(maria, envio.cabecera, envio.factores)
    expect(r).toEqual({ ok: false, error: { codigo: 'CALIFICACION_OFICIAL_EXISTE', destino: { tipo: 'general' }, mensaje: MENSAJE_OFICIAL_EXISTE } })
    // Con la llave completa: solo la oficial.
    const filas = await maria
      .from('calificaciones')
      .select('id')
      .eq('ejercicio', LLAVE_AIG.ejercicio)
      .eq('mercado', LLAVE_AIG.mercado)
      .eq('instrumento', LLAVE_AIG.instrumento)
      .eq('fecha_pago', LLAVE_AIG.fecha_pago)
      .eq('secuencia_evento', LLAVE_AIG.secuencia_evento)
    expect(filas.error).toBeNull()
    expect(filas.data).toEqual([{ id: OFICIAL_AIG }])
  })

  it('(d) limpieza: María elimina la copia con la función de la app y ya no existe', async () => {
    expect(copia).not.toBeNull()
    const c = await cargada(maria, copia!)
    expect(await eliminar(maria, copia!, c.version)).toEqual({ ok: true })
    const queda = await maria.from('calificaciones').select('id').eq('id', copia!)
    expect(queda.data).toEqual([])
    copia = null
  })
})
