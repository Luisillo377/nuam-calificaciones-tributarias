/**
 * Ruta pública /activar-cuenta (HU-04 T1, D19 punto 2).
 *
 * El enlace de invitación pasa por Supabase Auth y vuelve a la app con la
 * sesión en el fragmento (#access_token=…&type=invite) o con un error
 * (#error_code=otp_expired…). supabase-js lee el fragmento y lo borra al
 * iniciar, así que lib/supabase.ts lo guarda antes (FRAGMENTO_INICIAL).
 *
 * Supabase Auth responde lo mismo («otp_expired») si el enlace venció y si
 * ya se usó: no se pueden distinguir, y el mensaje cubre ambos casos.
 */
import type { ErrorAuthLike } from '../auth/errores'
import { LARGO_MINIMO } from './contrasena'

export type LecturaEnlace =
  | { tipo: 'invitacion' }
  | { tipo: 'error'; motivo: 'vencido' | 'invalido' }

export function leerEnlace(fragmento: string): LecturaEnlace {
  const p = new URLSearchParams(fragmento.replace(/^#/, ''))
  const codigo = p.get('error_code')
  if (codigo || p.get('error')) {
    return { tipo: 'error', motivo: codigo === 'otp_expired' ? 'vencido' : 'invalido' }
  }
  if (p.get('type') === 'invite' && p.get('access_token')) return { tipo: 'invitacion' }
  return { tipo: 'error', motivo: 'invalido' }
}

export const MENSAJES_ACTIVACION = {
  vencido:
    'Este enlace de activación venció o ya se usó. Pide al administrador que registre tu cuenta de nuevo o que te entregue un enlace nuevo.',
  invalido:
    'Este enlace de activación no es válido. Ábrelo completo, tal como te lo entregó el administrador, o pídele uno nuevo.',
  activada: 'Cuenta activada. Ya puedes iniciar sesión.',
  claveDebil: `La contraseña no cumple la política: ${LARGO_MINIMO} caracteres o más, con minúsculas, mayúsculas y números.`,
  sinConexion: 'No se pudo conectar con el servidor. Revisa tu conexión e intenta de nuevo.',
  generico: 'No pudimos guardar tu contraseña. Inténtalo de nuevo en unos minutos.',
} as const

/** Error de updateUser({ password }) a mensaje de persona. */
export function mensajeGuardarClave(error: ErrorAuthLike): string {
  if (error.code === 'weak_password' || error.code === 'same_password') return MENSAJES_ACTIVACION.claveDebil
  // La sesión del enlace ya no existe (otra pestaña la usó o venció mientras escribía).
  if (error.code === 'session_not_found' || error.code === 'session_expired' || error.status === 401 || error.status === 403) {
    return MENSAJES_ACTIVACION.vencido
  }
  if (error.name === 'AuthRetryableFetchError' || error.status === 0) return MENSAJES_ACTIVACION.sinConexion
  return MENSAJES_ACTIVACION.generico
}
