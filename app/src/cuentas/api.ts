/**
 * Acceso a datos de las cuentas (HU-04). Las páginas no llaman a Supabase:
 * usan este módulo (D20 G-10).
 * - Pantalla Usuarios: la base decide; la RLS (usuarios_select) y las
 *   funciones de D19 exigen administrador con aal2.
 * - Activación (/activar-cuenta): verifyOtp, updateUser y signOut de la
 *   propia persona invitada.
 */
import { FunctionsHttpError } from '@supabase/supabase-js'
import { supabase } from '../lib/supabase'
import { mensajeRegistro, type CuerpoCreado, type DatosCuenta, type ErroresCuenta } from '../../../supabase/functions/_shared/cuentas.ts'
import { mensajeAccion, type Cuenta } from './administracion'
import { mensajeGuardarClave, verificarInvitacion, type ResultadoActivacion } from './activacion'

export interface Corredora {
  id: number
  nombre: string
}

export type ResultadoRegistro =
  | { ok: true; id: string; enlace: string }
  | { ok: false; mensaje: string; campos?: ErroresCuenta }

export type ResultadoAccion<T> = { ok: true; valor: T } | { ok: false; mensaje: string }

/** Lo que la pantalla necesita; en desarrollo (break-ui) se reemplaza por datos de prueba. */
export interface FuenteCuentas {
  listar(): Promise<Cuenta[]>
  corredoras(): Promise<Corredora[]>
  registrar(datos: DatosCuenta): Promise<ResultadoRegistro>
  desactivar(id: string): Promise<ResultadoAccion<null>>
  cerrarSesiones(id: string): Promise<ResultadoAccion<number>>
}

async function listar(): Promise<Cuenta[]> {
  const { data, error } = await supabase
    .from('usuarios')
    .select('id, nombre, rut, correo, rol, activo, desactivado_en, corredor:corredores(razon_social)')
  if (error) throw error
  return data.map((u) => ({
    id: u.id,
    nombre: u.nombre,
    rut: u.rut,
    correo: u.correo,
    rol: u.rol,
    corredora: u.corredor?.razon_social ?? null,
    activo: u.activo,
    desactivadoEn: u.desactivado_en,
  }))
}

async function corredoras(): Promise<Corredora[]> {
  const { data, error } = await supabase.from('corredores').select('id, razon_social').eq('activo', true).order('razon_social')
  if (error) throw error
  return data.map((c) => ({ id: c.id, nombre: c.razon_social }))
}

async function registrar(datos: DatosCuenta): Promise<ResultadoRegistro> {
  const { data, error } = await supabase.functions.invoke<CuerpoCreado>('admin-crear-usuario', { body: datos })
  if (!error && data) return { ok: true, id: data.id, enlace: data.enlace }
  let estado: number | null = null
  let cuerpo: unknown = null
  if (error instanceof FunctionsHttpError) {
    const respuesta = error.context as Response
    estado = respuesta.status
    cuerpo = await respuesta.json().catch(() => null)
  }
  const m = mensajeRegistro(estado, cuerpo)
  return { ok: false, mensaje: m.mensaje, ...(m.campos ? { campos: m.campos } : {}) }
}

async function desactivar(id: string): Promise<ResultadoAccion<null>> {
  const { error } = await supabase.rpc('admin_desactivar_usuario', { p_usuario: id })
  return error ? { ok: false, mensaje: mensajeAccion('desactivar', error) } : { ok: true, valor: null }
}

async function cerrarSesiones(id: string): Promise<ResultadoAccion<number>> {
  const { data, error } = await supabase.rpc('admin_cerrar_sesiones', { p_usuario: id })
  return error ? { ok: false, mensaje: mensajeAccion('cerrar_sesiones', error) } : { ok: true, valor: data }
}

export const FUENTE_CUENTAS: FuenteCuentas = { listar, corredoras, registrar, desactivar, cerrarSesiones }

// ---------- Activación de la cuenta (/activar-cuenta, D19 punto 2 y adenda Z-5) ----------

/** «Activar mi cuenta»: una sola llamada a verifyOtp. La página la invoca solo desde el botón. */
export function activarInvitacion(tokenHash: string): Promise<ResultadoActivacion> {
  return verificarInvitacion(tokenHash, (p) => supabase.auth.verifyOtp(p))
}

/**
 * Guarda la contraseña nueva y cierra la sesión de la activación en el
 * servidor: la persona entra después por el login normal (D12).
 */
export async function definirContrasena(clave: string): Promise<ResultadoAccion<null>> {
  const { error } = await supabase.auth.updateUser({ password: clave })
  if (error) return { ok: false, mensaje: mensajeGuardarClave(error) }
  await supabase.auth.signOut()
  return { ok: true, valor: null }
}
