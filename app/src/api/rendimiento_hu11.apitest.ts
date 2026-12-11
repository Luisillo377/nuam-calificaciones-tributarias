/**
 * HISTÓRICO (adenda 6 de D27): desde la migración 20261210160000_limite_carga_factores
 * la carga de factores admite hasta 3.000 filas (FILAS_MAXIMAS), y la base rechaza las
 * 10.000 de esta medición con CARGA_DEMASIADO_GRANDE. El archivo queda como evidencia
 * de la medición del 1-dic (grabar 34,0 s y 24,7 s, con 3 factores por fila) y ya NO
 * se corre; no se actualiza. El peor caso de 10.000 filas (30 factores con 8 decimales)
 * se midió el 10-dic: validar 10,3 s de mediana por la API, y por eso el límite bajó.
 * ---------------------------------------------------------------------------------
 * HU-11 · Medición ÚNICA por la API del grabado de 10.000 filas (adenda 2 de D27, Z-1).
 *
 * Se omite siempre, salvo con NUAM_RENDIMIENTO_HU11=1. La corre el usuario, con
 * el token de María desde app/.env.test.local (nadie copia credenciales):
 *
 *   $env:NUAM_RENDIMIENTO_HU11 = '1'
 *   npx vitest run --config vitest.api.config.ts src/api/rendimiento_hu11.apitest.ts
 *   Remove-Item Env:NUAM_RENDIMIENTO_HU11
 *
 * Mide desde el cliente, con las mismas funciones de la pantalla (carga.ts):
 *   (a) subir el archivo, validar y grabar 10.000 filas nuevas;
 *   (b) recargar las mismas 10.000 filas con otros factores.
 * Umbral: cada grabado en 45 s o menos (75 % del límite de 60 s).
 *
 * Datos ficticios: instrumentos existentes del mercado AC, ejercicio 2024 (sin
 * calificaciones reales), llaves distintas por fecha y secuencia (900001 en
 * adelante) y la descripción PRUEBAHU11_RENDIMIENTO.
 *
 * Limpieza en la misma corrida: María elimina sus filas con eliminar_calificacion
 * (el camino de la HU-08), con 8 llamadas a la vez como máximo; sin SQL directo
 * ni service_role. Quedan por diseño (D27 A-7): 2 registros en cargas_masivas,
 * 2 objetos en Storage y la bitácora (INSERT, UPDATE y DELETE de cada fila).
 */
import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { afterAll, beforeAll, describe, expect, it } from 'vitest'
import { grabarCarga, miCorredora, rutaUnica, subirArchivo, validarEnBase, type FilaCarga } from '../calificaciones/carga.ts'
import { eliminar, versionDe } from '../calificaciones/mantencion.ts'
import type { Database } from '../lib/database.types.ts'

const url = process.env.VITE_SUPABASE_URL ?? ''
const clave = process.env.VITE_SUPABASE_PUBLISHABLE_KEY ?? ''
const X = { email: process.env.PRUEBA_X_CORREO ?? '', password: process.env.PRUEBA_X_CLAVE ?? '' }
const activa = process.env.NUAM_RENDIMIENTO_HU11 === '1' && Boolean(url && clave && X.email && X.password)

type Cliente = SupabaseClient<Database>

const DESCRIPCION = 'PRUEBAHU11_RENDIMIENTO'
const FILAS = 10_000
const UMBRAL_MS = 45_000
const MINUTO = 60_000

async function entrar(cred: { email: string; password: string }): Promise<Cliente> {
  const cliente = createClient<Database>(url, clave, { auth: { persistSession: false, autoRefreshToken: false } })
  const { error } = await cliente.auth.signInWithPassword(cred)
  if (error) throw new Error(`No se pudo iniciar sesión: ${error.message}`)
  const { data, error: e } = await cliente.rpc('registrar_actividad', { p_navegador: 'Prueba API (rendimiento HU-11)', p_actividad: true })
  if (e) throw e
  if ((data as { estado?: string } | null)?.estado !== 'vigente') {
    await cliente.auth.signOut({ scope: 'local' })
    throw new Error('La sesión de María no quedó vigente. ¿Está abierta en un navegador? Ciérrala y repite.')
  }
  return cliente
}

const pad = (n: number) => String(n).padStart(2, '0')
/** DD-MM-2024 a partir del día del año (sin Date, solo texto). */
function fecha2024(dia: number): string {
  const meses = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
  let d = dia
  let m = 0
  while (d >= meses[m]) d -= meses[m++]
  return `${pad(d + 1)}-${pad(m + 1)}-2024`
}

function filasFicticias(instrumentos: string[], f8: string, f9: string, f11: string): FilaCarga[] {
  return Array.from({ length: FILAS }, (_, i) => {
    // como la pantalla: a la base van solo los factores distintos de cero (un vacío vale 0)
    const factores: Record<string, string> = { '8': f8, '9': f9, '11': f11 }
    return {
      fila: String(i + 2),
      ejercicio: '2024',
      mercado: 'AC',
      nemo: instrumentos[i % instrumentos.length],
      fec_pago: fecha2024(i % 300),
      sec_eve: String(900001 + i),
      descripcion: DESCRIPCION,
      factores,
    }
  })
}

/** El mismo archivo en CSV (separador «;», coma decimal), para subirlo a Storage. */
function csv(filas: FilaCarga[]): Blob {
  const columnas = Array.from({ length: 30 }, (_, i) => `F${i + 8}`)
  const lineas = [['EJERCICIO', 'MERCADO', 'NEMO', 'FEC_PAGO', 'SEC_EVE', 'DESCRIPCION', ...columnas].join(';')]
  for (const f of filas) {
    lineas.push(
      [f.ejercicio, f.mercado, f.nemo, f.fec_pago, f.sec_eve, f.descripcion, ...columnas.map((c) => (f.factores[c.slice(1)] ?? '0').replace('.', ','))].join(';'),
    )
  }
  return new Blob([lineas.join('\r\n')], { type: 'text/csv' })
}

