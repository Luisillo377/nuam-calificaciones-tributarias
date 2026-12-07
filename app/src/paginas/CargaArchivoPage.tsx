import { useEffect, useId, useMemo, useRef, useState, type ChangeEvent } from 'react'
import { Link, useNavigate } from 'react-router'
import { puedeGrabarCarga, rutaUnica, unirErrores, type ErrorCelda, type FilaCarga, type FilaMontos } from '../calificaciones/carga'
import { crearRetornoFoco, leerNombres, type EstadoNombres } from '../calificaciones/cargaPantalla'
import { DialogoFormato } from '../calificaciones/DialogoFormato'
import { FUENTE_CARGA, type FuenteCarga } from '../calificaciones/fuenteCarga'
import { Aviso } from '../componentes/PantallaAcceso'
import { leerArchivo, leerArchivoMontos, type ResultadoCsv } from '../lib/csv'
import { descargarArchivo } from '../lib/descarga'
import { formatearFactor, formatearMonto } from '../lib/formato'
import { blobEjemploDe, FORMATOS_CARGA, mensajeDemasiadoGrande, TAMANO_MAXIMO, type FormatoCarga, type TipoCarga } from '../lib/formatoCsv'

/**
 * HU-11 · «Carga x Factor» (RF-11, D27 A-7) y HU-13 · «Carga x Monto» (RF-12,
 * D31 C-8): UNA página con el tipo de carga. Solo el analista (la ruta usa
 * SoloRoles y la base lo exige otra vez).
 *  1. Elegir un .csv de hasta 10 MB (TAMANO_MAXIMO).
 *  2. Leerlo en el navegador (csv.ts) y mostrar TODAS las filas, virtualizadas.
 *  3. Con cero errores en el navegador, revisar en la base:
 *     factores → validar_carga_factores; montos → previsualizar_carga_montos,
 *     que además devuelve los 30 factores calculados de cada fila (C-5).
 *  4. Con cero errores en las dos capas, Grabar sube el archivo a Storage y llama
 *     a grabar_carga_factores o grabar_carga_montos (todo o nada).
 * Los errores de las dos capas se unen sin repetir el par (fila, columna).
 * HU-12 · «Ver formato» abre el diálogo del contrato (D30 F-3 y F-6) y
 * «Descargar ejemplo» genera el .csv de ejemplo en el navegador (F-4). Los
 * textos y límites salen de formatoCsv.ts (F-2), del formato que toca (C-3).
 * «Carga x Factor» se ve exactamente igual que antes de la HU-13.
 *
 * Montos (Figma 23 · «Carga x monto · factores calculados»): cada monto va
 * junto a su factor calculado (M8 · F8 … M37 · F37). Los factores son de la
 * base, con 8 decimales y coma (lib/formato.ts), en columnas marcadas como
 * calculadas y con el nombre oficial de columnas_sii en el encabezado (D6).
 */

type Fase =
  | { tipo: 'inicio' }
  | { tipo: 'leyendo' }
  | { tipo: 'validando' }
  | { tipo: 'lista' }
  | { tipo: 'grabando' }

type Lectura = ResultadoCsv<FilaCarga> | ResultadoCsv<FilaMontos>

const ALTO_FILA = 40
const MARGEN_FILAS = 12

const numero = (n: number) => n.toLocaleString('es-CL')

/** Los textos propios de cada carga; los de «Carga x Factor» son los de la HU-11. */
const TEXTOS: Record<TipoCarga, { intro: string; validando: string; desliza: string; lista: string }> = {
  factores: {
    intro:
      'Sube un archivo CSV con los factores de muchas calificaciones, revísalo y grábalo. Las que ya existen se actualizan por su llave (ejercicio, mercado, instrumento, fecha de pago y secuencia). Nada se graba hasta que pulsas Grabar.',
    validando: 'Validando en la base… puede tardar hasta un minuto.',
    desliza: 'Desliza la tabla hacia los lados para ver los factores F8 a F37.',
    lista: 'Lista',
  },
  montos: {
    intro:
      'Sube un archivo CSV con los montos de la DJ 1948 de muchas calificaciones. La base calcula los 30 factores de cada fila con la misma regla del ingreso por montos; revísalos y graba. Las que ya existen se actualizan por su llave (ejercicio, mercado, instrumento, fecha de pago y secuencia). Nada se graba hasta que pulsas Grabar.',
    validando: 'Calculando los factores en la base… puede tardar hasta un minuto.',
    desliza: 'Desliza la tabla hacia los lados para ver los montos M8 a M37 y sus factores.',
    lista: 'Calculada',
  },
}

