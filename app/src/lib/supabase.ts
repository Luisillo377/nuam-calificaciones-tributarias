import { createClient } from '@supabase/supabase-js'
import type { Database } from './database.types'
import { leerEnv } from './env'

/**
 * Cliente único de Supabase para toda la app.
 * Toda la autorización vive en la base (RLS); el frontend no decide permisos.
 * Tipado con el esquema real: regenerar con `npm run db:types` tras cada migración.
 */
export const env = leerEnv(import.meta.env)

export const supabase = createClient<Database>(env.supabaseUrl, env.supabaseKey, {
  auth: {
    persistSession: true,
    autoRefreshToken: true,
    detectSessionInUrl: true,
  },
})

export type EstadoConexion =
  | { estado: 'ok'; version: string | null }
  | { estado: 'error'; detalle: string }

/** Comprueba que el proyecto responde y acepta la clave publicable. */
export async function comprobarConexion(signal?: AbortSignal): Promise<EstadoConexion> {
  try {
    const res = await fetch(`${env.supabaseUrl}/auth/v1/health`, {
      headers: { apikey: env.supabaseKey },
      signal,
    })
    if (!res.ok) {
      return { estado: 'error', detalle: `Supabase respondió ${res.status} ${res.statusText}`.trim() }
    }
    const cuerpo: unknown = await res.json().catch(() => null)
    const version =
      cuerpo && typeof cuerpo === 'object' && 'version' in cuerpo ? String((cuerpo as { version: unknown }).version) : null
    return { estado: 'ok', version }
  } catch (e) {
    if (e instanceof DOMException && e.name === 'AbortError') throw e
    return { estado: 'error', detalle: 'No se pudo contactar al proyecto (¿pausado o URL incorrecta?).' }
  }
}
