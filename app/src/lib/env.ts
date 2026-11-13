/**
 * Variables de entorno públicas del frontend.
 *
 * Solo se aceptan la URL del proyecto y la clave publicable (sb_publishable_…
 * o la anon legada). La service_role / secret key NUNCA va en el frontend:
 * si alguien la pega por error, la app se niega a arrancar.
 */
export interface EnvPublica {
  supabaseUrl: string
  supabaseKey: string
}

export class ErrorDeConfiguracion extends Error {
  constructor(mensaje: string) {
    super(mensaje)
    this.name = 'ErrorDeConfiguracion'
  }
}

function decodificarRolJwt(clave: string): string | null {
  const partes = clave.split('.')
  if (partes.length !== 3) return null
  try {
    const json = atob(partes[1].replace(/-/g, '+').replace(/_/g, '/'))
    const payload: unknown = JSON.parse(json)
    if (payload && typeof payload === 'object' && 'role' in payload) {
      return String((payload as { role: unknown }).role)
    }
    return null
  } catch {
    return null
  }
}

export function leerEnv(fuente: Record<string, string | undefined>): EnvPublica {
  const url = fuente.VITE_SUPABASE_URL?.trim()
  const clave = fuente.VITE_SUPABASE_PUBLISHABLE_KEY?.trim()

  if (!url) {
    throw new ErrorDeConfiguracion('Falta VITE_SUPABASE_URL en app/.env.local (ver app/.env.example).')
  }
  if (!clave) {
    throw new ErrorDeConfiguracion(
      'Falta VITE_SUPABASE_PUBLISHABLE_KEY en app/.env.local (ver app/.env.example).',
    )
  }

  let parsed: URL
  try {
    parsed = new URL(url)
  } catch {
    throw new ErrorDeConfiguracion(`VITE_SUPABASE_URL no es una URL válida: "${url}".`)
  }
  if (parsed.protocol !== 'https:') {
    throw new ErrorDeConfiguracion('VITE_SUPABASE_URL debe usar https (RNF-06).')
  }

  if (clave.startsWith('sb_secret_') || decodificarRolJwt(clave) === 'service_role') {
    throw new ErrorDeConfiguracion(
      'VITE_SUPABASE_PUBLISHABLE_KEY contiene una clave secreta (service_role). ' +
        'Usa la clave publicable: esa clave salta todas las políticas RLS y no puede ir en el navegador.',
    )
  }

  return { supabaseUrl: parsed.origin, supabaseKey: clave }
}
