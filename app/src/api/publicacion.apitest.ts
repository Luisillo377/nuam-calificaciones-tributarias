/**
 * HU-14 · Publicar las calificaciones oficiales — prueba contra la API REAL (P14-C, T2).
 *
 * Inicia sesión de verdad como Paula (administradora, con segundo factor),
 * María (Corredora X) y Andrés (Corredora Y), y recorre el mismo camino que la
 * pantalla, con las funciones de la app: publicarPorFactores, cargarCalificacion,
 * modificarPorFactores y eliminar. Ejecutar con: npm run test:api.
 * Sin credenciales en app/.env.test.local, se omite y no rompe la CI.
 *
 * El código TOTP se genera con PRUEBA_ADMIN_TOTP_SECRETO, como en cuentas.apitest.ts;
 * el secreto no se imprime ni se copia.
 *
 * Usa el evento ficticio de D29 P-8 (AIG, 2025, 30-09-2025, secuencia 900020) y
 * busca siempre por id o por la llave completa (Z-13 de D27). Lo que deja cada
 * ejecución en la bitácora (anotado en la auditoría): INSERT de la oficial (Paula),
 * INSERT del ajuste (María), UPDATE de la oficial (Paula), DELETE del ajuste (María)
 * y DELETE de la oficial (Paula). Las 4 oficiales que ya existían no se tocan.
 */
import { createHmac } from 'node:crypto'
import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { afterAll, beforeAll, describe, expect, it } from 'vitest'
import { COLUMNAS_FACTOR } from '../calificaciones/consulta.ts'
import { cabeceraParaBase, MENSAJE_SOLO_ADMIN, type CabeceraIngreso } from '../calificaciones/ingreso.ts'
import {
  cargarCalificacion,
  eliminar,
  factoresCompletos,
  MENSAJE_OFICIAL_CON_AJUSTES,
  modificarPorFactores,
  type CalificacionCargada,
} from '../calificaciones/mantencion.ts'
import { publicar, publicarPorFactores } from '../calificaciones/publicacion.ts'
import type { Database } from '../lib/database.types.ts'

const url = process.env.VITE_SUPABASE_URL ?? ''
const clave = process.env.VITE_SUPABASE_PUBLISHABLE_KEY ?? ''
const X = { email: process.env.PRUEBA_X_CORREO ?? '', password: process.env.PRUEBA_X_CLAVE ?? '' }
const Y = { email: process.env.PRUEBA_Y_CORREO ?? '', password: process.env.PRUEBA_Y_CLAVE ?? '' }
const ADMIN = { email: process.env.PRUEBA_ADMIN_CORREO ?? '', password: process.env.PRUEBA_ADMIN_CLAVE ?? '' }
const TOTP_SECRETO = process.env.PRUEBA_ADMIN_TOTP_SECRETO ?? ''
const hayCredenciales = Boolean(url && clave && X.email && X.password && Y.email && Y.password && ADMIN.email && ADMIN.password && TOTP_SECRETO)

type Cliente = SupabaseClient<Database>

/** Código TOTP (RFC 6238: SHA-1, 6 dígitos, 30 s), el mismo que muestra la app autenticadora. */
function codigoTotp(secretoBase32: string, ahora = Date.now()): string {
  const alfabeto = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'
  let bits = ''
  for (const c of secretoBase32.replace(/=+$/, '').toUpperCase()) bits += alfabeto.indexOf(c).toString(2).padStart(5, '0')
  const llave = Buffer.from(bits.match(/.{8}/g)!.map((b) => parseInt(b, 2)))
  const contador = Buffer.alloc(8)
  contador.writeBigUInt64BE(BigInt(Math.floor(ahora / 30_000)))
  const h = createHmac('sha1', llave).update(contador).digest()
  const o = h[h.length - 1] & 0xf
  return String((h.readUInt32BE(o) & 0x7fffffff) % 1_000_000).padStart(6, '0')
}

