import { beforeEach, describe, expect, it, vi } from 'vitest'

// D20 G-10: el conteo vive en el módulo de datos. Se simula el cliente de Supabase
// y se revisa qué filtros pide cada conteo (la RLS de la base decide qué filas ve cada rol).

type Paso = [string, ...unknown[]]
const consultas: Paso[][] = []
let fallaEn: string | null = null

function constructor(pasos: Paso[]) {
  const b = {
    is: (...a: unknown[]) => constructor([...pasos, ['is', ...a]]),
    eq: (...a: unknown[]) => constructor([...pasos, ['eq', ...a]]),
    not: (...a: unknown[]) => constructor([...pasos, ['not', ...a]]),
    neq: (...a: unknown[]) => constructor([...pasos, ['neq', ...a]]),
    then: (ok: (r: { count: number | null; error: { message: string } | null }) => unknown) => {
      consultas.push(pasos)
      const clave = pasos.map((p) => p[0]).join('+')
      return Promise.resolve(fallaEn === clave ? { count: null, error: { message: 'x' } } : { count: pasos.length * 10, error: null }).then(ok)
    },
  }
  return b
}

const from = vi.fn((tabla: string) => ({
  select: (...a: unknown[]) => constructor([['from', tabla], ['select', ...a]]),
}))
vi.mock('../lib/supabase', () => ({ supabase: { from } }))

const { contarCalificaciones } = await import('./resumen')

beforeEach(() => {
  consultas.length = 0
  fallaEn = null
})

describe('G-10 · contarCalificaciones (inicio provisorio de HU-01)', () => {
  it('analista: cuenta oficiales, las de su corredora y las de otras, sin traer filas', async () => {
    const r = await contarCalificaciones(7)
    expect(r).not.toBeNull()
    expect(consultas).toHaveLength(3)
    for (const c of consultas) expect(c[1]).toEqual(['select', 'id', { count: 'exact', head: true }])
    const filtros = consultas.map((c) => c.slice(2))
    expect(filtros).toContainEqual([['is', 'corredor_id', null]])
    expect(filtros).toContainEqual([['eq', 'corredor_id', 7]])
    expect(filtros).toContainEqual([['not', 'corredor_id', 'is', null], ['neq', 'corredor_id', 7]])
  })

  it('sin corredora (auditor o administrador): no consulta «propias» y las devuelve en 0', async () => {
    const r = await contarCalificaciones(null)
    expect(consultas).toHaveLength(2)
    expect(consultas.map((c) => c.slice(2))).toEqual([[['is', 'corredor_id', null]], [['not', 'corredor_id', 'is', null]]])
    expect(r?.propias).toBe(0)
  })

  it('si una lectura falla, devuelve null (la página muestra el aviso de error)', async () => {
    fallaEn = 'from+select+not+neq'
    expect(await contarCalificaciones(7)).toBeNull()
  })
})
