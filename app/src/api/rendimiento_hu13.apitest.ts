/**
 * HU-13 · Medición por la API de la carga por montos (D31 C-9, adendas 10 a 12;
 * con 10.000 filas hasta la adenda 16, con el máximo de 3.000 desde la 17).
 * Patrón de rendimiento_hu11.apitest.ts.
 *
 * Se omite siempre, salvo con NUAM_RENDIMIENTO_HU13=1. Usa la sesión de María
 * de app/.env.test.local (nadie copia credenciales). UNA corrida por
 * invocación, para aplicar la regla de tamaño entre corridas (adenda 8):
 *
 *   $env:NUAM_RENDIMIENTO_HU13 = '1'
 *   npx vitest run --config vitest.api.config.ts src/api/rendimiento_hu13.apitest.ts
 *   Remove-Item Env:NUAM_RENDIMIENTO_HU13
 *
 * Con $env:NUAM_RENDIMIENTO_FILAS = '1000' mide 1.000 filas (adenda 15 de D31);
 * sin la variable, FILAS_MAXIMAS_MONTOS (3.000, adenda 17).
 *
 * Cada corrida, desde el cliente:
 *   1. sube el archivo CSV a la carpeta de su corredora;
 *   2. vista previa como la pantalla (Z-13, adenda 15 de D31): preparar_lote_montos
 *      en lotes de 1.000 (de a 2), revisar_carga_preparada y la primera página de
 *      pagina_carga_montos (se informa el tiempo de cada parte);
 *   3. grabar_carga_preparada de las filas nuevas: 45 s o menos (75 % de 60 s).
 * La recarga queda fuera (adenda 10).
 *
 * Con $env:NUAM_RENDIMIENTO_SOLO_VISTA = '1' (adenda 17 de D31) la corrida no
 * graba: sube, hace la vista previa por el mismo camino de la pantalla (pasos 1
 * y 2), la descarta con descartarCargaPreparada y afirma que carga_preparacion
 * quedó sin filas de esa carga. No escribe calificaciones ni bitácora, así que
 * no hay limpieza; queda solo el objeto en Storage. Los tiempos van en el
 * resultado (correr con --silent=false).
 *
 * Datos ficticios, el peor caso de P13: 30 montos de 19 caracteres por fila
 * (entre 1.000.000.000 y 9.999.999.999, así ningún crédito supera la suma de 8
 * a 19), instrumentos existentes del mercado AC, ejercicio 2024, llaves propias
 * por fecha y secuencia (950001 en adelante) y la descripción
 * PRUEBAHU13_RENDIMIENTO. Los montos son texto: no pasan por Number.
 *
 * Limpieza en la misma corrida (adenda 16 de D31): María borra sus filas de
 * prueba con un solo DELETE por la API, filtrado por la descripción y su
 * corredora (la RLS de calif_delete manda). Es una sentencia: la bitácora
 * registra igual cada eliminación (tr_bitacora_delete, una entrada DELETE por
 * fila) y Realtime avisa una vez, no una por fila. Si ese DELETE choca con el
 * statement_timeout de 8 s del rol authenticated (57014), se revierte entero y
 * la limpieza se repite en bloques de 2.000 filas por rango de id; el resultado
 * dice qué camino se usó. Sin SQL directo ni service_role.
 * Quedan por diseño (D27 A-7): 1 registro en cargas_masivas, 1 objeto en
 * Storage y la bitácora (INSERT y DELETE de cada fila).
 */
import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { afterAll, beforeAll, describe, expect, it } from 'vitest'
import {
  descartarCargaPreparada,
  FILAS_MAXIMAS_MONTOS,
  FILAS_POR_LOTE,
  FILAS_POR_PAGINA,
  grabarCargaPreparada,
  miCorredora,
  paginaMontos,
  prepararYRevisarMontos,
  rutaUnica,
  subirArchivo,
} from '../calificaciones/carga.ts'
import type { Database } from '../lib/database.types.ts'

const url = process.env.VITE_SUPABASE_URL ?? ''
const clave = process.env.VITE_SUPABASE_PUBLISHABLE_KEY ?? ''
const X = { email: process.env.PRUEBA_X_CORREO ?? '', password: process.env.PRUEBA_X_CLAVE ?? '' }
const activa = process.env.NUAM_RENDIMIENTO_HU13 === '1' && Boolean(url && clave && X.email && X.password)

type Cliente = SupabaseClient<Database>

