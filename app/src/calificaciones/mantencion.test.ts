import { describe, expect, it } from 'vitest'
import fuenteMantencion from './mantencion.ts?raw'
import pagina from '../paginas/IngresoCalificacionPage.tsx?raw'
import {
  cabeceraDesde,
  cambiosCabecera,
  factoresCambiaron,
  factoresCompletos,
  factoresDesde,
  fechaBaseAChilena,
  hayCambiosCabecera,
  MENSAJE_DESACTUALIZADA,
  montosCambiaron,
  montosDesde,
  normalizarDecimal,
  puedeGrabarModificacion,
  textoUltimaModificacion,
  traducirErrorMantencion,
  versionDe,
  type CalificacionCargada,
} from './mantencion'

// K7 · HU-08 · mantencion.ts (D25 E-3, E-7 y adenda Z-3 a Z-5)

const FILA: CalificacionCargada = {
  id: 70876,
  ejercicio: '2025',
  mercado: 'AC',
  instrumento: 'PRUEBAHU06',
  fechaPago: '02-01-2025',
  secuencia: '100000897',
  descripcion: 'Prueba manual HU-06 (M1 a M3)',
  isfut: false,
  factorActualizacion: '0.00000000',
  esOficial: false,
  esAjuste: false,
  montos: { 8: '192770580.00000000', 9: '64161878.00000000', 11: '111812860.00000000' },
  factores: Object.fromEntries(
    Array.from({ length: 30 }, (_, i) => i + 8).map((n) => [n, { 8: '0.52277431', 9: '0.17400052', 11: '0.30322517' }[n] ?? '0.00000000']),
  ),
  version: '2026-11-23T21:14:05.123456+00:00',
  modificadoEn: null,
}

const error = (message: string, code = '22023') => traducirErrorMantencion({ code, message })

describe('K7 · traducción de los códigos nuevos (D25 E-3 y E-5)', () => {
  it('CALIFICACION_DESACTUALIZADA: explica que otra persona la cambió y que no se grabó', () => {
    const e = error('CALIFICACION_DESACTUALIZADA: otra persona cambió la calificación 70876 después de que la abriste')
    expect(e).toEqual({ codigo: 'CALIFICACION_DESACTUALIZADA', destino: { tipo: 'general' }, mensaje: MENSAJE_DESACTUALIZADA })
  })

  it('CALIFICACION_NO_ENCONTRADA, CAMPO_NO_EDITABLE y CALIFICACION_DUPLICADA (H-2) con su mensaje', () => {
    expect(error('CALIFICACION_NO_ENCONTRADA: la calificación 1 no existe o no la puedes ver', 'P0002').mensaje).toMatch(/ya no existe o no la puedes ver/)
    expect(error('CAMPO_NO_EDITABLE:instrumento: ese campo no se puede modificar')).toMatchObject({
      codigo: 'CAMPO_NO_EDITABLE',
      mensaje: expect.stringMatching(/no se puede modificar/),
    })
    expect(error('CALIFICACION_DUPLICADA: tu corredora ya tiene una calificación propia con la misma llave').mensaje).toMatch(
      /calificación propia con la misma llave/,
    )
  })

  it('OFICIAL_NO_SE_ELIMINA usa 42501, pero no se confunde con SOLO_ANALISTA', () => {
    const e = error('OFICIAL_NO_SE_ELIMINA: las calificaciones oficiales no se eliminan desde la corredora', '42501')
    expect(e.codigo).toBe('OFICIAL_NO_SE_ELIMINA')
    expect(e.mensaje).toBe('Las calificaciones oficiales de la Bolsa no se eliminan.')
    expect(error('SOLO_ANALISTA: solo un analista de corredora puede modificar calificaciones', '42501').mensaje).toMatch(/modificar o eliminar/)
  })

  it('los códigos de la HU-06 y la HU-07 siguen con su destino (suma, factor, campo de la cabecera)', () => {
    expect(error('SUMA_FACTORES_EXCEDE:1.05000000: la suma de los factores 8 a 16 supera 1').destino).toEqual({ tipo: 'suma' })
    expect(error('FACTOR_INVALIDO:20: entre 0 y 1, con hasta 8 decimales').destino).toEqual({ tipo: 'factor', columna: 20 })
    expect(error('CABECERA_INCOMPLETA:descripcion: indica la descripción').destino).toEqual({ tipo: 'cabecera', campo: 'descripcion' })
  })
})

