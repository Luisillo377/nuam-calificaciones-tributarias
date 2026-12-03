import { describe, expect, it } from 'vitest'
import app from '../App.tsx?raw'
import grilla from '../paginas/CalificacionesPage.tsx?raw'
import pagina from '../paginas/CopiarCalificacionPage.tsx?raw'
import formulario from '../paginas/IngresoCalificacionPage.tsx?raw'
import { idDeRuta, textoCopiaDe, tieneMontos, valoresParaCopia } from './copia'
import type { FilaCalificacion } from './consulta'
import { MENSAJE_OFICIAL_EXISTE, traducirError } from './ingreso'
import { COLUMNAS_FACTOR } from './consulta'
import type { CalificacionCargada } from './mantencion'
import { estadoAcciones, NOTA_SIN_SELECCION } from './seleccion'

// HU10-C3 · D28 C-2, C-4 a C-7

const ceros = (v: Record<number, string> = {}) => Object.fromEntries(COLUMNAS_FACTOR.map((n) => [n, v[n] ?? '0.00000000']))

const PROPIA_CON_MONTOS: CalificacionCargada = {
  id: 70951,
  ejercicio: '2025',
  mercado: 'AC',
  instrumento: 'PRUEBAHU06',
  fechaPago: '02-02-2025',
  secuencia: '100000912',
  descripcion: 'PRUEBA HU10 M1',
  isfut: true,
  factorActualizacion: '1.25000000',
  esOficial: false,
  esAjuste: false,
  // Así llega de cargarCalificacion: solo las columnas con monto no nulo, como texto exacto
  montos: { 8: '192770580.00000000', 9: '64161878.00000000', 10: '0.00000000', 11: '111812860.00000000' },
  factores: ceros({ 8: '0.52277431', 9: '0.17400052', 11: '0.30322517' }),
  version: '2026-12-03T15:00:00.123456+00:00',
  modificadoEn: '2026-12-03T15:00:00.123456+00:00',
}

const OFICIAL_AIG: CalificacionCargada = {
  ...PROPIA_CON_MONTOS,
  id: 44,
  instrumento: 'AIG',
  fechaPago: '31-03-2025',
  secuencia: '134636',
  descripcion: 'DIVIDENDO US$ 0,4',
  isfut: false,
  factorActualizacion: '0.00000000',
  esOficial: true,
  montos: {},
  factores: ceros({ 8: '0.60000000', 11: '0.40000000' }),
  modificadoEn: null,
}

describe('HU10-C3 · valoresParaCopia (C-4 y C-5)', () => {
  it('copia la cabecera y deja la secuencia vacía', () => {
    const v = valoresParaCopia(PROPIA_CON_MONTOS)
    expect(v.cabecera).toEqual({
      mercado: 'AC',
      ejercicio: '2025',
      instrumento: 'PRUEBAHU06',
      fechaPago: '02-02-2025',
      secuencia: '',
      descripcion: 'PRUEBA HU10 M1',
      isfut: true,
      factorActualizacion: '1,25',
    })
  })

  it('con montos: abre Montos con los montos (sin los ceros) y la pestaña Factores vacía (Grabar exige Calcular)', () => {
    const v = valoresParaCopia(PROPIA_CON_MONTOS)
    expect(v.pestana).toBe('montos')
    expect(v.montos).toEqual({ 8: '192.770.580', 9: '64.161.878', 11: '111.812.860' })
    expect(v.factores).toEqual({})
  })

  it('sin montos (oficial, por factores o por archivo): abre Factores con los 30 factores', () => {
    const v = valoresParaCopia(OFICIAL_AIG)
    expect(v.pestana).toBe('factores')
    expect(v.montos).toEqual({})
    expect(Object.keys(v.factores)).toHaveLength(30)
    expect(v.factores[8]).toBe('0,60000000')
    expect(v.factores[11]).toBe('0,40000000')
    expect(v.factores[37]).toBe('0,00000000')
    expect(v.cabecera.secuencia).toBe('')
    expect(v.cabecera.factorActualizacion).toBe('')
  })

  it('no copia id, secuencia, origen, corredora, vínculo, versión ni fechas: la cabecera solo tiene los campos del ingreso', () => {
    const v = valoresParaCopia({ ...OFICIAL_AIG, esAjuste: true })
    expect(Object.keys(v.cabecera).sort()).toEqual(
      ['descripcion', 'ejercicio', 'factorActualizacion', 'fechaPago', 'instrumento', 'isfut', 'mercado', 'secuencia'].sort(),
    )
    expect(JSON.stringify(v)).not.toMatch(/134636|2026-12-03|"id"|version|esOficial|esAjuste|corredor/)
  })

  it('«algún monto no nulo» decide la pestaña, aunque ese monto sea 0', () => {
    expect(tieneMontos(PROPIA_CON_MONTOS)).toBe(true)
    expect(tieneMontos(OFICIAL_AIG)).toBe(false)
    expect(tieneMontos({ ...OFICIAL_AIG, montos: { 10: '0.00000000' } })).toBe(true)
  })

  it('el texto bajo el título (C-7)', () => {
    expect(textoCopiaDe(OFICIAL_AIG)).toBe('Copia de AIG · 31-03-2025 · 134636. Se grabará como una calificación nueva de tu corredora.')
  })
})

