/**
 * HU-13 · Carga de montos por CSV — prueba contra la API REAL (P13-API del encargo).
 *
 * Una carga chica de punta a punta como María (Corredora X), con EXACTAMENTE las
 * funciones de la pantalla (lib/csv.ts y calificaciones/carga.ts): lectura, lotes a
 * la tabla de preparación, revisión, página con los factores de la base, subida,
 * grabado, recarga sin duplicados y limpieza con Eliminar (HU-08). Andrés
 * (Corredora Y) no ve nada de María. Ejecutar con: npm run test:api
 * Sin credenciales en app/.env.test.local, se omite y no rompe la CI.
 *
 * Lo que deja cada ejecución en la nube (anotado en la auditoría de cierre):
 *  - por diseño (D27 A-7), 2 objetos en Storage y 2 registros en cargas_masivas
 *    (tipo MONTO), que el analista no puede borrar;
 *  - la bitácora de María: 2 INSERT, 2 UPDATE de la recarga y 2 DELETE.
 * carga_preparacion queda vacía: grabar consume lo preparado.
 */
import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { afterAll, beforeAll, describe, expect, it } from 'vitest'
import {
  BUCKET_CARGAS,
  descartarCargaPreparada,
  grabarCargaPreparada,
  miCorredora,
  paginaMontos,
  prepararYRevisarMontos,
  rutaUnica,
  subirArchivo,
} from '../calificaciones/carga.ts'
import { eliminar, versionDe } from '../calificaciones/mantencion.ts'
import { leerCsvMontos } from '../lib/csv.ts'
import { FORMATO_CARGA_MONTOS } from '../lib/formatoCsv.ts'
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
  const { data, error: e } = await cliente.rpc('registrar_actividad', { p_navegador: 'Prueba API (Vitest)', p_actividad: true })
  if (e) throw e
  if ((data as { estado?: string } | null)?.estado !== 'vigente') {
    await cliente.auth.signOut({ scope: 'local' })
    throw new Error(`La sesión de ${cred.email} no quedó vigente. ¿Está abierta en un navegador? Ciérrala y repite.`)
  }
  return cliente
}

const DESCRIPCION = 'PRUEBA API HU13 P13-API'
/** Los montos del ejemplo del HDU (P1 de la HU-06): F8 = 0,52277431 (RF-05). */
const MONTOS_HDU = '192770580;64161878;0;111812860;0;0;0;0;0;0;0;0;0;0;0;0;0;71298705;0;0;0;0;15837333;0;0;0;0;0;0;0'
const CSV = [
  FORMATO_CARGA_MONTOS.encabezado,
  `2024;AC;ADP;12-01-2024;913001;${DESCRIPCION};${MONTOS_HDU}`,
  `2024;AC;ADP;13-01-2024;913002;${DESCRIPCION};${MONTOS_HDU}`,
].join('\r\n')