describe('K7 · Grabar sin cambios queda deshabilitado (E-7)', () => {
  it('con la fila tal como se cargó no hay cambios en la cabecera, los montos ni los factores', () => {
    const cab = cabeceraDesde(FILA)
    const cambios = cambiosCabecera(FILA, cab)
    expect(cambios).toEqual({ version: FILA.version })
    expect(hayCambiosCabecera(cambios)).toBe(false)
    expect(montosCambiaron(FILA, { 8: '192770580', 9: '64161878', 11: '111812860' })).toBe(false)
    expect(factoresCambiaron(FILA, { 8: '0.52277431', 9: '0.17400052', 11: '0.30322517' })).toBe(false)
    expect(puedeGrabarModificacion(true, false)).toBe(false)
  })

  it('un cambio en la descripción, ISFUT o el factor de actualización viaja solo con lo que cambió', () => {
    const cab = { ...cabeceraDesde(FILA), descripcion: '  Nueva descripción ', isfut: true, factorActualizacion: '1,5' }
    expect(cambiosCabecera(FILA, cab)).toEqual({
      version: FILA.version,
      descripcion: 'Nueva descripción',
      isfut: true,
      factor_actualizacion: '1.5',
    })
    expect(puedeGrabarModificacion(true, true)).toBe(true)
    expect(puedeGrabarModificacion(false, true)).toBe(false)
  })

  it('la columna 9 en 64.161.879 es un cambio de montos (M1); un factor distinto es un cambio de factores', () => {
    expect(montosCambiaron(FILA, { 8: '192770580', 9: '64161879', 11: '111812860' })).toBe(true)
    expect(factoresCambiaron(FILA, { 8: '0.52277431', 9: '0.17400052', 11: '0.30322516' })).toBe(true)
  })

  it('break-ui: una descripción guardada con un espacio al final no cuenta como cambio', () => {
    const conEspacio = { ...FILA, descripcion: 'DIVIDENDO US$ 0,4 ' }
    expect(hayCambiosCabecera(cambiosCabecera(conEspacio, cabeceraDesde(conEspacio)))).toBe(false)
  })

  it('un factor de actualización inválido no arma cambios (la pantalla ya lo marca)', () => {
    expect(cambiosCabecera(FILA, { ...cabeceraDesde(FILA), factorActualizacion: '-1' })).toBeNull()
  })

  it('los valores guardados pasan al formulario en formato chileno; sin montos, la pestaña Montos parte vacía', () => {
    expect(montosDesde(FILA)).toEqual({ 8: '192.770.580', 9: '64.161.878', 11: '111.812.860' })
    expect(factoresDesde(FILA)[8]).toBe('0,52277431')
    expect(factoresDesde(FILA)[20]).toBe('0,00000000')
    expect(montosDesde({ ...FILA, montos: {} })).toEqual({})
    expect(cabeceraDesde(FILA).factorActualizacion).toBe('')
  })

  it('Z-5: por factores se envían las 30 columnas (las vacías en 0)', () => {
    const f = factoresCompletos({ 8: '0.5', 11: '0.5' })
    expect(Object.keys(f)).toHaveLength(30)
    expect(f['8']).toBe('0.5')
    expect(f['37']).toBe('0.00000000')
  })
})

describe('K7 · la versión viaja exacta, sin pasar por Date (E-3, adenda Z-3)', () => {
  it('versionDe devuelve el texto de la base tal cual, con microsegundos', () => {
    expect(versionDe(null, '2026-11-23T21:14:05.123456+00:00')).toBe('2026-11-23T21:14:05.123456+00:00')
    expect(versionDe('2026-11-30T14:02:59.000001+00:00', '2026-11-23T21:14:05.123456+00:00')).toBe('2026-11-30T14:02:59.000001+00:00')
    // Date la cortaría a milisegundos: el texto exacto no es lo mismo que pasar por Date.
    expect(new Date('2026-11-23T21:14:05.123456+00:00').toISOString()).not.toBe('2026-11-23T21:14:05.123456+00:00')
  })

  it('en mantencion.ts la versión solo se arma con versionDe y Date solo se usa para mostrar la fecha', () => {
    expect(fuenteMantencion).toContain('version: versionDe(fila.modificado_en, fila.creado_en)')
    const usosDate = fuenteMantencion.match(/new Date\(/g) ?? []
    expect(usosDate).toHaveLength(1)
    expect(fuenteMantencion).toMatch(/const fecha = new Date\(modificadoEn\)/)
    // RNF-02: ningún monto ni factor pasa por punto flotante
    expect(fuenteMantencion).not.toMatch(/parseFloat|Number\(v\)|Number\(x\.(monto|factor)\)/)
  })

  it('la pantalla manda la versión que cargó, sin convertirla', () => {
    expect(pagina).toContain('m.modificarPorMontos(original.id, cambios, montosBase)')
    expect(pagina).not.toMatch(/new Date\(/)
  })

  it('«Última modificación: DD-MM-AAAA HH:MM» en hora de Chile, o «Sin modificaciones»', () => {
    expect(textoUltimaModificacion(null)).toBe('Sin modificaciones')
    expect(textoUltimaModificacion('2026-11-30T17:05:00.5+00:00')).toBe('Última modificación: 30-11-2026 14:05')
  })

  it('fechas y decimales se comparan como texto', () => {
    expect(fechaBaseAChilena('2025-01-02')).toBe('02-01-2025')
    expect(normalizarDecimal('192770580.00000000')).toBe('192770580')
    expect(normalizarDecimal('0.50000000')).toBe('0.5')
    expect(normalizarDecimal('')).toBe('0')
    expect(normalizarDecimal('000.10')).toBe('0.1')
  })
})
