import { describe, expect, it, vi } from 'vitest'

// consulta.ts importa el cliente de Supabase, que exige las variables de entorno: se simula.
vi.mock('../lib/supabase', () => ({ supabase: {} }))

const { POR_PAGINA, diaChile, filtrosPorDefecto, formatearFechaHora, inicioDiaChile, parametrosConsulta, sumarDias, validarDia } =
  await import('./consulta')

describe('B6 · días calendario en hora de Chile', () => {
  it('invierno (UTC-4): el día empieza a las 04:00 UTC', () => {
    expect(inicioDiaChile('2026-07-15').toISOString()).toBe('2026-07-15T04:00:00.000Z')
  })

  it('verano (UTC-3): el día empieza a las 03:00 UTC', () => {
    expect(inicioDiaChile('2026-12-15').toISOString()).toBe('2026-12-15T03:00:00.000Z')
  })

  // Chile adelanta la hora a medianoche del primer domingo de septiembre y la atrasa
  // el primer domingo de abril. En cualquier caso, el inicio calculado debe caer en
  // el día pedido y un milisegundo antes debe ser el día anterior.
  it.each(['2026-09-06', '2026-04-05', '2026-09-05', '2026-04-04'])('cambio de horario %s: el inicio es exacto', (dia) => {
    const inicio = inicioDiaChile(dia)
    expect(diaChile(inicio)).toBe(dia)
    expect(diaChile(new Date(inicio.getTime() - 1))).toBe(sumarDias(dia, -1))
  })

  it('el día que se adelanta la hora dura 23 horas; el que se atrasa, 25', () => {
    const horas = (dia: string) => (inicioDiaChile(sumarDias(dia, 1)).getTime() - inicioDiaChile(dia).getTime()) / 3_600_000
    // Septiembre: el sábado a las 24:00 pasa a la 01:00 del domingo → el domingo dura 23 h.
    expect(horas('2026-09-06')).toBe(23)
    // Abril: el sábado a las 24:00 vuelve a las 23:00 del sábado → el sábado dura 25 h.
    expect(horas('2026-04-04')).toBe(25)
    expect(horas('2026-04-05')).toBe(24)
    expect(horas('2026-07-15')).toBe(24)
  })
})

describe('B6 · filtros por defecto', () => {
  it('últimos 7 días, hoy incluido, según el día de Chile (no el de UTC)', () => {
    // 14-nov 02:30 UTC = 13-nov 23:30 en Chile (verano, UTC-3)
    expect(filtrosPorDefecto(new Date('2026-11-14T02:30:00Z'))).toEqual({ desde: '2026-11-07', hasta: '2026-11-13', cursores: [] })
  })
})

describe('B6 · parámetros de la consulta', () => {
  const base = { desde: '2026-11-07', hasta: '2026-11-13', cursores: [] }

  it('rango inclusive: hasta el inicio del día siguiente', () => {
    const p = parametrosConsulta(base)
    expect(p.desde).toBe('2026-11-07T03:00:00.000Z')
    expect(p.hasta).toBe('2026-11-14T03:00:00.000Z')
    expect(p.igual).toEqual([])
    expect(p.esNulo).toEqual([])
  })

  it('primera página: sin cursor ni filas saltadas', () => {
    expect(parametrosConsulta(base).despuesDe).toBeNull()
    expect(parametrosConsulta(base).saltadas).toBe(0)
  })

  it('paginación por cursor: continúa después de la última fila, con desempate por id', () => {
    const c1 = { fecha_hora: '2026-11-13T21:01:00.123456+00:00', id: 210 }
    const c2 = { fecha_hora: '2026-11-12T10:00:00+00:00', id: 150 }
    const p = parametrosConsulta({ ...base, cursores: [c1, c2] })
    expect(p.despuesDe).toBe(
      'fecha_hora.lt."2026-11-12T10:00:00+00:00",and(fecha_hora.eq."2026-11-12T10:00:00+00:00",id.lt.150)',
    )
    expect(p.saltadas).toBe(2 * POR_PAGINA)
  })

  it('el cursor conserva los microsegundos de la API (no pasa por Date)', () => {
    const p = parametrosConsulta({ ...base, cursores: [{ fecha_hora: '2026-11-13T21:01:00.123456+00:00', id: 7 }] })
    expect(p.despuesDe).toContain('"2026-11-13T21:01:00.123456+00:00"')
  })

  it('filtros por acción, corredora, usuario e id de calificación', () => {
    const p = parametrosConsulta({
      ...base,
      accion: 'UPDATE',
      corredora: 1,
      usuarioId: '545e322f-56d7-423e-8bdb-6bcc82aba45e',
      calificacionId: 170,
    })
    expect(p.igual).toEqual([
      ['accion', 'UPDATE'],
      ['corredor_id', 1],
      ['usuario_id', '545e322f-56d7-423e-8bdb-6bcc82aba45e'],
      ['calificacion_id', 170],
    ])
  })

  it('corredora «Bolsa» filtra los cambios sin corredora', () => {
    const p = parametrosConsulta({ ...base, corredora: 'bolsa' })
    expect(p.esNulo).toEqual(['corredor_id'])
    expect(p.igual).toEqual([])
  })

  it('rechaza fechas inválidas o invertidas', () => {
    expect(() => parametrosConsulta({ ...base, desde: '2026-02-30' })).toThrow()
    expect(() => parametrosConsulta({ ...base, desde: '13-11-2026' })).toThrow()
    expect(() => parametrosConsulta({ ...base, desde: '2026-11-14' })).toThrow(/posterior/)
    expect(validarDia('2026-11-13')).toBe(true)
  })
})

describe('formato de fecha y hora', () => {
  it('24 h en hora de Chile', () => {
    expect(formatearFechaHora('2026-11-14T02:18:45Z')).toBe('13-11-2026 23:18:45')
  })
})
