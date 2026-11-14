/**
 * D13 · Bloqueo del formulario de login tras un 429 de Supabase Auth.
 *
 * Supabase frena los intentos por IP (ráfaga de ~30) y después vuelve a dejar
 * pasar uno cada ~2 s. Para que la pantalla cumpla lo que dice el mensaje
 * («bloqueamos temporalmente… espera unos minutos») y HU-01 esc. 2, el
 * formulario queda deshabilitado BLOQUEO_MS en este navegador.
 *
 * Es una capa de experiencia de usuario: la protección real es el límite del
 * servidor (quien llame directo a la API no pasa por este formulario).
 */
export const BLOQUEO_MS = 5 * 60 * 1000
export const CLAVE_BLOQUEO = 'nuam:login-bloqueado-hasta'

/** Milisegundos que faltan de bloqueo (0 si no hay bloqueo o el valor guardado es inválido). */
export function restanteBloqueo(guardado: string | null, ahora: number): number {
  const hasta = guardado ? Number(guardado) : NaN
  if (!Number.isFinite(hasta)) return 0
  // Un valor absurdo (reloj cambiado o manipulación) nunca bloquea más que el máximo.
  return Math.min(Math.max(hasta - ahora, 0), BLOQUEO_MS)
}

/** «4:59», «0:05». */
export function formatearRestante(ms: number): string {
  const total = Math.ceil(ms / 1000)
  const minutos = Math.floor(total / 60)
  const segundos = total % 60
  return `${minutos}:${String(segundos).padStart(2, '0')}`
}