async function medir<T>(fn: () => Promise<T>): Promise<[T, number]> {
  const t0 = performance.now()
  const r = await fn()
  return [r, Math.round(performance.now() - t0)]
}

describe.skipIf(!activa)('HU-11 · medición única por la API: 10.000 filas (adenda 2 de D27)', () => {
  let maria: Cliente
  let corredor: number
  let instrumentos: string[] = []
  const resultados: string[] = []

  beforeAll(async () => {
    maria = await entrar(X)
    corredor = (await miCorredora(maria)) ?? NaN
    // instrumentos existentes del mercado AC (la carga no crea instrumentos)
    const i = await maria.from('instrumentos').select('nemo').eq('mercado', 'AC').order('nemo').limit(10)
    instrumentos = (i.data ?? []).map((x) => x.nemo)
    // una corrida anterior interrumpida no debe mezclarse con esta
    const previa = await maria.from('calificaciones').select('id', { count: 'exact', head: true }).eq('descripcion', DESCRIPCION)
    if ((previa.count ?? 0) > 0) throw new Error(`Hay ${previa.count} filas ${DESCRIPCION} de una corrida anterior: la limpieza se hace al final de esta.`)
  }, MINUTO)

  afterAll(async () => {
    if (!maria) return
    // Limpieza: María elimina sus filas de prueba con eliminar_calificacion (HU-08), 8 a la vez
    const t0 = performance.now()
    const filas: { id: number; creado_en: string; modificado_en: string | null }[] = []
    for (let desde = 0; ; desde += 1000) {
      const p = await maria
        .from('calificaciones')
        .select('id, creado_en, modificado_en')
        .eq('descripcion', DESCRIPCION)
        .order('id')
        .range(desde, desde + 999)
      if (p.error) throw p.error
      filas.push(...(p.data ?? []))
      if ((p.data ?? []).length < 1000) break
    }
    let siguiente = 0
    let fallas = 0
    await Promise.all(
      Array.from({ length: 8 }, async () => {
        while (siguiente < filas.length) {
          const f = filas[siguiente++]
          const r = await eliminar(maria, f.id, versionDe(f.modificado_en, f.creado_en))
          if (!r.ok) fallas++
        }
      }),
    )
    const quedan = await maria.from('calificaciones').select('id', { count: 'exact', head: true }).eq('descripcion', DESCRIPCION)
    resultados.push(`Limpieza: ${filas.length - fallas} de ${filas.length} filas eliminadas en ${Math.round(performance.now() - t0)} ms; quedan ${quedan.count ?? '?'}`)
    console.info(['', '===== HU-11 · medición por la API =====', ...resultados, ''].join('\n'))
    await maria.auth.signOut({ scope: 'local' })
  }, 30 * MINUTO)

  it('(a) subir, validar y grabar 10.000 filas nuevas: grabar en 45 s o menos', async () => {
    expect(instrumentos.length).toBeGreaterThan(0)
    const filas = filasFicticias(instrumentos, '0.52277431', '0.17400052', '0.30322517')
    const archivo = csv(filas)
    const ruta = rutaUnica(corredor, 'pruebahu11_rendimiento_a.csv')
    const [s, subir] = await medir(() => subirArchivo(maria, ruta, archivo))
    if (!s.ok) throw new Error(s.mensaje)
    const [v, validar] = await medir(() => validarEnBase(maria, filas))
    if (!v.ok) throw new Error(v.mensaje)
    expect(v.errores).toEqual([])
    const [g, grabar] = await medir(() => grabarCarga(maria, 'pruebahu11_rendimiento_a.csv', ruta, filas))
    if (!g.ok) throw new Error(`${g.codigo} ${g.mensaje}`)
    resultados.push(
      `(a) ${FILAS} nuevas · ${(archivo.size / 1024 / 1024).toFixed(2)} MB · subir ${subir} ms · validar ${validar} ms · grabar ${grabar} ms · total ${subir + validar + grabar} ms · ${JSON.stringify(g)}`,
    )
    expect(g.insertadas).toBe(FILAS)
    expect(grabar).toBeLessThanOrEqual(UMBRAL_MS)
  }, 10 * MINUTO)

  it('(b) recargar las mismas 10.000 filas con otros factores: grabar en 45 s o menos', async () => {
    const filas = filasFicticias(instrumentos, '0.5', '0.2', '0.3')
    const archivo = csv(filas)
    const ruta = rutaUnica(corredor, 'pruebahu11_rendimiento_b.csv')
    const [s, subir] = await medir(() => subirArchivo(maria, ruta, archivo))
    if (!s.ok) throw new Error(s.mensaje)
    const [v, validar] = await medir(() => validarEnBase(maria, filas))
    if (!v.ok) throw new Error(v.mensaje)
    expect(v.errores).toEqual([])
    const [g, grabar] = await medir(() => grabarCarga(maria, 'pruebahu11_rendimiento_b.csv', ruta, filas))
    if (!g.ok) throw new Error(`${g.codigo} ${g.mensaje}`)
    resultados.push(`(b) recarga · subir ${subir} ms · validar ${validar} ms · grabar ${grabar} ms · total ${subir + validar + grabar} ms · ${JSON.stringify(g)}`)
    expect(g.actualizadas).toBe(FILAS)
    expect(grabar).toBeLessThanOrEqual(UMBRAL_MS)
  }, 10 * MINUTO)
})
