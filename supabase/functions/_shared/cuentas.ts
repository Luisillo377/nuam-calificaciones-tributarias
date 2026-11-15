/**
 * Reglas de una cuenta nueva (HU-04, RF-15, D19). Fuente única: la usan la
 * Edge Function admin-crear-usuario (validación real, del lado servidor) y la
 * app (validación en vivo del formulario). TypeScript puro, sin dependencias,
 * para que corra igual en Deno y en el navegador.
 *
 * La base vuelve a validar: CHECK ck_usuarios_rut (rut_valido), largo de las
 * columnas y ck_usuarios_corredor. Estos límites son los de la tabla usuarios.
 */

export type RolCuenta = 'analista' | 'auditor' | 'administrador'
export const ROLES: readonly RolCuenta[] = ['analista', 'auditor', 'administrador']

/** Largo máximo de cada columna de usuarios (20261113202944_modelo.sql). */
export const LIMITES = { nombre: 100, correo: 120, rut: 12 } as const

/**
 * Vigencia del enlace de activación: otp_expiry de Supabase Auth (3600 s),
 * verificado con `supabase config diff` el 15-nov. Si cambia en la nube, cambia aquí.
 */
export const VIGENCIA_ENLACE = '1 hora'

// ---------- RUT ---------------------------------------------------------

/** Dígito verificador módulo 11 (pesos 2 a 7 desde la derecha; 10 → K, 11 → 0). */
export function digitoVerificador(cuerpo: string): string {
  let suma = 0
  for (let i = 0; i < cuerpo.length; i++) {
    suma += Number(cuerpo[cuerpo.length - 1 - i]) * (2 + (i % 6))
  }
  const resto = 11 - (suma % 11)
  return resto === 11 ? '0' : resto === 10 ? 'K' : String(resto)
}

/**
 * Lleva un RUT escrito como sea («12345678-5», «12.345.678-5», «123456785»,
 * con k minúscula o espacios) a la forma canónica que guarda la base:
 * «12.345.678-5» o «999.999-K». Devuelve null si no tiene forma de RUT (no
 * revisa el dígito). Misma forma que el CHECK de la base:
 * ^[1-9][0-9]{0,2}(\.[0-9]{3}){1,2}-[0-9K]$ (4 a 9 dígitos de cuerpo).
 */
export function normalizarRut(entrada: string): string | null {
  // «12.456.789» trae puntos pero no guion: le falta el dígito verificador (no se toma el 9 como DV).
  if (entrada.includes('.') && !entrada.includes('-')) return null
  const limpio = entrada.replace(/[\s.-]/g, '').toUpperCase()
  const m = /^([1-9][0-9]{3,8})([0-9K])$/.exec(limpio)
  if (!m) return null
  const cuerpo = m[1]
  const conPuntos = cuerpo.replace(/\B(?=(\d{3})+(?!\d))/g, '.')
  return `${conPuntos}-${m[2]}`
}

/** RUT en forma canónica si es válido (formato y dígito verificador); si no, null. */
export function rutCanonico(entrada: string): string | null {
  const rut = normalizarRut(entrada)
  if (!rut) return null
  const [cuerpo, dv] = rut.replace(/\./g, '').split('-')
  return digitoVerificador(cuerpo) === dv ? rut : null
}

// ---------- Correo ------------------------------------------------------

/** Correo en minúsculas y sin espacios, o null si no tiene forma de correo. */
export function correoNormalizado(entrada: string): string | null {
  const correo = entrada.trim().toLowerCase()
  if (correo.length === 0 || correo.length > LIMITES.correo) return null
  return /^[^\s@]+@[^\s@.]+(\.[^\s@.]+)+$/.test(correo) ? correo : null
}

// ---------- Cuenta completa ---------------------------------------------

export interface DatosCuenta {
  nombre: string
  rut: string
  correo: string
  rol: RolCuenta
  corredor_id: number | null
}

export type CampoCuenta = keyof DatosCuenta
export type ErroresCuenta = Partial<Record<CampoCuenta, string>>

export type ResultadoValidacion =
  | { ok: true; datos: DatosCuenta }
  | { ok: false; errores: ErroresCuenta }

function texto(v: unknown): string {
  return typeof v === 'string' ? v : ''
}

/**
 * Valida y normaliza la entrada { nombre, rut, correo, rol, corredor_id }.
 * Los mensajes van al formulario tal cual: son para personas.
 */
