import { describe, expect, it } from 'vitest'
import { mensajeError, nombreSeguro, puedeGrabarCarga, rutaUnica, traducirErrorCarga, unirErrores, type ErrorCelda } from './carga'

// Q8 · HU-11 · carga.ts (D27 A-4, A-5 y A-7)

describe('Q8 · ruta única en Storage (A-7)', () => {
  it('{corredor}/{AAAA-MM-DD}_{uuid8}_{nombre}', () => {
    expect(rutaUnica(9, 'PRUEBAHU11_valido.csv', new Date(2026, 11, 2), '1a2b3c4d-0000-4000-8000-000000000000')).toBe(
      '9/2026-12-02_1a2b3c4d_PRUEBAHU11_valido.csv',
    )
  })

  it('dos subidas del mismo archivo no chocan (sin sobrescribir)', () => {
    const a = rutaUnica(9, 'x.csv', new Date(2026, 11, 2))
    const b = rutaUnica(9, 'x.csv', new Date(2026, 11, 2))
    expect(a).not.toBe(b)
  })

  it('el nombre queda seguro: sin carpetas, sin espacios ni tildes y siempre .csv', () => {
    expect(nombreSeguro('Mi carga (diciembre) año.CSV')).toBe('Mi_carga_diciembre_ano.csv')
    expect(nombreSeguro('../../9/otra.csv')).toBe('9_otra.csv')
    expect(nombreSeguro('.csv')).toBe('carga.csv')
    expect(rutaUnica(9, '../otra/x.csv', new Date(2026, 11, 2), '00000000')).toMatch(/^9\/2026-12-02_00000000_[A-Za-z0-9._-]+\.csv$/)
  })
})

describe('Q8 · traducción de los códigos', () => {
  const t = (message: string, code = '22023') => traducirErrorCarga({ code, message })
  it('errores de la carga completa', () => {
    expect(t('CARGA_CON_ERRORES:3: la carga tiene errores')).toMatch(/no se grabó nada/)
    expect(t('ARCHIVO_NO_ENCONTRADO: el archivo de la carga no está', 'P0002')).toMatch(/Vuelve a elegirlo/)
    expect(t('SOLO_ANALISTA: solo un analista', '42501')).toBe('Solo un analista de corredora puede cargar calificaciones.')
    expect(t('CARGA_DEMASIADO_GRANDE: la carga admite hasta 3.000 filas')).toBe('El archivo tiene más de 3.000 filas.')
    expect(traducirErrorCarga({ code: '57014', message: 'canceling statement due to statement timeout' })).toMatch(/tardó demasiado/)
    expect(traducirErrorCarga(null, 0)).toMatch(/conectar/)
  })

  it('cada código de celda con un mensaje que dice qué corregir', () => {
    expect(mensajeError('CABECERA_INCOMPLETA', 'FEC_PAGO', 'fecha_pago')).toBe('La fecha de pago debe existir y escribirse como DD-MM-AAAA.')
    expect(mensajeError('INSTRUMENTO_NO_EXISTE', 'NEMO')).toMatch(/no crea instrumentos/)
    expect(mensajeError('INSTRUMENTO_OTRO_MERCADO', 'NEMO')).toMatch(/otro mercado/)
    expect(mensajeError('FACTOR_INVALIDO', 'F12')).toBe('El factor F12 debe estar entre 0 y 1, con coma y hasta 8 decimales.')
    expect(mensajeError('SUMA_FACTORES_EXCEDE', 'F8-F16', '1.05000000')).toBe('La suma de F8 a F16 es 1,05000000 y no puede superar 1.')
    expect(mensajeError('FACTORES_EN_CERO', 'F8-F37')).toMatch(/al menos uno/)
    expect(mensajeError('LLAVE_REPETIDA', 'LLAVE', '20')).toBe('La misma llave ya está en la fila 20.')
    expect(mensajeError('LLAVE_REPETIDA', 'LLAVE', 'llave')).toBe('La misma llave ya está en otra fila del archivo.')
  })
})

describe('Q8 · dos capas sin repetir y estado de Grabar (A-4, Z-4)', () => {
  const e = (fila: number, columna: string, codigo = 'X'): ErrorCelda => ({ fila, columna, codigo, mensaje: codigo })

  it('une las dos capas sin repetir el par (fila, columna), ordenado por fila', () => {
    const unidos = unirErrores([e(15, 'FEC_PAGO', 'NAV'), e(17, 'F8')], [e(15, 'FEC_PAGO', 'BASE'), e(16, 'NEMO', 'INSTRUMENTO_NO_EXISTE')])
    expect(unidos.map((x) => `${x.fila}:${x.columna}:${x.codigo}`)).toEqual(['15:FEC_PAGO:NAV', '16:NEMO:INSTRUMENTO_NO_EXISTE', '17:F8:X'])
  })

  it('Grabar se deshabilita con errores de cualquiera de las dos capas o sin validar en la base', () => {
    expect(puedeGrabarCarga(3, [], true)).toBe(true)
    expect(puedeGrabarCarga(3, unirErrores([e(2, 'F8')], []), true)).toBe(false)
    expect(puedeGrabarCarga(3, unirErrores([], [e(2, 'NEMO')]), true)).toBe(false)
    expect(puedeGrabarCarga(3, [], false)).toBe(false)
    expect(puedeGrabarCarga(0, [], true)).toBe(false)
  })
})
