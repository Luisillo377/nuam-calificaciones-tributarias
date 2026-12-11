import { renderToString } from 'react-dom/server'
import { MemoryRouter } from 'react-router'
import { describe, expect, it, vi } from 'vitest'
import CargaArchivoPage from '../paginas/CargaArchivoPage'
import {
  AVISO_SIN_NOMBRES,
  blobEjemplo,
  blobEjemploDe,
  ENCABEZADO_EJEMPLO,
  FORMATO_CARGA_FACTORES,
  FORMATO_CARGA_MONTOS,
  FORMATO_CSV,
  NOMBRE_EJEMPLO,
  PARRAFO_ARCHIVO,
  REGLAS_ARCHIVO,
  textoObligatoria,
  TITULO_FORMATO,
  type TipoCarga,
} from '../lib/formatoCsv'
import { abrirModal, alCancelar, crearRetornoFoco, leerNombres } from './cargaPantalla'
import { DialogoFormato, type EstadoNombres } from './DialogoFormato'
import type { FuenteCarga } from './fuenteCarga'
import { leerNombresColumnas } from './ingreso'

// La página importa el cliente único; en estas pruebas no se llama (la fuente es falsa)
vi.mock('../lib/supabase', () => ({ supabase: {} }))

// P12-U · HU-12 · D30 F-3 y F-6: el diálogo «Formato del archivo» en la página «Carga x Factor»

const NOMBRES: Record<number, string> = {
  8: 'Con crédito por IDPC generados a contar del 01.01.2017',
  20: 'Rentas afectas · no sujetos a restitución hasta 31.12.2019 · sin derecho a devolución',
}

function html(nombres: Record<number, string> = NOMBRES, estado: EstadoNombres = 'listo'): string {
  return renderToString(<DialogoFormato nombres={nombres} estadoNombres={estado} alCerrar={() => {}} />)
}

/** Las filas del cuerpo de la tabla, con el texto de cada celda. */
function filas(h: string): string[][] {
  const cuerpo = /<tbody[^>]*>([\s\S]*)<\/tbody>/.exec(h)?.[1] ?? ''
  return [...cuerpo.matchAll(/<tr[^>]*>([\s\S]*?)<\/tr>/g)].map((m) =>
    [...m[1].matchAll(/<t[hd][^>]*>([\s\S]*?)<\/t[hd]>/g)].map((c) => c[1].replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim()),
  )
}

/** HU-13 · D31 Z-4 (a): la página renderizada de cada carga, con una fuente que no se usa al renderizar. */
function paginaRenderizada(tipo: TipoCarga): string {
  const fuente = {} as FuenteCarga
  return renderToString(
    <MemoryRouter>
      <CargaArchivoPage tipo={tipo} fuente={fuente} />
    </MemoryRouter>,
  )
}

/** El texto visible, sin etiquetas ni los separadores <!-- --> de React. */
const textoDe = (h: string) => desescapar(h.replace(/<!-- -->/g, '').replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' '))

