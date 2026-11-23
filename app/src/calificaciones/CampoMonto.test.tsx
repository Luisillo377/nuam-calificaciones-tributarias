import { renderToString } from 'react-dom/server'
import { describe, expect, it } from 'vitest'
import { CampoMonto } from './CampoMonto'
import pagina from '../paginas/IngresoCalificacionPage.tsx?raw'

// I8 · Z-7 (adenda de D23): Tab salta de un monto al siguiente y el input
// anuncia el nombre oficial de la columna (y el error, si hay).
const nada = () => {}
const atributo = (html: string, nombre: string) => html.match(new RegExp(`<input[^>]*${nombre}="([^"]*)"`))?.[1]

describe('I8 · Z-7 · <CampoMonto>', () => {
  it('sin error: el input lleva aria-describedby con el id del nombre oficial, y ese id es el del globo', () => {
    const html = renderToString(<CampoMonto idBase="f" columna={8} nombre="Con crédito por IDPC generados a contar del 01.01.2017" valor="" onCambio={nada} onSalir={nada} />)
    expect(atributo(html, 'aria-describedby')).toBe('f-m8-nombre')
    expect(html).toContain('role="tooltip" id="f-m8-nombre"')
    expect(html).toContain('Con crédito por IDPC generados a contar del 01.01.2017')
    expect(atributo(html, 'aria-invalid')).toBeUndefined()
  })

  it('con error: describe primero el nombre y luego el error, y marca el campo inválido', () => {
    const html = renderToString(<CampoMonto idBase="f" columna={9} nombre="Con crédito por IDPC acumulados hasta el 31.12.2016" valor="-5" error="Los montos no pueden ser negativos." onCambio={nada} onSalir={nada} />)
    expect(atributo(html, 'aria-describedby')).toBe('f-m9-nombre f-m9-error')
    expect(html).toContain('id="f-m9-error"')
    expect(atributo(html, 'aria-invalid')).toBe('true')
  })

  it('la única parada de tabulación es el input: la ayuda de la etiqueta tiene tabindex=-1', () => {
    const html = renderToString(<CampoMonto idBase="f" columna={11} nombre="Sin derecho a crédito" valor="" onCambio={nada} onSalir={nada} />)
    expect(html.match(/tabindex="0"/g)).toBeNull()
    expect(html).toContain('tabindex="-1"')
  })

  it('la página usa CampoMonto para los montos y deja enfocable la ayuda de la tabla de factores', () => {
    expect(pagina).toContain('<CampoMonto')
    expect(pagina).not.toContain('enfocable={false}')
    expect(pagina).toMatch(/<Ayuda texto=\{catalogos\.columnas\[f\.columna\][^>]*>F\{f\.columna\}<\/Ayuda>/)
  })
})
