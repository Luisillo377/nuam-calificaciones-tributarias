/**
 * admin-crear-usuario · HU-04 T1 (NUAM-46) · RF-15 · D19 punto 1
 *
 * Registra una cuenta: crea el usuario en Supabase Auth SIN contraseña
 * (invitación por enlace) y su fila en `usuarios`. Devuelve el enlace de
 * activación una sola vez; no se guarda en ningún lado.
 *
 *  1. Valida al que llama con SU token: rpc('es_admin') exige rol
 *     administrador, segundo factor (aal2), cuenta activa y sesión vigente.
 *  2. Con la clave secreta crea el usuario: auth.admin.generateLink('invite').
 *     El enlace que se entrega apunta a la app con el token_hash (adenda Z-5 de
 *     D19): abrirlo no consume nada; la app verifica cuando la persona pulsa
 *     «Activar mi cuenta». Así la vista previa de un chat no gasta el enlace.
 *  3. Con el cliente del ADMINISTRADOR inserta en `usuarios`: la RLS
 *     usuarios_insert sigue siendo la que autoriza y creado_por = auth.uid().
 *  4. Si el INSERT falla, borra el usuario recién creado en Auth.
 *
 * Este archivo no depende de Deno: index.ts le entrega los clientes reales y
 * las pruebas (app/src/cuentas/registro.test.ts), dobles.
 */
import {
  cuerpoError,
  ESTADO_HTTP,
  validarCuenta,
  type CodigoError,
  type CuerpoCreado,
  type DatosCuenta,
  type ErroresCuenta,
} from '../_shared/cuentas.ts'

/** Error con la forma de los de supabase-js (PostgREST o Auth). */
export interface ErrorSupabase {
  code?: string
  status?: number
}

/** Lo único que el manejador usa del cliente con el token del administrador. */
export interface ClienteDelAdmin {
  esAdmin(): Promise<{ data: unknown; error: ErrorSupabase | null }>
  insertarUsuario(fila: DatosCuenta & { id: string }): Promise<{ error: ErrorSupabase | null }>
}

/** Lo único que el manejador usa del cliente con la clave secreta. */
export interface ClienteSecreto {
  /** Crea el usuario sin contraseña y devuelve su id y el hashed_token de la invitación. */
  invitar(correo: string): Promise<{ id: string; tokenHash: string } | { error: ErrorSupabase }>
  borrarUsuario(id: string): Promise<{ error: ErrorSupabase | null }>
}

export interface Dependencias {
  /** Orígenes de la app (CORS y destino del enlace). */
  origenes: readonly string[]
  clienteDelAdmin(autorizacion: string): ClienteDelAdmin
  clienteSecreto: ClienteSecreto
  registrar(evento: string, codigo: string | undefined): void
}

/** Enlace de activación: /activar-cuenta?token_hash=…&type=invite en el origen de la app. */
export function armarEnlace(origen: string, tokenHash: string): string {
  const url = new URL('/activar-cuenta', origen)
  url.searchParams.set('token_hash', tokenHash)
  url.searchParams.set('type', 'invite')
  return url.toString()
}

function cabecerasCors(origenes: readonly string[], origen: string | null): Record<string, string> {
  if (!origen || !origenes.includes(origen)) return { Vary: 'Origin' }
  return {
    'Access-Control-Allow-Origin': origen,
    'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    Vary: 'Origin',
  }
}

/** Correo ya registrado en Auth o RUT ya usado en `usuarios`. */
function esDuplicado(e: ErrorSupabase | null | undefined): boolean {
  return !!e && (e.code === 'email_exists' || e.code === 'user_already_exists' || e.code === '23505')
}

export function crearManejador(d: Dependencias): (req: Request) => Promise<Response> {
  return async (req) => {
    const origen = req.headers.get('Origin')
    const responder = (estado: number, cuerpo: unknown) =>
      new Response(JSON.stringify(cuerpo), {
        status: estado,
        headers: { ...cabecerasCors(d.origenes, origen), 'Content-Type': 'application/json; charset=utf-8' },
      })
    const fallo = (codigo: CodigoError, campos?: ErroresCuenta) => responder(ESTADO_HTTP[codigo], cuerpoError(codigo, campos))

    // CORS: el origen es obligatorio y debe estar exactamente en la lista (OPTIONS y POST).
    if (!origen || !d.origenes.includes(origen)) return fallo('no_autorizado')
    if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cabecerasCors(d.origenes, origen) })
    if (req.method !== 'POST') return fallo('datos_invalidos')

    // ---------- 1. ¿Quién llama? Un administrador con aal2 ---------------
    const autorizacion = req.headers.get('Authorization') ?? ''
    if (!/^Bearer \S+$/.test(autorizacion)) return fallo('sin_sesion')
    const delAdmin = d.clienteDelAdmin(autorizacion)
    const { data: esAdmin, error: errAdmin } = await delAdmin.esAdmin()
    if (errAdmin) {
      d.registrar('es_admin', errAdmin.code)
      // Token vencido, revocado o mal formado: PostgREST responde 401.
      return fallo(errAdmin.status === 401 || errAdmin.code === 'PGRST301' || errAdmin.code === 'PGRST303' ? 'sin_sesion' : 'error_interno')
    }
    if (esAdmin !== true) return fallo('no_autorizado')

    // ---------- Entrada ---------------------------------------------------
    let entrada: unknown
    try {
      entrada = await req.json()
    } catch {
      return fallo('datos_invalidos')
    }
    const validacion = validarCuenta(entrada)
    if (!validacion.ok) return fallo('datos_invalidos', validacion.errores)
    const datos = validacion.datos

    // ---------- 2. Usuario en Auth, sin contraseña -------------------------
    const invitacion = await d.clienteSecreto.invitar(datos.correo)
    if ('error' in invitacion) {
      if (esDuplicado(invitacion.error)) return fallo('duplicado')
      d.registrar('generateLink', invitacion.error.code)
      return fallo('error_interno')
    }

    // ---------- 3. Fila en usuarios con el cliente del administrador -------
    const { error: errFila } = await delAdmin.insertarUsuario({ id: invitacion.id, ...datos })
    if (errFila) {
      // ---------- 4. Sin cuentas huérfanas en Auth -------------------------
      const { error: errBorrado } = await d.clienteSecreto.borrarUsuario(invitacion.id)
      if (errBorrado) d.registrar('deleteUser tras fallar el INSERT', errBorrado.code)
      if (esDuplicado(errFila)) return fallo('duplicado')
      d.registrar('insert usuarios', errFila.code)
      // CHECK de la base (RUT, rol↔corredora) o corredora inexistente (FK)
      if (errFila.code === '23514' || errFila.code === '23503') return fallo('datos_invalidos')
      return fallo('error_interno')
    }

    const creado: CuerpoCreado = { id: invitacion.id, enlace: armarEnlace(origen, invitacion.tokenHash) }
    return responder(201, creado)
  }
}
