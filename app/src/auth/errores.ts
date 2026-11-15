/**
 * Traduce los errores de Supabase Auth a mensajes para el usuario.
 * Regla de seguridad (OWASP A07): nunca decir si falló el correo o la
 * contraseña, ni si la cuenta existe.
 */
export interface ErrorAuthLike {
  code?: string
  status?: number
  name?: string
  message?: string
}

export const MENSAJES = {
  credenciales:
    'Correo o contraseña incorrectos. Después de varios intentos fallidos el acceso se bloquea por un tiempo.',
  bloqueado:
    'Por seguridad, bloqueamos temporalmente el inicio de sesión desde este equipo por demasiados intentos. Espera unos minutos e inténtalo de nuevo.',
  /** Mismo aviso, para cuando se conoce la hora exacta de desbloqueo (formulario bloqueado, D13). */
  bloqueadoHasta: (hora: string) =>
    `Por seguridad, bloqueamos temporalmente el inicio de sesión desde este equipo por demasiados intentos. Podrás intentar de nuevo a las ${hora}.`,
  desactivada: 'Tu cuenta está desactivada. Contacta al administrador de la Bolsa.',
  claveDebil: 'Tu contraseña ya no cumple la política de seguridad. Pide al administrador que la restablezca.',
  codigoInvalido: 'El código no es válido o ya expiró. Revisa que la hora de tu teléfono esté sincronizada.',
  codigoExpirado: 'El código expiró. Ingresa el código que muestra ahora tu app autenticadora.',
  sinConexion: 'No se pudo conectar con el servidor. Revisa tu conexión e intenta de nuevo.',
  sinRol:
    'No se pudo validar tu acceso: tu cuenta no tiene un rol asignado o tu sesión ya no es válida. Vuelve a ingresar o contacta al administrador de la Bolsa.',
  /** HU-04 (encargo T2): texto exacto para una cuenta desactivada que intenta entrar. */
  inactivo: 'Tu cuenta está desactivada. Si crees que es un error, contacta al administrador.',
  inactividad: 'Tu sesión se cerró tras 30 minutos sin actividad. Vuelve a ingresar para continuar.',
  revocada: 'Tu sesión ya no es válida. Vuelve a ingresar.',
  generico: 'No se pudo completar la operación. Intenta de nuevo en unos segundos.',
} as const

export function mensajeAuth(error: ErrorAuthLike | null | undefined): string {
  if (!error) return MENSAJES.generico
  switch (error.code) {
    case 'invalid_credentials':
    case 'email_not_confirmed':
    case 'user_not_found':
      return MENSAJES.credenciales
    case 'over_request_rate_limit':
      return MENSAJES.bloqueado
    case 'user_banned':
      return MENSAJES.desactivada
    case 'weak_password':
      return MENSAJES.claveDebil
    case 'mfa_verification_failed':
    case 'mfa_verification_rejected':
      return MENSAJES.codigoInvalido
    case 'mfa_challenge_expired':
      return MENSAJES.codigoExpirado
  }
  if (error.status === 429) return MENSAJES.bloqueado
  if (error.status === 400 && /invalid login credentials/i.test(error.message ?? '')) return MENSAJES.credenciales
  if (error.name === 'AuthRetryableFetchError' || error.status === 0) return MENSAJES.sinConexion
  return MENSAJES.generico
}
