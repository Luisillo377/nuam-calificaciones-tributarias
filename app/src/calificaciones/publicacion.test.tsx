import { renderToString } from 'react-dom/server'
import { describe, expect, it, vi } from 'vitest'
import app from '../App.tsx?raw'
import grilla from '../paginas/CalificacionesPage.tsx?raw'
import formulario from '../paginas/IngresoCalificacionPage.tsx?raw'
import modificar from '../paginas/ModificarCalificacionPage.tsx?raw'
import { DialogoEliminar } from './DialogoEliminar'
import type { FilaCalificacion } from './consulta'
import { COLUMNAS_FACTOR } from './consulta'
import { idDeRuta } from './copia'
import type { FuenteMantencion } from './fuenteMantencion'
import {
  cabeceraParaBase,
  cabeceraPorDefecto,
  construirFactores,
  MENSAJE_SOLO_ADMIN,
  MENSAJE_SOLO_INSCRITOS,
  motivoNoGrabarFactores,
  traducirError,
  validarCabecera,
  type CabeceraIngreso,
} from './ingreso'
import { MENSAJE_OFICIAL_CON_AJUSTES, traducirErrorMantencion } from './mantencion'
import {
  ayudaInstrumentoOficial,
  leerPublicacion,
  MENSAJE_SOLO_CORREGIR_OFICIAL,
  publicar,
  publicarPorFactores,
  textoBotonGrabar,
  textoPublicada,
  tituloFormulario,
} from './publicacion'
import { estadoAccionesAdmin, NOTA_PUBLICAR, NOTA_SIN_SELECCION, NOTA_SOLO_OFICIALES } from './seleccion'

// P14-U · HU-14 · D29 P-1 a P-6: botones del administrador, modo oficial del formulario, mensajes y rutas

const fila = (f: Partial<FilaCalificacion> = {}): FilaCalificacion => ({
  id: 44,
  ejercicio: 2025,
  mercado: 'AC',
  instrumento: 'AIG',
  fechaPago: '30-09-2025',
  descripcion: 'PRUEBA HU14',
  secuencia: 900020,
  isfut: false,
  origen: 'SISTEMA',
  factorActualizacion: '0.00000000',
  corredorId: null,
  esAjusteLocal: false,
  factores: COLUMNAS_FACTOR.map(() => '0.00000000'),
  ...f,
})

const HOY = new Date(2026, 11, 4)
const cabecera = (c: Partial<CabeceraIngreso> = {}): CabeceraIngreso => ({
  ...cabeceraPorDefecto(HOY),
  mercado: 'AC',
  ejercicio: '2025',
  instrumento: 'AIG',
  fechaPago: '30-09-2025',
  secuencia: '900020',
  descripcion: 'PRUEBA HU14',
  ...c,
})

