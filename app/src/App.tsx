import { lazy, Suspense } from 'react'
import { BrowserRouter, Navigate, Route, Routes } from 'react-router'
import { AuthProvider } from './auth/AuthProvider'
import { RutaAcceso, RutaProtegida, SoloRoles } from './rutas/Guardias'
import LoginPage from './paginas/LoginPage'
import VerificacionPage from './paginas/VerificacionPage'
import ConsentimientoPage from './paginas/ConsentimientoPage'
import AppLayout from './paginas/AppLayout'
import CalificacionesPage from './paginas/CalificacionesPage'
import PendientePage from './paginas/PendientePage'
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
      <AuthProvider>
        <Routes>
          <Route path="/login" element={<RutaAcceso paso="/login"><LoginPage /></RutaAcceso>} />
          <Route path="/verificacion" element={<RutaAcceso paso="/verificacion"><VerificacionPage /></RutaAcceso>} />
          <Route path="/consentimiento" element={<RutaAcceso paso="/consentimiento"><ConsentimientoPage /></RutaAcceso>} />

          <Route element={<RutaProtegida><AppLayout /></RutaProtegida>}>
            <Route index element={<Navigate to="/calificaciones" replace />} />
            <Route path="/calificaciones" element={<CalificacionesPage />} />
            <Route
              path="/bitacora"
              element={
                <SoloRoles roles={['administrador', 'auditor']}>
                  <PendientePage
                    titulo="Bitácora de auditoría"
                    historia="HU-03"
                    texto="Quién creó, modificó o eliminó cada calificación, con sus valores anteriores y nuevos."
                  />
                </SoloRoles>
              }
            />
            <Route
              path="/usuarios"
              element={
                <SoloRoles roles={['administrador']}>
                  <PendientePage
                    titulo="Usuarios y roles"
                    historia="HU-04"
                    texto="Cada usuario tiene un rol y, si es analista, una corredora. Las cuentas se desactivan, no se borran."
                  />
                </SoloRoles>
              }
            />
          </Route>

          <Route path="*" element={<Navigate to="/" replace />} />
        </Routes>
      </AuthProvider>
    </BrowserRouter>
  )
}
