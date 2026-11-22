import { afterEach, describe, expect, it, vi } from 'vitest'
import {
  COLUMNAS_FACTOR,
  ETIQUETA_ORIGEN,
  OPCIONES_ORIGEN,
  POR_PAGINA,
  TEMA_OFICIAL,
  consultarCalificaciones,
  ejerciciosDisponibles,
  filtrosPorDefecto,
  mercadoPorDefecto,
  rangoDePagina,
  suscribirAvisos,
  temaCorredora,
  temasDeAviso,
  ultimaPagina,
  validarFiltros,
  type FiltrosCalificaciones,
} from './consulta'

// G9 · HU-05 · consulta.ts: filtros por defecto, Limpiar, validación, range() y etiquetas.

const HOY = new Date(2026, 10, 22) // 22-nov-2026

describe('G9 · filtros por defecto y Limpiar (D22 C-4)', () => {
  it('por defecto: Acciones, Todos y el año actual − 1', () => {
    expect(filtrosPorDefecto(HOY)).toEqual({ mercado: 'AC', origen: 'TODOS', ejercicio: 2025 })
    expect(filtrosPorDefecto(new Date(2027, 0, 1)).ejercicio).toBe(2026)
  })

  it('Limpiar vuelve exactamente a los valores por defecto, sin arrastrar lo anterior', () => {
    const tocados: FiltrosCalificaciones = { mercado: 'AC', origen: 'ARCHIVO', ejercicio: 2019 }
    const limpios = filtrosPorDefecto(HOY)
    expect(limpios).not.toEqual(tocados)
    expect(limpios).toEqual({ mercado: 'AC', origen: 'TODOS', ejercicio: 2025 })
  })

  it('Z-4: AC si está en el catálogo; si no, el primer mercado del catálogo', () => {
    const conAc = [{ valor: 'CF', texto: 'CFI' }, { valor: 'AC', texto: 'Acciones' }]
    const sinAc = [{ valor: 'CF', texto: 'CFI' }, { valor: 'FM', texto: 'Fondos Mutuos' }]
    expect(mercadoPorDefecto(conAc)).toBe('AC')
    expect(mercadoPorDefecto(sinAc)).toBe('CF')
    expect(mercadoPorDefecto([])).toBe('AC')
    expect(filtrosPorDefecto(HOY, sinAc)).toEqual({ mercado: 'CF', origen: 'TODOS', ejercicio: 2025 })
    expect(filtrosPorDefecto(HOY, conAc)).toEqual({ mercado: 'AC', origen: 'TODOS', ejercicio: 2025 })
  })

  it('período: del año actual a 2000, del más reciente al más antiguo', () => {
    const anios = ejerciciosDisponibles(HOY)
    expect(anios[0]).toBe(2026)
    expect(anios.at(-1)).toBe(2000)
    expect(anios).toHaveLength(27)
  })

  it('origen: Todos, Sistema, Manual o Archivo', () => {
    expect(OPCIONES_ORIGEN.map((o) => o.texto)).toEqual(['Todos', 'Sistema', 'Manual', 'Archivo'])
  })
})

describe('G9 · validación de la entrada antes de llamar a la base', () => {
  const ok: FiltrosCalificaciones = { mercado: 'AC', origen: 'TODOS', ejercicio: 2025 }

  it('acepta los filtros válidos', () => {
    expect(validarFiltros(ok, HOY)).toBeNull()
    expect(validarFiltros({ ...ok, origen: 'ARCHIVO', ejercicio: 2000 }, HOY)).toBeNull()
    expect(validarFiltros({ ...ok, ejercicio: 2026 }, HOY)).toBeNull()
  })

  it('mercado con el formato del catálogo (dos mayúsculas)', () => {
    for (const m of ['', 'ac', 'A', 'ACC', "AC' OR '1'='1", 'A1'])
      expect(validarFiltros({ ...ok, mercado: m }, HOY)).toBe('Elige un mercado de la lista.')
  })

  it('origen dentro del enum', () => {
    expect(validarFiltros({ ...ok, origen: 'OTRO' as never }, HOY)).toBe('Elige un origen de la lista.')
    expect(validarFiltros({ ...ok, origen: 'manual' as never }, HOY)).toBe('Elige un origen de la lista.')
  })

  it('ejercicio entero de 2000 al año actual', () => {
    for (const e of [1999, 2027, 2025.5, Number.NaN])
      expect(validarFiltros({ ...ok, ejercicio: e }, HOY)).toBe('El período debe ser un año entre 2000 y 2026.')
  })
})

describe('G9 · range() por página', () => {
  it('50 filas por página, extremos incluidos', () => {
    expect(POR_PAGINA).toBe(50)
    expect(rangoDePagina(1)).toEqual([0, 49])
    expect(rangoDePagina(2)).toEqual([50, 99])
    expect(rangoDePagina(201)).toEqual([10000, 10049])
  })

  it('una página inválida se trata como la 1', () => {
    expect(rangoDePagina(0)).toEqual([0, 49])
    expect(rangoDePagina(-3)).toEqual([0, 49])
    expect(rangoDePagina(1.5)).toEqual([0, 49])
  })

  it('última página según el total', () => {
    expect(ultimaPagina(0)).toBe(1)
    expect(ultimaPagina(50)).toBe(1)
    expect(ultimaPagina(51)).toBe(2)
    expect(ultimaPagina(10004)).toBe(201)
  })
})