describe('P14-U · los botones del administrador (P-1)', () => {
  it('sin selección, Corregir y Retirar quedan deshabilitados y dicen por qué', () => {
    const e = estadoAccionesAdmin(null)
    expect(e.corregir).toEqual({ habilitado: false, nota: NOTA_SIN_SELECCION })
    expect(e.retirar).toEqual({ habilitado: false, nota: NOTA_SIN_SELECCION })
  })

  it('con una oficial seleccionada, los dos se habilitan y su nota nombra la fila', () => {
    const e = estadoAccionesAdmin(fila())
    expect(e.corregir.habilitado).toBe(true)
    expect(e.corregir.nota).toBe('Corregir AIG · 30-09-2025 en el mismo registro. Los ajustes de las corredoras no cambian.')
    expect(e.retirar.habilitado).toBe(true)
    expect(e.retirar.nota).toBe('Retirar AIG · 30-09-2025. Solo se puede si ninguna corredora la ajustó.')
  })

  it('una fila de corredora (la RLS no se la muestra, pero si llegara) no se corrige ni se retira', () => {
    const e = estadoAccionesAdmin(fila({ corredorId: 1, origen: 'MANUAL' }))
    expect(e.corregir).toEqual({ habilitado: false, nota: NOTA_SOLO_OFICIALES })
    expect(e.retirar).toEqual({ habilitado: false, nota: NOTA_SOLO_OFICIALES })
  })

  it('la grilla: los tres botones solo para el administrador, cada uno con su nota por aria-describedby', () => {
    expect(grilla).toContain("const esAdmin = perfil.rol === 'administrador'")
    expect(grilla).toMatch(/\{esAdmin && \(\s*<div className="acciones-grilla">/)
    for (const nota of ['corregir-nota', 'retirar-nota', 'publicar-nota']) {
      expect(grilla).toContain(`aria-describedby={\`\${grupoSeleccion}-${nota}\`}`)
      expect(grilla).toContain(`id={\`\${grupoSeleccion}-${nota}\`}`)
    }
    expect(grilla).toContain('{NOTA_PUBLICAR}')
    expect(NOTA_PUBLICAR).toMatch(/todas las corredoras/)
    expect(grilla).toContain('Publicar calificación')
    expect(grilla).toContain('to="/calificaciones/oficial/nueva"')
    expect(grilla).toContain('navegar(`/calificaciones/${filaSeleccionada.id}/corregir`)')
  })

  it('Retirar abre la confirmación de Eliminar en modo retirar, y el aviso dice «retirada»', () => {
    expect(grilla).toContain("setEliminando({ fila: filaSeleccionada, modo: 'retirar' })")
    expect(grilla).toContain('modo={eliminando.modo}')
    expect(grilla).toContain("${modo === 'retirar' ? 'retirada' : 'eliminada'}")
  })

  it('Publicar no depende de la selección; Corregir y Retirar sí', () => {
    expect(grilla).toContain('disabled={!accionesAdmin.corregir.habilitado}')
    expect(grilla).toContain('disabled={!accionesAdmin.retirar.habilitado}')
    expect(grilla).not.toMatch(/to="\/calificaciones\/oficial\/nueva"[^>]*disabled/)
  })
})

describe('P14-U · la confirmación de retirar (P-6)', () => {
  const fuente: FuenteMantencion = {
    cargar: () => new Promise(() => {}),
    modificarPorMontos: vi.fn(),
    modificarPorFactores: vi.fn(),
    eliminar: vi.fn(),
  }

  it('en modo retirar dice «Retirar» y explica que no se puede si alguna corredora la ajustó', () => {
    const html = renderToString(<DialogoEliminar fila={fila()} fuente={fuente} alCerrar={() => {}} modo="retirar" />)
    expect(html).toContain('¿Retirar esta calificación oficial?')
    expect(html).toContain('Si alguna corredora la ajustó, no se puede retirar.')
    expect(html).toMatch(/>Retirar<\/button>/)
    expect(html).not.toContain('Eliminar')
  })

  it('sin modo sigue siendo la confirmación de Eliminar del analista (D25 E-8)', () => {
    const html = renderToString(<DialogoEliminar fila={fila({ corredorId: 1 })} fuente={fuente} alCerrar={() => {}} />)
    expect(html).toContain('¿Eliminar esta calificación?')
    expect(html).toMatch(/>Eliminar<\/button>/)
    expect(html).not.toContain('Retirar')
  })
})

describe('P14-U · el formulario en modo oficial (P-2 y P-5)', () => {
  it('títulos: publicar, corregir y los de siempre', () => {
    expect(tituloFormulario(false, false, true)).toBe('Publicar calificación oficial')
    expect(tituloFormulario(true, false, true)).toBe('Corregir calificación oficial')
    expect(tituloFormulario(true, false, false)).toBe('Modificar calificación')
    expect(tituloFormulario(false, true, false)).toBe('Copiar calificación')
    expect(tituloFormulario(false, false, false)).toBe('Ingresar calificación')
  })

  it('al publicar, un instrumento nuevo o no inscrito marca el campo; uno inscrito no', () => {
    expect(validarCabecera(cabecera({ instrumento: 'TP14X' }), { tipo: 'nuevo' }, HOY, true).instrumento).toBe(MENSAJE_SOLO_INSCRITOS)
    expect(validarCabecera(cabecera({ instrumento: 'TJEEP' }), { tipo: 'no_inscrito', mercado: 'AC' }, HOY, true).instrumento).toBe(
      MENSAJE_SOLO_INSCRITOS,
    )
    expect(validarCabecera(cabecera(), { tipo: 'inscrito', mercado: 'AC' }, HOY, true)).toEqual({})
  })

  it('el ingreso del analista no cambia: un instrumento nuevo sigue siendo válido', () => {
    expect(validarCabecera(cabecera({ instrumento: 'TP14X', secuencia: '' }), { tipo: 'nuevo' }, HOY)).toEqual({})
  })

  it('al publicar, la secuencia es obligatoria con un instrumento inscrito', () => {
    expect(validarCabecera(cabecera({ secuencia: '' }), { tipo: 'inscrito', mercado: 'AC' }, HOY, true).secuencia).toBeDefined()
  })

  it('al publicar, la secuencia viaja siempre; en el ingreso, solo si el instrumento es inscrito', () => {
    expect(cabeceraParaBase(cabecera(), { tipo: 'nuevo' }, true).secuencia_evento).toBe('900020')
    expect(cabeceraParaBase(cabecera(), { tipo: 'nuevo' }).secuencia_evento).toBeUndefined()
    expect(cabeceraParaBase(cabecera(), { tipo: 'inscrito', mercado: 'AC' }).secuencia_evento).toBe('900020')
  })

  it('la ayuda del instrumento dice que solo se publican inscritos', () => {
    expect(ayudaInstrumentoOficial({ tipo: 'inscrito', mercado: 'AC' })).toBe('Instrumento inscrito.')
    expect(ayudaInstrumentoOficial({ tipo: 'nuevo' })).toMatch(/solo se publican instrumentos inscritos/)
    expect(ayudaInstrumentoOficial({ tipo: 'no_inscrito', mercado: 'AC' })).toMatch(/solo se publican instrumentos inscritos/)
    expect(ayudaInstrumentoOficial({ tipo: 'desconocido' })).toMatch(/Solo instrumentos inscritos/)
  })

  it('el formulario publica con las RPC del administrador y no ofrece la secuencia automática', () => {
    expect(formulario).toContain('const autoSecuencia = !oficial && secuenciaAutomatica(instrumento)')
    expect(formulario).toContain('const cab = cabeceraParaBase(cabecera, instrumento, true)')
    expect(formulario).toContain('await fuente.publicar(cab, montosBase)')
    expect(formulario).toContain('await fuente.publicarPorFactores(cab, estadoFactores.factores)')
    expect(formulario).toContain("state: { aviso: textoPublicada(r.vinculadas) }")
  })

  it('W-3: el botón dice «Publicar» al publicar, y «Grabar» al corregir y en los demás modos', () => {
    expect(textoBotonGrabar(true, false)).toBe('Publicar')
    expect(textoBotonGrabar(true, true)).toBe('Publicando…')
    expect(textoBotonGrabar(false, false)).toBe('Grabar')
    expect(textoBotonGrabar(false, true)).toBe('Grabando…')
    // «Publicar» solo con oficial y sin edición: Corregir (oficial con edición) sigue en «Grabar».
    expect(formulario).toContain('const publicando = oficial && !original')
    expect(formulario).toContain('{textoBotonGrabar(publicando, grabando)}')
    expect(formulario).not.toContain("'Grabando…' : 'Grabar'")
  })

  it('break-ui de W-3: la nota junto al botón usa el mismo verbo que el botón', () => {
    expect(formulario).toContain("const verbo = publicando ? 'publicar' : 'grabar'")
    expect(formulario).toContain("`${publicando ? 'Publicar' : 'Grabar'} se habilita después de calcular")
    expect(formulario).toContain('motivoNoGrabarFactores(cabeceraSinErrores, estadoFactores, verbo)')
    expect(formulario).not.toContain("'Grabar se habilita después de calcular")
    // La suma que supera 1 y el aviso de la pestaña Factores también siguen el verbo del botón.
    expect(formulario).toContain('corrige los factores para poder {verbo}.')
    expect(formulario).toContain("Al {verbo} por factores, los montos de la pestaña Montos no se guardan: solo se {publicando ? 'publican' : 'graban'} los factores.")
    const vacio = construirFactores({})
    expect(motivoNoGrabarFactores(false, vacio, 'publicar')).toBe('Completa la cabecera para publicar.')
    expect(motivoNoGrabarFactores(true, vacio, 'publicar')).toBe('Ingresa al menos un factor para publicar.')
    expect(motivoNoGrabarFactores(true, vacio)).toBe('Ingresa al menos un factor para grabar.')
  })

  it('al corregir, el aviso del analista (crear un ajuste) no aparece y el de la grilla dice «corregida»', () => {
    expect(formulario).toContain('{original?.esOficial && !oficial && (')
    expect(formulario).toContain("const hecho = oficial ? 'Calificación oficial corregida' : 'Calificación modificada'")
  })
})

describe('P14-U · los mensajes nuevos (P-4 y P-6)', () => {
  it('«Publicada.» y cuántas corredoras la conservan como su ajuste', () => {
    expect(textoPublicada(0)).toBe('Publicada.')
    expect(textoPublicada(1)).toBe('Publicada. 1 corredora ya la tenía y la conserva como su ajuste.')
    expect(textoPublicada(3)).toBe('Publicada. 3 corredoras ya la tenían y la conservan como su ajuste.')
    expect(textoPublicada(1284)).toBe('Publicada. 1.284 corredoras ya la tenían y la conservan como su ajuste.')
  })

  it('la respuesta {id, vinculadas} se lee sin confiar en su forma', () => {
    expect(leerPublicacion({ id: 71000, vinculadas: 1 })).toEqual({ id: 71000, vinculadas: 1 })
    expect(leerPublicacion({ id: 71000 })).toEqual({ id: 71000, vinculadas: 0 })
    expect(leerPublicacion({ id: '71000', vinculadas: -2 })).toEqual({ id: 0, vinculadas: 0 })
    expect(leerPublicacion(null)).toEqual({ id: 0, vinculadas: 0 })
  })

  it('INSTRUMENTO_NO_INSCRITO marca el campo Instrumento', () => {
    const e = traducirError({ code: '22023', message: 'INSTRUMENTO_NO_INSCRITO: el instrumento TP14N no está inscrito; solo se publican calificaciones de instrumentos inscritos' })
    expect(e).toEqual({ codigo: 'INSTRUMENTO_NO_INSCRITO', destino: { tipo: 'cabecera', campo: 'instrumento' }, mensaje: MENSAJE_SOLO_INSCRITOS })
  })

  it('SOLO_ADMIN (42501) se traduce como tal, no como SOLO_ANALISTA', () => {
    const error = { code: '42501', message: 'SOLO_ADMIN: solo el administrador de la Bolsa, con segundo factor, puede publicar calificaciones oficiales' }
    expect(traducirError(error)).toMatchObject({ codigo: 'SOLO_ADMIN', mensaje: MENSAJE_SOLO_ADMIN })
    expect(traducirErrorMantencion(error)).toMatchObject({ codigo: 'SOLO_ADMIN', mensaje: MENSAJE_SOLO_ADMIN })
  })

  it('OFICIAL_CON_AJUSTES dice el texto exacto de P-6', () => {
    const e = traducirErrorMantencion({ code: '23503', message: 'OFICIAL_CON_AJUSTES: No se puede retirar: hay corredoras que la ajustaron.' })
    expect(e).toEqual({ codigo: 'OFICIAL_CON_AJUSTES', destino: { tipo: 'general' }, mensaje: 'No se puede retirar: hay corredoras que la ajustaron.' })
    expect(MENSAJE_OFICIAL_CON_AJUSTES).toBe('No se puede retirar: hay corredoras que la ajustaron.')
  })

  it('otra falla de FK (23503 sin el código) no se toma por OFICIAL_CON_AJUSTES', () => {
    const e = traducirErrorMantencion({ code: '23503', message: 'update or delete on table "calificaciones" violates foreign key constraint "t_fk"' })
    expect(e.codigo).not.toBe('OFICIAL_CON_AJUSTES')
  })
})

describe('P14-U · las llamadas a la base (P-2)', () => {
  const cliente = (respuesta: { data?: unknown; error?: { code: string; message: string } | null; status?: number }) => {
    const rpc = vi.fn().mockResolvedValue({ data: respuesta.data ?? null, error: respuesta.error ?? null, status: respuesta.status ?? 200 })
    return { rpc, c: { rpc } as unknown as Parameters<typeof publicar>[0] }
  }

  it('publicar llama a publicar_por_montos con la cabecera y los montos como texto', async () => {
    const { rpc, c } = cliente({ data: { id: 71000, vinculadas: 1 } })
    const r = await publicar(c, { instrumento: 'AIG' }, { '8': '100' })
    expect(rpc).toHaveBeenCalledWith('publicar_por_montos', { p_cabecera: { instrumento: 'AIG' }, p_montos: { '8': '100' } })
    expect(r).toEqual({ ok: true, id: 71000, vinculadas: 1 })
  })

  it('publicarPorFactores llama a publicar_por_factores y traduce el error', async () => {
    const { rpc, c } = cliente({ error: { code: '42501', message: 'SOLO_ADMIN: solo el administrador…' }, status: 403 })
    const r = await publicarPorFactores(c, { instrumento: 'AIG' }, { '8': '0.60000000' })
    expect(rpc).toHaveBeenCalledWith('publicar_por_factores', { p_cabecera: { instrumento: 'AIG' }, p_factores: { '8': '0.60000000' } })
    expect(r).toEqual({ ok: false, error: { codigo: 'SOLO_ADMIN', destino: { tipo: 'general' }, mensaje: MENSAJE_SOLO_ADMIN } })
  })
})

describe('P14-U · las rutas del administrador', () => {
  it('/calificaciones/oficial/nueva y /calificaciones/:id/corregir son solo del administrador y no duplican páginas', () => {
    expect(app).toMatch(/path="\/calificaciones\/oficial\/nueva"\s*element=\{\s*<SoloRoles roles=\{\['administrador'\]\}>\s*<IngresoCalificacionPage oficial \/>/)
    expect(app).toMatch(/path="\/calificaciones\/:id\/corregir"\s*element=\{\s*<SoloRoles roles=\{\['administrador'\]\}>\s*<ModificarCalificacionPage oficial \/>/)
  })

  it('un id inválido en /calificaciones/:id/corregir vuelve a la grilla', () => {
    for (const malo of [undefined, '', '0', '-1', '07', 'abc', '1.5', '1e3', ' 1', '1234567890123456789', 'nueva']) expect(idDeRuta(malo)).toBeNull()
    expect(idDeRuta('44')).toBe(44)
    expect(modificar).toContain('const id = idDeRuta(idTexto)')
    expect(modificar).toContain('if (id === null) return <Navigate to="/calificaciones" replace />')
  })

  it('al corregir nunca se abre un ajuste y solo vale una oficial', () => {
    expect(modificar).toContain("if (r.ok && 'ajusteId' in r && !oficial)")
    expect(modificar).toContain("const noEsOficial = r.ok && ('ajusteId' in r || (oficial && !r.calificacion.esOficial))")
    expect(MENSAJE_SOLO_CORREGIR_OFICIAL).toMatch(/Solo se corrigen las calificaciones oficiales/)
  })
})
