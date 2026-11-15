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