export function validarCuenta(entrada: unknown): ResultadoValidacion {
  const e = (entrada && typeof entrada === 'object' ? entrada : {}) as Record<string, unknown>
  const errores: ErroresCuenta = {}

  const nombre = texto(e.nombre).trim().replace(/\s+/g, ' ')
  if (nombre.length === 0) errores.nombre = 'Escribe el nombre completo.'
  else if (nombre.length > LIMITES.nombre) errores.nombre = `El nombre admite hasta ${LIMITES.nombre} caracteres.`

  const rutEscrito = texto(e.rut)
  const rut = rutCanonico(rutEscrito)
  if (rutEscrito.trim().length === 0) errores.rut = 'Escribe el RUT.'
  else if (!normalizarRut(rutEscrito)) errores.rut = 'Escribe el RUT con su dígito verificador, por ejemplo 12.345.678-5.'
  else if (!rut) errores.rut = 'El dígito verificador no corresponde a este RUT.'
  // El CHECK admite 9 dígitos de cuerpo, pero la columna rut es varchar(12): «100.000.000-K» no cabe.
  else if (rut.length > LIMITES.rut) errores.rut = 'El RUT es demasiado largo: revisa los dígitos.'

  const correoEscrito = texto(e.correo)
  const correo = correoNormalizado(correoEscrito)
  if (correoEscrito.trim().length === 0) errores.correo = 'Escribe el correo.'
  else if (correoEscrito.trim().length > LIMITES.correo) errores.correo = `El correo admite hasta ${LIMITES.correo} caracteres.`
  else if (!correo) errores.correo = 'Escribe un correo válido, por ejemplo nombre@empresa.cl.'

  const rol = ROLES.find((r) => r === e.rol) ?? null
  if (!rol) errores.rol = 'Elige el rol.'

  const crudo = e.corredor_id
  const corredorId = crudo === null || crudo === undefined || crudo === '' ? null : Number(crudo)
  if (rol === 'analista') {
    if (corredorId === null) errores.corredor_id = 'Un analista debe pertenecer a una corredora.'
    else if (!Number.isInteger(corredorId) || corredorId <= 0) errores.corredor_id = 'Elige una corredora de la lista.'
  } else if (rol && corredorId !== null) {
    errores.corredor_id = 'Solo los analistas pertenecen a una corredora.'
  }

  if (Object.keys(errores).length > 0 || !rut || rut.length > LIMITES.rut || !correo || !rol) return { ok: false, errores }
  return { ok: true, datos: { nombre, rut, correo, rol, corredor_id: rol === 'analista' ? corredorId : null } }
}

// ---------- Respuestas de la Edge Function --------------------------------

export type CodigoError = 'datos_invalidos' | 'sin_sesion' | 'no_autorizado' | 'duplicado' | 'error_interno'

/** Mensajes humanos, sin detalle técnico (encargo HU-04, T1). */
export const MENSAJES_REGISTRO: Record<CodigoError, string> = {
  datos_invalidos: 'Revisa los datos marcados: hay campos incompletos o con un formato que no corresponde.',
  sin_sesion: 'Tu sesión venció. Vuelve a iniciar sesión para registrar usuarios.',
  no_autorizado: 'Solo un administrador con segundo factor puede registrar usuarios.',
  duplicado: 'Ya existe una cuenta con ese correo o ese RUT.',
  error_interno: 'No pudimos registrar la cuenta. Inténtalo de nuevo en unos minutos.',
}

export const ESTADO_HTTP: Record<CodigoError, number> = {
  datos_invalidos: 400,
  sin_sesion: 401,
  no_autorizado: 403,
  duplicado: 409,
  error_interno: 500,
}

export interface CuerpoError {
  error: { codigo: CodigoError; mensaje: string; campos?: ErroresCuenta }
}

export interface CuerpoCreado {
  id: string
  enlace: string
}

export function cuerpoError(codigo: CodigoError, campos?: ErroresCuenta): CuerpoError {
  return { error: { codigo, mensaje: MENSAJES_REGISTRO[codigo], ...(campos ? { campos } : {}) } }
}

/**
 * Mensaje para el administrador a partir de la respuesta de la función.
 * Si la respuesta no trae un código conocido (red caída, 502 del gateway),
 * se elige por el estado HTTP.
 */
export function mensajeRegistro(estado: number | null, cuerpo: unknown): { codigo: CodigoError; mensaje: string; campos?: ErroresCuenta } {
  const err = (cuerpo && typeof cuerpo === 'object' && 'error' in cuerpo ? (cuerpo as CuerpoError).error : null)
  if (err && err.codigo in MENSAJES_REGISTRO) {
    return { codigo: err.codigo, mensaje: MENSAJES_REGISTRO[err.codigo], ...(err.campos ? { campos: err.campos } : {}) }
  }
  const codigo: CodigoError =
    estado === 400 ? 'datos_invalidos'
      : estado === 401 ? 'sin_sesion'
        : estado === 403 ? 'no_autorizado'
          : estado === 409 ? 'duplicado'
            : 'error_interno'
  return { codigo, mensaje: MENSAJES_REGISTRO[codigo] }
}
