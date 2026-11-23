import { renderToString } from 'react-dom/server'
import { describe, expect, it } from 'vitest'
import { Ayuda } from './Ayuda'
import { siguienteAyuda, type EventoAyuda } from './ayudaEstado'

// Z-9 (D22, adenda del 23-nov): la ayuda se abre, se cierra y SE VUELVE A ABRIR
// con el puntero, con el teclado y con un toque, cuantas veces se quiera.

/** Aplica una secuencia de eventos y devuelve el estado después de cada uno. */
function recorrer(eventos: EventoAyuda[], inicial = false): boolean[] {
  const estados: boolean[] = []
  let abierta = inicial
  for (const e of eventos) {
    abierta = siguienteAyuda(abierta, e)
    estados.push(abierta)
  }
  return estados
}

describe('Z-9 · siguienteAyuda', () => {
  it('puntero (mouse): entra abre, sale cierra, y vuelve a abrir tres veces seguidas', () => {
    const entrar: EventoAyuda = { tipo: 'entrar', puntero: 'mouse' }
    const salir: EventoAyuda = { tipo: 'salir', puntero: 'mouse' }
    expect(recorrer([entrar, salir, entrar, salir, entrar, salir])).toEqual([true, false, true, false, true, false])
  })

  it('puntero (mouse): un clic no la cierra ni la abre; Esc la cierra y al volver a entrar se abre', () => {
    expect(
      recorrer([
        { tipo: 'entrar', puntero: 'mouse' },
        { tipo: 'tocar', puntero: 'mouse' },
        { tipo: 'escape' },
        { tipo: 'salir', puntero: 'mouse' },
        { tipo: 'entrar', puntero: 'mouse' },
      ]),
    ).toEqual([true, true, false, false, true])
  })

  it('teclado: el foco abre, Esc cierra, Enter o Espacio la vuelve a abrir, salir del foco cierra, y otra vez', () => {
    expect(
      recorrer([
        { tipo: 'foco' },
        { tipo: 'escape' },
        { tipo: 'activar' },
        { tipo: 'desenfoque' },
        { tipo: 'foco' },
        { tipo: 'desenfoque' },
      ]),
    ).toEqual([true, false, true, false, true, false])
  })

  it('toque: un toque abre (también le da el foco), otro cierra y otro vuelve a abrir; levantar el dedo no la cierra', () => {
    expect(
      recorrer([
        { tipo: 'entrar', puntero: 'touch' },
        { tipo: 'tocar', puntero: 'touch' },
        { tipo: 'foco' },
        { tipo: 'salir', puntero: 'touch' },
        { tipo: 'tocar', puntero: 'touch' },
        { tipo: 'tocar', puntero: 'touch' },
      ]),
    ).toEqual([false, true, true, true, false, true])
  })

  it('toque fuera, desplazar o Esc la cierran, y después se vuelve a abrir', () => {
    for (const cierre of [{ tipo: 'fuera' }, { tipo: 'desplazar' }, { tipo: 'escape' }] as EventoAyuda[]) {
      expect(recorrer([{ tipo: 'tocar', puntero: 'touch' }, cierre, { tipo: 'tocar', puntero: 'touch' }])).toEqual([true, false, true])
    }
  })

  it('lápiz se comporta como un toque', () => {
    expect(recorrer([{ tipo: 'tocar', puntero: 'pen' }, { tipo: 'tocar', puntero: 'pen' }])).toEqual([true, false])
  })
})

describe('Z-9 · <Ayuda> en el HTML', () => {
  const html = renderToString(<Ayuda texto="Con crédito por IDPC generados a contar del 01.01.2017">F8</Ayuda>)

  it('el disparador se enfoca con el teclado y apunta a su globo con aria-describedby', () => {
    const id = html.match(/aria-describedby="([^"]+)"/)?.[1]
    expect(id).toBeTruthy()
    expect(html).toContain('tabindex="0"')
    expect(html).toContain(`role="tooltip" id="${id}"`)
  })

  it('el globo existe aunque esté cerrado (el lector de pantalla lo lee como descripción) y empieza oculto', () => {
    expect(html).toMatch(/role="tooltip"[^>]*hidden=""/)
    expect(html).toContain('Con crédito por IDPC generados a contar del 01.01.2017')
  })

  it('no usa el atributo title', () => {
    expect(html).not.toContain('title=')
  })
})

describe('Z-7 (HU-06) · <Ayuda enfocable={false}>', () => {
  const html = renderToString(
    <Ayuda texto="Sin derecho a crédito" enfocable={false} idTexto="monto-11-nombre">
      11
    </Ayuda>,
  )

  it('deja de ser una parada de tabulación (tabindex=-1), pero sigue apuntando a su globo', () => {
    expect(html).toContain('tabindex="-1"')
    expect(html).not.toContain('tabindex="0"')
    expect(html).toContain('aria-describedby="monto-11-nombre"')
  })

  it('el globo usa el id que se le pasa, para que el campo vecino lo anuncie', () => {
    expect(html).toContain('role="tooltip" id="monto-11-nombre"')
    expect(html).toContain('Sin derecho a crédito')
  })

  it('por defecto no cambia: sin la prop sigue enfocable y con su propio id', () => {
    const porDefecto = renderToString(<Ayuda texto="Sin derecho a crédito">F11</Ayuda>)
    expect(porDefecto).toContain('tabindex="0"')
    expect(porDefecto).not.toContain('monto-11-nombre')
  })
})