const fila = (f: Partial<FilaCalificacion>): FilaCalificacion => ({
  id: 70876,
  ejercicio: 2025,
  mercado: 'AC',
  instrumento: 'PRUEBAHU06',
  fechaPago: '02-01-2025',
  descripcion: 'Prueba manual HU-06',
  secuencia: 100000897,
  isfut: false,
  origen: 'MANUAL',
  factorActualizacion: '0.00000000',
  corredorId: 1,
  esAjusteLocal: false,
  factores: [],
  ...f,
})

describe('HU10-C3 · estadoAcciones con Copiar (C-2)', () => {
  it('sin selección: Copiar deshabilitado con la nota de siempre', () => {
    expect(estadoAcciones(null).copiar).toEqual({ habilitado: false, nota: NOTA_SIN_SELECCION })
  })

  it('con una propia, un ajuste, una de archivo o una oficial: Copiar habilitado con su nota', () => {
    const nota = 'Copiar PRUEBAHU06 · 02-01-2025 como base de una calificación nueva.'
    expect(estadoAcciones(fila({})).copiar).toEqual({ habilitado: true, nota })
    expect(estadoAcciones(fila({ esAjusteLocal: true })).copiar).toEqual({ habilitado: true, nota })
    expect(estadoAcciones(fila({ origen: 'ARCHIVO' })).copiar).toEqual({ habilitado: true, nota })
    expect(estadoAcciones(fila({ id: 44, instrumento: 'AIG', fechaPago: '31-03-2025', corredorId: null, origen: 'SISTEMA' })).copiar).toEqual({
      habilitado: true,
      nota: 'Copiar AIG · 31-03-2025 como base de una calificación nueva.',
    })
  })

  it('la grilla: Copiar solo para el analista, junto a Modificar, anuncia su nota y lleva a /calificaciones/:id/copiar', () => {
    expect(grilla).toMatch(/\{esAnalista && \(\s*<div className="acciones-grilla">/)
    expect(grilla).toContain('disabled={!acciones.copiar.habilitado}')
    expect(grilla).toContain('aria-describedby={`${grupoSeleccion}-copiar-nota`}')
    expect(grilla).toContain('id={`${grupoSeleccion}-copiar-nota`}')
    expect(grilla).toContain('navegar(`/calificaciones/${filaSeleccionada.id}/copiar`)')
    expect(grilla.indexOf('Modificar\n')).toBeLessThan(grilla.indexOf('Copiar\n'))
  })
})

describe('HU10-C3 · traducción de CALIFICACION_OFICIAL_EXISTE (C-6)', () => {
  it('es un error general con el texto exacto de D28', () => {
    const e = traducirError({ code: '22023', message: `CALIFICACION_OFICIAL_EXISTE: ${MENSAJE_OFICIAL_EXISTE}` })
    expect(e).toEqual({ codigo: 'CALIFICACION_OFICIAL_EXISTE', destino: { tipo: 'general' }, mensaje: MENSAJE_OFICIAL_EXISTE })
    expect(MENSAJE_OFICIAL_EXISTE).toBe(
      'Ya existe una calificación oficial de la Bolsa con ese ejercicio, instrumento, fecha de pago y secuencia. Para ajustarla, selecciónala en la grilla y usa Modificar.',
    )
  })

  it('CALIFICACION_DUPLICADA no cambia', () => {
    expect(traducirError({ code: '22023', message: 'CALIFICACION_DUPLICADA: ya existe esa calificación' }).mensaje).toBe(
      'Ya existe una calificación con ese ejercicio, instrumento, fecha de pago y secuencia.',
    )
  })
})

describe('HU10-C3 · la ruta /calificaciones/:id/copiar (C-7)', () => {
  it('un id inválido no es un id: la página vuelve a la grilla', () => {
    for (const malo of [undefined, '', '0', '-1', '07', 'abc', '1.5', '1e3', ' 1', '1234567890123456789']) expect(idDeRuta(malo)).toBeNull()
    expect(idDeRuta('44')).toBe(44)
    expect(pagina).toContain('if (id === null) return <Navigate to="/calificaciones" replace />')
  })

  it('la ruta es solo del analista y la página reutiliza el formulario en modo copia', () => {
    expect(app).toMatch(/path="\/calificaciones\/:id\/copiar"\s*element=\{\s*<SoloRoles roles=\{\['analista'\]\}>\s*<CopiarCalificacionPage \/>/)
    expect(pagina).toContain('<IngresoCalificacionPage key={r.calificacion.id} fuente={fuente} copia={r.calificacion} />')
    expect(pagina).toContain('to={`/calificaciones/${r.ajusteId}/copiar`}')
  })

  it('el formulario en modo copia: título propio, llave editable y Grabar por el ingreso normal', () => {
    expect(formulario).toContain('<h1 className="contenido-titulo">Copiar calificación</h1>')
    // La llave solo es de lectura con `original` (modo edición); la copia no lo usa.
    expect(formulario).toContain('const [inicialCopia] = useState(() => (!original && copia ? valoresParaCopia(copia) : null))')
    expect(formulario).toContain('if (!original && !inicialCopia) setCabecera')
  })
})
