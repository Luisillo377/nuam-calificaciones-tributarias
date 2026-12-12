/**
 * SOLO DESARROLLO (break-ui): muestra las pantallas de HU-01 con datos demo y
 * con el peor caso realista, sin tocar Supabase. Ruta: /_dev/peores-casos?data=worst
 * No se incluye en producción: App.tsx solo la registra si import.meta.env.DEV.
 */
import { useMemo, useState, type ReactNode } from 'react'
import { MemoryRouter, Route, Routes } from 'react-router'
import { Contexto, type ContextoAuth } from '../auth/contexto'
import type { EstadoAuth, Perfil } from '../auth/estado'
import { MENSAJES } from '../auth/errores'
import AppLayout from '../paginas/AppLayout'
import PendientePage from '../paginas/PendientePage'
import ConsentimientoPage from '../paginas/ConsentimientoPage'
import BitacoraPage from '../paginas/BitacoraPage'
import { fuenteDePrueba } from './bitacoraFixtures'
import UsuariosPage from '../paginas/UsuariosPage'
import CalificacionesPage from '../paginas/CalificacionesPage'
import IngresoCalificacionPage from '../paginas/IngresoCalificacionPage'
import { fuenteIngresoDePrueba } from './ingresoFixtures'
import ModificarCalificacionPage from '../paginas/ModificarCalificacionPage'
import CopiarCalificacionPage from '../paginas/CopiarCalificacionPage'
import { fuenteMantencionDePrueba } from './mantencionFixtures'
import CargaArchivoPage from '../paginas/CargaArchivoPage'
import { fuenteCargaDePrueba } from './cargaFixtures'
import { fuenteCalificacionesDePrueba } from './calificacionesFixtures'
import { fuenteCuentasDePrueba, ID_ADMIN_DEMO } from './cuentasFixtures'
import { Aviso, PantallaAcceso } from '../componentes/PantallaAcceso'

type Caso = 'demo' | 'worst' | 'one' | 'admin' | 'empty' | 'error'
type Pantalla = 'login' | 'menu' | 'consentimiento' | 'bitacora' | 'usuarios' | 'calificaciones' | 'auditor' | 'ingreso' | 'modificar' | 'copiar' | 'carga' | 'carga-montos' | 'oficial' | 'publicar'

const AUDITOR: Perfil = {
  id: 'auditor',
  nombre: 'Jorge Silva',
  correo: 'jorge.silva@nuam.example',
  rol: 'auditor',
  activo: true,
  corredora: null,
  consentimientoEn: '2026-11-13T00:00:00Z',
}

const ADMIN_USUARIOS: Perfil = {
  id: ID_ADMIN_DEMO,
  nombre: 'Paula Díaz',
  correo: 'paula.diaz@nuam.example',
  rol: 'administrador',
  activo: true,
  corredora: null,
  consentimientoEn: '2026-11-13T00:00:00Z',
}

const PERFILES: Record<Exclude<Caso, 'empty' | 'error'>, Perfil> = {
  demo: {
    id: 'demo',
    nombre: 'María Pérez',
    correo: 'maria.perez@corredorax.cl',
    rol: 'analista',
    activo: true,
    corredora: { id: 1, razonSocial: 'Corredora X' },
    consentimientoEn: '2026-11-13T00:00:00Z',
  },
  // Nombres reales chilenos largos: 58 y 98 caracteres (límites 100 y 120 en la base)
  worst: {
    id: 'worst',
    nombre: 'María de los Ángeles Wiśniewska-Kowalczyk Errázuriz',
    correo: 'maria.de.los.angeles.wisniewska-kowalczyk@larrainvial-corredora-de-bolsa.cl',
    rol: 'analista',
    activo: true,
    corredora: { id: 7, razonSocial: 'Larraín Vial S.A. Corredora de Bolsa y Administradora General de Fondos de Inversión' },
    consentimientoEn: '2026-11-13T00:00:00Z',
  },
  admin: {
    id: 'admin',
    nombre: 'Bartholomew Fitzgerald-Montgomery Ugarte',
    correo: 'b.fitzgerald-montgomery@nuam.example',
    rol: 'administrador',
    activo: true,
    corredora: null,
    consentimientoEn: '2026-11-13T00:00:00Z',
  },
  one: {
    id: 'one',
    nombre: 'Jo',
    correo: 'jo@x.cl',
    rol: 'analista',
    activo: true,
    corredora: { id: 2, razonSocial: 'BCI' },
    consentimientoEn: '2026-11-13T00:00:00Z',
  },
}

