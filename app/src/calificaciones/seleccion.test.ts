import { describe, expect, it } from 'vitest'
import grilla from '../paginas/CalificacionesPage.tsx?raw'
import dialogo from './DialogoEliminar.tsx?raw'
import { estadoAcciones, NOTA_OFICIAL_ELIMINAR, NOTA_OFICIAL_MODIFICAR, NOTA_SIN_SELECCION, seleccionVigente } from './seleccion'
import type { FilaCalificacion } from './consulta'

// K8 · HU-08 · D25 E-6: selección de la grilla y estado de Modificar y Eliminar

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

describe('K8 · estados de Modificar y Eliminar', () => {
  it('sin selección: los dos deshabilitados (escenario 3 de la versión U1)', () => {
    // HU-10 agregó `copiar` (se prueba en copia.test.ts); aquí se revisan los dos de la HU-08, igual que antes.
    expect(estadoAcciones(null)).toMatchObject({
      modificar: { habilitado: false, nota: NOTA_SIN_SELECCION },
      eliminar: { habilitado: false, nota: NOTA_SIN_SELECCION },
    })
  })

  it('con una propia: los dos habilitados', () => {
    const e = estadoAcciones(fila({}))
    expect(e.modificar.habilitado).toBe(true)
    expect(e.eliminar.habilitado).toBe(true)
  })

  it('con un ajuste de la corredora: los dos habilitados (eliminarlo devuelve la oficial)', () => {
    const e = estadoAcciones(fila({ id: 170, instrumento: 'ADP', esAjusteLocal: true }))
    expect(e.modificar.habilitado && e.eliminar.habilitado).toBe(true)
  })

  it('con una oficial: Eliminar deshabilitado y explicado; Modificar avisa que se creará un ajuste', () => {
    const e = estadoAcciones(fila({ id: 43, instrumento: 'AGG', corredorId: null, origen: 'SISTEMA' }))
    expect(e.eliminar).toEqual({ habilitado: false, nota: NOTA_OFICIAL_ELIMINAR })
    expect(e.modificar).toEqual({ habilitado: true, nota: NOTA_OFICIAL_MODIFICAR })
  })
})

describe('K8 · la selección se limpia si la fila desaparece', () => {
  it('se mantiene si la fila sigue y se limpia si otro la eliminó', () => {
    const filas = [{ id: 43 }, { id: 70876 }]
    expect(seleccionVigente(70876, filas)).toBe(70876)
    expect(seleccionVigente(70951, filas)).toBeNull()
    expect(seleccionVigente(null, filas)).toBeNull()
    expect(seleccionVigente(43, [])).toBeNull()
  })

  it('la grilla la aplica cada vez que llega una página (también tras el aviso de Realtime)', () => {
    expect(grilla).toContain('setSeleccion((s) => seleccionVigente(s, r.filas))')
  })

  // HU-14 · D29 P-1: la selección se habilita también para el administrador (el auditor sigue sin ella);
  // los botones del analista siguen siendo solo del analista.
  it('el analista y el administrador ven la columna de selección; los botones del analista, solo el analista', () => {
    expect(grilla).toContain("const esAnalista = perfil.rol === 'analista'")
    expect(grilla).toContain("const esAdmin = perfil.rol === 'administrador'")
    expect(grilla).toContain('const conSeleccion = esAnalista || esAdmin')
    expect(grilla).toContain('seleccion={conSeleccion ?')
    expect(grilla).toMatch(/\{esAnalista && \(\s*<div className="acciones-grilla">/)
  })

  it('E-8: el diálogo de eliminación pone el foco inicial en Cancelar y dice que no se puede deshacer', () => {
    expect(dialogo).toContain('cancelar.current?.focus()')
    expect(dialogo).toContain('no se puede deshacer y queda registrada en la bitácora')
  })
})
