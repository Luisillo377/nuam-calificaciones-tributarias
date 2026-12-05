import { renderToString } from 'react-dom/server'
import { describe, expect, it, vi } from 'vitest'
import pagina from '../paginas/CargaFactoresPage.tsx?raw'
import { AVISO_SIN_NOMBRES, ENCABEZADO_EJEMPLO, FORMATO_CSV, REGLAS_ARCHIVO, textoObligatoria, TITULO_FORMATO } from '../lib/formatoCsv'
import { DialogoFormato, type EstadoNombres } from './DialogoFormato'
import dialogo from './DialogoFormato.tsx?raw'
import { leerNombresColumnas } from './ingreso'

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

  it('la página no se rompe si la lectura lanza: la promesa tiene catch y marca el error', () => {
    expect(pagina).toMatch(/\.nombresFactores\(\)[\s\S]*?\.catch\(\(\) => setEstadoNombres\('error'\)\)/)
    expect(pagina).toMatch(/setEstadoNombres\(Object\.keys\(n\)\.length > 0 \? 'listo' : 'error'\)/)
  })
})

describe('P12-U (f) · Esc cierra y el foco vuelve a «Ver formato»', () => {
  it('<dialog> nativo con showModal(), foco inicial en Cerrar', () => {
    expect(dialogo).toMatch(/if \(d && !d\.open\) d\.showModal\(\)\s+cerrar\.current\?\.focus\(\)/)
    expect(dialogo).toMatch(/<button ref=\{cerrar\} type="button"[^>]*onClick=\{alCerrar\}>\s+Cerrar/)
  })

  it('Esc (evento cancel) cierra por la página, que devuelve el foco al botón', () => {
    expect(dialogo).toMatch(/onCancel=\{\(e\) => \{\s+e\.preventDefault\(\)\s+alCerrar\(\)/)
    expect(pagina).toMatch(/function cerrarFormato\(\) \{\s+devolverFoco\.current = true\s+setVerFormato\(false\)/)
    // el foco vuelve cuando el diálogo ya no está (con showModal la página es inerte)
    expect(pagina).toMatch(/if \(verFormato \|\| !devolverFoco\.current\) return\s+devolverFoco\.current = false\s+botonFormato\.current\?\.focus\(\)\s+\}, \[verFormato\]\)/)
    expect(pagina).toMatch(/<button ref=\{botonFormato\} type="button"[^>]*onClick=\{abrirFormato\}[^>]*>\s+Ver formato/)
    expect(pagina).toMatch(/alCerrar=\{cerrarFormato\}/)
  })

  it('la tabla se desplaza en su propio marco con foco y nombre (F-6), no la página', () => {
    expect(dialogo).toMatch(/className="formato-tabla-marco" tabIndex=\{0\} role="region" aria-labelledby=\{leyenda\}/)
  })
})

describe('P12-U · la página toma sus textos del contrato (F-2)', () => {
  it('el párrafo, el encabezado, el aviso de tamaño y el ejemplo salen de formatoCsv.ts', () => {
    expect(pagina).toContain('<p className="contenido-texto">{PARRAFO_ARCHIVO}</p>')
    expect(pagina).toContain('{ENCABEZADO_EJEMPLO}')
    expect(pagina).toContain('setAviso(mensajeDemasiadoGrande(f.size))')
    expect(pagina).toContain('descargarArchivo(blobEjemplo(), NOMBRE_EJEMPLO)')
    // ya no quedan límites escritos a mano
    expect(pagina).not.toMatch(/10\.000|10 MB y|hasta 8 decimales/)
  })
})
