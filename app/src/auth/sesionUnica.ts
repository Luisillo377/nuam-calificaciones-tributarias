/**
 * D12 · Una sola sesión a la vez y cierre tras 30 minutos sin actividad.
 * La base decide (registrar_actividad / sesion_vigente); aquí solo se
 * interpreta su respuesta y se mide la inactividad del usuario en pantalla.
 */

/** Debe coincidir con limite_inactividad() de la base (30 minutos). */
export const INACTIVIDAD_MS = 30 * 60 * 1000
/** Cada cuánto, como máximo, se informa actividad a la base. */
export const LATIDO_MS = 60 * 1000

export type ResultadoSesion =
  | { estado: 'vigente' }
  | { estado: 'otra_sesion'; desde: string | null; navegador: string | null }
  | { estado: 'inactiva' }
  | { estado: 'sin_sesion' }

/** Normaliza la respuesta jsonb de registrar_actividad (desconocido → sin_sesion). */
export function leerResultadoSesion(valor: unknown): ResultadoSesion {
  if (!valor || typeof valor !== 'object' || !('estado' in valor)) return { estado: 'sin_sesion' }
  const v = valor as { estado: unknown; desde?: unknown; navegador?: unknown }
  switch (v.estado) {
    case 'vigente':
      return { estado: 'vigente' }
    case 'inactiva':
      return { estado: 'inactiva' }
    case 'otra_sesion':
      return {
        estado: 'otra_sesion',
        desde: typeof v.desde === 'string' ? v.desde : null,
        navegador: typeof v.navegador === 'string' && v.navegador.trim() ? v.navegador : null,
      }
    default:
      return { estado: 'sin_sesion' }
  }
}

/** Clave compartida entre pestañas: la actividad en cualquiera mantiene viva la sesión de todas. */
export const CLAVE_ACTIVIDAD = 'nuam:ultima-actividad'

/** La actividad más reciente entre esta pestaña y lo guardado por las demás. */
export function actividadMasReciente(local: number, guardada: string | null): number {
  const otra = guardada ? Number(guardada) : NaN
  return Number.isFinite(otra) && otra > local ? otra : local
}

export function debeCerrarPorInactividad(ultimaActividad: number, ahora: number): boolean {
  return ahora - ultimaActividad >= INACTIVIDAD_MS
}

export function debeEnviarLatido(ultimoLatido: number, ahora: number): boolean {
  return ahora - ultimoLatido >= LATIDO_MS
}

/** «Chrome en Windows», «Safari en iPhone»… (solo para el aviso; no es un control de seguridad). */
export function describirNavegador(ua: string): string {
  const navegador = /Edg\//.test(ua)
    ? 'Edge'
    : /OPR\/|Opera/.test(ua)
      ? 'Opera'
      : /Firefox\//.test(ua)
        ? 'Firefox'
        : /Chrome\//.test(ua)
          ? 'Chrome'
          : /Safari\//.test(ua)
            ? 'Safari'
            : 'otro navegador'
  const sistema = /iPhone/.test(ua)
    ? 'iPhone'
    : /iPad/.test(ua)
      ? 'iPad'
      : /Android/.test(ua)
        ? 'Android'
        : /Windows/.test(ua)
          ? 'Windows'
          : /Mac OS X|Macintosh/.test(ua)
            ? 'Mac'
            : /Linux/.test(ua)
              ? 'Linux'
              : null
  return sistema ? `${navegador} en ${sistema}` : navegador
}

/** Aviso para quien intenta entrar teniendo otra sesión abierta. */
export function mensajeOtraSesion(navegador: string | null, desde: string | null): string {
  const donde = navegador ? `en ${navegador}` : 'en otro navegador'
  const fecha = desde ? new Date(desde) : null
  const cuando =
    fecha && !Number.isNaN(fecha.getTime())
      ? ` desde las ${fecha.toLocaleTimeString('es-CL', { hour: '2-digit', minute: '2-digit', hourCycle: 'h23' })}`
      : ''
  return (
    `Ya tienes una sesión abierta ${donde}${cuando}. Por seguridad solo se permite una sesión a la vez: ` +
    'ciérrala ahí para entrar aquí. Si quedó abierta por error, se cerrará sola tras 30 minutos sin actividad.'
  )
}