const DESCRIPCION = 'PRUEBAHU13_RENDIMIENTO'
/** Filas por corrida: el máximo de la carga de montos por defecto (adenda 17: 3.000); NUAM_RENDIMIENTO_FILAS permite una medición más liviana. */
const FILAS = Number(process.env.NUAM_RENDIMIENTO_FILAS ?? String(FILAS_MAXIMAS_MONTOS))
if (!Number.isInteger(FILAS) || FILAS < 1 || FILAS > FILAS_MAXIMAS_MONTOS) {
  throw new Error(`NUAM_RENDIMIENTO_FILAS debe ser un entero de 1 a ${FILAS_MAXIMAS_MONTOS.toLocaleString('es-CL')}`)
}
const FILAS_TXT = FILAS.toLocaleString('es-CL')
/** Solo vista previa, sin grabar (adenda 17). */
const SOLO_VISTA = process.env.NUAM_RENDIMIENTO_SOLO_VISTA === '1'
const COLUMNAS = Array.from({ length: 30 }, (_, i) => String(i + 8))
const UMBRAL_MS = 45_000
const MINUTO = 60_000

interface FilaMontos {
  fila: string
  ejercicio: string
  mercado: string
  nemo: string
  fec_pago: string
  sec_eve: string
  descripcion: string
  montos: Record<string, string>
}

async function entrar(cred: { email: string; password: string }): Promise<Cliente> {
  const cliente = createClient<Database>(url, clave, { auth: { persistSession: false, autoRefreshToken: false } })
  const { error } = await cliente.auth.signInWithPassword(cred)
  if (error) throw new Error(`No se pudo iniciar sesión: ${error.message}`)
  const { data, error: e } = await cliente.rpc('registrar_actividad', { p_navegador: 'Prueba API (rendimiento HU-13)', p_actividad: true })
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

/** Dígitos pseudoaleatorios con semilla fija (mulberry32): las corridas son iguales entre sí. */
function generador(semilla: number): () => number {
  let a = semilla >>> 0
  return () => {
    a = (a + 0x6d2b79f5) >>> 0
    let t = a
    t = Math.imul(t ^ (t >>> 15), t | 1)
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61)
    return ((t ^ (t >>> 14)) >>> 0) % 10
  }
}

/** Un monto de 19 caracteres, como texto: 10 dígitos enteros (el primero de 1 a 9), punto y 8 decimales. */
function monto(digito: () => number): string {
  let s = String(1 + (digito() % 9))
  for (let i = 0; i < 9; i++) s += digito()
  s += '.'
  for (let i = 0; i < 8; i++) s += digito()
  return s
}

function filasFicticias(instrumentos: string[]): FilaMontos[] {
  const digito = generador(13)
  return Array.from({ length: FILAS }, (_, i) => ({
    fila: String(i + 2),
    ejercicio: '2024',
    mercado: 'AC',
    nemo: instrumentos[i % instrumentos.length],
    fec_pago: fecha2024(i % 300),
    sec_eve: String(950001 + i),
    descripcion: DESCRIPCION,
    montos: Object.fromEntries(COLUMNAS.map((c) => [c, monto(digito)])),
  }))
}

/** El mismo archivo en CSV (separador «;», coma decimal), para subirlo a Storage. */
function csv(filas: FilaMontos[]): Blob {
  const lineas = [['EJERCICIO', 'MERCADO', 'NEMO', 'FEC_PAGO', 'SEC_EVE', 'DESCRIPCION', ...COLUMNAS.map((c) => `M${c}`)].join(';')]
  for (const f of filas) {
    lineas.push([f.ejercicio, f.mercado, f.nemo, f.fec_pago, f.sec_eve, f.descripcion, ...COLUMNAS.map((c) => f.montos[c].replace('.', ','))].join(';'))
  }
  return new Blob([lineas.join('\r\n')], { type: 'text/csv' })
}

async function medir<T>(fn: () => PromiseLike<T>): Promise<[T, number]> {
  const t0 = performance.now()
  const r = await fn()
  return [r, Math.round(performance.now() - t0)]
}