async function entrar(cred: { email: string; password: string }, conTotp = false): Promise<Cliente> {
  const cliente = createClient<Database>(url, clave, { auth: { persistSession: false, autoRefreshToken: false } })
  const { error } = await cliente.auth.signInWithPassword(cred)
  if (error) throw new Error(`No se pudo iniciar sesión como ${cred.email}: ${error.message}`)
  if (conTotp) {
    const { data: f, error: ef } = await cliente.auth.mfa.listFactors()
    const factorId = ef ? undefined : f?.totp[0]?.id
    let fallo: string | null = factorId ? null : `${cred.email} no tiene un factor TOTP verificado`
    if (factorId) {
      let r = await cliente.auth.mfa.challengeAndVerify({ factorId, code: codigoTotp(TOTP_SECRETO) })
      // Un mismo código no se acepta dos veces (cuentas.apitest.ts pudo usarlo hace segundos):
      // se espera a la ventana siguiente de 30 s y se intenta una vez más.
      if (r.error) {
        await new Promise((ok) => setTimeout(ok, 30_000 - (Date.now() % 30_000) + 1_000))
        r = await cliente.auth.mfa.challengeAndVerify({ factorId, code: codigoTotp(TOTP_SECRETO) })
      }
      if (r.error) fallo = `El código TOTP de ${cred.email} fue rechazado dos veces`
    }
    if (fallo) {
      // No dejar abierta la sesión que ya se creó con la contraseña (sesión única, D12).
      await cliente.auth.signOut({ scope: 'local' })
      throw new Error(fallo)
    }
  }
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

// D29 P-8: el evento ficticio, por su llave completa.
const LLAVE = { ejercicio: 2025, mercado: 'AC', instrumento: 'AIG', fecha_pago: '2025-09-30', secuencia_evento: 900020 }
const CABECERA: CabeceraIngreso = {
  mercado: 'AC',
  ejercicio: '2025',
  instrumento: 'AIG',
  fechaPago: '30-09-2025',
  secuencia: '900020',
  descripcion: 'PRUEBA HU14 P14-C',
  isfut: false,
  factorActualizacion: '',
}
const cab = () => cabeceraParaBase(CABECERA, { tipo: 'inscrito', mercado: 'AC' }, true)

/** Filas con la llave completa que ve un cliente (la RLS decide cuáles). */
async function filasConLlave(c: Cliente) {
  const r = await c
    .from('calificaciones')
    .select('id, origen, corredor_id, calificacion_oficial_id')
    .eq('ejercicio', LLAVE.ejercicio)
    .eq('mercado', LLAVE.mercado)
    .eq('instrumento', LLAVE.instrumento)
    .eq('fecha_pago', LLAVE.fecha_pago)
    .eq('secuencia_evento', LLAVE.secuencia_evento)
  if (r.error) throw r.error
  return r.data
}

/** Lo que muestra la grilla (v_calificaciones_vigentes) para la llave, con F8 como texto exacto. */
async function grillaConLlave(c: Cliente) {
  const r = await c
    .from('v_calificaciones_vigentes')
    .select('id, origen, es_ajuste_local, f08::text')
    .eq('ejercicio', LLAVE.ejercicio)
    .eq('mercado', LLAVE.mercado)
    .eq('instrumento', LLAVE.instrumento)
    .eq('fecha_pago_orden', LLAVE.fecha_pago)
    .eq('secuencia_evento', LLAVE.secuencia_evento)
  if (r.error) throw r.error
  return r.data as unknown as { id: number; origen: string; es_ajuste_local: boolean; f08: string }[]
}

const factores = (f8: string, f11: string) => factoresCompletos({ '8': f8, '11': f11 })

describe.skipIf(!hayCredenciales)('P14-C · HU-14 por la API real (publicar, corregir y retirar con el JWT de cada usuario)', () => {
  let admin: Cliente
  let maria: Cliente
  let andres: Cliente
  let oficial: number | null = null
  let ajuste: number | null = null

  beforeAll(async () => {
    maria = await entrar(X)
    andres = await entrar(Y)
    admin = await entrar(ADMIN, true)
    // Sin restos de una ejecución anterior: la llave ficticia debe estar libre.
    expect(await filasConLlave(admin)).toEqual([])
    expect(await filasConLlave(maria)).toEqual([])
    expect(await filasConLlave(andres)).toEqual([])
  }, 90_000)

  afterAll(async () => {
    // Limpieza si una prueba falló a medio camino: primero el ajuste (FK RESTRICT), después la oficial.
    if (ajuste !== null) await maria?.from('calificaciones').delete().eq('id', ajuste)
    if (oficial !== null) await admin?.from('calificaciones').delete().eq('id', oficial)
    await maria?.auth.signOut({ scope: 'local' })
    await andres?.auth.signOut({ scope: 'local' })
    await admin?.auth.signOut({ scope: 'local' })
  })

  it('(e) María y Andrés no pueden publicar: 42501 SOLO_ADMIN y nada se graba', async () => {
    for (const c of [maria, andres]) {
      for (const r of [await publicarPorFactores(c, cab(), factores('0.60000000', '0.40000000')), await publicar(c, cab(), { '8': '60', '11': '40' })]) {
        expect(r).toEqual({ ok: false, error: { codigo: 'SOLO_ADMIN', destino: { tipo: 'general' }, mensaje: MENSAJE_SOLO_ADMIN } })
      }
    }
    expect(await filasConLlave(admin)).toEqual([])
  })

  it('(a) Paula publica AIG 30-09-2025 900020 por factores, y María y Andrés la ven como «Sistema»', async () => {
    const r = await publicarPorFactores(admin, cab(), factores('0.60000000', '0.40000000'))
    if (!r.ok) throw new Error(JSON.stringify(r.error))
    expect(r.vinculadas).toBe(0)
    oficial = r.id
    expect(await filasConLlave(admin)).toEqual([{ id: oficial, origen: 'SISTEMA', corredor_id: null, calificacion_oficial_id: null }])
    for (const c of [maria, andres]) {
      expect(await grillaConLlave(c)).toEqual([{ id: oficial, origen: 'SISTEMA', es_ajuste_local: false, f08: '0.60000000' }])
    }
  })

  it('(b) T2: María la ajusta, Paula la corrige; el ajuste de María no cambia y Andrés ve la oficial corregida', async () => {
    expect(oficial).not.toBeNull()
    const id = oficial!
    // María ajusta (F8 = 0,5): para el analista, modificar una oficial crea su ajuste (HU-08).
    const vistaMaria = await cargada(maria, id)
    const m = await modificarPorFactores(maria, id, { version: vistaMaria.version }, factores('0.50000000', '0.50000000'))
    if (!m.ok) throw new Error(JSON.stringify(m.error))
    ajuste = m.id
    expect(ajuste).not.toBe(id)
    const ajusteAntes = await cargada(maria, ajuste)
    expect(ajusteAntes.esAjuste).toBe(true)

    // Paula corrige la oficial en el mismo registro (F8 = 0,7): modificar_por_factores devuelve el mismo id.
    const vistaAdmin = await cargada(admin, id)
    expect(vistaAdmin.esOficial).toBe(true)
    const p = await modificarPorFactores(admin, id, { version: vistaAdmin.version }, factores('0.70000000', '0.30000000'))
    if (!p.ok) throw new Error(JSON.stringify(p.error))
    expect(p.id).toBe(id)
    // Paula no ve el ajuste de María (RLS): sigue viendo una sola fila, la oficial corregida.
    expect((await cargada(admin, id)).factores[8]).toBe('0.70000000')

    // El ajuste de María queda idéntico: sus 30 factores y su versión.
    const ajusteDespues = await cargada(maria, ajuste)
    for (const n of COLUMNAS_FACTOR) expect(ajusteDespues.factores[n]).toBe(ajusteAntes.factores[n])
    expect(ajusteDespues.version).toBe(ajusteAntes.version)
    expect(ajusteDespues.factores[8]).toBe('0.50000000')
    // La grilla de María muestra una sola fila, su ajuste; la de Andrés, la oficial corregida.
    expect(await grillaConLlave(maria)).toEqual([{ id: ajuste, origen: 'MANUAL', es_ajuste_local: true, f08: '0.50000000' }])
    expect(await grillaConLlave(andres)).toEqual([{ id, origen: 'SISTEMA', es_ajuste_local: false, f08: '0.70000000' }])
  })

  it('(c) retirar una oficial con ajustes responde OFICIAL_CON_AJUSTES y nada se retira', async () => {
    const id = oficial!
    const v = await cargada(admin, id)
    expect(await eliminar(admin, id, v.version)).toEqual({
      ok: false,
      error: { codigo: 'OFICIAL_CON_AJUSTES', destino: { tipo: 'general' }, mensaje: MENSAJE_OFICIAL_CON_AJUSTES },
    })
    expect((await filasConLlave(admin)).map((f) => f.id)).toEqual([id])
  })

  it('(d) limpieza: María elimina su ajuste y Paula retira la oficial; la llave queda libre', async () => {
    const vAjuste = await cargada(maria, ajuste!)
    expect(await eliminar(maria, ajuste!, vAjuste.version)).toEqual({ ok: true })
    ajuste = null
    const vOficial = await cargada(admin, oficial!)
    expect(await eliminar(admin, oficial!, vOficial.version)).toEqual({ ok: true })
    oficial = null
    for (const c of [admin, maria, andres]) expect(await filasConLlave(c)).toEqual([])
  })
})
