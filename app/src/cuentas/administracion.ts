/**
 * Pantalla Usuarios del administrador (HU-04 T2, RF-16, D12, D19).
 * Funciones puras: textos de la tabla y mensajes de las acciones.
 */
import type { RolCuenta } from '../../../supabase/functions/_shared/cuentas.ts'

export interface Cuenta {
  id: string
  nombre: string
  rut: string
  correo: string
  rol: RolCuenta
  corredora: string | null
  activo: boolean
  desactivadoEn: string | null
}

export const ROL_TEXTO: Record<RolCuenta, string> = {
  analista: 'Analista',
  auditor: 'Auditor',
  administrador: 'Administrador',
}

/** Sin corredora: auditores y administradores son de la Bolsa (prototipo, pantalla 29). */
export function textoCorredora(c: Cuenta): string {
  return c.corredora ?? 'Bolsa'
}

const FORMATO_FECHA = new Intl.DateTimeFormat('es-CL', {
  timeZone: 'America/Santiago',
  day: '2-digit',
  month: '2-digit',
  year: 'numeric',
})

export function textoEstado(c: Cuenta): string {
  if (c.activo) return 'Activa'
  return c.desactivadoEn ? `Desactivada el ${FORMATO_FECHA.format(new Date(c.desactivadoEn))}` : 'Desactivada'
}

/** Activas primero, luego por nombre (orden de la colación es-CL). */
export function ordenarCuentas(cuentas: readonly Cuenta[]): Cuenta[] {
  return [...cuentas].sort((a, b) => Number(b.activo) - Number(a.activo) || a.nombre.localeCompare(b.nombre, 'es-CL'))
}

// ---------- Errores de las funciones SQL --------------------------------

export interface ErrorRpc {
  code?: string
  hint?: string | null
  message?: string
}

export type Accion = 'desactivar' | 'cerrar_sesiones'

/**
 * Mensaje para un error de admin_desactivar_usuario / admin_cerrar_sesiones.
 * Se elige por el HINT estable de la función o por el SQLSTATE, nunca por el texto.
 */
export function mensajeAccion(accion: Accion, e: ErrorRpc): string {
  switch (e.hint) {
    case 'propia_cuenta':
      return accion === 'desactivar'
        ? 'No puedes desactivar tu propia cuenta.'
        : 'Para cerrar tu propia sesión usa «Cerrar sesión» en el menú.'
    case 'ultimo_administrador':
      return 'No se puede desactivar al último administrador activo.'
    case 'no_existe':
      return 'La cuenta ya no existe. Actualiza la lista.'
    case 'ya_inactiva':
      return 'Esta cuenta ya estaba desactivada. Actualiza la lista.'
  }
  if (e.code === '42501' || e.code === 'PGRST301' || e.code === 'PGRST303') {
    return 'Tu sesión ya no tiene permiso de administrador. Vuelve a iniciar sesión con tu segundo factor.'
  }
  return accion === 'desactivar'
    ? 'No pudimos desactivar la cuenta. Inténtalo de nuevo en unos minutos.'
    : 'No pudimos cerrar las sesiones. Inténtalo de nuevo en unos minutos.'
}

/** «Se cerraron N sesiones de …», con el singular y el caso sin sesiones. */
export function mensajeCierre(n: number, nombre: string): string {
  if (n === 0) return `${nombre} no tenía sesiones abiertas.`
  if (n === 1) return `Se cerró 1 sesión de ${nombre}.`
  return `Se cerraron ${n} sesiones de ${nombre}.`
}
