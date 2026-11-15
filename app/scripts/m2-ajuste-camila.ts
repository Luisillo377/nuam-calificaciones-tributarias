/**
 * HU-04 · Prueba manual M2, paso 1 (adenda Z-6 de D19).
 *
 * Camila Reyes, analista de la Corredora X, crea un ajuste local sobre una
 * calificación oficial con SU PROPIO inicio de sesión, igual que las pruebas de
 * `npm run test:api`: correo y contraseña se leen de app/.env.test.local, que
 * el usuario completa (nadie más los maneja). No usa tokens copiados, t_como
 * ni la clave secreta. La pantalla para modificar es HU-08 (Sprint 3).
 *
 * Uso (con el navegador de Camila CERRADO: una sola sesión a la vez, D12):
 *   npm run m2:ajuste
 *
 * Crea un registro real: una calificación MANUAL de la Corredora X y su fila
 * en la bitácora. Es lo que el escenario 2 necesita que exista.
 */
import { createClient } from '@supabase/supabase-js'

const url = process.env.VITE_SUPABASE_URL ?? ''
const clave = process.env.VITE_SUPABASE_PUBLISHABLE_KEY ?? ''
const correo = process.env.PRUEBA_CAMILA_CORREO ?? ''
const contrasena = process.env.PRUEBA_CAMILA_CLAVE ?? ''

function salir(mensaje: string): never {
  console.error(`✗ ${mensaje}`)
  process.exit(1)
}

if (!url || !clave) salir('Falta app/.env.local con VITE_SUPABASE_URL y VITE_SUPABASE_PUBLISHABLE_KEY.')
if (!correo || !contrasena) salir('Completa PRUEBA_CAMILA_CORREO y PRUEBA_CAMILA_CLAVE en app/.env.test.local.')

const camila = createClient(url, clave, { auth: { persistSession: false, autoRefreshToken: false } })

const { error: errLogin } = await camila.auth.signInWithPassword({ email: correo, password: contrasena })
if (errLogin) salir(`No se pudo iniciar sesión como ${correo}: ${errLogin.message}`)

class Falla extends Error {}
function fallar(mensaje: string): never {
  throw new Falla(mensaje)
}

try {
  // D12: la sesión debe quedar vigente (si el navegador de Camila está abierto, la base la rechaza)
  const { data: sesion, error: errSesion } = await camila.rpc('registrar_actividad', {
    p_navegador: 'Script M2 (Node)',
    p_actividad: true,
  })
  if (errSesion) fallar(`registrar_actividad: ${errSesion.message}`)
  const estado = (sesion as { estado?: string } | null)?.estado
  if (estado !== 'vigente') fallar(`La sesión no quedó vigente (${estado}). Cierra el navegador donde Camila tiene la app abierta y repite.`)

  // Una oficial que la Corredora X todavía no haya ajustado (la RLS solo deja ver oficiales y las de X)
  const { data: filas, error: errLista } = await camila
    .from('calificaciones')
    .select('id, instrumento, secuencia_evento, corredor_id, calificacion_oficial_id')
    .order('id')
  if (errLista) fallar(`No se pudieron leer las calificaciones: ${errLista.message}`)
  const ajustadas = new Set(filas.filter((f) => f.corredor_id !== null).map((f) => f.calificacion_oficial_id))
  const oficial = filas.find((f) => f.corredor_id === null && !ajustadas.has(f.id))
  if (!oficial) fallar('No queda ninguna calificación oficial sin ajuste de la Corredora X.')

  const { data: idAjuste, error: errAjuste } = await camila.rpc('ajustar_calificacion_oficial', {
    p_oficial_id: oficial.id,
    p_descripcion: 'Ajuste de prueba M2 (HU-04)',
  })
  if (errAjuste) fallar(`ajustar_calificacion_oficial: ${errAjuste.message}`)

  console.log(`✓ Camila creó el ajuste ${idAjuste} sobre la oficial ${oficial.id} (${oficial.instrumento} · sec. ${oficial.secuencia_evento}).`)
  console.log('  Queda en la bitácora como «Creó · Manual · Camila Reyes · Corredora X».')
} catch (e) {
  console.error(`✗ ${e instanceof Falla ? e.message : String(e)}`)
  process.exitCode = 1
} finally {
  // Cierra esta sesión en el servidor: no queda nada abierto a nombre de Camila.
  await camila.auth.signOut({ scope: 'local' })
}