export default function CargaArchivoPage({ tipo = 'factores', fuente = FUENTE_CARGA }: { tipo?: TipoCarga; fuente?: FuenteCarga }) {
  const formato = FORMATOS_CARGA[tipo]
  const textos = TEXTOS[tipo]
  const id = useId()
  const navegar = useNavigate()
  const entrada = useRef<HTMLInputElement>(null)
  const [archivo, setArchivo] = useState<File | null>(null)
  const [lectura, setLectura] = useState<Lectura | null>(null)
  const [erroresBase, setErroresBase] = useState<ErrorCelda[]>([])
  const [factoresBase, setFactoresBase] = useState<Map<number, readonly string[]>>(new Map())
  const [validadaEnBase, setValidadaEnBase] = useState(false)
  const [fase, setFase] = useState<Fase>({ tipo: 'inicio' })
  const [aviso, setAviso] = useState<string | null>(null)
  const [destino, setDestino] = useState<{ fila: number; columna: string } | null>(null)
  const [verFormato, setVerFormato] = useState(false)
  const [nombres, setNombres] = useState<Record<number, string>>({})
  const [estadoNombres, setEstadoNombres] = useState<EstadoNombres | null>(null)
  const botonFormato = useRef<HTMLButtonElement>(null)
  const retornoFoco = useRef(crearRetornoFoco())

  function cargarNombres() {
    // Los nombres de F8 a F37 se leen una sola vez (o de nuevo si fallaron)
    if (estadoNombres === 'listo' || estadoNombres === 'cargando') return
    setEstadoNombres('cargando')
    void leerNombres(fuente.nombresFactores).then((r) => {
      setNombres(r.nombres)
      setEstadoNombres(r.estado)
    })
  }

  // Montos: los encabezados de los factores calculados llevan el nombre oficial desde el inicio.
  // Factores: como en la HU-12, se leen al abrir «Ver formato» por primera vez.
  useEffect(() => {
    if (tipo === 'montos') cargarNombres()
    // solo al montar: cargarNombres ya evita lecturas repetidas
    // oxlint-disable-next-line react-hooks/exhaustive-deps
  }, [])

  function abrirFormato() {
    setVerFormato(true)
    cargarNombres()
  }

  function cerrarFormato() {
    retornoFoco.current.marcar()
    setVerFormato(false)
  }

  useEffect(() => {
    retornoFoco.current.alCambiar(verFormato, () => botonFormato.current?.focus())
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
    setFactoresBase(new Map())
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
    const r: Lectura = tipo === 'montos' ? await leerArchivoMontos(f) : await leerArchivo(f)
    setLectura(r)
    if (r.erroresArchivo.length > 0 || r.errores.length > 0) return setFase({ tipo: 'lista' })
    // Sin errores en el navegador: la base revisa lo que solo ella sabe (A-4) y, en montos, calcula los factores (C-5)
    setFase({ tipo: 'validando' })
    if (tipo === 'montos') {
      const v = await fuente.previsualizarMontos(r.filas as FilaMontos[])
      if (!v.ok) {
        setAviso(v.mensaje)
        return setFase({ tipo: 'lista' })
      }
      setErroresBase(v.errores)
      setFactoresBase(v.factores)
    } else {
      const v = await fuente.validar(r.filas as FilaCarga[])
      if (!v.ok) {
        setAviso(v.mensaje)
        return setFase({ tipo: 'lista' })
      }
      setErroresBase(v.errores)
    }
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
    // C-6: los montos se graban con su RPC, que vuelve a calcular los factores; nunca se envían factores
    const g =
      tipo === 'montos'
        ? await fuente.grabarMontos(archivo.name, ruta, lectura.filas as FilaMontos[])
        : await fuente.grabar(archivo.name, ruta, lectura.filas as FilaCarga[])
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
        <h1 className="contenido-titulo">{formato.titulo}</h1>
        <p className="contenido-texto">{textos.intro}</p>
      </header>

      <section className="tarjeta carga-elegir" aria-labelledby={`${id}-elegir`}>
        <h2 className="ingreso-subtitulo" id={`${id}-elegir`}>
          Archivo
        </h2>
        <p className="contenido-texto">{formato.parrafo}</p>
        <code className="carga-encabezado" tabIndex={0} aria-label="Encabezado del archivo">
          {formato.encabezado}
        </code>
        <div className="carga-formato">
          <button ref={botonFormato} type="button" className="boton boton-secundario" onClick={abrirFormato} aria-haspopup="dialog">
            Ver formato
          </button>
          <button type="button" className="boton boton-secundario" onClick={() => descargarArchivo(blobEjemploDe(formato), formato.nombreEjemplo)}>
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
                ? textos.validando
                : 'Grabando la carga… puede tardar hasta un minuto. No cierres esta página.'}
          </p>
        )}
      </div>

      {lectura && lectura.erroresArchivo.length === 0 && (
        <VistaPrevia
          formato={formato}
          textos={textos}
          lectura={lectura}
          errores={errores}
          porCelda={porCelda}
          porFila={porFila}
          factores={factoresBase}
          nombres={nombres}
          destino={destino}
          onIr={(e) => setDestino({ fila: e.fila, columna: e.columna })}
        />
      )}

      {verFormato && <DialogoFormato formato={formato} nombres={nombres} estadoNombres={estadoNombres ?? 'cargando'} alCerrar={cerrarFormato} />}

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

