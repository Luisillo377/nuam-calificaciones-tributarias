import { renderToString } from 'react-dom/server'
import { MemoryRouter } from 'react-router'
import { describe, expect, it, vi } from 'vitest'
import app from '../App.tsx?raw'
import { Contexto, type ContextoAuth } from '../auth/contexto'
import type { Perfil } from '../auth/estado'
import { navPorRol } from '../auth/navegacion'
import CalificacionesPage from '../paginas/CalificacionesPage'
import {
  COLUMNAS_FACTOR,
  LOTE_EXPORTACION,
  MENSAJE_EXPORTAR_CAMBIO,
  TOPE_EXPORTACION,
  consultarTodasParaExportar,
  type FilaCalificacion,
  type FiltrosCalificaciones,
} from './consulta'
import fuenteExportar from './exportar.ts?raw'
import {
  BOM_UTF8,
  ENCABEZADOS_EXPORTACION,
  SALTO_LINEA_CSV,
  blobCsvCalificaciones,
  celdaTextoCsv,
  ejecutarExportacion,
  estadoBotonExportar,
  filaACeldasCsv,
  generarCsvCalificaciones,
  nombreArchivoExportacion,
  textoExportado,
} from './exportar'
import type { FuenteCalificaciones } from './fuente'
import type { FuenteMantencion } from './fuenteMantencion'

// La página importa el cliente único; en estas pruebas de renderizado se usa una fuente falsa.
vi.mock('../lib/supabase', () => ({ supabase: {} }))

// HU-15 · RF-18, RF-19 y OWASP A03-c (NUAM-35 / NUAM-67)

const HOY = new Date(2026, 11, 11) // 11-dic-2026
const FILTROS: FiltrosCalificaciones = { mercado: 'AC', origen: 'TODOS', ejercicio: 2025 }

const ceros = () => COLUMNAS_FACTOR.map(() => '0.00000000') as (string | null)[]

const fila = (cambios: Partial<FilaCalificacion> = {}): FilaCalificacion => ({
  id: 1,
  ejercicio: 2025,
  mercado: 'AC',
  instrumento: 'ADP',
  fechaPago: '01-04-2025',
  descripcion: 'DIVIDENDO US$ 1,54',
  secuencia: 133947,
  isfut: false,
  origen: 'SISTEMA',
  factorActualizacion: '0.00000000',
  corredorId: null,
  esAjusteLocal: false,
  factores: ceros(),
  ...cambios,
})

const filaVista = (id: number) => ({
  id,
  ejercicio: 2025,
  mercado: 'AC',
  instrumento: 'ADP',
  fecha_pago: '01-04-2025',
  descripcion: `DIVIDENDO ${id}`,
  secuencia_evento: 133947 + id,
  isfut: false,
  origen: 'SISTEMA',
  corredor_id: null,
  es_ajuste_local: false,
  factor_actualizacion: '0.00000000',
  ...Object.fromEntries(COLUMNAS_FACTOR.map((n) => [`f${String(n).padStart(2, '0')}`, n === 8 ? '0.52277431' : null])),
})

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
      then: (
        onFulfilled?: ((v: Respuesta | undefined) => unknown) | null,
        onRejected?: ((e: unknown) => unknown) | null,
      ) => Promise.resolve(respuestas.shift()).then(onFulfilled, onRejected),
    }
    return b
  })
  return { cliente: { from } as never, consultas }
}

describe('HU-15 · A03-c celdaTextoCsv (neutralizarFormula + RFC 4180)', () => {
  it.each([
    ['DIVIDENDO US$ 1,54', 'DIVIDENDO US$ 1,54'],
    ['DIVIDENDO; INF "A"', '"DIVIDENDO; INF ""A"""'],
    ["=CMD|' /C calc'!A0", "'=CMD|' /C calc'!A0"],
    ['+1+1', "'+1+1"],
    ['-2+3', "'-2+3"],
    ['@SUM(1+1)', "'@SUM(1+1)"],
    ['\t=1+1', "'\t=1+1"],
    ['\r=1+1', `"'${'\r'}=1+1"`],
    ['', ''],
    ['=SUM(A1;B1)', `"'=SUM(A1;B1)"`],
  ])('serializa %j como %j', (entrada, esperado) => {
    expect(celdaTextoCsv(entrada)).toBe(esperado)
  })
})