export default function PeoresCasos() {
  // Sin hooks de router: esta página se monta fuera del BrowserRouter de la app.
  const [params, setParamsState] = useState(() => new URLSearchParams(window.location.search))
  const setParams = (p: Record<string, string>) => {
    const nuevos = new URLSearchParams(p)
    window.history.replaceState(null, '', `?${nuevos}`)
    setParamsState(nuevos)
  }
  const caso = (['demo', 'worst', 'one', 'admin', 'empty', 'error'].includes(params.get('data') ?? '') ? params.get('data') : 'demo') as Caso
  const pantalla = (['login', 'consentimiento', 'bitacora', 'usuarios', 'calificaciones', 'auditor', 'ingreso', 'modificar', 'copiar', 'carga', 'carga-montos', 'oficial', 'publicar'].includes(params.get('pantalla') ?? '') ? params.get('pantalla') : 'menu') as Pantalla
  // Calificaciones: el peor caso lo ve el auditor, para mostrar también la columna Corredora; pantalla=auditor permite probar todos los casos de HU-15.
  const perfil =
    pantalla === 'bitacora' || pantalla === 'auditor' || (pantalla === 'calificaciones' && caso === 'worst')
      ? AUDITOR
      : pantalla === 'usuarios'
        ? ADMIN_USUARIOS
        : // HU-14: la grilla y el formulario del administrador; en el peor caso, el nombre largo
          pantalla === 'oficial' || pantalla === 'publicar'
          ? caso === 'worst'
            ? PERFILES.admin
            : ADMIN_USUARIOS
          : PERFILES[caso === 'empty' || caso === 'error' ? 'demo' : caso]
  const fuente = useMemo(() => fuenteDePrueba(caso), [caso])
  const fuenteCuentas = useMemo(() => fuenteCuentasDePrueba(caso), [caso])
  const fuenteCalificaciones = useMemo(() => fuenteCalificacionesDePrueba(caso), [caso])
  const fuenteIngreso = useMemo(() => fuenteIngresoDePrueba(caso), [caso])
  const fuenteMantencion = useMemo(() => fuenteMantencionDePrueba(caso), [caso])
  const fuenteCarga = useMemo(() => fuenteCargaDePrueba(caso), [caso])
  const fuenteOficiales = useMemo(() => fuenteCalificacionesDePrueba(caso, true), [caso])
  const mantencionOficiales = useMemo(() => fuenteMantencionDePrueba(caso, true), [caso])

  const valor = useMemo<ContextoAuth>(() => {
    const estado: EstadoAuth = { tipo: 'listo', perfil, aal: perfil.rol === 'administrador' ? 'aal2' : 'aal1' }
    const nada = async () => null
    return {
      estado,
      avisoLogin: null,
      iniciarSesion: nada,
      cerrarSesion: async () => {},
      enrolarTotp: async () => ({ error: 'demo' }),
      verificarTotp: nada,
      aceptarConsentimiento: nada,
    }
  }, [perfil])

  return (
    <>
      {pantalla === 'usuarios' ? (
        <Contexto.Provider value={valor}>
          <MemoryRouter initialEntries={['/usuarios']}>
            <Routes>
              <Route element={<AppLayout />}>
                <Route path="/usuarios" element={<UsuariosPage key={caso} fuente={fuenteCuentas} />} />
              </Route>
            </Routes>
          </MemoryRouter>
        </Contexto.Provider>
      ) : pantalla === 'oficial' || pantalla === 'publicar' ? (
        // HU-14 · break-ui: la grilla del administrador (Publicar, Corregir y Retirar) y el formulario en modo oficial
        <Contexto.Provider value={valor}>
          <MemoryRouter initialEntries={[pantalla === 'publicar' ? '/calificaciones/oficial/nueva' : '/calificaciones']}>
            <Routes>
              <Route element={<AppLayout />}>
                <Route path="/calificaciones" element={<CalificacionesPage key={caso} fuente={fuenteOficiales} mantencion={mantencionOficiales} />} />
                <Route path="/calificaciones/oficial/nueva" element={<IngresoCalificacionPage key={caso} fuente={fuenteIngreso} oficial />} />
                <Route
                  path="/calificaciones/:id/corregir"
                  element={<ModificarCalificacionPage key={caso} fuente={fuenteIngreso} mantencion={mantencionOficiales} oficial />}
                />
              </Route>
            </Routes>
          </MemoryRouter>
        </Contexto.Provider>
      ) : pantalla === 'carga' ? (
        // HU-11: «Carga x Factor» con una fuente falsa; el archivo se elige como en la app
        <Contexto.Provider value={valor}>
          <MemoryRouter initialEntries={['/calificaciones/carga']}>
            <Routes>
              <Route element={<AppLayout />}>
                <Route path="/calificaciones/carga" element={<CargaArchivoPage key={caso} tipo="factores" fuente={fuenteCarga} />} />
                <Route path="/calificaciones" element={<CalificacionesPage key={caso} fuente={fuenteCalificaciones} mantencion={fuenteMantencion} />} />
              </Route>
            </Routes>
          </MemoryRouter>
        </Contexto.Provider>
      ) : pantalla === 'carga-montos' ? (
        // HU-13: «Carga x Monto» con la misma fuente falsa (la base «calcula» los factores)
        <Contexto.Provider value={valor}>
          <MemoryRouter initialEntries={['/calificaciones/carga-montos']}>
            <Routes>
              <Route element={<AppLayout />}>
                <Route path="/calificaciones/carga-montos" element={<CargaArchivoPage key={caso} tipo="montos" fuente={fuenteCarga} />} />
                <Route path="/calificaciones" element={<CalificacionesPage key={caso} fuente={fuenteCalificaciones} mantencion={fuenteMantencion} />} />
              </Route>
            </Routes>
          </MemoryRouter>
        </Contexto.Provider>
      ) : pantalla === 'copiar' ? (
        // HU-10 · break-ui: el formulario en modo copia, directo sobre una fila con montos (70876; en el peor caso, la de llave al límite)
        <Contexto.Provider value={valor}>
          <MemoryRouter initialEntries={[`/calificaciones/${caso === 'worst' ? 900001 : 70876}/copiar`]}>
            <Routes>
              <Route element={<AppLayout />}>
                <Route
                  path="/calificaciones/:id/copiar"
                  element={<CopiarCalificacionPage key={caso} fuente={fuenteIngreso} mantencion={fuenteMantencion} />}
                />
                <Route path="/calificaciones" element={<CalificacionesPage key={caso} fuente={fuenteCalificaciones} mantencion={fuenteMantencion} />} />
              </Route>
            </Routes>
          </MemoryRouter>
        </Contexto.Provider>
      ) : pantalla === 'modificar' ? (
        // HU-08: grilla del analista con selección, diálogo de eliminación y /calificaciones/:id/modificar
        // HU-10: también Copiar → /calificaciones/:id/copiar
        <Contexto.Provider value={valor}>
          <MemoryRouter initialEntries={['/calificaciones']}>
            <Routes>
              <Route element={<AppLayout />}>
                <Route path="/calificaciones" element={<CalificacionesPage key={caso} fuente={fuenteCalificaciones} mantencion={fuenteMantencion} />} />
                <Route
                  path="/calificaciones/:id/modificar"
                  element={<ModificarCalificacionPage key={caso} fuente={fuenteIngreso} mantencion={fuenteMantencion} />}
                />
                <Route
                  path="/calificaciones/:id/copiar"
                  element={<CopiarCalificacionPage key={caso} fuente={fuenteIngreso} mantencion={fuenteMantencion} />}
                />
                <Route path="/calificaciones/nueva" element={<IngresoCalificacionPage key={caso} fuente={fuenteIngreso} />} />
              </Route>
            </Routes>
          </MemoryRouter>
        </Contexto.Provider>
      ) : pantalla === 'ingreso' ? (
        <Contexto.Provider value={valor}>
          <MemoryRouter initialEntries={['/calificaciones/nueva']}>
            <Routes>
              <Route element={<AppLayout />}>
                <Route path="/calificaciones/nueva" element={<IngresoCalificacionPage key={caso} fuente={fuenteIngreso} />} />
                <Route path="/calificaciones" element={<CalificacionesPage key={caso} fuente={fuenteCalificaciones} />} />
              </Route>
            </Routes>
          </MemoryRouter>
        </Contexto.Provider>
      ) : pantalla === 'calificaciones' || pantalla === 'auditor' ? (
        <Contexto.Provider value={valor}>
          <MemoryRouter initialEntries={['/calificaciones']}>
            <Routes>
              <Route element={<AppLayout />}>
                <Route path="/calificaciones" element={<CalificacionesPage key={`${pantalla}-${caso}`} fuente={fuenteCalificaciones} />} />
              </Route>
            </Routes>
          </MemoryRouter>
        </Contexto.Provider>
      ) : pantalla === 'bitacora' ? (
        <Contexto.Provider value={valor}>
          <MemoryRouter initialEntries={['/bitacora']}>
            <Routes>
              <Route element={<AppLayout />}>
                <Route path="/bitacora" element={<BitacoraPage key={caso} fuente={fuente} />} />
              </Route>
            </Routes>
          </MemoryRouter>
        </Contexto.Provider>
      ) : pantalla === 'consentimiento' ? (
        <Contexto.Provider value={valor}>
          <ConsentimientoPage />
        </Contexto.Provider>
      ) : pantalla === 'menu' ? (
        <Contexto.Provider value={valor}>
          <MemoryRouter initialEntries={['/calificaciones']}>
            <Routes>
              <Route element={<AppLayout />}>
                <Route
                  path="/calificaciones"
                  element={<PendientePage titulo="Calificaciones tributarias" historia="HU-05" texto={perfil.corredora ? `Ves los ajustes de ${perfil.corredora.razonSocial}.` : 'Administras la versión oficial de la Bolsa.'} />}
                />
              </Route>
            </Routes>
          </MemoryRouter>
        </Contexto.Provider>
      ) : (
        <LoginEstatico caso={caso} correo={perfil.correo} />
      )}
      <Selector
        caso={caso}
        pantalla={pantalla}
        onCambio={(c, p) => setParams({ data: c, pantalla: p })}
      />
    </>
  )
}