/** Una columna de la tabla: las del archivo y, en montos, el factor calculado junto a cada monto. */
type Columna = { clave: string; tipo: 'cabecera' | 'valor' } | { clave: string; tipo: 'calculado'; indice: number; numero: number }

function columnasDeLaTabla(formato: FormatoCarga): Columna[] {
  const lista: Columna[] = []
  for (const c of formato.columnas) {
    if (c.factor === undefined) lista.push({ clave: c.nombre, tipo: 'cabecera' })
    else {
      lista.push({ clave: c.nombre, tipo: 'valor' })
      if (formato.tipo === 'montos') lista.push({ clave: `F${c.factor}`, tipo: 'calculado', indice: c.factor - 8, numero: c.factor })
    }
  }
  return lista
}

function VistaPrevia({
  formato,
  textos,
  lectura,
  errores,
  porCelda,
  porFila,
  factores,
  nombres,
  destino,
  onIr,
}: {
  formato: FormatoCarga
  textos: (typeof TEXTOS)[TipoCarga]
  lectura: Lectura
  errores: ErrorCelda[]
  porCelda: Map<string, string>
  porFila: Map<number, ErrorCelda[]>
  factores: Map<number, readonly string[]>
  nombres: Record<number, string>
  destino: { fila: number; columna: string } | null
  onIr: (e: ErrorCelda) => void
}) {
  const id = useId()
  const caja = useRef<HTMLDivElement>(null)
  const [desplazado, setDesplazado] = useState(0)
  const [altoVisible, setAltoVisible] = useState(480)
  const filas = lectura.vista
  const filasConError = porFila.size
  const columnasFila = useMemo(() => new Set<string>(formato.columnasCsv), [formato])
  const columnas = useMemo(() => columnasDeLaTabla(formato), [formato])
  const conCalculo = formato.tipo === 'montos'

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
        const celda = document.getElementById(`${id}-${destino.fila}-${columnasFila.has(destino.columna) ? destino.columna : 'ESTADO'}`)
        // «center», no «nearest»: con «nearest» la celda queda al borde de la ventana, tapada por la barra fija de Grabar
        celda?.scrollIntoView({ block: 'center', inline: 'center' })
        celda?.focus({ preventScroll: true })
      }),
    )
  }, [destino, filas, id, columnasFila])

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
                  Fila {e.fila} · {columnasFila.has(e.columna) ? e.columna : 'fila completa'}
                </button>
                <span>{e.mensaje}</span>
              </li>
            ))}
          </ul>
        </details>
      )}

      {conCalculo && (
        <p className="carga-leyenda-calculo">
          <span className="carga-leyenda-muestra" aria-hidden="true" />
          Las columnas F son los factores que calculó la base desde los montos de la fila; no se escriben en el archivo.
        </p>
      )}
      <p className="desliza-aviso" aria-hidden="true">
        {textos.desliza}
      </p>
      <div
        ref={caja}
        className="tabla-desplazable carga-tabla-caja"
        tabIndex={0}
        role="region"
        aria-label={`Filas del archivo (${numero(filas.length)})`}
        onScroll={(e) => setDesplazado(e.currentTarget.scrollTop)}
      >
        <table className={conCalculo ? 'tabla carga-tabla carga-tabla-montos' : 'tabla carga-tabla'} aria-rowcount={filas.length + 1}>
          <thead>
            <tr aria-rowindex={1}>
              <th scope="col" className="carga-col-fila">
                Fila
              </th>
              <th scope="col">Estado</th>
              {columnas.map((c) =>
                c.tipo === 'calculado' ? (
                  <th key={c.clave} scope="col" className="num carga-col-calculada" title={nombres[c.numero]}>
                    <span className="carga-col-codigo">{c.clave} factor</span>
                    {nombres[c.numero] && <span className="carga-col-nombre">{nombres[c.numero]}</span>}
                  </th>
                ) : (
                  <th key={c.clave} scope="col" className={c.tipo === 'valor' ? 'num' : undefined}>
                    {c.clave}
                  </th>
                ),
              )}
            </tr>
          </thead>
          <tbody>
            {desde > 0 && <tr aria-hidden="true" style={{ height: desde * ALTO_FILA }} />}
            {visibles.map((f, i) => {
              const deFila = porFila.get(f.fila) ?? []
              const deLaFila = deFila.filter((e) => !columnasFila.has(e.columna))
              const calculados = factores.get(f.fila)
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
                      <span className="etiqueta origen-sistema">{textos.lista}</span>
                    )}
                  </td>
                  {columnas.map((c) => {
                    if (c.tipo === 'calculado') {
                      const texto = calculados ? formatearFactor(calculados[c.indice]) : null
                      return (
                        <td key={c.clave} className="num tabular carga-col-calculada">
                          {texto ?? <span className="carga-vacio">—</span>}
                        </td>
                      )
                    }
                    const err = porCelda.get(`${f.fila}|${c.clave}`)
                    const esValor = c.tipo === 'valor'
                    // Montos sin error: con puntos de miles, como el Figma y la grilla (RNF-07; texto, sin Number).
                    // Con error, o en factores, el texto tal como viene en el archivo.
                    const valor = conCalculo && esValor && !err && f.celdas[c.clave] ? (formatearMonto(f.celdas[c.clave].trim().replace(',', '.')) ?? f.celdas[c.clave]) : f.celdas[c.clave]
                    return (
                      <td
                        key={c.clave}
                        id={`${id}-${f.fila}-${c.clave}`}
                        tabIndex={err ? -1 : undefined}
                        className={[esValor ? 'num tabular' : '', c.clave === 'DESCRIPCION' ? 'carga-col-descripcion' : '', err ? 'celda-error' : '']
                          .filter(Boolean)
                          .join(' ') || undefined}
                        title={err ?? (c.clave === 'DESCRIPCION' && valor.length > 40 ? valor : undefined)}
                      >
                        {valor || (esValor ? <span className="carga-vacio">0</span> : '')}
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