describe.skipIf(!hayCredenciales)('HU-13 por la API real (P13-API: csv.ts y carga.ts con el JWT de cada usuario)', () => {
  let maria: Cliente
  let andres: Cliente
  let cx: number
  let cargaId = 0
  let ruta = ''
  const pendientes: string[] = []

  beforeAll(async () => {
    maria = await entrar(X)
    andres = await entrar(Y)
    cx = (await miCorredora(maria)) ?? NaN
  })

  afterAll(async () => {
    try {
      // Una carga preparada que no llegó a grabarse (si una prueba falló a medio camino)
      for (const c of pendientes) await descartarCargaPreparada(maria, c)
      // Limpieza: María elimina sus filas de prueba con eliminar_calificacion (HU-08)
      const f = await maria?.from('calificaciones').select('id, creado_en, modificado_en').eq('descripcion', DESCRIPCION)
      for (const x of f?.data ?? []) await eliminar(maria, x.id, versionDe(x.modificado_en, x.creado_en))
    } finally {
      await maria?.auth.signOut({ scope: 'local' })
      await andres?.auth.signOut({ scope: 'local' })
    }
  })

  /** El flujo de la pantalla: leer, preparar y revisar, primera página, subir y grabar. */
  async function cargar(nombre: string) {
    const leido = leerCsvMontos(CSV)
    expect(leido.erroresArchivo).toEqual([])
    expect(leido.errores).toEqual([])
    const carga = crypto.randomUUID()
    pendientes.push(carga)
    const revision = await prepararYRevisarMontos(maria, carga, leido.filas)
    if (!revision.ok) throw new Error(revision.mensaje)
    const pagina = await paginaMontos(maria, carga, 1)
    if (!pagina.ok) throw new Error(pagina.mensaje)
    const r = rutaUnica(cx, nombre)
    expect(await subirArchivo(maria, r, new Blob([CSV], { type: 'text/csv' }))).toEqual({ ok: true, ruta: r })
    const g = await grabarCargaPreparada(maria, nombre, r, carga, leido.filas.length)
    if (!g.ok) throw new Error(g.mensaje)
    pendientes.splice(pendientes.indexOf(carga), 1)
    return { revision, pagina, ruta: r, g }
  }

  it('P13-API · María revisa, ve los factores de la base (RF-05), sube y graba: 2 nuevas con origen ARCHIVO', async () => {
    const { revision, pagina, ruta: r, g } = await cargar('prueba_api_hu13.csv')
    ruta = r
    expect(revision.resumen).toEqual({ filas: 2, filasConError: 0, errores: 0, filasError: [] })
    expect(pagina.errores).toEqual([])
    expect(pagina.factores.get(2)?.[0]).toBe('0.52277431')
    expect(pagina.factores.get(3)?.[0]).toBe('0.52277431')
    expect(g).toMatchObject({ insertadas: 2, actualizadas: 0 })
    cargaId = g.cargaId
    const filas = await maria.from('calificaciones').select('id, origen, carga_id, corredor_id').eq('descripcion', DESCRIPCION)
    expect(filas.data?.map(({ origen, carga_id, corredor_id }) => ({ origen, carga_id, corredor_id }))).toEqual([
      { origen: 'ARCHIVO', carga_id: cargaId, corredor_id: cx },
      { origen: 'ARCHIVO', carga_id: cargaId, corredor_id: cx },
    ])
    // Montos y factores guardados: F8 con su monto del archivo y el factor de la base
    const f8 = await maria
      .from('factores')
      .select('monto, factor')
      .in('calificacion_id', (filas.data ?? []).map((x) => x.id))
      .eq('columna', 8)
    expect(f8.data?.map((x) => [Number(x.monto), Number(x.factor)])).toEqual([
      [192770580, 0.52277431],
      [192770580, 0.52277431],
    ])
    const k = await maria.from('cargas_masivas').select('tipo').eq('id', cargaId)
    expect(k.data).toEqual([{ tipo: 'MONTO' }])
  })

  it('P13-API · Recargar el mismo archivo no duplica: 0 nuevas, siguen 2 filas', async () => {
    const { g } = await cargar('prueba_api_hu13_recarga.csv')
    expect(g).toMatchObject({ insertadas: 0, actualizadas: 2 })
    const filas = await maria.from('calificaciones').select('id').eq('descripcion', DESCRIPCION)
    expect(filas.data).toHaveLength(2)
    const prep = await maria.from('carga_preparacion').select('posicion', { count: 'exact', head: true })
    expect(prep.count).toBe(0)
  })

  it('P13-API · Andrés no ve las filas, la carga ni el archivo de María', async () => {
    const c = await andres.from('calificaciones').select('id').eq('descripcion', DESCRIPCION)
    expect(c.data).toEqual([])
    const k = await andres.from('cargas_masivas').select('id').eq('id', cargaId)
    expect(k.data).toEqual([])
    const d = await andres.storage.from(BUCKET_CARGAS).download(ruta)
    expect(d.data).toBeNull()
  })
})
