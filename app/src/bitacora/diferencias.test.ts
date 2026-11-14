import { describe, expect, it } from 'vitest'
import type { Json } from '../lib/database.types'
import { diferencias, formatearFactor, formatearMonto } from './diferencias'

// JSON tal como lo entrega v_bitacora: cada número como string con su texto exacto
// (json_numeros_exactos, D17). Copiado de la base real y recortado.
const FOTO_INSERT: Json = {
  id: '170',
  isfut: false,
  origen: 'MANUAL',
  mercado: 'AC',
  carga_id: null,
  factores: { '8': '0.60000000', '11': '0.40000000' },
  ejercicio: '2025',
  creado_por: '545e322f-56d7-423e-8bdb-6bcc82aba45e',
  fecha_pago: '2025-04-01',
  corredor_id: '1',
  descripcion: 'DIVIDENDO US$ 1,54',
  instrumento: 'ADP',
  secuencia_evento: '133947',
  factor_actualizacion: '0.00000000',
  calificacion_oficial_id: '41',
}

describe('B5 · formato chileno desde el texto exacto (RNF-02)', () => {
  it('factor con 8 decimales y coma', () => {
    expect(formatearFactor('0.52277431')).toBe('0,52277431')
    expect(formatearFactor('0.6')).toBe('0,60000000')
    expect(formatearFactor('0.60000000')).toBe('0,60000000')
    expect(formatearFactor('1')).toBe('1,00000000')
    expect(formatearFactor('0')).toBe('0,00000000')
    expect(formatearFactor('1.02345678')).toBe('1,02345678')
    expect(formatearFactor(null)).toBeNull()
  })

  it('monto con separador de miles y sin perder precisión', () => {
    expect(formatearMonto('192770580.00000000')).toBe('192.770.580')
    expect(formatearMonto('1234.5')).toBe('1.234,5')
    expect(formatearMonto('999')).toBe('999')
    expect(formatearMonto(null)).toBeNull()
  })

  it('montos que un número de JavaScript no puede representar se muestran completos', () => {
    // 9999999999.99999999 como double sería 10000000000; aquí se conserva cada dígito.
    expect(formatearMonto('9999999999.99999999')).toBe('9.999.999.999,99999999')
    expect(formatearMonto('12345678901.12345678')).toBe('12.345.678.901,12345678')
    expect(formatearMonto('-0.00000001')).toBe('-0,00000001')
  })
})

describe('B5 · diferencias: las tres formas de la bitácora', () => {
  it('INSERT: foto completa en «después», sin datos técnicos, con factores', () => {
    const c = diferencias(null, FOTO_INSERT)
    expect(c.every((x) => x.antes === null)).toBe(true)
    expect(c).toContainEqual({ campo: 'Instrumento', antes: null, despues: 'ADP' })
    expect(c).toContainEqual({ campo: 'Ejercicio', antes: null, despues: '2025' })
    expect(c).toContainEqual({ campo: 'Fecha de pago', antes: null, despues: '01-04-2025' })
    expect(c).toContainEqual({ campo: 'Origen', antes: null, despues: 'Manual' })
    expect(c).toContainEqual({ campo: 'ISFUT', antes: null, despues: 'No' })
    expect(c).toContainEqual({ campo: 'Factor de actualización', antes: null, despues: '0,00000000' })
    expect(c).toContainEqual({ campo: 'Factor-08', antes: null, despues: '0,60000000' })
    expect(c).toContainEqual({ campo: 'Factor-11', antes: null, despues: '0,40000000' })
    expect(c).toContainEqual({ campo: 'Ajuste de la calificación oficial', antes: null, despues: '41' })
    expect(c.map((x) => x.campo)).not.toContain('creado_por')
    expect(c.map((x) => x.campo)).not.toContain('id')
  })

  it('los factores se ordenan por columna (8, 11, 37), no como texto', () => {
    const c = diferencias(null, { factores: { '37': '0.1', '11': '0.2', '8': '0.3' } })
    expect(c.map((x) => x.campo)).toEqual(['Factor-08', 'Factor-11', 'Factor-37'])
  })

  it('DELETE: foto completa en «antes»', () => {
    const c = diferencias(FOTO_INSERT, null)
    expect(c.every((x) => x.despues === null)).toBe(true)
    expect(c).toContainEqual({ campo: 'Factor-08', antes: '0,60000000', despues: null })
  })

  it('UPDATE de cabecera: solo las llaves que cambiaron', () => {
    const c = diferencias({ descripcion: 'DIVIDENDO', isfut: false }, { descripcion: 'DIVIDENDO N°45', isfut: true })
    expect(c).toEqual([
      { campo: 'Descripción', antes: 'DIVIDENDO', despues: 'DIVIDENDO N°45' },
      { campo: 'ISFUT', antes: 'No', despues: 'Sí' },
    ])
  })

  it('UPDATE de factor: {columna, monto, factor}', () => {
    expect(
      diferencias({ monto: null, factor: '0.45000000', columna: '8' }, { monto: null, factor: '0.42000000', columna: '8' }),
    ).toEqual([{ campo: 'Factor-08', antes: '0,45000000', despues: '0,42000000' }])
  })

  it('UPDATE de factor con monto: agrega la fila del monto sin perder dígitos', () => {
    expect(
      diferencias(
        { monto: '192770580.00000000', factor: '0.52277431', columna: '8' },
        { monto: '9999999999.99999999', factor: '0.53000000', columna: '8' },
      ),
    ).toEqual([
      { campo: 'Factor-08', antes: '0,52277431', despues: '0,53000000' },
      { campo: 'Monto-08', antes: '192.770.580', despues: '9.999.999.999,99999999' },
    ])
  })

  it('valores nulos dentro de la foto no generan filas vacías', () => {
    const c = diferencias(null, { instrumento: 'ADP', carga_id: null, calificacion_oficial_id: null, factores: {} })
    expect(c).toEqual([{ campo: 'Instrumento', antes: null, despues: 'ADP' }])
  })

  it('sin datos → lista vacía', () => {
    expect(diferencias(null, null)).toEqual([])
  })
})
