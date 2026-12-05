import { useEffect, useId, useMemo, useRef, useState, type ChangeEvent } from 'react'
import { Link, useNavigate } from 'react-router'
import { puedeGrabarCarga, rutaUnica, unirErrores, type ErrorCelda } from '../calificaciones/carga'
import { DialogoFormato, type EstadoNombres } from '../calificaciones/DialogoFormato'
import { FUENTE_CARGA, type FuenteCarga } from '../calificaciones/fuenteCarga'
import { Aviso } from '../componentes/PantallaAcceso'
import { leerArchivo, type ResultadoCsv } from '../lib/csv'
import { descargarArchivo } from '../lib/descarga'
import {
  blobEjemplo,
  COLUMNAS_CSV,
  ENCABEZADO_EJEMPLO,
  mensajeDemasiadoGrande,
  NOMBRE_EJEMPLO,
  PARRAFO_ARCHIVO,
  TAMANO_MAXIMO,
} from '../lib/formatoCsv'

/**
 * HU-11 · «Carga x Factor» (RF-11, D27 A-7). Solo el analista (la ruta usa
 * SoloRoles y la base lo exige otra vez).
 *  1. Elegir un .csv de hasta 10 MB (TAMANO_MAXIMO).
 *  2. Leerlo en el navegador (csv.ts) y mostrar TODAS las filas, virtualizadas.
 *  3. Con cero errores en el navegador, validar en la base (validar_carga_factores).
 *  4. Con cero errores en las dos capas, Grabar sube el archivo a Storage y llama
 *     a grabar_carga_factores (todo o nada).
 * Los errores de las dos capas se unen sin repetir el par (fila, columna).
 * HU-12 · «Ver formato» abre el diálogo del contrato (D30 F-3 y F-6) y
 * «Descargar ejemplo» genera el .csv de ejemplo en el navegador (F-4). Los
 * textos y límites salen de formatoCsv.ts (F-2).
 */

type Fase =
  | { tipo: 'inicio' }
  | { tipo: 'leyendo' }
  | { tipo: 'validando' }
  | { tipo: 'lista' }
  | { tipo: 'grabando' }

const ALTO_FILA = 40
const MARGEN_FILAS = 12
const COLUMNAS_FILA = new Set<string>(COLUMNAS_CSV)

const numero = (n: number) => n.toLocaleString('es-CL')

