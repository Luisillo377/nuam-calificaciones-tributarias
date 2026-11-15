/**
 * admin-crear-usuario · HU-04 T1 (NUAM-46). La lógica está en manejador.ts;
 * aquí solo se conectan los clientes reales de Supabase.
 *
 * La clave secreta (service_role) existe solo aquí, como variable del runtime
 * (SUPABASE_SECRET_KEYS). Nunca va al repositorio ni al navegador.
 * verify_jwt = false (supabase/config.toml): el gateway no entiende las claves
 * nuevas; la autorización la hace el manejador con es_admin().
 */
import { createClient } from 'npm:@supabase/supabase-js@2.119.0'
import { crearManejador } from './manejador.ts'

/** Orígenes de la app. Al publicar la app en un hosting se agrega su origen. */
const ORIGENES_APP = ['http://localhost:5173']

const URL_PROYECTO = Deno.env.get('SUPABASE_URL') ?? ''
const CLAVE_PUBLICABLE: string = JSON.parse(Deno.env.get('SUPABASE_PUBLISHABLE_KEYS') ?? '{}').default ?? ''
const CLAVE_SECRETA: string = JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') ?? '{}').default ?? ''
const SIN_SESION_LOCAL = { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false }

const secreto = createClient(URL_PROYECTO, CLAVE_SECRETA, { auth: SIN_SESION_LOCAL })

Deno.serve(
  crearManejador({
    origenes: ORIGENES_APP,
    clienteDelAdmin(autorizacion) {
      const cliente = createClient(URL_PROYECTO, CLAVE_PUBLICABLE, {
        global: { headers: { Authorization: autorizacion } },
        auth: SIN_SESION_LOCAL,
      })
      return {
        esAdmin: async () => await cliente.rpc('es_admin'),
        insertarUsuario: async (fila) => await cliente.from('usuarios').insert(fila),
      }
    },
    clienteSecreto: {
      async invitar(correo) {
        const { data, error } = await secreto.auth.admin.generateLink({ type: 'invite', email: correo })
        if (error || !data.user) return { error: error ?? { code: 'sin_usuario' } }
        if (!data.properties.hashed_token) {
          // No debería ocurrir; si ocurre, no se deja una cuenta huérfana en Auth.
          await secreto.auth.admin.deleteUser(data.user.id)
          return { error: { code: 'sin_token' } }
        }
        // Solo el hashed_token: el action_link de Auth se consume al abrirlo (adenda Z-5 de D19).
        return { id: data.user.id, tokenHash: data.properties.hashed_token }
      },
      borrarUsuario: async (id) => await secreto.auth.admin.deleteUser(id),
    },
    // Solo el evento y el código de error: sin correos, RUT ni tokens en los registros.
    registrar: (evento, codigo) => console.error(`admin-crear-usuario: ${evento}`, codigo ?? 'sin código'),
  }),
)
