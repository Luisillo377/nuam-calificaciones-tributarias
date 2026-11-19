/**
 * Acceso a datos del inicio provisorio de calificaciones (HU-01). Las páginas
 * no llaman a Supabase: usan este módulo (D20 G-10). La grilla completa es
 * HU-05 (Sprint 3).
 *
 * Cuenta lo que la RLS deja ver al usuario. Así se comprueba el criterio de
 * HU-01 «el analista ve solo las calificaciones de su corredora».
 */
import { supabase } from '../lib/supabase'

export type Resumen = { oficiales: number; propias: number; otras: number }

/** null si alguna de las lecturas falla. */
export async function contarCalificaciones(corredoraId: number | null): Promise<Resumen | null> {
  // Conteos en la base (head: true): no traen filas ni chocan con el límite de 1.000 de la API.
  const contar = () => supabase.from('calificaciones').select('id', { count: 'exact', head: true })
  const [oficiales, propias, otras] = await Promise.all([
    contar().is('corredor_id', null),
    corredoraId === null ? Promise.resolve({ count: 0, error: null }) : contar().eq('corredor_id', corredoraId),
    corredoraId === null ? contar().not('corredor_id', 'is', null) : contar().not('corredor_id', 'is', null).neq('corredor_id', corredoraId),
  ])
  if (oficiales.error || propias.error || otras.error) return null
  return { oficiales: oficiales.count ?? 0, propias: propias.count ?? 0, otras: otras.count ?? 0 }
}
