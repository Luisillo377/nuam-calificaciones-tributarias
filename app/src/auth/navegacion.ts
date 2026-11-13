import type { Perfil, Rol } from './estado'

/**
 * Menú lateral por rol (prototipo EV2, pantallas 05, 25 y 29).
 * Ocultar una opción es comodidad; la protección real es la RLS de la base.
 */
export interface ItemNav {
  ruta: '/calificaciones' | '/bitacora' | '/usuarios'
  etiqueta: string
  roles: readonly Rol[]
}

export const NAVEGACION: readonly ItemNav[] = [
  { ruta: '/calificaciones', etiqueta: 'Calificaciones', roles: ['analista', 'administrador', 'auditor'] },
  { ruta: '/bitacora', etiqueta: 'Bitácora', roles: ['administrador', 'auditor'] },
  { ruta: '/usuarios', etiqueta: 'Usuarios', roles: ['administrador'] },
]

export function navPorRol(rol: Rol): ItemNav[] {
  return NAVEGACION.filter((item) => item.roles.includes(rol))
}

export function puedeVer(rol: Rol, ruta: string): boolean {
  return navPorRol(rol).some((item) => ruta === item.ruta || ruta.startsWith(`${item.ruta}/`))
}

/** Subtítulo del usuario en el menú, sin inferir género a partir del nombre. */
export function descripcionPerfil(perfil: Pick<Perfil, 'rol' | 'corredora'>): string {
  switch (perfil.rol) {
    case 'analista':
      return `Análisis tributario · ${perfil.corredora?.razonSocial ?? 'sin corredora'}`
    case 'administrador':
      return 'Administración · Bolsa (nuam)'
    case 'auditor':
      return 'Auditoría · Cumplimiento'
  }
}
