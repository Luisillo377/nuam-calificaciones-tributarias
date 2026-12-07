import { lazy, Suspense } from 'react'
import { BrowserRouter, Navigate, Route, Routes } from 'react-router'
import { AuthProvider } from './auth/AuthProvider'
import { RutaAcceso, RutaProtegida, SoloRoles } from './rutas/Guardias'
import LoginPage from './paginas/LoginPage'
import VerificacionPage from './paginas/VerificacionPage'
import ConsentimientoPage from './paginas/ConsentimientoPage'
import AppLayout from './paginas/AppLayout'
import CalificacionesPage from './paginas/CalificacionesPage'
import UsuariosPage from './paginas/UsuariosPage'
import ActivarCuentaPage from './paginas/ActivarCuentaPage'
import BitacoraPage from './paginas/BitacoraPage'
import IngresoCalificacionPage from './paginas/IngresoCalificacionPage'
import ModificarCalificacionPage from './paginas/ModificarCalificacionPage'
import CopiarCalificacionPage from './paginas/CopiarCalificacionPage'
import CargaArchivoPage from './paginas/CargaArchivoPage'
import { Cargando } from './componentes/Cargando'

// Solo en desarrollo (break-ui): no entra al build de producción.
const PeoresCasos = import.meta.env.DEV ? lazy(() => import('./dev/PeoresCasos')) : null

export default function App() {
  if (PeoresCasos && window.location.pathname === '/_dev/peores-casos') {
    return (
      <Suspense fallback={<Cargando />}>
        <PeoresCasos />
      </Suspense>
    )
  }
  return (
    <BrowserRouter>
      <Routes>
        {/* HU-04: ruta pública, fuera de AuthProvider (la sesión del enlace no es una sesión de trabajo) */}
        <Route path="/activar-cuenta" element={<ActivarCuentaPage />} />
        <Route path="*" element={<RutasConSesion />} />
      </Routes>
    </BrowserRouter>
  )
}

function RutasConSesion() {
  return (
    <AuthProvider>
      <Routes>
        <Route path="/login" element={<RutaAcceso paso="/login"><LoginPage /></RutaAcceso>} />
        <Route path="/verificacion" element={<RutaAcceso paso="/verificacion"><VerificacionPage /></RutaAcceso>} />
        <Route path="/consentimiento" element={<RutaAcceso paso="/consentimiento"><ConsentimientoPage /></RutaAcceso>} />

        <Route element={<RutaProtegida><AppLayout /></RutaProtegida>}>
          <Route index element={<Navigate to="/calificaciones" replace />} />
          <Route path="/calificaciones" element={<CalificacionesPage />} />
          {/* HU-06 · D23 M-1 y M-5: solo el analista ingresa (la base lo exige otra vez) */}
          <Route
            path="/calificaciones/nueva"
            element={
              <SoloRoles roles={['analista']}>
                <IngresoCalificacionPage />
              </SoloRoles>
            }
          />
          {/* HU-11 · D27 A-1: solo el analista carga por CSV (la base lo exige otra vez) */}
          <Route
            path="/calificaciones/carga"
            element={
              <SoloRoles roles={['analista']}>
                <CargaArchivoPage tipo="factores" />
              </SoloRoles>
            }
          />
          {/* HU-13 · D31 C-1 y C-8: «Carga x Monto», solo el analista (la base lo exige otra vez) */}
          <Route
            path="/calificaciones/carga-montos"
            element={
              <SoloRoles roles={['analista']}>
                <CargaArchivoPage key="montos" tipo="montos" />
              </SoloRoles>
            }
          />
          {/* HU-08 · D25 E-7: solo el analista modifica (la base lo exige otra vez) */}
          <Route
            path="/calificaciones/:id/modificar"
            element={
              <SoloRoles roles={['analista']}>
                <ModificarCalificacionPage />
              </SoloRoles>
            }
          />
          {/* HU-10 · D28 C-1 y C-7: solo el analista copia (la base lo exige otra vez al grabar) */}
          <Route
            path="/calificaciones/:id/copiar"
            element={
              <SoloRoles roles={['analista']}>
                <CopiarCalificacionPage />
              </SoloRoles>
            }
          />
          {/* HU-14 · D29 P-1, P-2 y P-5: solo el administrador publica y corrige oficiales (la base exige es_admin() otra vez) */}
          <Route
            path="/calificaciones/oficial/nueva"
            element={
              <SoloRoles roles={['administrador']}>
                <IngresoCalificacionPage oficial />
              </SoloRoles>
            }
          />
          <Route
            path="/calificaciones/:id/corregir"
            element={
              <SoloRoles roles={['administrador']}>
                <ModificarCalificacionPage oficial />
              </SoloRoles>
            }
          />
          <Route
            path="/bitacora"
            element={
              <SoloRoles roles={['administrador', 'auditor']}>
                <BitacoraPage />
              </SoloRoles>
            }
          />
          <Route
            path="/usuarios"
            element={
              <SoloRoles roles={['administrador']}>
                <UsuariosPage />
              </SoloRoles>
            }
          />
        </Route>

        <Route path="*" element={<Navigate to="/" replace />} />
      </Routes>
    </AuthProvider>
  )
}
