/**
 * Ruta pública /activar-cuenta (HU-04 T1, D19 punto 2 y adenda Z-5).
 *
 * El enlace trae ?token_hash=…&type=invite. Abrirlo NO consume la invitación:
 * la página solo lee la URL y espera a que la persona pulse «Activar mi
 * cuenta»; recién entonces llama a verifyOtp. Así, la vista previa de un chat
 * (WhatsApp, Teams, Slack) que abre el enlace no lo gasta.
 *
 * Supabase Auth responde «otp_expired» tanto si el token venció como si ya se
 * usó: no se pueden distinguir, y el mensaje cubre ambos casos.
 */
import type { ErrorAuthLike } from '../auth/errores'
import { LARGO_MINIMO } from './contrasena'

export type LecturaEnlace = { tipo: 'invitacion'; tokenHash: string } | { tipo: 'invalido' }

/** Lee el enlace desde location.search. Función pura: no llama a Supabase. */
export function leerEnlace(busqueda: string): LecturaEnlace {
  const p = new URLSearchParams(busqueda)
  const tokenHash = p.get('token_hash')?.trim() ?? ''
  if (p.get('type') === 'invite' && /^[A-Za-z0-9_-]{8,}$/.test(tokenHash)) return { tipo: 'invitacion', tokenHash }
  return { tipo: 'invalido' }
}

export const MENSAJES_ACTIVACION = {
  vencido:
    'Este enlace de activación venció o ya se usó. Pide al administrador que registre tu cuenta de nuevo o que te entregue un enlace nuevo.',
  invalido:
    'Este enlace de activación no es válido. Ábrelo completo, tal como te lo entregó el administrador, o pídele uno nuevo.',
  activada: 'Cuenta activada. Ya puedes iniciar sesión.',
  claveDebil: `La contraseña no cumple la política: ${LARGO_MINIMO} caracteres o más, con minúsculas, mayúsculas y números.`,
  sinConexion: 'No se pudo conectar con el servidor. Revisa tu conexión e intenta de nuevo.',
  generico: 'No pudimos completar la activación. Inténtalo de nuevo en unos minutos.',
} as const

/** Error de verifyOtp({ token_hash, type: 'invite' }) a mensaje de persona. */
export function mensajeVerificacion(error: ErrorAuthLike): string {
  if (error.code === 'otp_expired') return MENSAJES_ACTIVACION.vencido
  if (error.name === 'AuthRetryableFetchError' || error.status === 0) return MENSAJES_ACTIVACION.sinConexion
  if (error.code === 'otp_disabled' || error.status === 429 || (error.status ?? 0) >= 500) return MENSAJES_ACTIVACION.generico
  // validation_failed, bad_jwt, token mal formado o de otro tipo
  return MENSAJES_ACTIVACION.invalido
}

export type ResultadoActivacion =
  | { tipo: 'formulario'; correo: string }
  /** Vencido, ya usado o inválido: reintentar no sirve. */
  | { tipo: 'error'; mensaje: string }
  /** Sin red o error del servidor: se puede volver a pulsar. */
  | { tipo: 'reintentar'; mensaje: string }

export type Verificar = (p: { token_hash: string; type: 'invite' }) => Promise<{
  data: { user: { email?: string } | null }
  error: ErrorAuthLike | null
}>

/**
 * Lo que hace «Activar mi cuenta»: UNA llamada a verifyOtp. La página la
 * invoca solo desde el botón; al cargar nunca se llama.
 */
export async function verificarInvitacion(tokenHash: string, verificar: Verificar): Promise<ResultadoActivacion> {
  const { data, error } = await verificar({ token_hash: tokenHash, type: 'invite' })
  if (error) {
    const mensaje = mensajeVerificacion(error)
    return mensaje === MENSAJES_ACTIVACION.vencido || mensaje === MENSAJES_ACTIVACION.invalido
      ? { tipo: 'error', mensaje }
      : { tipo: 'reintentar', mensaje }
  }
  const correo = data.user?.email
  return correo ? { tipo: 'formulario', correo } : { tipo: 'error', mensaje: MENSAJES_ACTIVACION.invalido }
}

/** Error de updateUser({ password }) a mensaje de persona. */
export function mensajeGuardarClave(error: ErrorAuthLike): string {
  if (error.code === 'weak_password' || error.code === 'same_password') return MENSAJES_ACTIVACION.claveDebil
  // La sesión de la activación ya no existe (venció o se cerró mientras escribía).
  if (error.code === 'session_not_found' || error.code === 'session_expired' || error.status === 401 || error.status === 403) {
    return MENSAJES_ACTIVACION.vencido
  }
  if (error.name === 'AuthRetryableFetchError' || error.status === 0) return MENSAJES_ACTIVACION.sinConexion
  return MENSAJES_ACTIVACION.generico
}