function LoginEstatico({ caso, correo }: { caso: Caso; correo: string }) {
  const mensaje = caso === 'worst' ? MENSAJES.claveDebil : caso === 'one' ? MENSAJES.bloqueado : null
  return (
    <PantallaAcceso>
      <h1 className="acceso-titulo">Iniciar sesión</h1>
      <p className="acceso-texto">Ingresa con la cuenta que te asignó el administrador.</p>
      {mensaje && <Aviso tono="error">{mensaje}</Aviso>}
      <form className="formulario" onSubmit={(e) => e.preventDefault()}>
        <div className="campo">
          <label htmlFor="correo-dev">Correo</label>
          <input id="correo-dev" type="email" defaultValue={correo} aria-invalid={mensaje ? true : undefined} />
        </div>
        <div className="campo">
          <label htmlFor="clave-dev">Contraseña</label>
          <div className="campo-con-accion">
            <input id="clave-dev" type="password" defaultValue="xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" />
            <button type="button" className="boton-texto campo-accion">Mostrar</button>
          </div>
        </div>
        <button type="submit" className="boton boton-primario boton-ancho">Ingresar</button>
      </form>
    </PantallaAcceso>
  )
}

function Selector({
  caso,
  pantalla,
  onCambio,
}: {
  caso: Caso
  pantalla: Pantalla
  onCambio: (c: Caso, p: Pantalla) => void
}) {
  const boton = (activo: boolean, texto: ReactNode, fn: () => void) => (
    <button
      type="button"
      onClick={fn}
      style={{
        border: 0,
        padding: '4px 10px',
        borderRadius: 999,
        background: activo ? '#fff' : 'transparent',
        boxShadow: activo ? '0 1px 2px rgba(0,0,0,.2)' : 'none',
        font: '12px system-ui',
        color: '#222',
        cursor: 'pointer',
      }}
    >
      {texto}
    </button>
  )
  return (
    <div
      style={{
        position: 'fixed',
        bottom: 12,
        left: '50%',
        transform: 'translateX(-50%)',
        display: 'flex',
        flexWrap: 'wrap',
        justifyContent: 'center',
        width: 'max-content',
        maxWidth: 'calc(100vw - 24px)',
        gap: 4,
        padding: 4,
        background: '#e5e5e5',
        borderRadius: 16,
        zIndex: 1000,
      }}
    >
      {boton(caso === 'demo', 'Demo data', () => onCambio('demo', pantalla))}
      {boton(caso === 'worst', 'Worst case', () => onCambio('worst', pantalla))}
      {boton(caso === 'one', 'One', () => onCambio('one', pantalla))}
      {boton(caso === 'admin', 'Admin', () => onCambio('admin', pantalla))}
      {boton(caso === 'empty', 'Empty', () => onCambio('empty', pantalla))}
      {boton(caso === 'error', 'Error', () => onCambio('error', pantalla))}
      <span style={{ width: 1, background: '#bbb' }} />
      {boton(pantalla === 'menu', 'Menú', () => onCambio(caso, 'menu'))}
      {boton(pantalla === 'login', 'Login', () => onCambio(caso, 'login'))}
      {boton(pantalla === 'consentimiento', 'Consent.', () => onCambio(caso, 'consentimiento'))}
      {boton(pantalla === 'bitacora', 'Bitácora', () => onCambio(caso, 'bitacora'))}
      {boton(pantalla === 'usuarios', 'Usuarios', () => onCambio(caso, 'usuarios'))}
      {boton(pantalla === 'calificaciones', 'Calificaciones', () => onCambio(caso, 'calificaciones'))}
      {boton(pantalla === 'auditor', 'Auditor (HU-15)', () => onCambio(caso, 'auditor'))}
      {boton(pantalla === 'ingreso', 'Ingreso', () => onCambio(caso, 'ingreso'))}
      {boton(pantalla === 'modificar', 'Modificar', () => onCambio(caso, 'modificar'))}
      {boton(pantalla === 'copiar', 'Copiar', () => onCambio(caso, 'copiar'))}
      {boton(pantalla === 'carga', 'Carga', () => onCambio(caso, 'carga'))}
      {boton(pantalla === 'carga-montos', 'Carga montos', () => onCambio(caso, 'carga-montos'))}
      {boton(pantalla === 'oficial', 'Oficial', () => onCambio(caso, 'oficial'))}
      {boton(pantalla === 'publicar', 'Publicar', () => onCambio(caso, 'publicar'))}
    </div>
  )
}
