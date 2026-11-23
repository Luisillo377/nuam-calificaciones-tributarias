import { useEffect, useId, useLayoutEffect, useRef, useState, type KeyboardEvent, type PointerEvent, type ReactNode } from 'react'
import { createPortal } from 'react-dom'
import { siguienteAyuda, type EventoAyuda } from './ayudaEstado'

/**
 * Ayuda emergente propia (D22, adenda del 23-nov, Z-9). Reemplaza al atributo
 * `title`, que el navegador muestra cuando quiere: no vuelve a aparecer si el
 * puntero no sale del todo, no funciona con el teclado ni con un toque, y los
 * lectores de pantalla no lo leen bien.
 *
 * - Se abre con el puntero, con el foco del teclado (o Enter/Espacio) y con un toque.
 * - Se cierra con Esc, al salir, al tocar fuera o al desplazar.
 * - `role="tooltip"` + `aria-describedby`: el texto queda en el DOM (oculto si
 *   está cerrada) para que el lector de pantalla lo lea como descripción.
 * - Se dibuja en `document.body` con posición fija: no lo recorta la grilla desplazable.
 *
 * `soloSiRecortado`: para textos con `line-clamp`. Si el texto cabe entero no
 * hay nada que explicar: no se vuelve foco del teclado ni muestra ayuda.
 *
 * `enfocable={false}` (Z-7, HU-06): el disparador deja de ser una parada de
 * tabulación (`tabIndex=-1`); la ayuda sigue con el puntero y con un toque. Se
 * usa cuando el campo vecino ya anuncia el texto: ese campo apunta al globo con
 * `aria-describedby`, usando el id que se pasa en `idTexto`.
 */

const MARGEN = 8

export function Ayuda({
  texto,
  children,
  className,
  soloSiRecortado = false,
  enfocable = true,
  idTexto,
}: {
  texto: string
  children: ReactNode
  className?: string
  soloSiRecortado?: boolean
  enfocable?: boolean
  idTexto?: string
}) {
  const idPropio = useId()
  const id = idTexto ?? idPropio
  const disparador = useRef<HTMLSpanElement>(null)
  const globo = useRef<HTMLSpanElement>(null)
  const [abierta, setAbierta] = useState(false)
  const [recortado, setRecortado] = useState(!soloSiRecortado)
  const activa = !soloSiRecortado || recortado
  const enviar = (e: EventoAyuda) => setAbierta((a) => siguienteAyuda(a, e))

  // ¿El texto está recortado? Se revisa al montar y cada vez que cambia el tamaño.
  useEffect(() => {
    if (!soloSiRecortado) return
    const el = disparador.current
    if (!el) return
    const medir = () => setRecortado(el.scrollHeight > el.clientHeight + 1 || el.scrollWidth > el.clientWidth + 1)
    medir()
    const ro = new ResizeObserver(medir)
    ro.observe(el)
    return () => ro.disconnect()
  }, [soloSiRecortado, texto])

  // Mientras está abierta: Esc, un toque fuera o un desplazamiento la cierran.
  useEffect(() => {
    if (!abierta) return
    const tecla = (e: globalThis.KeyboardEvent) => e.key === 'Escape' && enviar({ tipo: 'escape' })
    const fuera = (e: globalThis.PointerEvent) => {
      if (!disparador.current?.contains(e.target as Node)) enviar({ tipo: 'fuera' })
    }
    const desplazar = () => enviar({ tipo: 'desplazar' })
    document.addEventListener('keydown', tecla)
    document.addEventListener('pointerdown', fuera)
    window.addEventListener('scroll', desplazar, true)
    window.addEventListener('resize', desplazar)
    return () => {
      document.removeEventListener('keydown', tecla)
      document.removeEventListener('pointerdown', fuera)
      window.removeEventListener('scroll', desplazar, true)
      window.removeEventListener('resize', desplazar)
    }
  }, [abierta])

  // Posición: debajo del disparador (o encima si no cabe), dentro de la pantalla.
  useLayoutEffect(() => {
    const d = disparador.current
    const g = globo.current
    if (!abierta || !d || !g) return
    const r = d.getBoundingClientRect()
    const ancho = g.offsetWidth
    const alto = g.offsetHeight
    const abajo = r.bottom + 6 + alto + MARGEN <= window.innerHeight
    const izquierda = Math.min(Math.max(MARGEN, r.left + r.width / 2 - ancho / 2), window.innerWidth - ancho - MARGEN)
    g.style.left = `${Math.round(izquierda)}px`
    g.style.top = `${Math.round(abajo ? r.bottom + 6 : r.top - 6 - alto)}px`
    g.dataset.lado = abajo ? 'abajo' : 'arriba'
  }, [abierta, texto])

  if (!activa) {
    return (
      <span ref={disparador} className={className}>
        {children}
      </span>
    )
  }

  return (
    <>
      <span
        ref={disparador}
        className={['ayuda', className].filter(Boolean).join(' ')}
        tabIndex={enfocable ? 0 : -1}
        aria-describedby={id}
        onPointerEnter={(e: PointerEvent) => enviar({ tipo: 'entrar', puntero: e.pointerType })}
        onPointerLeave={(e: PointerEvent) => enviar({ tipo: 'salir', puntero: e.pointerType })}
        onPointerDown={(e: PointerEvent) => enviar({ tipo: 'tocar', puntero: e.pointerType })}
        onFocus={() => enviar({ tipo: 'foco' })}
        onBlur={() => enviar({ tipo: 'desenfoque' })}
        onKeyDown={(e: KeyboardEvent) => {
          if (e.key === 'Enter' || e.key === ' ') {
            e.preventDefault()
            enviar({ tipo: 'activar' })
          }
        }}
      >
        {children}
      </span>
      {typeof document === 'undefined' ? (
        <span ref={globo} role="tooltip" id={id} className="ayuda-globo" hidden={!abierta}>
          {texto}
        </span>
      ) : (
        createPortal(
          <span ref={globo} role="tooltip" id={id} className="ayuda-globo" hidden={!abierta}>
            {texto}
          </span>,
          document.body,
        )
      )}
    </>
  )
}
