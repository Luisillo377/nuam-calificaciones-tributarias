import type { ResultadoSesion } from './sesionUnica'

/**
 * Estado de la sesión de HU-01 como función pura (sin React ni red), para
 * poder probar cada camino del inicio de sesión con Vitest.
 *
 * La autorización real vive en la base (RLS + es_admin() exige aal2). Este
 * estado solo decide qué pantalla mostrar; nunca concede acceso a datos.
 */
export type Rol = 'analista' | 'administrador' | 'auditor'
export type NivelAal = 'aal1' | 'aal2'

export interface Perfil {
  id: string
  nombre: string
  correo: string
  rol: Rol
  activo: boolean
  corredora: { id: number; razonSocial: string } | null
  /** Fecha en que aceptó el registro de sus acciones (pantalla 04, Ley 19.628). */
  consentimientoEn: string | null
}

/**
 * sin_rol: sin fila en usuarios · inactivo: cuenta desactivada ·
 * otra_sesion: ya hay una sesión vigente en otro navegador (D12) ·
 * inactividad: 30 minutos sin actividad (D12) · revocada: la sesión ya no existe (RF-02).
 */
export type MotivoSinAcceso = 'sin_rol' | 'inactivo' | 'otra_sesion' | 'inactividad' | 'revocada'

export type EstadoAuth =
  | { tipo: 'cargando' }
  | { tipo: 'anonimo' }
  | { tipo: 'sin_acceso'; motivo: MotivoSinAcceso; otraSesion?: { navegador: string | null; desde: string | null } }
  | { tipo: 'mfa_enrolar'; perfil: Perfil }
  | { tipo: 'mfa_verificar'; perfil: Perfil; factorId: string }
  | { tipo: 'consentimiento'; perfil: Perfil }
  | { tipo: 'listo'; perfil: Perfil; aal: NivelAal }

export interface DatosSesion {
  /** Hay una sesión de Supabase Auth en el navegador. */
  haySesion: boolean
  /** Respuesta de registrar_actividad (D12): si la base considera vigente esta sesión. */
  sesion: ResultadoSesion
  /** Fila de la tabla usuarios del propio usuario (null si no existe: sin rol). */
  perfil: Perfil | null
  /** Nivel actual del token y el que podría alcanzar (Supabase MFA). */
  aalActual: NivelAal | null
  aalSiguiente: NivelAal | null
  /** Primer factor TOTP ya verificado, si existe. */
  factorTotpVerificado: string | null
}

export function resolverEstado(d: DatosSesion): EstadoAuth {
  if (!d.haySesion) return { tipo: 'anonimo' }

  // D12 / RF-02: la sesión debe ser la única vigente del usuario y tener actividad reciente.
  switch (d.sesion.estado) {
    case 'otra_sesion':
      return {
        tipo: 'sin_acceso',
        motivo: 'otra_sesion',
        otraSesion: { navegador: d.sesion.navegador, desde: d.sesion.desde },
      }
    case 'inactiva':
      return { tipo: 'sin_acceso', motivo: 'inactividad' }
    case 'sin_sesion':
      return { tipo: 'sin_acceso', motivo: 'revocada' }
  }

  // RF-01: un usuario sin rol en la tabla maestra no entra.
  if (!d.perfil) return { tipo: 'sin_acceso', motivo: 'sin_rol' }
  // RF-16 / HU-04: una cuenta desactivada no entra.
  if (!d.perfil.activo) return { tipo: 'sin_acceso', motivo: 'inactivo' }

  const aal = d.aalActual ?? 'aal1'

  // Quien ya tiene un factor verificado debe usarlo, sea cual sea su rol.
  if (aal === 'aal1' && d.aalSiguiente === 'aal2' && d.factorTotpVerificado) {
    return { tipo: 'mfa_verificar', perfil: d.perfil, factorId: d.factorTotpVerificado }
  }

  // RNF-01: el administrador siempre necesita segundo factor.
  if (d.perfil.rol === 'administrador' && aal !== 'aal2') {
    return d.factorTotpVerificado
      ? { tipo: 'mfa_verificar', perfil: d.perfil, factorId: d.factorTotpVerificado }
      : { tipo: 'mfa_enrolar', perfil: d.perfil }
  }

  // Primer ingreso: aceptar el registro de acciones antes de operar (después del 2FA,
  // para que nadie sin segundo factor deje constancia a nombre del administrador).
  if (!d.perfil.consentimientoEn) return { tipo: 'consentimiento', perfil: d.perfil }

  return { tipo: 'listo', perfil: d.perfil, aal }
}

/** Pantalla a la que corresponde ir según el estado (null = la app). */
export type RutaAcceso = '/login' | '/verificacion' | '/consentimiento'

export function rutaDeEstado(estado: EstadoAuth): RutaAcceso | null {
  switch (estado.tipo) {
    case 'anonimo':
    case 'sin_acceso':
      return '/login'
    case 'mfa_enrolar':
    case 'mfa_verificar':
      return '/verificacion'
    case 'consentimiento':
      return '/consentimiento'
    default:
      return null
  }
}
