import type { ReactNode } from 'react'
import { Navigate, useLocation } from 'react-router'
import { useAuth } from '../auth/contexto'
import { rutaDeEstado, type Rol, type RutaAcceso as Paso } from '../auth/estado'
import { puedeVer } from '../auth/navegacion'
import { Cargando } from '../componentes/Cargando'

/** Solo deja pasar a una sesión completa (perfil activo y, si es admin, aal2). */
export function RutaProtegida({ children }: { children: ReactNode }) {
  const { estado } = useAuth()
  const ubicacion = useLocation()
  if (estado.tipo === 'cargando') return <Cargando />
  const destino = rutaDeEstado(estado)
  if (destino) return <Navigate to={destino} replace state={{ desde: ubicacion.pathname }} />
  return children
}

/** Restringe una sección a ciertos roles (el analista no ve Bitácora ni Usuarios). */
export function SoloRoles({ roles, children }: { roles: readonly Rol[]; children: ReactNode }) {
  const { estado } = useAuth()
  const ubicacion = useLocation()
  if (estado.tipo !== 'listo') return <Cargando />
  if (!roles.includes(estado.perfil.rol) || !puedeVer(estado.perfil.rol, ubicacion.pathname)) {
    return <Navigate to="/calificaciones" replace />
  }
  return children
}

/** Pantallas de acceso: si ya hay sesión completa, se va a la app. */
export function RutaAcceso({ paso, children }: { paso: Paso; children: ReactNode }) {
  const { estado } = useAuth()
  const ubicacion = useLocation()
  if (estado.tipo === 'cargando') return <Cargando />
  const destino = rutaDeEstado(estado)
  if (destino === paso) return children
  if (destino) return <Navigate to={destino} replace />
  const desde = (ubicacion.state as { desde?: string } | null)?.desde
  return <Navigate to={desde && desde !== '/' ? desde : '/calificaciones'} replace />
}