describe('G9 · etiquetas de origen', () => {
  it('SISTEMA, MANUAL y ARCHIVO se muestran con su nombre', () => {
    expect(ETIQUETA_ORIGEN).toEqual({ SISTEMA: 'Sistema', MANUAL: 'Manual', ARCHIVO: 'Archivo' })
  })
})

// ---------- La consulta que arma consulta.ts (cliente simulado) -----------

type Llamada = [string, ...unknown[]]
type Respuesta = { data: unknown[] | null; count: number | null; error: { code?: string; message?: string } | null; status: number }

function clienteFalso(respuestas: Respuesta[]) {
  const consultas: Llamada[][] = []
  const from = vi.fn((tabla: string) => {
    const pasos: Llamada[] = [['from', tabla]]
    consultas.push(pasos)
    const b = {
      select: (...a: unknown[]) => (pasos.push(['select', ...a]), b),
      eq: (...a: unknown[]) => (pasos.push(['eq', ...a]), b),
      order: (...a: unknown[]) => (pasos.push(['order', ...a]), b),
      range: (...a: unknown[]) => (pasos.push(['range', ...a]), Promise.resolve(respuestas.shift())),
    }
    return b
  })
  return { cliente: { from } as never, consultas }
}

const filaVista = (id: number) => ({
  id,
  ejercicio: 2025,
  mercado: 'AC',
  instrumento: 'ADP',
  fecha_pago: '01-04-2025',
  descripcion: 'DIVIDENDO',
  secuencia_evento: 133947,
  isfut: false,
  origen: 'MANUAL',
  corredor_id: 9,
  es_ajuste_local: true,
  factor_actualizacion: '0.00000000',
  ...Object.fromEntries(COLUMNAS_FACTOR.map((n) => [`f${String(n).padStart(2, '0')}`, n === 8 ? '0.60000000' : null])),
})

describe('consultarCalificaciones', () => {
  const filtros: FiltrosCalificaciones = { mercado: 'AC', origen: 'TODOS', ejercicio: 2025 }

  it('filtra por mercado y ejercicio; «Todos» no agrega filtro de origen; orden de D22 C-3 y range', async () => {
    const { cliente, consultas } = clienteFalso([{ data: [filaVista(170)], count: 1, error: null, status: 200 }])
    const r = await consultarCalificaciones(cliente, filtros, 1, HOY)
    expect(r).toMatchObject({ ok: true, total: 1, pagina: 1 })
    const pasos = consultas[0]
    expect(pasos[0]).toEqual(['from', 'v_calificaciones_vigentes'])
    expect(pasos[1][2]).toEqual({ count: 'exact' })
    expect(String(pasos[1][1])).toContain('f08::text')
    expect(String(pasos[1][1])).toContain('factor_actualizacion::text')
    expect(pasos.filter((p) => p[0] === 'eq')).toEqual([
      ['eq', 'mercado', 'AC'],
      ['eq', 'ejercicio', 2025],
    ])
    expect(pasos.filter((p) => p[0] === 'order').map((p) => p[1])).toEqual([
      'ejercicio',
      'mercado',
      'instrumento',
      'fecha_pago_orden',
      'secuencia_evento',
      'id',
    ])
    expect(pasos.find((p) => p[0] === 'order' && p[1] === 'ejercicio')?.[2]).toEqual({ ascending: false })
    expect(pasos.at(-1)).toEqual(['range', 0, 49])
  })

  it('un origen concreto agrega su filtro', async () => {
    const { cliente, consultas } = clienteFalso([{ data: [], count: 0, error: null, status: 200 }])
    await consultarCalificaciones(cliente, { ...filtros, origen: 'ARCHIVO' }, 1, HOY)
    expect(consultas[0]).toContainEqual(['eq', 'origen', 'ARCHIVO'])
  })

  it('mapea la fila: factores como texto exacto en el orden F8 a F37', async () => {
    const { cliente } = clienteFalso([{ data: [filaVista(170)], count: 1, error: null, status: 200 }])
    const r = await consultarCalificaciones(cliente, filtros, 1, HOY)
    if (!r.ok) throw new Error('debía responder')
    expect(r.filas[0]).toMatchObject({ id: 170, instrumento: 'ADP', fechaPago: '01-04-2025', origen: 'MANUAL', corredorId: 9, esAjusteLocal: true })
    expect(r.filas[0].factores).toHaveLength(30)
    expect(r.filas[0].factores[0]).toBe('0.60000000')
    expect(r.filas[0].factores[1]).toBeNull()
  })

  it('entrada inválida: no llama a la base', async () => {
    const { cliente, consultas } = clienteFalso([])
    const r = await consultarCalificaciones(cliente, { ...filtros, mercado: "AC' OR '1'='1" }, 1, HOY)
    expect(r).toEqual({ ok: false, motivo: 'entrada', mensaje: 'Elige un mercado de la lista.' })
    expect(consultas).toHaveLength(0)
  })

  it('página que ya no existe (PGRST103): vuelve a la última con datos', async () => {
    const { cliente, consultas } = clienteFalso([
      { data: null, count: null, error: { code: 'PGRST103', message: 'Requested range not satisfiable' }, status: 416 },
      { data: [filaVista(1)], count: 60, error: null, status: 206 },
      { data: [filaVista(51)], count: 60, error: null, status: 206 },
    ])
    const r = await consultarCalificaciones(cliente, filtros, 5, HOY)
    expect(r).toMatchObject({ ok: true, total: 60, pagina: 2 })
    expect(consultas.map((c) => c.at(-1))).toEqual([
      ['range', 200, 249],
      ['range', 0, 49],
      ['range', 50, 99],
    ])
  })

  it('errores: sin detalle técnico, distingue red y servidor', async () => {
    const red = clienteFalso([{ data: null, count: null, error: { code: '', message: 'TypeError: fetch failed' }, status: 0 }])
    expect(await consultarCalificaciones(red.cliente, filtros, 1, HOY)).toMatchObject({ ok: false, motivo: 'red' })
    const srv = clienteFalso([{ data: null, count: null, error: { code: '57014', message: 'canceling statement' }, status: 500 }])
    const r = await consultarCalificaciones(srv.cliente, filtros, 1, HOY)
    expect(r).toMatchObject({ ok: false, motivo: 'servidor' })
    expect(JSON.stringify(r)).not.toContain('57014')
  })
})