export default function CargaFactoresPage({ fuente = FUENTE_CARGA }: { fuente?: FuenteCarga }) {
  const id = useId()
  const navegar = useNavigate()
  const entrada = useRef<HTMLInputElement>(null)
  const [archivo, setArchivo] = useState<File | null>(null)
  const [lectura, setLectura] = useState<ResultadoCsv | null>(null)
  const [erroresBase, setErroresBase] = useState<ErrorCelda[]>([])
  const [validadaEnBase, setValidadaEnBase] = useState(false)
  const [fase, setFase] = useState<Fase>({ tipo: 'inicio' })
  const [aviso, setAviso] = useState<string | null>(null)
  const [destino, setDestino] = useState<{ fila: number; columna: string } | null>(null)
  const [verFormato, setVerFormato] = useState(false)
  const [nombres, setNombres] = useState<Record<number, string>>({})
  const [estadoNombres, setEstadoNombres] = useState<EstadoNombres | null>(null)
  const botonFormato = useRef<HTMLButtonElement>(null)
  const devolverFoco = useRef(false)

  function abrirFormato() {
    setVerFormato(true)
    // Los nombres de F8 a F37 se leen una sola vez, al abrir por primera vez (o de nuevo si fallaron)
    if (estadoNombres === 'listo' || estadoNombres === 'cargando') return
    setEstadoNombres('cargando')
    fuente
      .nombresFactores()
      .then((n) => {
        setNombres(n)
        setEstadoNombres(Object.keys(n).length > 0 ? 'listo' : 'error')
      })
      .catch(() => setEstadoNombres('error'))
  }

  function cerrarFormato() {
    devolverFoco.current = true
    setVerFormato(false)
  }

  // El foco vuelve a «Ver formato» cuando el diálogo ya se cerró: mientras está
  // abierto con showModal(), el resto de la página es inerte y focus() no hace nada
  useEffect(() => {
    if (verFormato || !devolverFoco.current) return
    devolverFoco.current = false
    botonFormato.current?.focus()
  }, [verFormato])

  const errores = useMemo(() => unirErrores(lectura?.errores ?? [], erroresBase), [lectura, erroresBase])
  const porCelda = useMemo(() => {
    const m = new Map<string, string>()
    for (const e of errores) if (!m.has(`${e.fila}|${e.columna}`)) m.set(`${e.fila}|${e.columna}`, e.mensaje)
    return m
  }, [errores])
  const porFila = useMemo(() => {
    const m = new Map<number, ErrorCelda[]>()
    for (const e of errores) m.set(e.fila, [...(m.get(e.fila) ?? []), e])
    return m
  }, [errores])
  const filasConError = porFila.size
  const ocupado = fase.tipo === 'leyendo' || fase.tipo === 'validando' || fase.tipo === 'grabando'
  const grabable = !!lectura && puedeGrabarCarga(lectura.filas.length, errores, validadaEnBase) && !ocupado

  async function elegir(e: ChangeEvent<HTMLInputElement>) {
    const f = e.target.files?.[0] ?? null
    e.target.value = '' // permite volver a elegir el mismo archivo corregido
    setAviso(null)
    setLectura(null)
    setErroresBase([])
    setValidadaEnBase(false)
    setArchivo(f)
    if (!f) return setFase({ tipo: 'inicio' })
    // A-7 y S1: solo .csv, hasta TAMANO_MAXIMO
    if (!/\.csv$/i.test(f.name)) {
      setFase({ tipo: 'inicio' })
      return setAviso('El archivo debe ser un .csv (separado por punto y coma). Los .xlsx, .txt u otros no se aceptan.')
    }
    if (f.size > TAMANO_MAXIMO) {
      setFase({ tipo: 'inicio' })
      return setAviso(mensajeDemasiadoGrande(f.size))
    }
    setFase({ tipo: 'leyendo' })
    const r = await leerArchivo(f)
    setLectura(r)
    if (r.erroresArchivo.length > 0 || r.errores.length > 0) return setFase({ tipo: 'lista' })
    // Sin errores en el navegador: la base revisa lo que solo ella sabe (A-4)
    setFase({ tipo: 'validando' })
    const v = await fuente.validar(r.filas)
    if (!v.ok) {
      setAviso(v.mensaje)
      return setFase({ tipo: 'lista' })
    }
    setErroresBase(v.errores)
    setValidadaEnBase(true)
    setFase({ tipo: 'lista' })
  }

  async function grabar() {
    if (!archivo || !lectura || !grabable) return
    setAviso(null)
    setFase({ tipo: 'grabando' })
    const corredor = await fuente.miCorredora()
    if (corredor === null) {
      setFase({ tipo: 'lista' })
      return setAviso('No se pudo leer tu corredora. Vuelve a entrar e intenta de nuevo.')
    }
    const ruta = rutaUnica(corredor, archivo.name)
    const s = await fuente.subir(ruta, archivo)
    if (!s.ok) {
      setFase({ tipo: 'lista' })
      return setAviso(s.mensaje)
    }
    const g = await fuente.grabar(archivo.name, ruta, lectura.filas)
    if (!g.ok) {
      setFase({ tipo: 'lista' })
      // A-7: el archivo quedó en Storage sin carga; es un rastro del intento y no afecta a los datos
      return setAviso(`${g.mensaje} El archivo quedó guardado en la carpeta de tu corredora, sin carga: no cambia ningún dato.`)
    }
    navegar('/calificaciones', {
      state: { aviso: `Carga grabada · ${numero(g.insertadas)} ${g.insertadas === 1 ? 'nueva' : 'nuevas'} · ${numero(g.actualizadas)} ${g.actualizadas === 1 ? 'actualizada' : 'actualizadas'}` },
    })
  }

  return (
    <>
      <header className="contenido-encabezado">
        <h1 className="contenido-titulo">Carga x Factor</h1>
        <p className="contenido-texto">
          Sube un archivo CSV con los factores de muchas calificaciones, revísalo y grábalo. Las que ya existen se actualizan por su llave (ejercicio,
          mercado, instrumento, fecha de pago y secuencia). Nada se graba hasta que pulsas Grabar.
        </p>
      </header>

      <section className="tarjeta carga-elegir" aria-labelledby={`${id}-elegir`}>
        <h2 className="ingreso-subtitulo" id={`${id}-elegir`}>
          Archivo
        </h2>
        <p className="contenido-texto">{PARRAFO_ARCHIVO}</p>
        <code className="carga-encabezado" tabIndex={0} aria-label="Encabezado del archivo">
          {ENCABEZADO_EJEMPLO}
        </code>
        <div className="carga-formato">
          <button ref={botonFormato} type="button" className="boton boton-secundario" onClick={abrirFormato} aria-haspopup="dialog">
            Ver formato
          </button>
          <button type="button" className="boton boton-secundario" onClick={() => descargarArchivo(blobEjemplo(), NOMBRE_EJEMPLO)}>
            Descargar ejemplo
          </button>
        </div>
        <div className="carga-elegir-fila">
          <input
            ref={entrada}
            id={`${id}-archivo`}
            className="sr-only"
            type="file"
            accept=".csv,text/csv"
            onChange={(e) => void elegir(e)}
            disabled={ocupado}
          />
          <label htmlFor={`${id}-archivo`} className={`boton boton-secundario${ocupado ? ' boton-deshabilitado' : ''}`} aria-disabled={ocupado || undefined}>
            {archivo ? 'Elegir otro archivo' : 'Elegir archivo'}
          </label>
          {archivo && (
            <p className="carga-archivo" title={archivo.name}>
              <span className="carga-archivo-nombre">{archivo.name}</span>
              {lectura && lectura.erroresArchivo.length === 0 && (
                <span className="carga-archivo-resumen tabular">
                  {numero(lectura.vista.length)} {lectura.vista.length === 1 ? 'fila' : 'filas'} · {numero(filasConError)} con errores
                </span>
              )}
            </p>
          )}
        </div>
      </section>

      {aviso && <Aviso tono="error">{aviso}</Aviso>}
      {lectura?.erroresArchivo.map((m) => (
        <Aviso key={m} tono="error">
          {m} Corrige el archivo y vuelve a elegirlo.
        </Aviso>
      ))}

      {/* La región viva queda montada siempre: si se inserta ya con texto, los lectores de pantalla no la anuncian */}
      <div role="status">
        {ocupado && (
          <p className="carga-estado">
            <span className="carga-girador" aria-hidden="true" />
            {fase.tipo === 'leyendo'
              ? 'Leyendo el archivo…'
              : fase.tipo === 'validando'
                ? 'Validando en la base… puede tardar hasta un minuto.'
                : 'Grabando la carga… puede tardar hasta un minuto. No cierres esta página.'}
          </p>
        )}
      </div>

      {lectura && lectura.erroresArchivo.length === 0 && (
        <VistaPrevia
          lectura={lectura}
          errores={errores}
          porCelda={porCelda}
          porFila={porFila}
          destino={destino}
          onIr={(e) => setDestino({ fila: e.fila, columna: e.columna })}
        />
      )}

      {verFormato && <DialogoFormato nombres={nombres} estadoNombres={estadoNombres ?? 'cargando'} alCerrar={cerrarFormato} />}

      <div className="ingreso-acciones">
        <Link to="/calificaciones" className="boton boton-secundario">
          Cancelar
        </Link>
        <button type="button" className="boton boton-primario" disabled={!grabable} onClick={() => void grabar()} aria-describedby={`${id}-nota`}>
          {fase.tipo === 'grabando' ? 'Grabando…' : 'Grabar'}
        </button>
        <p className="ingreso-nota" id={`${id}-nota`}>
          {!lectura
            ? 'Elige un archivo para ver la vista previa.'
            : lectura.erroresArchivo.length > 0
              ? 'El archivo no se pudo leer.'
              : errores.length > 0
                ? 'Corrige las filas marcadas y vuelve a elegir el archivo.'
                : !validadaEnBase
                  ? 'Falta la validación en la base.'
                  : 'Listo para grabar: no se encontraron errores.'}
        </p>
      </div>
    </>
  )
}

