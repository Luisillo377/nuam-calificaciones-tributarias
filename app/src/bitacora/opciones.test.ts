import { beforeEach, describe, expect, it, vi } from 'vitest'

// D20 G-10: las opciones de los filtros de la bitácora viven en el módulo de datos.

const respuestas: Record<string, { data: unknown[] | null; error: { message: string } | null }> = {}
const from = vi.fn((tabla: string) => ({
  select: () => ({ order: () => Promise.resolve(respuestas[tabla]) }),
}))
vi.mock('../lib/supabase', () => ({ supabase: { from } }))

const { FUENTE_BITACORA, consultarBitacora, opcionesFiltros } = await import('./consulta')

beforeEach(() => {
  respuestas.corredores = { data: [{ id: 3, razon_social: 'Corredora X' }], error: null }
  respuestas.usuarios = { data: [{ id: 'u-1', nombre: 'María Pérez' }], error: null }
})

describe('G-10 · opciones de los filtros de la bitácora', () => {
  it('convierte corredoras y usuarios en opciones { valor, texto }', async () => {
    expect(await opcionesFiltros()).toEqual({
      corredoras: [{ valor: '3', texto: 'Corredora X' }],
      usuarios: [{ valor: 'u-1', texto: 'María Pérez' }],
    })
  })

  it('si una lectura falla, esa lista queda vacía y la otra se mantiene', async () => {
    respuestas.usuarios = { data: null, error: { message: 'x' } }
    expect(await opcionesFiltros()).toEqual({ corredoras: [{ valor: '3', texto: 'Corredora X' }], usuarios: [] })
  })

  it('la fuente real de la página usa la consulta y las opciones del módulo', () => {
    expect(FUENTE_BITACORA).toEqual({ cargar: consultarBitacora, cargarOpciones: opcionesFiltros })
  })
})
