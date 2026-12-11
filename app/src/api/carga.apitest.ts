/**
 * HU-11 · Carga de factores por CSV — prueba contra la API REAL (Q6).
 *
 * Inicia sesión de verdad como María (Corredora X) y Andrés (Corredora Y) y usa
 * EXACTAMENTE las funciones de la pantalla (lib/csv.ts y calificaciones/carga.ts)
 * con el token de cada uno. Ejecutar con: npm run test:api
 * Sin credenciales en app/.env.test.local, se omite y no rompe la CI.
 *
 * Lo que deja cada ejecución en la nube (anotado en la auditoría):
 *  - por diseño (D27 A-7), 1 objeto en Storage y 1 registro en cargas_masivas,
 *    que el analista no puede borrar;
 *  - la bitácora de María: 2 INSERT y 2 DELETE (las 2 filas se graban y se eliminan).
 * P11 (adenda 3 de D27) solo valida: no escribe nada.
 */
import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { afterAll, beforeAll, describe, expect, it } from 'vitest'
import { BUCKET_CARGAS, grabarCarga, miCorredora, rutaUnica, subirArchivo, validarEnBase } from '../calificaciones/carga.ts'
import { eliminar, versionDe } from '../calificaciones/mantencion.ts'
import { ENCABEZADO_EJEMPLO, leerCsv } from '../lib/csv.ts'
import { FILAS_MAXIMAS } from '../lib/formatoCsv.ts'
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

const DESCRIPCION = 'PRUEBA API HU11 Q6'
const vacios = Array.from({ length: 26 }, () => '').join(';')
const CSV = [
  ENCABEZADO_EJEMPLO,
  `2024;AC;ADP;10-01-2024;910001;${DESCRIPCION};0,6;0,4;;;${vacios}`,
  `2024;AC;ADP;11-01-2024;910002;${DESCRIPCION};0,25;;;0,75;${vacios}`,
].join('\r\n')

describe.skipIf(!hayCredenciales)('HU-11 por la API real (csv.ts y carga.ts con el JWT de cada usuario)', () => {
  let maria: Cliente
  let andres: Cliente
  let cx: number
  let cy: number
  let ruta = ''
  let cargaId = 0

  beforeAll(async () => {
    maria = await entrar(X)
    andres = await entrar(Y)
    cx = (await miCorredora(maria)) ?? NaN
    cy = (await miCorredora(andres)) ?? NaN
  })

  afterAll(async () => {
    // Limpieza: María elimina sus filas de prueba con eliminar_calificacion (HU-08)
    const f = await maria?.from('calificaciones').select('id, creado_en, modificado_en').eq('descripcion', DESCRIPCION)
    for (const x of f?.data ?? []) await eliminar(maria, x.id, versionDe(x.modificado_en, x.creado_en))
    await maria?.auth.signOut({ scope: 'local' })
    await andres?.auth.signOut({ scope: 'local' })
  })

  it('Q6 · María lee un CSV chico, lo sube a su carpeta, lo valida y lo graba', async () => {
    const leido = leerCsv(CSV)
    expect(leido.erroresArchivo).toEqual([])
    expect(leido.errores).toEqual([])
    const v = await validarEnBase(maria, leido.filas)
    expect(v).toEqual({ ok: true, errores: [] })
    ruta = rutaUnica(cx, 'prueba_api_hu11_q6.csv')
    const s = await subirArchivo(maria, ruta, new Blob([CSV], { type: 'text/csv' }))
    expect(s).toEqual({ ok: true, ruta })
    const g = await grabarCarga(maria, 'prueba_api_hu11_q6.csv', ruta, leido.filas)
    if (!g.ok) throw new Error(g.mensaje)
    cargaId = g.cargaId
    expect(g).toMatchObject({ insertadas: 2, actualizadas: 0 })
    const filas = await maria.from('calificaciones').select('origen, carga_id, corredor_id').eq('descripcion', DESCRIPCION)
    expect(filas.data).toEqual([
      { origen: 'ARCHIVO', carga_id: cargaId, corredor_id: cx },
      { origen: 'ARCHIVO', carga_id: cargaId, corredor_id: cx },
    ])
  })

  it('Q6 · Andrés no ve las filas, la carga ni el archivo de María', async () => {
    const c = await andres.from('calificaciones').select('id').eq('descripcion', DESCRIPCION)
    expect(c.data).toEqual([])
    const v = await andres.from('v_calificaciones_vigentes').select('id').eq('descripcion', DESCRIPCION)
    expect(v.data).toEqual([])
    const k = await andres.from('cargas_masivas').select('id').eq('id', cargaId)
    expect(k.data).toEqual([])
    const d = await andres.storage.from(BUCKET_CARGAS).download(ruta)
    expect(d.data).toBeNull()
  })

  it('Q6 · S1: una ruta de otra corredora y un .txt se rechazan; grabar con una ruta ajena da ARCHIVO_NO_ENCONTRADO', async () => {
    const ajena = await subirArchivo(maria, rutaUnica(cy, 'ajena.csv'), new Blob([CSV], { type: 'text/csv' }))
    expect(ajena.ok).toBe(false)
    const txt = await maria.storage.from(BUCKET_CARGAS).upload(`${cx}/prueba_q6.txt`, new Blob(['hola'], { type: 'text/plain' }), { upsert: false })
    expect(txt.error).not.toBeNull()
    const g = await grabarCarga(maria, 'q6.csv', `${cy}/no_es_mia.csv`, leerCsv(CSV).filas)
    expect(g).toMatchObject({ ok: false, codigo: 'ARCHIVO_NO_ENCONTRADO' })
  })

  it('P11 · adenda 3 de D27: la base valida 3.000 filas y rechaza 3.001 con el mensaje del límite (sin grabar)', async () => {
    // 3.000 filas leídas como en la pantalla, con llaves distintas (fecha y secuencia)
    const lineas = Array.from({ length: FILAS_MAXIMAS }, (_, i) =>
      `2024;AC;ADP;${String((i % 28) + 1).padStart(2, '0')}-02-2024;${920001 + i};PRUEBA API HU11 P11;0,6;0,4;;;${vacios}`,
    )
    const justo = leerCsv([ENCABEZADO_EJEMPLO, ...lineas].join('\r\n'))
    expect(justo.erroresArchivo).toEqual([])
    expect(justo.filas).toHaveLength(FILAS_MAXIMAS)
    const v = await validarEnBase(maria, justo.filas)
    expect(v).toEqual({ ok: true, errores: [] })
    // 3.001: el navegador no las deja pasar; aquí se mandan igual para probar el tope de la base
    const deMas = [...justo.filas, { ...justo.filas[0], fila: String(FILAS_MAXIMAS + 2), sec_eve: '929999' }]
    expect(await validarEnBase(maria, deMas)).toEqual({ ok: false, mensaje: 'El archivo tiene más de 3.000 filas.' })
  }, 60_000)
})