describe('HU-15 · armado del CSV (41 columnas, BOM, CRLF y precisión a 8 decimales)', () => {
  it('encabezado exacto de 41 columnas en el orden de la grilla con Ajuste local aparte', () => {
    expect(ENCABEZADOS_EXPORTACION).toHaveLength(41)
    expect(ENCABEZADOS_EXPORTACION.slice(0, 12)).toEqual([
      'Corredora',
      'Ejercicio',
      'Mercado',
      'Instrumento',
      'Fecha de pago',
      'Descripción',
      'Secuencia',
      'ISFUT',
      'Origen',
      'Ajuste local',
      'Factor de actualización',
      'F8',
    ])
    expect(ENCABEZADOS_EXPORTACION.at(-1)).toBe('F37')
  })

  it('usa BOM UTF-8, separador «;» y CRLF; ningún factor pasa por Number ni parseFloat', async () => {
    const csv = generarCsvCalificaciones([fila()], { 1: 'Corredora X' })
    expect(csv.startsWith(BOM_UTF8)).toBe(true)
    const lineas = csv.slice(1).split(SALTO_LINEA_CSV)
    expect(lineas).toHaveLength(2)
    expect(lineas[0].split(';')).toHaveLength(41)
    expect(lineas[1].split(';')).toHaveLength(41)
    expect(fuenteExportar).not.toMatch(/parseFloat|Number\(/)

    const blob = blobCsvCalificaciones([fila()], { 1: 'Corredora X' })
    expect(blob.type).toBe('text/csv;charset=utf-8')
    const bytes = new Uint8Array(await blob.arrayBuffer())
    expect([...bytes.slice(0, 3)]).toEqual([0xef, 0xbb, 0xbf])
    expect(new TextDecoder('utf-8', { ignoreBOM: true }).decode(bytes)).toBe(csv)
  })

  it('formatea números exactos a 8 decimales con coma y sin separador de miles (useGrouping: false)', () => {
    const factores = COLUMNAS_FACTOR.map(() => null as string | null)
    factores[0] = '0.52277431'
    factores[1] = '0'
    factores[2] = '1'
    const celdas = filaACeldasCsv(
      fila({
        corredorId: 1,
        isfut: true,
        origen: 'MANUAL',
        esAjusteLocal: true,
        factorActualizacion: '1234.5',
        factores,
      }),
      { 1: 'Corredora X' },
    )
    expect(celdas[0]).toBe('Corredora X')
    expect(celdas[7]).toBe('Sí')
    expect(celdas[8]).toBe('Manual')
    expect(celdas[9]).toBe('Sí')
    expect(celdas[10]).toBe('1234,50000000')
    expect(celdas[11]).toBe('0,52277431')
    expect(celdas[12]).toBe('0,00000000')
    expect(celdas[13]).toBe('1,00000000')
    expect(celdas[14]).toBe('')

    // Precisión completa de NUMERIC(18,8) sin pérdida binaria
    const celdasLargas = filaACeldasCsv(fila({ factorActualizacion: '9999999999.12345678' }))
    expect(celdasLargas[10]).toBe('9999999999,12345678')
  })

  it('mapea corredora oficial como «Bolsa», desconocida como «Corredora #id» y neutraliza texto malicioso', () => {
    const oficial = filaACeldasCsv(fila({ corredorId: null, origen: 'SISTEMA', esAjusteLocal: false }))
    expect(oficial[0]).toBe('Bolsa')
    expect(oficial[7]).toBe('No')
    expect(oficial[8]).toBe('Sistema')
    expect(oficial[9]).toBe('No')

    const maliciosa = filaACeldasCsv(
      fila({
        corredorId: 7,
        instrumento: '+NEMO',
        descripcion: '=CMD|\' /C calc\'!A0; "test"',
        origen: 'ARCHIVO',
      }),
      { 7: '@Corredora; X' },
    )
    expect(maliciosa[0]).toBe('"\'@Corredora; X"')
    expect(maliciosa[3]).toBe("'+NEMO")
    expect(maliciosa[5]).toBe(`"'=CMD|' /C calc'!A0; ""test"""`)
    expect(maliciosa[8]).toBe('Archivo')

    const desconocida = filaACeldasCsv(fila({ corredorId: 99 }), {})
    expect(desconocida[0]).toBe('Corredora #99')
  })
})

describe('HU-15 · nombreArchivoExportacion', () => {
  it('incluye mercado, ejercicio, origen y fecha local YYYY-MM-DD', () => {
    expect(nombreArchivoExportacion(FILTROS, HOY)).toBe('calificaciones_AC_2025_todos_2026-12-11.csv')
    expect(nombreArchivoExportacion({ mercado: 'AC', origen: 'MANUAL', ejercicio: 2025 }, HOY)).toBe(
      'calificaciones_AC_2025_manual_2026-12-11.csv',
    )
    expect(nombreArchivoExportacion({ mercado: 'CF', origen: 'ARCHIVO', ejercicio: 2024 }, new Date(2026, 0, 5))).toBe(
      'calificaciones_CF_2024_archivo_2026-01-05.csv',
    )
  })
})

describe('HU-15 · lectura paginada para exportación (Z-13 y desempate único por id)', () => {
  it('constantes de paginación: lotes de 500 y tope de 10.000', () => {
    expect(LOTE_EXPORTACION).toBe(500)
    expect(TOPE_EXPORTACION).toBe(10_000)
  })

  it('resultado de 1 página (4 filas): lee el bloque con count exact y revalida el conteo con head: true', async () => {
    const { cliente, consultas } = clienteFalso([
      { data: [filaVista(1), filaVista(2), filaVista(3), filaVista(4)], count: 4, error: null, status: 200 },
      { data: null, count: 4, error: null, status: 200 },
    ])
    const r = await consultarTodasParaExportar(cliente, FILTROS, { hoy: HOY })
    expect(r).toMatchObject({ ok: true, total: 4 })
    if (r.ok) expect(r.filas.map((f) => f.id)).toEqual([1, 2, 3, 4])
    expect(consultas).toHaveLength(2)
    expect(consultas[0][1][2]).toEqual({ count: 'exact' })
    expect(consultas[0].at(-1)).toEqual(['range', 0, 499])
    expect(consultas[1][1]).toEqual(['select', 'id', { count: 'exact', head: true }])
  })

  it('resultado multipágina (1.250 filas en bloques de 500): 3 bloques secuenciales + conteo final head: true', async () => {
    const bloque = (inicio: number, largo: number) => Array.from({ length: largo }, (_, i) => filaVista(inicio + i))
    const { cliente, consultas } = clienteFalso([
      { data: bloque(1, 500), count: 1250, error: null, status: 206 },
      { data: bloque(501, 500), count: null, error: null, status: 206 },
      { data: bloque(1001, 250), count: null, error: null, status: 206 },
      { data: null, count: 1250, error: null, status: 200 },
    ])
    const avances: [number, number][] = []
    const r = await consultarTodasParaExportar(cliente, FILTROS, {
      hoy: HOY,
      alAvanzar: (c, t) => avances.push([c, t]),
    })
    expect(r.ok).toBe(true)
    if (!r.ok) throw new Error('debía exportar')
    expect(r.filas).toHaveLength(1250)
    expect(r.filas[0].id).toBe(1)
    expect(r.filas[1249].id).toBe(1250)
    expect(avances).toEqual([
      [500, 1250],
      [1000, 1250],
      [1250, 1250],
    ])
    expect(consultas).toHaveLength(4)
    expect(consultas.slice(0, 3).map((c) => c.at(-1))).toEqual([
      ['range', 0, 499],
      ['range', 500, 999],
      ['range', 1000, 1499],
    ])
    // Solo el primer bloque pide count: 'exact'; los intermedios no; al final se revalida con head: true
    expect(consultas[0][1][2]).toEqual({ count: 'exact' })
    expect(consultas[1][1][2]).toBeUndefined()
    expect(consultas[2][1][2]).toBeUndefined()
    expect(consultas[3][1]).toEqual(['select', 'id', { count: 'exact', head: true }])
  })

  it('ordena cada bloque terminando siempre en la columna única id (sin duplicados ni saltos)', async () => {
    const bloque = (inicio: number, largo: number) => Array.from({ length: largo }, (_, i) => filaVista(inicio + i))
    const { cliente, consultas } = clienteFalso([
      { data: bloque(1, 500), count: 600, error: null, status: 206 },
      { data: bloque(501, 100), count: null, error: null, status: 206 },
      { data: null, count: 600, error: null, status: 200 },
    ])
    const r = await consultarTodasParaExportar(cliente, FILTROS, { hoy: HOY })
    expect(r.ok).toBe(true)
    expect(consultas).toHaveLength(3)
    for (const pasos of consultas.slice(0, 2)) {
      const ordenes = pasos.filter((p) => p[0] === 'order')
      expect(ordenes.map((p) => p[1])).toEqual([
        'ejercicio',
        'mercado',
        'instrumento',
        'fecha_pago_orden',
        'secuencia_evento',
        'id',
      ])
      expect(ordenes[0][2]).toEqual({ ascending: false })
      expect(ordenes.at(-1)?.[1]).toBe('id')
    }
  })

  it('lectura consistente (a): si aparece un id repetido entre bloques, falla con MENSAJE_EXPORTAR_CAMBIO y no descarga', async () => {
    const { cliente, consultas } = clienteFalso([
      { data: [filaVista(1), filaVista(2), filaVista(3)], count: 5, error: null, status: 206 },
      // El id 3 se repite en el segundo bloque por un INSERT concurrente
      { data: [filaVista(3), filaVista(4)], count: null, error: null, status: 206 },
    ])
    const descargar = vi.fn()
    const r = await ejecutarExportacion(
      FILTROS,
      {},
      (f, op) => consultarTodasParaExportar(cliente, f, { ...op, lote: 3 }),
      descargar,
      { hoy: HOY },
    )
    expect(r).toEqual({
      ok: false,
      cancelado: false,
      mensaje: 'Los datos cambiaron mientras se exportaba. Intenta de nuevo.',
    })
    expect(MENSAJE_EXPORTAR_CAMBIO).toBe('Los datos cambiaron mientras se exportaba. Intenta de nuevo.')
    expect(descargar).not.toHaveBeenCalled()
    // Al detectar duplicado no hace falta la consulta head final
    expect(consultas).toHaveLength(2)
  })

  it('lectura consistente (b): si el conteo exacto final difiere de las filas leídas, falla y no descarga', async () => {
    const { cliente, consultas } = clienteFalso([
      { data: [filaVista(1), filaVista(2), filaVista(3)], count: 5, error: null, status: 206 },
      { data: [filaVista(4), filaVista(5)], count: null, error: null, status: 206 },
      // Un analista grabó una fila más mientras se exportaba: el conteo final pasa a 6
      { data: null, count: 6, error: null, status: 200 },
    ])
    const descargar = vi.fn()
    const r = await ejecutarExportacion(
      FILTROS,
      {},
      (f, op) => consultarTodasParaExportar(cliente, f, { ...op, lote: 3 }),
      descargar,
      { hoy: HOY },
    )
    expect(r).toEqual({
      ok: false,
      cancelado: false,
      mensaje: 'Los datos cambiaron mientras se exportaba. Intenta de nuevo.',
    })
    expect(descargar).not.toHaveBeenCalled()
    expect(consultas).toHaveLength(3)
    expect(consultas[2][1]).toEqual(['select', 'id', { count: 'exact', head: true }])
  })

  it('total superior a TOPE_EXPORTACION (10.001): rechaza sin pedir páginas siguientes', async () => {
    const { cliente, consultas } = clienteFalso([{ data: [filaVista(1)], count: 10_001, error: null, status: 206 }])
    const r = await consultarTodasParaExportar(cliente, FILTROS, { hoy: HOY })
    expect(r).toMatchObject({ ok: false, motivo: 'limite' })
    if (!r.ok) expect(r.mensaje).toContain('10.000')
    expect(consultas).toHaveLength(1)
  })

  it('error de red o servidor en la página 2: detiene la lectura sin detalle técnico', async () => {
    const bloque = Array.from({ length: 500 }, (_, i) => filaVista(i + 1))
    const { cliente, consultas } = clienteFalso([
      { data: bloque, count: 1000, error: null, status: 206 },
      { data: null, count: null, error: { code: '57014', message: 'statement timeout' }, status: 500 },
    ])
    const r = await consultarTodasParaExportar(cliente, FILTROS, { hoy: HOY })
    expect(r).toMatchObject({ ok: false, motivo: 'servidor' })
    expect(JSON.stringify(r)).not.toContain('57014')
    expect(consultas).toHaveLength(2)
  })

  it('cancelación con AbortSignal: detiene antes del siguiente bloque y no dispara descarga', async () => {
    const ac = new AbortController()
    const bloque = Array.from({ length: 500 }, (_, i) => filaVista(i + 1))
    const { cliente, consultas } = clienteFalso([
      { data: bloque, count: 1000, error: null, status: 206 },
      { data: bloque, count: null, error: null, status: 206 },
    ])
    const descargar = vi.fn()
    const r = await ejecutarExportacion(
      FILTROS,
      {},
      (f, op) =>
        consultarTodasParaExportar(cliente, f, {
          ...op,
          alAvanzar: () => ac.abort(),
        }),
      descargar,
      { hoy: HOY, senal: ac.signal },
    )
    expect(r).toEqual({ ok: false, cancelado: true, mensaje: '' })
    expect(descargar).not.toHaveBeenCalled()
    expect(consultas).toHaveLength(1)
  })

  it('ejecutarExportacion descarga el CSV con el nombre exacto si todo sale bien, y no descarga ante error', async () => {
    const descargar = vi.fn()
    const ok = await ejecutarExportacion(
      FILTROS,
      { 1: 'Corredora X' },
      async () => ({ ok: true, filas: [fila({ corredorId: 1 })], total: 1 }),
      descargar,
      { hoy: HOY },
    )
    expect(ok).toEqual({ ok: true, total: 1, nombre: 'calificaciones_AC_2025_todos_2026-12-11.csv' })
    expect(descargar).toHaveBeenCalledTimes(1)
    expect(descargar.mock.calls[0][1]).toBe('calificaciones_AC_2025_todos_2026-12-11.csv')

    const descargarError = vi.fn()
    const err = await ejecutarExportacion(
      FILTROS,
      {},
      async () => ({ ok: false, motivo: 'red', mensaje: 'No se pudo exportar el archivo.' }),
      descargarError,
      { hoy: HOY },
    )
    expect(err).toEqual({ ok: false, cancelado: false, mensaje: 'No se pudo exportar el archivo.' })
    expect(descargarError).not.toHaveBeenCalled()
  })
})

describe('HU-15 · estados del botón Exportar CSV', () => {
  it('cubre listo (1 y N), sin resultados, cargando, sobre el tope y exportando con avance', () => {
    expect(estadoBotonExportar('listo', 4, null)).toEqual({
      habilitado: true,
      textoBoton: 'Exportar CSV',
      nota: 'Exporta las 4 calificaciones de los filtros aplicados (CSV para Excel).',
    })
    expect(estadoBotonExportar('listo', 1, null).nota).toBe('Exporta la 1 calificación de los filtros aplicados (CSV para Excel).')
    expect(estadoBotonExportar('listo', 0, null)).toEqual({
      habilitado: false,
      textoBoton: 'Exportar CSV',
      nota: 'No hay registros para exportar con los filtros actuales.',
    })
    expect(estadoBotonExportar('cargando', 0, null).habilitado).toBe(false)
    expect(estadoBotonExportar('listo', 10_001, null)).toEqual({
      habilitado: false,
      textoBoton: 'Exportar CSV',
      nota: 'El resultado supera 10.000 filas; acota los filtros para exportar.',
    })
    expect(estadoBotonExportar('listo', 1250, { cargadas: 500, total: 1250 })).toEqual({
      habilitado: false,
      textoBoton: 'Exportando… (500 de 1.250)',
      nota: 'Generando archivo CSV, espera un momento.',
    })
    expect(textoExportado(1)).toBe('Archivo exportado · 1 calificación.')
    expect(textoExportado(1250)).toBe('Archivo exportado · 1.250 calificaciones.')
  })
})

describe('HU-15 · CalificacionesPage por rol y rutas de solo lectura', () => {
  const fuenteVacia: FuenteCalificaciones = {
    consultar: () => new Promise(() => {}),
    exportar: () => new Promise(() => {}),
    catalogos: () => new Promise(() => {}),
    suscribir: () => () => {},
  }
  const mantencionVacia: FuenteMantencion = {
    cargar: () => new Promise(() => {}),
    modificarPorMontos: vi.fn(),
    modificarPorFactores: vi.fn(),
    eliminar: vi.fn(),
  }

  function renderizarComo(rol: Perfil['rol']): string {
    const perfil: Perfil = {
      id: `u-${rol}`,
      nombre: rol === 'auditor' ? 'Jorge Silva' : rol === 'analista' ? 'María Pérez' : 'Paula Díaz',
      correo: `${rol}@nuam.example`,
      rol,
      activo: true,
      corredora: rol === 'analista' ? { id: 1, razonSocial: 'Corredora X' } : null,
      consentimientoEn: '2026-11-13T00:00:00Z',
    }
    const auth: ContextoAuth = {
      estado: { tipo: 'listo', perfil, aal: rol === 'administrador' ? 'aal2' : 'aal1' },
      avisoLogin: null,
      iniciarSesion: async () => null,
      cerrarSesion: async () => {},
      enrolarTotp: async () => ({ error: 'no' }),
      verificarTotp: async () => null,
      aceptarConsentimiento: async () => null,
    }
    return renderToString(
      <Contexto.Provider value={auth}>
        <MemoryRouter initialEntries={['/calificaciones']}>
          <CalificacionesPage fuente={fuenteVacia} mantencion={mantencionVacia} />
        </MemoryRouter>
      </Contexto.Provider>,
    )
  }

  it('auditor: ve Exportar CSV y texto de solo lectura; cero botones de modificación ni radios', () => {
    const html = renderizarComo('auditor')
    expect(html).toContain('Vista de solo lectura de todas las calificaciones (oficiales y de cada corredora).')
    expect(html).toContain('>Exportar CSV</button>')
    expect(html).toContain('aria-describedby="')
    expect(html).toContain('No hay registros para exportar con los filtros actuales.')
    for (const prohibido of [
      'Ingresar calificación',
      '>Modificar<',
      '>Eliminar<',
      '>Copiar<',
      'Carga x Factor',
      'Carga x Monto',
      'Publicar calificación',
      '>Corregir<',
      '>Retirar<',
      'type="radio"',
    ]) {
      expect(html).not.toContain(prohibido)
    }
  })

  it('analista: conserva sus 6 botones y NO ve Exportar CSV', () => {
    const html = renderizarComo('analista')
    for (const boton of ['Modificar', 'Copiar', 'Eliminar', 'Carga x Factor', 'Carga x Monto', 'Ingresar calificación']) {
      expect(html).toContain(boton)
    }
    expect(html).not.toContain('Exportar CSV')
  })

  it('administrador: conserva sus 3 botones y NO ve Exportar CSV', () => {
    const html = renderizarComo('administrador')
    for (const boton of ['Corregir', 'Retirar', 'Publicar calificación']) {
      expect(html).toContain(boton)
    }
    expect(html).not.toContain('Exportar CSV')
  })

  it('el auditor solo tiene Calificaciones y Bitácora en el menú, y ninguna ruta de escritura lo incluye', () => {
    expect(navPorRol('auditor').map((m) => m.ruta)).toEqual(['/calificaciones', '/bitacora'])
    const rutasEscritura = [
      '/calificaciones/nueva',
      '/calificaciones/carga',
      '/calificaciones/carga-montos',
      '/calificaciones/:id/modificar',
      '/calificaciones/:id/copiar',
      '/calificaciones/oficial/nueva',
      '/calificaciones/:id/corregir',
      '/usuarios',
    ]
    for (const ruta of rutasEscritura) {
      const bloque = new RegExp(`path="${ruta.replace(/[/:]/g, '\\$&')}"[\\s\\S]{0,180}?<SoloRoles roles=\\{\\[([^\\]]+)\\]\\}>`).exec(app)
      expect(bloque, `ruta ${ruta} debe tener SoloRoles`).not.toBeNull()
      expect(bloque?.[1]).not.toContain('auditor')
    }
  })
})
