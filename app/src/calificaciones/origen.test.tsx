import { renderToString } from 'react-dom/server'
import { describe, expect, it } from 'vitest'
import grilla from '../paginas/CalificacionesPage.tsx?raw'
import { LeyendaOrigen } from './LeyendaOrigen'
import { CLAVE_LEYENDA, etiquetasOrigen, guardarLeyendaVisible, leerLeyendaVisible, leyendaOrigen } from './origen'

// N3 · HU-09 · D26 O-3 y O-4: etiquetas del origen, leyenda y su preferencia

describe('N3 · etiquetas de la columna Origen (O-3)', () => {
  it('los tres orígenes se leen con texto', () => {
    expect(etiquetasOrigen({ origen: 'SISTEMA', esAjusteLocal: false })).toEqual([{ clave: 'sistema', texto: 'Sistema' }])
    expect(etiquetasOrigen({ origen: 'MANUAL', esAjusteLocal: false })).toEqual([{ clave: 'manual', texto: 'Manual' }])
    expect(etiquetasOrigen({ origen: 'ARCHIVO', esAjusteLocal: false })).toEqual([{ clave: 'archivo', texto: 'Archivo' }])
  })

  it('un ajuste muestra «Manual» y, al lado, «Ajuste»', () => {
    expect(etiquetasOrigen({ origen: 'MANUAL', esAjusteLocal: true })).toEqual([
      { clave: 'manual', texto: 'Manual' },
      { clave: 'ajuste', texto: 'Ajuste' },
    ])
  })

  it('HU-11 · un ajuste que llegó por archivo muestra «Archivo» y, al lado, «Ajuste»', () => {
    expect(etiquetasOrigen({ origen: 'ARCHIVO', esAjusteLocal: true })).toEqual([
      { clave: 'archivo', texto: 'Archivo' },
      { clave: 'ajuste', texto: 'Ajuste' },
    ])
  })

  it('la grilla pinta cada etiqueta con su texto, sin globo de ayuda por fila (Z-7 de D23)', () => {
    const celda = grilla.slice(grilla.indexOf('<td className="col-origen">'), grilla.indexOf('</td>', grilla.indexOf('<td className="col-origen">')))
    expect(celda).toContain('etiquetasOrigen(fila).map')
    expect(celda).toContain('{e.texto}')
    expect(celda).not.toMatch(/<Ayuda|tabIndex|<button/)
  })
})

describe('N3 · texto de la leyenda según el rol (O-4)', () => {
  it('para el analista: «tu corredora»', () => {
    const l = leyendaOrigen('analista')
    expect(l.map((e) => e.termino)).toEqual(['Sistema', 'Manual', 'Ajuste', 'Archivo'])
    expect(l[0].definicion).toBe('Versión oficial publicada por la Bolsa.')
    expect(l[1].definicion).toBe('Ingresada por tu corredora.')
    expect(l[2].definicion).toBe('Cambio de tu corredora sobre la versión oficial; solo lo ve tu corredora y la oficial no cambia.')
    expect(l[3].definicion).toBe('Cargada desde un archivo CSV.')
  })

  it('para el auditor: «por una corredora»', () => {
    const l = leyendaOrigen('auditor')
    expect(l[1].definicion).toBe('Ingresada por una corredora.')
    expect(l[2].definicion).toMatch(/^Cambio de una corredora/)
  })
})

describe('N3 · la preferencia de ocultar la leyenda (O-4)', () => {
  const memoria = () => {
    const m = new Map<string, string>()
    return { getItem: (k: string) => m.get(k) ?? null, setItem: (k: string, v: string) => void m.set(k, v), m }
  }
  const roto = {
    getItem: () => {
      throw new Error('SecurityError')
    },
    setItem: () => {
      throw new Error('QuotaExceededError')
    },
  }

  it('visible por defecto; oculta si se guardó así', () => {
    const a = memoria()
    expect(leerLeyendaVisible(a)).toBe(true)
    expect(guardarLeyendaVisible(false, a)).toBe(true)
    expect(a.m.get(CLAVE_LEYENDA)).toBe('oculta')
    expect(leerLeyendaVisible(a)).toBe(false)
    guardarLeyendaVisible(true, a)
    expect(leerLeyendaVisible(a)).toBe(true)
  })

  it('si localStorage falla, la leyenda queda visible y nada se rompe', () => {
    expect(leerLeyendaVisible(roto)).toBe(true)
    expect(guardarLeyendaVisible(false, roto)).toBe(false)
    expect(leerLeyendaVisible(null)).toBe(true)
    expect(guardarLeyendaVisible(false, null)).toBe(false)
  })
})

describe('N3 · <LeyendaOrigen> es una <dl> con una sola parada de tabulación', () => {
  it('cuatro términos y definiciones; el único control es el botón Ocultar', () => {
    const html = renderToString(<LeyendaOrigen rol="analista" />)
    expect(html.match(/<dt>/g)).toHaveLength(4)
    expect(html.match(/<dd>/g)).toHaveLength(4)
    expect(html.match(/<button/g)).toHaveLength(1)
    expect(html).toContain('aria-expanded="true"')
    expect(html).not.toMatch(/tabindex/i)
    expect(html).toContain('Ingresada por tu corredora.')
  })

  it('el auditor ve el texto de Manual para todas las corredoras', () => {
    expect(renderToString(<LeyendaOrigen rol="auditor" />)).toContain('Ingresada por una corredora.')
  })
})
