import { useEffect, useState } from 'react'
import { comprobarConexion, env, type EstadoConexion } from './lib/supabase'

type Estado = { estado: 'cargando' } | EstadoConexion

/**
 * Pantalla provisoria del Sprint 2: confirma que el frontend llega al proyecto
 * Supabase. HU-01 (T06, 19–20 nov) la reemplaza por el inicio de sesión.
 */
export default function App() {
  const [estado, setEstado] = useState<Estado>({ estado: 'cargando' })
  const host = new URL(env.supabaseUrl).host

  useEffect(() => {
    const control = new AbortController()
    comprobarConexion(control.signal)
      .then(setEstado)
      .catch(() => {
        /* abortado al desmontar */
      })
    return () => control.abort()
  }, [])

  return (
    <main className="pantalla">
      <section className="tarjeta" aria-live="polite">
        <p className="eyebrow">nuam · Mantenedor de calificaciones tributarias</p>
        <h1 className="titulo">Base del proyecto lista</h1>
        <p className="texto">
          React + TypeScript conectado a Supabase. El inicio de sesión por rol llega con la HU-01.
        </p>

        <dl className="estado" data-estado={estado.estado}>
          <div className="fila">
            <dt>Proyecto</dt>
            <dd className="mono">{host}</dd>
          </div>
          <div className="fila">
            <dt>Conexión</dt>
            <dd>
              <span className="punto" aria-hidden="true" />
              {estado.estado === 'cargando' && 'Comprobando…'}
              {estado.estado === 'ok' && `Conectado${estado.version ? ` · Auth ${estado.version}` : ''}`}
              {estado.estado === 'error' && estado.detalle}
            </dd>
          </div>
        </dl>
      </section>
    </main>
  )
}