// ---------- Aviso de cambios (adenda de D22, C-7d) ------------------------

describe('temasDeAviso (C-7d)', () => {
  it('analista: oficial y su corredora', () => {
    expect(temasDeAviso('analista', 9, [9, 10])).toEqual([TEMA_OFICIAL, 'calificaciones:corredor:9'])
  })
  it('administrador: solo oficial', () => {
    expect(temasDeAviso('administrador', null, [9, 10])).toEqual([TEMA_OFICIAL])
  })
  it('auditor: oficial y cada corredora del catálogo', () => {
    expect(temasDeAviso('auditor', null, [9, 10])).toEqual([TEMA_OFICIAL, temaCorredora(9), temaCorredora(10)])
  })
})

describe('suscribirAvisos', () => {
  afterEach(() => vi.useRealTimers())

  function realtimeFalso() {
    const manejadores: Record<string, () => void> = {}
    const canales: { tema: string; opciones: unknown }[] = []
    const removidos: string[] = []
    const cliente = {
      realtime: { setAuth: vi.fn(() => Promise.resolve()) },
      channel: (tema: string, opciones: unknown) => {
        canales.push({ tema, opciones })
        const canal = {
          tema,
          on: (_t: string, _f: unknown, cb: () => void) => ((manejadores[tema] = cb), canal),
          subscribe: () => canal,
        }
        return canal
      },
      removeChannel: (c: { tema: string }) => (removidos.push(c.tema), Promise.resolve('ok')),
    }
    return { cliente: cliente as never, manejadores, canales, removidos, setAuth: cliente.realtime.setAuth }
  }

  it('llama a setAuth, se une a temas privados y agrupa una ráfaga en un solo aviso a los 500 ms', async () => {
    vi.useFakeTimers()
    const rt = realtimeFalso()
    const alCambiar = vi.fn()
    const cancelar = suscribirAvisos(rt.cliente, [TEMA_OFICIAL, temaCorredora(9)], alCambiar)
    await vi.waitFor(() => expect(rt.canales).toHaveLength(2))
    expect(rt.setAuth).toHaveBeenCalledTimes(1)
    expect(rt.canales.every((c) => JSON.stringify(c.opciones) === JSON.stringify({ config: { private: true } }))).toBe(true)

    rt.manejadores[TEMA_OFICIAL]()
    rt.manejadores[temaCorredora(9)]()
    vi.advanceTimersByTime(300)
    rt.manejadores[TEMA_OFICIAL]()
    vi.advanceTimersByTime(499)
    expect(alCambiar).not.toHaveBeenCalled()
    vi.advanceTimersByTime(1)
    expect(alCambiar).toHaveBeenCalledTimes(1)
    cancelar()
  })

  it('cancelar saca los canales y descarta un aviso pendiente', async () => {
    vi.useFakeTimers()
    const rt = realtimeFalso()
    const alCambiar = vi.fn()
    const cancelar = suscribirAvisos(rt.cliente, [TEMA_OFICIAL], alCambiar)
    await vi.waitFor(() => expect(rt.canales).toHaveLength(1))
    rt.manejadores[TEMA_OFICIAL]()
    cancelar()
    vi.advanceTimersByTime(1000)
    expect(alCambiar).not.toHaveBeenCalled()
    expect(rt.removidos).toEqual([TEMA_OFICIAL])
  })
})
