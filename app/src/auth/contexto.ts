import { createContext, useContext } from 'react'
import type { EstadoAuth } from './estado'

export interface ContextoAuth {
  estado: EstadoAuth
  /** Mensaje para mostrar en el login después de expulsar a alguien (sin rol / inactivo). */
  avisoLogin: string | null
  iniciarSesion: (correo: string, clave: string) => Promise<string | null>
  cerrarSesion: () => Promise<void>
  /** Crea un factor TOTP nuevo (descarta los pendientes) y devuelve el QR. */
  enrolarTotp: () => Promise<{ factorId: string; qr: string; secreto: string } | { error: string }>
  /** Verifica un código de 6 dígitos y sube la sesión a aal2. */
  verificarTotp: (factorId: string, codigo: string) => Promise<string | null>
  /** Registra en la base que el usuario aceptó el registro de sus acciones. */
  aceptarConsentimiento: () => Promise<string | null>
}

export const Contexto = createContext<ContextoAuth | null>(null)

export function useAuth(): ContextoAuth {
  const ctx = useContext(Contexto)
  if (!ctx) throw new Error('useAuth debe usarse dentro de <AuthProvider>')
  return ctx
}