const desescapar = (t: string) => t.replace(/&amp;/g, '&').replace(/&quot;/g, '"').replace(/&#x27;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>')

describe('P12-U (d) · el diálogo muestra las 36 filas con los 7 datos de F-3', () => {
  it('título, caption, encabezados con scope y la columna «Orden en el ejemplo» (Z-1)', () => {
    const h = html()
    expect(h).toContain(`>${TITULO_FORMATO}</h2>`)
    expect(h).toContain('<caption')
    const encabezados = [...h.matchAll(/<th scope="col"[^>]*>([^<]*)<\/th>/g)].map((m) => m[1])
    expect(encabezados).toEqual(['Orden en el ejemplo', 'Campo', 'Tipo', 'Largo', 'Decimales', 'Obligatorio', 'Ejemplo', 'Regla'])
    expect(h).not.toContain('Posición')
    expect(h.match(/<th scope="row"/g)).toHaveLength(36)
  })

  it('cada fila trae orden, campo, tipo, largo, decimales, obligatorio, ejemplo y regla del contrato', () => {
    const f = filas(html({}, 'listo'))
    expect(f).toHaveLength(36)
    f.forEach((celdas, i) => {
      const c = FORMATO_CSV[i]
      expect(celdas.map(desescapar)).toEqual([String(c.orden), c.nombre, c.tipo, String(c.largo), c.decimales === null ? '—' : String(c.decimales), textoObligatoria(c), c.ejemplo, c.regla])
    })
  })

  it('los factores muestran su nombre oficial de columnas_sii (D6) bajo «F8»', () => {
    const f = filas(html())
    expect(desescapar(f[6][1])).toBe(`F8 ${NOMBRES[8]}`)
    expect(desescapar(f[18][1])).toBe(`F20 ${NOMBRES[20]}`)
    expect(f[7][1]).toBe('F9') // sin nombre en la lectura: solo la columna
  })

  it('las reglas del archivo van debajo, con la de Z-1', () => {
    const h = desescapar(html())
    for (const r of REGLAS_ARCHIVO) expect(h).toContain(`<li>${r}</li>`)
  })

  it('(c) el orden de los campos del diálogo arma el encabezado que exige leerCsv', () => {
    expect(filas(html({})).map((c) => c[1]).join(';')).toBe(ENCABEZADO_EJEMPLO)
  })
})

describe('P12-U (e) · si columnas_sii falla, muestra «F8» sin romperse', () => {
  it('leerNombresColumnas devuelve {} cuando la base responde con error (la misma lectura de la HU-07)', async () => {
    const orden = vi.fn(async () => ({ data: null, error: { message: 'sin red' } }))
    const cliente = { from: vi.fn(() => ({ select: vi.fn(() => ({ order: orden })) })) }
    // @ts-expect-error: un cliente mínimo con solo lo que usa la lectura
    expect(await leerNombresColumnas(cliente)).toEqual({})
    expect(cliente.from).toHaveBeenCalledWith('columnas_sii')
  })

  it('con la lectura fallida, las 30 filas de factores dicen solo su columna y aparece el aviso', () => {
    const h = html({}, 'error')
    const f = filas(h)
    expect(f).toHaveLength(36)
    f.slice(6).forEach((celdas, i) => expect(celdas[1]).toBe(`F${i + 8}`))
    expect(h).not.toContain('formato-nombre')
    expect(desescapar(h)).toContain(AVISO_SIN_NOMBRES)
    expect(html({}, 'cargando')).not.toContain(AVISO_SIN_NOMBRES)
  })

  // Z-4 (a) · antes: dos expresiones regulares sobre el código fuente de la página («.catch(() => setEstadoNombres('error'))»).
  // Ahora: la función que usa la página, ejecutada con una lectura que lanza, que devuelve {} y que trae nombres.
  it('la página no se rompe si la lectura lanza: leerNombres marca el error (y también si devuelve {})', async () => {
    expect(await leerNombres(async () => Promise.reject(new Error('sin red')))).toEqual({ nombres: {}, estado: 'error' })
    expect(await leerNombres(async () => ({}))).toEqual({ nombres: {}, estado: 'error' })
    expect(await leerNombres(async () => NOMBRES)).toEqual({ nombres: NOMBRES, estado: 'listo' })
  })
})

describe('P12-U (f) · Esc cierra y el foco vuelve a «Ver formato»', () => {
  // Z-4 (a) · antes: expresiones regulares sobre el código fuente del diálogo y de la página.
  // Ahora: las funciones que usan los dos, con un <dialog> y un botón falsos, y el HTML renderizado.
  it('<dialog> nativo con showModal() (solo si no está abierto) y foco inicial en Cerrar', () => {
    const orden: string[] = []
    const dialogo = { open: false, showModal: vi.fn(() => orden.push('showModal')) }
    const cerrar = { focus: vi.fn(() => orden.push('focus')) }
    abrirModal(dialogo, cerrar)
    expect(orden).toEqual(['showModal', 'focus'])
    abrirModal({ ...dialogo, open: true }, cerrar)
    expect(dialogo.showModal).toHaveBeenCalledOnce()
    expect(renderToString(<DialogoFormato nombres={{}} estadoNombres="listo" alCerrar={() => {}} />)).toMatch(/<button type="button" class="boton boton-secundario">Cerrar<\/button>/)
  })

  it('Esc (evento cancel) no cierra solo: lo cierra la página, que así devuelve el foco al botón', () => {
    const e = { preventDefault: vi.fn() }
    const alCerrar = vi.fn()
    alCancelar(alCerrar)(e)
    expect(e.preventDefault).toHaveBeenCalledOnce()
    expect(alCerrar).toHaveBeenCalledOnce()
  })

  it('el foco vuelve una sola vez, y solo cuando el diálogo ya se cerró (con showModal la página es inerte)', () => {
    const enfocar = vi.fn()
    const r = crearRetornoFoco()
    r.alCambiar(false, enfocar) // al montar: nada que devolver
    r.alCambiar(true, enfocar) // abierto
    expect(enfocar).not.toHaveBeenCalled()
    r.marcar() // Cerrar o Esc
    r.alCambiar(true, enfocar) // todavía abierto: no enfoca
    expect(enfocar).not.toHaveBeenCalled()
    r.alCambiar(false, enfocar) // ya cerrado
    r.alCambiar(false, enfocar)
    expect(enfocar).toHaveBeenCalledOnce()
  })

  it.each(['factores', 'montos'] as const)('«Ver formato» de %s es un botón que anuncia el diálogo', (tipo) => {
    expect(paginaRenderizada(tipo)).toMatch(/<button type="button" class="boton boton-secundario" aria-haspopup="dialog">Ver formato<\/button>/)
  })

  it('la tabla se desplaza en su propio marco con foco y nombre (F-6), no la página', () => {
    const h = html()
    const marco = /<div class="formato-tabla-marco"[^>]*>/.exec(h)?.[0] ?? ''
    expect(marco).toMatch(/tabindex="0"/)
    expect(marco).toMatch(/role="region"/)
    const leyenda = /aria-labelledby="([^"]+)"/.exec(marco)?.[1]
    expect(h).toContain(`<caption id="${leyenda}">Columnas del archivo de factores</caption>`)
  })
})

