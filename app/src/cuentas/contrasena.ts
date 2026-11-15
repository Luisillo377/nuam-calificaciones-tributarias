/**
 * Política de contraseñas del Informe EV2 (Tabla 17, «Contraseñas robustas»):
 * 12 caracteres o más, con minúsculas, mayúsculas y números.
 *
 * Esta revisión solo da un mensaje claro antes de enviar. La que manda es la
 * de Supabase Auth (minimum_password_length y password_requirements =
 * lower_upper_letters_digits), que rechaza la contraseña aunque se salte esta.
 */
export const LARGO_MINIMO = 12
/** Límite de bcrypt en Supabase Auth: más allá de 72 bytes no se considera. */
export const LARGO_MAXIMO = 72

export interface ReglasContrasena {
  largo: boolean
  minuscula: boolean
  mayuscula: boolean
  numero: boolean
}

export function revisarContrasena(clave: string): ReglasContrasena {
  return {
    largo: clave.length >= LARGO_MINIMO,
    minuscula: /[a-z]/.test(clave),
    mayuscula: /[A-Z]/.test(clave),
    numero: /[0-9]/.test(clave),
  }
}

export const TEXTO_REGLAS: Record<keyof ReglasContrasena, string> = {
  largo: `${LARGO_MINIMO} caracteres o más`,
  minuscula: 'Una minúscula',
  mayuscula: 'Una mayúscula',
  numero: 'Un número',
}

export interface ProblemaContrasena {
  campo: 'clave' | 'confirmacion'
  mensaje: string
}

/** Primer problema que impide guardar, en lenguaje de persona; null si se puede enviar. */
export function errorContrasena(clave: string, confirmacion: string): ProblemaContrasena | null {
  const r = revisarContrasena(clave)
  if (!r.largo) return { campo: 'clave', mensaje: `La contraseña debe tener al menos ${LARGO_MINIMO} caracteres.` }
  if (new TextEncoder().encode(clave).length > LARGO_MAXIMO) {
    return { campo: 'clave', mensaje: `La contraseña admite hasta ${LARGO_MAXIMO} bytes (las letras con tilde ocupan dos).` }
  }
  if (!r.minuscula || !r.mayuscula || !r.numero) {
    return { campo: 'clave', mensaje: 'La contraseña debe combinar minúsculas, mayúsculas y números.' }
  }
  if (clave !== confirmacion) return { campo: 'confirmacion', mensaje: 'Las dos contraseñas no coinciden.' }
  return null
}
