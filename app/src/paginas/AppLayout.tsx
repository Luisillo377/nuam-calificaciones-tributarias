import { useState } from 'react'
import { NavLink, Outlet } from 'react-router'
import { useAuth } from '../auth/contexto'
import { descripcionPerfil, navPorRol } from '../auth/navegacion'

/** Estructura de las pantallas 05, 25 y 29: menú lateral por rol + contenido. */
export default function AppLayout() {
  const { estado, cerrarSesion } = useAuth()
  const [saliendo, setSaliendo] = useState(false)
  if (estado.tipo !== 'listo') return null
  const { perfil } = estado

  async function salir() {
    setSaliendo(true)
    await cerrarSesion()
  }

  return (
    <div className="app">
      <nav className="menu" aria-label="Principal">
        <div className="menu-marca">
          <p className="menu-marca-titulo">Calificaciones</p>
          <p className="menu-marca-sub">Mantenedor tributario · nuam</p>
        </div>

        <ul className="menu-lista">
          {navPorRol(perfil.rol).map((item) => (
            <li key={item.ruta}>
              <NavLink to={item.ruta} className={({ isActive }) => `menu-item${isActive ? ' activo' : ''}`}>
                {item.etiqueta}
              </NavLink>
            </li>
          ))}
        </ul>

        <div className="menu-usuario">
          <p className="menu-usuario-nombre">{perfil.nombre}</p>
          <p className="menu-usuario-rol" title={descripcionPerfil(perfil)}>
            {descripcionPerfil(perfil)}
          </p>
        </div>
        <button type="button" className="menu-salir" onClick={() => void salir()} disabled={saliendo}>
          <svg viewBox="0 0 20 20" width="18" height="18" aria-hidden="true">
            <path
              d="M8 4H5a1 1 0 00-1 1v10a1 1 0 001 1h3M13 14l4-4-4-4M17 10H8"
              fill="none"
              stroke="currentColor"
              strokeWidth="1.6"
              strokeLinecap="round"
              strokeLinejoin="round"
            />
          </svg>
          {saliendo ? 'Cerrando sesión…' : 'Cerrar sesión'}
        </button>
      </nav>

      <main className="contenido">
        <Outlet />
      </main>
    </div>
  )
}
