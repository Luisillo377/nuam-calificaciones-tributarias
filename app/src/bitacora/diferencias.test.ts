import { describe, expect, it } from 'vitest'
import { diferencias, formatearFactor, formatearMonto, leerJsonExacto } from './diferencias'

// Textos tal como los entrega v_bitacora (copiados de la base real, recortados)
const FOTO_INSERT =
  '{"id": 170, "isfut": false, "origen": "MANUAL", "mercado": "AC", "carga_id": null, "factores": {"8": 0.60000000, "11": 0.40000000}, "ejercicio": 2025, "creado_por": "545e322f-56d7-423e-8bdb-6bcc82aba45e", "fecha_pago": "2025-04-01", "corredor_id": 1, "descripcion": "DIVIDENDO US$ 1,54", "instrumento": "ADP", "secuencia_evento": 133947, "factor_actualizacion": 0.00000000, "calificacion_oficial_id": 41}'

describe('B5 · leerJsonExacto (RNF-02)', () => {
  it('conserva el texto exacto de cada número, sin pasar por punto flotante', () => {
    const v = leerJsonExacto('{"f": 0.45000000, "m": 12345678901.12345678, "n": -3, "e": 1e-8}')
    expect(v).toEqual({ f: { numero: '0.45000000' }, m: { numero: '12345678901.12345678' }, n: { numero: '-3' }, e: { numero: '1e-8' } })
  })

  it('no confunde números dentro de cadenas ni comillas escapadas', () => {
    expect(leerJsonExacto('{"d": "DIVIDENDO US$ 1,54 \\"0.5\\"", "x": 2}')).toEqual({
      d: 'DIVIDENDO US$ 1,54 "0.5"',
      x: { numero: '2' },
    })
  })

  it('null, vacío o undefined → null', () => {
    expect(leerJsonExacto(null)).toBeNull()
    expect(leerJsonExacto('')).toBeNull()
    expect(leerJsonExacto(undefined)).toBeNull()
    expect(leerJsonExacto('null')).toBeNull()
  })
})

describe('B5 · formato chileno', () => {
  it('factor con 8 decimales y coma', () => {
    expect(formatearFactor('0.52277431')).toBe('0,52277431')
    expect(formatearFactor('0.6')).toBe('0,60000000')
    expect(formatearFactor('1')).toBe('1,00000000')
    expect(formatearFactor('0')).toBe('0,00000000')
    expect(formatearFactor(null)).toBeNull()
  })

  it('monto con separador de miles y sin perder precisión', () => {
    expect(formatearMonto('192770580.00000000')).toBe('192.770.580')
    expect(formatearMonto('1234.5')).toBe('1.234,5')
    expect(formatearMonto('12345678901.12345678')).toBe('12.345.678.901,12345678')
    expect(formatearMonto('999')).toBe('999')
    expect(formatearMonto(null)).toBeNull()
  })
})

describe('B5 · diferencias: las tres formas de la bitácora', () => {
  it('INSERT: foto completa en «después», sin datos técnicos, con factores', () => {
    const c = diferencias(null, FOTO_INSERT)
    expect(c.every((x) => x.antes === null)).toBe(true)
    expect(c).toContainEqual({ campo: 'Instrumento', antes: null, despues: 'ADP' })
    expect(c).toContainEqual({ campo: 'Fecha de pago', antes: null, despues: '01-04-2025' })
    expect(c).toContainEqual({ campo: 'Origen', antes: null, despues: 'Manual' })
    expect(c).toContainEqual({ campo: 'ISFUT', antes: null, despues: 'No' })
    expect(c).toContainEqual({ campo: 'Factor-08', antes: null, despues: '0,60000000' })
    expect(c).toContainEqual({ campo: 'Factor-11', antes: null, despues: '0,40000000' })
    expect(c).toContainEqual({ campo: 'Ajuste de la calificación oficial', antes: null, despues: '41' })
    expect(c.map((x) => x.campo)).not.toContain('creado_por')
    expect(c.map((x) => x.campo)).not.toContain('id')
  })

  it('DELETE: foto completa en «antes»', () => {
    const c = diferencias(FOTO_INSERT, null)
    expect(c.every((x) => x.despues === null)).toBe(true)
    expect(c).toContainEqual({ campo: 'Factor-08', antes: '0,60000000', despues: null })
  })

  it('UPDATE de cabecera: solo las llaves que cambiaron', () => {
    const c = diferencias('{"descripcion": "DIVIDENDO", "isfut": false}', '{"descripcion": "DIVIDENDO N°45", "isfut": true}')
    expect(c).toEqual([
      { campo: 'Descripción', antes: 'DIVIDENDO', despues: 'DIVIDENDO N°45' },
      { campo: 'ISFUT', antes: 'No', despues: 'Sí' },
    ])
  })

  it('UPDATE de factor: {columna, monto, factor}', () => {
    expect(
      diferencias('{"monto": null, "factor": 0.45000000, "columna": 8}', '{"monto": null, "factor": 0.42000000, "columna": 8}'),
    ).toEqual([{ campo: 'Factor-08', antes: '0,45000000', despues: '0,42000000' }])
  })

  it('UPDATE de factor con monto: agrega la fila del monto', () => {
    expect(
      diferencias(
        '{"monto": 192770580.00000000, "factor": 0.52277431, "columna": 8}',
        '{"monto": 200000000.00000000, "factor": 0.53000000, "columna": 8}',
      ),
    ).toEqual([
      { campo: 'Factor-08', antes: '0,52277431', despues: '0,53000000' },
      { campo: 'Monto-08', antes: '192.770.580', despues: '200.000.000' },
    ])
  })

  it('valores nulos dentro de la foto no generan filas vacías', () => {
    const c = diferencias(null, '{"instrumento": "ADP", "carga_id": null, "calificacion_oficial_id": null, "factores": {}}')
    expect(c).toEqual([{ campo: 'Instrumento', antes: null, despues: 'ADP' }])
  })

  it('sin datos → lista vacía', () => {
    expect(diferencias(null, null)).toEqual([])
  })
})