describe.skipIf(!activa)(`HU-13 · medición por la API: ${FILAS_TXT} filas por montos (adendas 10 a 12 y 15 de D31)`, () => {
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
    // La sesión de María se cierra aunque falle la consulta paginada o la limpieza
    try {
      if (SOLO_VISTA) {
        console.info(['', '===== HU-13 · medición por la API (solo vista previa) =====', ...resultados, ''].join('\n'))
        return
      }
      // Limpieza (adenda 16): un solo DELETE de las filas de prueba de María
      const t0 = performance.now()
      const antes = await maria.from('calificaciones').select('id', { count: 'exact', head: true }).eq('descripcion', DESCRIPCION)
      const total = antes.count ?? 0
      let camino = 'una sentencia'
      const una = await maria.from('calificaciones').delete().eq('descripcion', DESCRIPCION).eq('corredor_id', corredor)
      if (una.error?.code === '57014') {
        // statement_timeout: el DELETE se revirtió entero; se repite por rangos de id
        camino = 'bloques de 2.000 (la sentencia única chocó con el statement_timeout)'
        for (;;) {
          const p = await maria.from('calificaciones').select('id').eq('descripcion', DESCRIPCION).order('id').range(1999, 1999)
          if (p.error) throw p.error
          const hasta = p.data?.[0]?.id
          const q = maria.from('calificaciones').delete().eq('descripcion', DESCRIPCION).eq('corredor_id', corredor)
          const r = await (hasta === undefined ? q : q.lte('id', hasta))
          if (r.error) throw r.error
          if (hasta === undefined) break
        }
      } else if (una.error) {
        throw una.error
      }
      const quedan = await maria.from('calificaciones').select('id', { count: 'exact', head: true }).eq('descripcion', DESCRIPCION)
      resultados.push(`Limpieza en ${camino}: ${total - (quedan.count ?? 0)} de ${total} filas eliminadas en ${Math.round(performance.now() - t0)} ms; quedan ${quedan.count ?? '?'}`)
      console.info(['', '===== HU-13 · medición por la API =====', ...resultados, ''].join('\n'))
    } finally {
      await maria.auth.signOut({ scope: 'local' })
    }
  }, 30 * MINUTO)

  it(SOLO_VISTA ? `subir, previsualizar y descartar ${FILAS_TXT} filas por montos (sin grabar)` : `subir, previsualizar y grabar ${FILAS_TXT} filas nuevas por montos: grabar en 45 s o menos`, async () => {
    expect(instrumentos.length).toBeGreaterThan(0)
    const filas = filasFicticias(instrumentos)
    // El envío más grande ahora es un lote de FILAS_POR_LOTE filas, no el archivo entero
    const envio = new TextEncoder().encode(JSON.stringify({ p_carga: crypto.randomUUID(), p_inicio: 1, p_filas: filas.slice(0, FILAS_POR_LOTE) })).length
    const archivo = csv(filas)
    const nombre = 'pruebahu13_rendimiento.csv'
    const ruta = rutaUnica(corredor, nombre)
    const [s, subir] = await medir(() => subirArchivo(maria, ruta, archivo))
    if (!s.ok) throw new Error(s.mensaje)
    const carga = crypto.randomUUID()
    const [v, preparar] = await medir(() => prepararYRevisarMontos(maria, carga, filas))
    if (!v.ok) throw new Error(`vista previa: ${v.codigo} ${v.mensaje}`)
    expect(v.resumen).toEqual({ filas: FILAS, filasConError: 0, errores: 0, filasError: [] })
    const [pg, pagina] = await medir(() => paginaMontos(maria, carga, 1, FILAS_POR_PAGINA))
    if (!pg.ok) throw new Error(`página: ${pg.codigo} ${pg.mensaje}`)
    expect(pg.errores).toEqual([])
    expect(pg.factores.size).toBe(Math.min(FILAS, FILAS_POR_PAGINA))
    if (SOLO_VISTA) {
      const linea =
        `${FILAS} filas, solo vista previa · archivo ${(archivo.size / 1024 / 1024).toFixed(2)} MB · lote más grande ${(envio / 1024 / 1024).toFixed(2)} MB · ` +
        `subir ${subir} ms · preparar y revisar ${preparar} ms · primera página ${pagina} ms · vista previa ${preparar + pagina} ms`
      resultados.push(linea)
      // La pantalla descarta igual; después la carga no deja filas en la preparación
      const [, descartar] = await medir(() => descartarCargaPreparada(maria, carga))
      const quedan = await maria.from('carga_preparacion').select('posicion', { count: 'exact', head: true }).eq('carga_id', carga)
      if (quedan.error) throw quedan.error
      resultados.push(`descartar ${descartar} ms · filas de la carga en carga_preparacion: ${quedan.count}`)
      expect(quedan.count).toBe(0)
      return
    }
    const [g, grabar] = await medir(() => grabarCargaPreparada(maria, nombre, ruta, carga, FILAS))
    if (!g.ok) throw new Error(`grabar: ${g.codigo} ${g.mensaje}`)
    resultados.push(
      `${FILAS} nuevas · archivo ${(archivo.size / 1024 / 1024).toFixed(2)} MB · lote más grande ${(envio / 1024 / 1024).toFixed(2)} MB · subir ${subir} ms · ` +
        `preparar y revisar ${preparar} ms · primera página ${pagina} ms · vista previa ${preparar + pagina} ms · grabar ${grabar} ms · ${JSON.stringify(g)}`,
    )
    expect(g.insertadas).toBe(FILAS)
    expect(grabar).toBeLessThanOrEqual(UMBRAL_MS)
  }, 10 * MINUTO)
})
