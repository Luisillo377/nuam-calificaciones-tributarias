import { StrictMode, type ReactNode } from 'react'
import { createRoot } from 'react-dom/client'
import './index.css'

const root = createRoot(document.getElementById('root')!)

function render(node: ReactNode) {
  root.render(<StrictMode>{node}</StrictMode>)
}

// App se carga de forma diferida: si falta la configuración de Supabase,
// se muestra el motivo en vez de una pantalla en blanco.
import('./App')
  .then(({ default: App }) => render(<App />))
  .catch((error: unknown) => {
    const mensaje = error instanceof Error ? error.message : String(error)
    render(
      <main className="acceso-panel" style={{ minHeight: '100dvh' }}>
        <section className="tarjeta acceso-tarjeta" role="alert">
          <h1 className="acceso-titulo">La aplicación no puede conectarse</h1>
          <p className="acceso-texto">{mensaje}</p>
        </section>
      </main>,
    )
  })