describe('P12-U · la página toma sus textos del contrato (F-2)', () => {
  // Z-4 (a) · antes: se buscaban en el código fuente los nombres PARRAFO_ARCHIVO, ENCABEZADO_EJEMPLO, blobEjemplo…
  // Ahora: la página renderizada muestra esos textos, y el ejemplo que descarga es el del contrato.
  it('«Carga x Factor» muestra el párrafo y el encabezado del contrato, y ningún límite escrito a mano', () => {
    const t = textoDe(paginaRenderizada('factores'))
    expect(t).toContain('Carga x Factor')
    expect(t).toContain(PARRAFO_ARCHIVO)
    expect(t).toContain(ENCABEZADO_EJEMPLO)
    expect(t.replace(PARRAFO_ARCHIVO, '')).not.toMatch(/10\.000|10 MB y|hasta 8 decimales/)
    // adenda 6 de D27: la carga de factores también admite 3.000 filas
    expect(t).toContain('Hasta 10 MB y 3.000 filas.')
    expect(t).not.toMatch(/10\.000/)
  })

  it('el ejemplo que descarga «Carga x Factor» es el de la HU-12, con su nombre', async () => {
    expect(FORMATO_CARGA_FACTORES.nombreEjemplo).toBe(NOMBRE_EJEMPLO)
    expect(new Uint8Array(await blobEjemploDe(FORMATO_CARGA_FACTORES).arrayBuffer())).toEqual(new Uint8Array(await blobEjemplo().arrayBuffer()))
  })

  it('HU-13 · «Carga x Monto» muestra su título, su párrafo y su encabezado (M8 a M37), no los de factores', () => {
    const t = textoDe(paginaRenderizada('montos'))
    expect(t).toContain('Carga x Monto')
    expect(t).toContain(FORMATO_CARGA_MONTOS.parrafo)
    expect(t).toContain(FORMATO_CARGA_MONTOS.encabezado)
    expect(t).not.toContain(ENCABEZADO_EJEMPLO)
    expect(t).not.toContain('Carga x Factor')
    // adenda 17 (y adenda 6 de D27): el límite es 3.000 y ningún 10.000 queda a la vista
    expect(t).toContain('Hasta 10 MB y 3.000 filas.')
    expect(t).not.toMatch(/10\.000/)
  })
})

describe('P13-U (c) · el diálogo de montos muestra el encabezado que exige el lector', () => {
  it('36 filas con M8 a M37, sus reglas y su leyenda', () => {
    const h = renderToString(<DialogoFormato formato={FORMATO_CARGA_MONTOS} nombres={NOMBRES} estadoNombres="listo" alCerrar={() => {}} />)
    const f = filas(h)
    expect(f.map((c) => c[1].split(' ')[0]).join(';')).toBe(FORMATO_CARGA_MONTOS.encabezado)
    expect(desescapar(f[6][1])).toBe(`M8 ${NOMBRES[8]}`)
    const t = textoDe(h)
    expect(t).toContain('Las 36 columnas que lee «Carga x Monto».')
    expect(h).toContain('Columnas del archivo de montos</caption>')
    for (const r of FORMATO_CARGA_MONTOS.reglas) expect(desescapar(h)).toContain(`<li>${r}</li>`)
  })
})