function VistaPrevia({
  lectura,
  errores,
  porCelda,
  porFila,
  destino,
  onIr,
}: {
  lectura: ResultadoCsv
  errores: ErrorCelda[]
  porCelda: Map<string, string>
  porFila: Map<number, ErrorCelda[]>
  destino: { fila: number; columna: string } | null
  onIr: (e: ErrorCelda) => void
}) {
  const id = useId()
  const caja = useRef<HTMLDivElement>(null)
  const [desplazado, setDesplazado] = useState(0)
  const [altoVisible, setAltoVisible] = useState(480)
  const filas = lectura.vista
  const filasConError = porFila.size

  useEffect(() => {
    const c = caja.current
    if (!c) return
    const medir = () => setAltoVisible(c.clientHeight)
    medir()
    const ro = new ResizeObserver(medir)
    ro.observe(c)
    return () => ro.disconnect()
  }, [])

  // «Ir al primer error» (y los enlaces de la lista): lleva la fila a la vista y pone el foco en la celda
  useEffect(() => {
    if (!destino || !caja.current) return
    const i = filas.findIndex((f) => f.fila === destino.fila)
    if (i < 0) return
    caja.current.scrollTop = Math.max(0, i * ALTO_FILA - ALTO_FILA * 2)
    setDesplazado(caja.current.scrollTop)
    requestAnimationFrame(() =>
      requestAnimationFrame(() => {
        const celda = document.getElementById(`${id}-${destino.fila}-${COLUMNAS_FILA.has(destino.columna) ? destino.columna : 'ESTADO'}`)
        // «center», no «nearest»: con «nearest» la celda queda al borde de la ventana, tapada por la barra fija de Grabar
        celda?.scrollIntoView({ block: 'center', inline: 'center' })
        celda?.focus({ preventScroll: true })
      }),
    )
  }, [destino, filas, id])

  const desde = Math.max(0, Math.floor(desplazado / ALTO_FILA) - MARGEN_FILAS)
  const hasta = Math.min(filas.length, Math.ceil((desplazado + altoVisible) / ALTO_FILA) + MARGEN_FILAS)
  const visibles = filas.slice(desde, hasta)
  const lista = errores.slice(0, 100)

  return (
    <section className="tarjeta tabla-tarjeta carga-vista" aria-labelledby={`${id}-titulo`}>
      <div className="carga-vista-encabezado">
        <h2 className="ingreso-subtitulo" id={`${id}-titulo`}>
          Vista previa
        </h2>
        <p className={filasConError ? 'carga-resumen carga-resumen-error' : 'carga-resumen'} aria-live="polite">
          <strong className="tabular">{numero(filas.length)}</strong> {filas.length === 1 ? 'fila' : 'filas'} ·{' '}
          <strong className="tabular">{numero(filasConError)}</strong> con errores
        </p>
        {errores.length > 0 && (
          <button type="button" className="boton boton-secundario" onClick={() => onIr(errores[0])}>
            Ir al primer error
          </button>
        )}
      </div>

      {errores.length > 0 && (
        <details className="carga-errores" open={errores.length <= 20}>
          <summary>
            {numero(errores.length)} {errores.length === 1 ? 'error' : 'errores'}
            {errores.length > lista.length ? ` (se listan los primeros ${lista.length})` : ''}
          </summary>
          <ul>
            {lista.map((e) => (
              <li key={`${e.fila}|${e.columna}`}>
                <button type="button" className="boton-texto" onClick={() => onIr(e)}>
                  Fila {e.fila} · {COLUMNAS_FILA.has(e.columna) ? e.columna : 'fila completa'}
                </button>
                <span>{e.mensaje}</span>
              </li>
            ))}
          </ul>
        </details>
      )}

      <p className="desliza-aviso" aria-hidden="true">
        Desliza la tabla hacia los lados para ver los factores F8 a F37.
      </p>
      <div
        ref={caja}
        className="tabla-desplazable carga-tabla-caja"
        tabIndex={0}
        role="region"
        aria-label={`Filas del archivo (${numero(filas.length)})`}
        onScroll={(e) => setDesplazado(e.currentTarget.scrollTop)}
      >
        <table className="tabla carga-tabla" aria-rowcount={filas.length + 1}>
          <thead>
            <tr aria-rowindex={1}>
              <th scope="col" className="carga-col-fila">
                Fila
              </th>
              <th scope="col">Estado</th>
              {COLUMNAS_CSV.map((c) => (
                <th key={c} scope="col" className={c.startsWith('F') && c !== 'FEC_PAGO' ? 'num' : undefined}>
                  {c}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {desde > 0 && <tr aria-hidden="true" style={{ height: desde * ALTO_FILA }} />}
            {visibles.map((f, i) => {
              const deFila = porFila.get(f.fila) ?? []
              const deLaFila = deFila.filter((e) => !COLUMNAS_FILA.has(e.columna))
              return (
                <tr key={f.fila} aria-rowindex={desde + i + 2} className={deFila.length ? 'fila-con-error' : undefined}>
                  <th scope="row" className="carga-col-fila tabular">
                    {f.fila}
                  </th>
                  <td id={`${id}-${f.fila}-ESTADO`} tabIndex={-1} className="carga-col-estado">
                    {deFila.length ? (
                      <span className="carga-estado-error" title={deLaFila.map((e) => e.mensaje).join(' ') || undefined}>
                        Con error{deLaFila.length ? `: ${deLaFila.map((e) => e.mensaje).join(' ')}` : ''}
                      </span>
                    ) : (
                      <span className="etiqueta origen-sistema">Lista</span>
                    )}
                  </td>
                  {COLUMNAS_CSV.map((c) => {
                    const err = porCelda.get(`${f.fila}|${c}`)
                    const valor = f.celdas[c]
                    const esFactor = c.startsWith('F') && c !== 'FEC_PAGO'
                    return (
                      <td
                        key={c}
                        id={`${id}-${f.fila}-${c}`}
                        tabIndex={err ? -1 : undefined}
                        className={[esFactor ? 'num tabular' : '', c === 'DESCRIPCION' ? 'carga-col-descripcion' : '', err ? 'celda-error' : '']
                          .filter(Boolean)
                          .join(' ') || undefined}
                        title={err ?? (c === 'DESCRIPCION' && valor.length > 40 ? valor : undefined)}
                      >
                        {valor || (esFactor ? <span className="carga-vacio">0</span> : '')}
                        {err && <span className="sr-only"> (error: {err})</span>}
                      </td>
                    )
                  })}
                </tr>
              )
            })}
            {hasta < filas.length && <tr aria-hidden="true" style={{ height: (filas.length - hasta) * ALTO_FILA }} />}
          </tbody>
        </table>
      </div>
    </section>
  )
}
