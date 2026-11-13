import type { ReactNode } from 'react'

/** Diseño de las pantallas 01–04 del prototipo: panel de marca + tarjeta. */
export function PantallaAcceso({ children }: { children: ReactNode }) {
  return (
    <div className="acceso">
      <aside className="acceso-marca" aria-label="nuam">
        <div className="acceso-marca-contenido">
          <h2 className="acceso-marca-titulo">Mantenedor de Calificaciones Tributarias</h2>
          <p className="acceso-marca-subtitulo">nuam · Bolsas de Santiago, Lima y Colombia</p>
          <ul className="acceso-marca-lista">
            <li>Una sola regla de cálculo a 8 decimales para todas las corredoras</li>
            <li>Tus ajustes solo afectan a tu corredora; la versión de la Bolsa no se sobrescribe</li>
            <li>Cada cambio queda registrado en una bitácora para fiscalizaciones</li>
          </ul>
        </div>
      </aside>
      <main className="acceso-panel">
        <section className="tarjeta acceso-tarjeta">{children}</section>
      </main>
    </div>
  )
}

export function Aviso({ tono, children }: { tono: 'error' | 'info'; children: ReactNode }) {
  return (
    <div className={`aviso aviso-${tono}`} role={tono === 'error' ? 'alert' : 'status'}>
      <svg className="aviso-icono" viewBox="0 0 20 20" aria-hidden="true">
        <circle cx="10" cy="10" r="8" fill="none" stroke="currentColor" strokeWidth="1.6" />
        {tono === 'error' ? (
          <path d="M10 5.8v5.2M10 13.6v.1" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" />
        ) : (
          <path d="M10 9v5M10 6.2v.1" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" />
        )}
      </svg>
      <p>{children}</p>
    </div>
  )
}
