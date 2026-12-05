import { useEffect, useId, useMemo, useRef, useState, type FormEvent, type KeyboardEvent, type ReactNode } from 'react'
import { Link, useNavigate } from 'react-router'
import { ejerciciosDisponibles, mercadoPorDefecto } from '../calificaciones/consulta'
import {
  cabeceraParaBase,
  cabeceraPorDefecto,
  construirFactores,
  construirMontos,
  factorAlSalir,
  factoresParaCorregir,
  firmaFormulario,
  motivoNoGrabarFactores,
  puedeGrabar,
  puedeGrabarEnPestana,
  puedeGrabarFactores,
  secuenciaAutomatica,
  validarCabecera,
  type CabeceraIngreso,
  type CampoCabecera,
  type CatalogosIngreso,
  type ErrorIngreso,
  type EstadoInstrumento,
  type FactorCalculado,
  type Pestana,
} from '../calificaciones/ingreso'
import { FUENTE_INGRESO, type FuenteIngreso } from '../calificaciones/fuenteIngreso'
import type { FuenteMantencion } from '../calificaciones/fuenteMantencion'
import {
  cabeceraDesde,
  cambiosCabecera,
  factoresCambiaron,
  factoresCompletos,
  factoresDesde,
  hayCambiosCabecera,
  montosCambiaron,
  montosDesde,
  textoUltimaModificacion,
  type CalificacionCargada,
} from '../calificaciones/mantencion'
import { textoCopiaDe, valoresParaCopia } from '../calificaciones/copia'
import { ayudaInstrumentoOficial, textoBotonGrabar, textoPublicada, tituloFormulario } from '../calificaciones/publicacion'
import { Aviso } from '../componentes/PantallaAcceso'
import { Ayuda } from '../componentes/Ayuda'
import { CampoFactor, CampoMonto } from '../calificaciones/CampoMonto'
import { Cargando } from '../componentes/Cargando'
import { celdaFactor, formatearFactor, formatearMonto } from '../lib/formato'

/**
 * HU-06 · Ingresar por montos y calcular factores (RF-04, RF-05; D23 M-5).
 * HU-07 · Ingresar o corregir factores directamente (RF-06; D24 F-5 y F-6).
 * Solo el analista (la ruta usa SoloRoles y la base lo exige otra vez).
 * Montos: el cálculo lo hace la base; «Calcular» pide la vista previa y
 * «Grabar» vuelve a calcular dentro de la misma transacción (D23 M-2).
 * Factores: se escriben (o se copian con «Corregir factores»), se redondean a
 * 8 decimales al salir del campo y la suma 8 a 16 se calcula con BigInt.
 * Grabar sigue a la pestaña activa.
 * HU-08 · D25 E-7: el mismo formulario modifica una calificación (`edicion`):
 * la llave queda en modo lectura, las pestañas parten con lo guardado y Grabar
 * se habilita solo si hay un cambio válido. La página no se duplica: la ruta
 * /calificaciones/:id/modificar (ModificarCalificacionPage) carga la fila y usa esta.
 * HU-10 · D28 C-4, C-5 y C-7: en modo `copia` el formulario es un ingreso normal
 * que parte con los datos de otra fila (valoresParaCopia): la llave se puede
 * editar, la secuencia llega vacía y Grabar crea una calificación nueva.
 * La ruta /calificaciones/:id/copiar (CopiarCalificacionPage) carga la fila y usa esta.
 * HU-14 · D29 P-2 y P-5: en modo `oficial` lo usa el administrador. Sin `edicion`
 * publica una oficial nueva (/calificaciones/oficial/nueva): solo instrumentos
 * inscritos y la secuencia siempre se escribe. Con `edicion` corrige la oficial
 * en el mismo registro (/calificaciones/:id/corregir): los ajustes no cambian.
 */

/** Grupos de columnas de la DJ 1949 (prototipo, Figura 11). */
const GRUPOS: { titulo: string; columnas: number[] }[] = [
  { titulo: 'Afectos a Impuesto Global Complementario y/o Adicional · columnas 8 a 11', columnas: [8, 9, 10, 11] },
  { titulo: 'Rentas exentas e ingresos no constitutivos de renta · columnas 12 a 19', columnas: [12, 13, 14, 15, 16, 17, 18, 19] },
  { titulo: 'Créditos · columnas 20 a 37', columnas: Array.from({ length: 18 }, (_, i) => i + 20) },
]

const PESTANAS: { clave: Pestana; texto: string }[] = [
  { clave: 'montos', texto: 'Montos' },
  { clave: 'factores', texto: 'Factores' },
]

type Calculo =
  | { tipo: 'nada' }
  | { tipo: 'calculando' }
  | { tipo: 'listo'; factores: FactorCalculado[]; firma: string }
  | { tipo: 'error'; error: ErrorIngreso }

const ETIQUETAS: Record<CampoCabecera, string> = {
  mercado: 'Mercado',
  ejercicio: 'Ejercicio',
  instrumento: 'Instrumento',
  fechaPago: 'Fecha de pago',
  secuencia: 'Secuencia del evento',
  descripcion: 'Descripción',
  isfut: 'ISFUT',
  factorActualizacion: 'Factor de actualización',
}

export interface Edicion {
  calificacion: CalificacionCargada
  mantencion: FuenteMantencion
  /** Vuelve a leer la fila (después de CALIFICACION_DESACTUALIZADA). */
  alRecargar: () => void
}

/** `fuente` solo se reemplaza en la ruta de desarrollo (break-ui); en la app es Supabase. */
export default function IngresoCalificacionPage({
  fuente = FUENTE_INGRESO,
  edicion,
  copia,
  oficial = false,
}: {
  fuente?: FuenteIngreso
  edicion?: Edicion
  /** HU-10: fila que se copia como base (nunca junto con `edicion`). */
  copia?: CalificacionCargada
  /** HU-14: el administrador publica (sin `edicion`) o corrige (con `edicion`) una oficial. */
  oficial?: boolean
}) {
  const id = useId()
  const navegar = useNavigate()
  const original = edicion?.calificacion ?? null
  // D28 C-4: valores iniciales de la copia; se calculan una vez, al montar.
  const [inicialCopia] = useState(() => (!original && copia ? valoresParaCopia(copia) : null))
  const [catalogos, setCatalogos] = useState<CatalogosIngreso | null>(null)
  const [errorCatalogo, setErrorCatalogo] = useState(false)
  const [cabecera, setCabecera] = useState<CabeceraIngreso>(() =>
    original ? cabeceraDesde(original) : (inicialCopia?.cabecera ?? cabeceraPorDefecto()),
  )
  // E-7: la pestaña Montos parte con los montos guardados; si la fila no tiene montos, se abre Factores.
  // D28 C-4: la copia abre Montos si la fila tiene montos; si no, Factores.
  const [pestana, setPestana] = useState<Pestana>(() =>
    original ? (Object.keys(original.montos).length === 0 ? 'factores' : 'montos') : (inicialCopia?.pestana ?? 'montos'),
  )
  const [montos, setMontos] = useState<Record<number, string>>(() => (original ? montosDesde(original) : (inicialCopia?.montos ?? {})))
  const [factores, setFactores] = useState<Record<number, string>>(() =>
    original ? factoresDesde(original) : (inicialCopia?.factores ?? {}),
  )
  // Lo que respondió la base para un instrumento escrito (se ignora si el texto ya cambió).
  const [consultado, setConsultado] = useState<{ nemo: string; estado: EstadoInstrumento } | null>(null)
  const [tocados, setTocados] = useState<Partial<Record<string, boolean>>>({})
  const [calculo, setCalculo] = useState<Calculo>({ tipo: 'nada' })
  const [grabando, setGrabando] = useState(false)
  const [errorGrabar, setErrorGrabar] = useState<ErrorIngreso | null>(null)
  const [intentoEnviar, setIntentoEnviar] = useState(false)
  const resultados = useRef<HTMLElement>(null)
  const avisoError = useRef<HTMLDivElement>(null)
  // Cada error general al grabar cambia este número; el efecto lleva la vista y el foco al aviso ya pintado.
  const [errorMostrado, setErrorMostrado] = useState(0)
  useEffect(() => {
    if (errorMostrado === 0) return
    avisoError.current?.scrollIntoView({ block: 'center' })
    avisoError.current?.focus({ preventScroll: true })
  }, [errorMostrado])

  useEffect(() => {
    let vigente = true
    fuente
      .catalogos()
      .then((c) => {
        if (!vigente) return
        setCatalogos(c)
        // Z-4 de D22: AC si está en el catálogo; si no, el primero. Al modificar o copiar, el mercado es el de la fila.
        if (!original && !inicialCopia) setCabecera((cab) => ({ ...cab, mercado: mercadoPorDefecto(c.mercados) }))
      })
      .catch(() => vigente && setErrorCatalogo(true))
    return () => {
      vigente = false
    }
  }, [fuente, original, inicialCopia])

  // El campo secuencia depende de si el instrumento está inscrito (D23 M-5).
  const nemoActual = cabecera.instrumento.trim()
  const instrumento = useMemo<EstadoInstrumento>(
    () =>
      // Al modificar, la llave no cambia: no se consulta el instrumento ni se exige la secuencia.
      original
        ? { tipo: 'no_inscrito', mercado: original.mercado }
        : nemoActual !== '' && consultado?.nemo === nemoActual
          ? consultado.estado
          : { tipo: 'desconocido' },
    [nemoActual, consultado, original],
  )
  useEffect(() => {
    if (nemoActual === '' || original) return
    let vigente = true
    const t = setTimeout(() => {
      fuente.instrumento(nemoActual).then((estado) => vigente && setConsultado({ nemo: nemoActual, estado }))
    }, 300)
    return () => {
      vigente = false
      clearTimeout(t)
    }
  }, [nemoActual, fuente, original])

  const errores = useMemo(() => validarCabecera(cabecera, instrumento, undefined, oficial && !original), [cabecera, instrumento, oficial, original])
  const { montos: montosBase, errores: erroresMontos } = useMemo(() => construirMontos(montos), [montos])
  const estadoFactores = useMemo(() => construirFactores(factores), [factores])
  const firma = firmaFormulario(cabecera, montos)
  const cabeceraSinErrores = Object.keys(errores).length === 0
  const sinErrores = cabeceraSinErrores && Object.keys(erroresMontos).length === 0
  // E-7: al modificar, Grabar exige además un cambio (en la cabecera o en los valores de la pestaña).
  const cambios = original ? cambiosCabecera(original, cabecera) : null
  const cambioCabecera = hayCambiosCabecera(cambios)
  const sinCambioMontos = original !== null && cambios !== null && !cambioCabecera && !montosCambiaron(original, montosBase)
  const sinCambioFactores = original !== null && cambios !== null && !cambioCabecera && !factoresCambiaron(original, estadoFactores.factores)
  const grabableMontos = puedeGrabar(calculo.tipo === 'listo' ? calculo.firma : null, firma, sinErrores) && !sinCambioMontos
  const grabableFactores = puedeGrabarFactores(cabeceraSinErrores, estadoFactores) && !sinCambioFactores
  const grabable = puedeGrabarEnPestana(pestana, grabableMontos, grabableFactores) && !grabando
  const calculoVigente = calculo.tipo === 'listo' && calculo.firma === firma
  // HU-14 · P-2: una oficial nunca recibe la secuencia automática (solo instrumentos inscritos).
  const autoSecuencia = !oficial && secuenciaAutomatica(instrumento)
  const mercadoElegido = catalogos?.mercados.find((m) => m.valor === cabecera.mercado)
  const sinCalculo = mercadoElegido !== undefined && !mercadoElegido.calculo
  const hayMontos = Object.values(montos).some((v) => v.trim() !== '')

  // Error que la base asignó a un campo (después de Calcular o Grabar)
  const errorBase = pestana === 'montos' && calculo.tipo === 'error' ? calculo.error : errorGrabar
  const errorDeCampo = (c: CampoCabecera) =>
    errorBase?.destino.tipo === 'cabecera' && errorBase.destino.campo === c ? errorBase.mensaje : undefined
  const mostrar = (c: CampoCabecera) => (tocados[c] || intentoEnviar ? (errores[c] ?? errorDeCampo(c)) : errorDeCampo(c))

  function cambiar<K extends keyof CabeceraIngreso>(campo: K, valor: CabeceraIngreso[K]) {
    setCabecera((c) => ({ ...c, [campo]: valor }))
    setErrorGrabar(null)
    if (calculo.tipo === 'error') setCalculo({ tipo: 'nada' })
  }

  function irA(p: Pestana, enfocar = false) {
    setPestana(p)
    setErrorGrabar(null)
    if (enfocar) requestAnimationFrame(() => document.getElementById(`${id}-tab-${p}`)?.focus())
  }

  // Pestañas con teclado (patrón ARIA de pestañas, activación automática)
  function teclaPestanas(e: KeyboardEvent<HTMLDivElement>) {
    const i = PESTANAS.findIndex((p) => p.clave === pestana)
    const destino =
      e.key === 'ArrowRight' ? PESTANAS[(i + 1) % PESTANAS.length]
      : e.key === 'ArrowLeft' ? PESTANAS[(i - 1 + PESTANAS.length) % PESTANAS.length]
      : e.key === 'Home' ? PESTANAS[0]
      : e.key === 'End' ? PESTANAS[PESTANAS.length - 1]
      : null
    if (!destino) return
    e.preventDefault()
    irA(destino.clave, true)
  }

  async function calcularFactores() {
    setIntentoEnviar(true)
    setErrorGrabar(null)
    if (sinCalculo || Object.keys(erroresMontos).length > 0) return
    const firmaPedida = firma
    setCalculo({ tipo: 'calculando' })
    const r = await fuente.calcular(montosBase)
    if (!r.ok) return setCalculo({ tipo: 'error', error: r.error })
    setCalculo({ tipo: 'listo', factores: r.factores, firma: firmaPedida })
    requestAnimationFrame(() => resultados.current?.focus())
  }

  function enviar(e: FormEvent) {
    e.preventDefault()
    // Enter en Montos calcula; en Factores no graba por accidente.
    if (pestana === 'montos') void calcularFactores()
    else setIntentoEnviar(true)
  }

  function corregirFactores() {
    if (calculo.tipo !== 'listo') return
    setFactores(factoresParaCorregir(calculo.factores))
    irA('factores', true)
  }

  // break-ui HU-08: un error general (red, duplicada, desactualizada) se muestra
  // bajo los 30 campos; se lleva la vista y el foco al aviso para que se lea.
  function mostrarErrorGrabar(e: ErrorIngreso) {
    setErrorGrabar(e)
    if (e.destino.tipo === 'general') setErrorMostrado((n) => n + 1)
  }

  async function grabarCalificacion() {
    setIntentoEnviar(true)
    if (!grabable) return
    setGrabando(true)
    setErrorGrabar(null)
    if (edicion && original && cambios) {
      // E-3: la versión viaja tal como la entregó la base; los factores van las 30 columnas (Z-5).
      const m = edicion.mantencion
      const r =
        pestana === 'montos'
          ? await m.modificarPorMontos(original.id, cambios, montosBase)
          : await m.modificarPorFactores(original.id, cambios, factoresCompletos(estadoFactores.factores))
      setGrabando(false)
      if (!r.ok) return mostrarErrorGrabar(r.error)
      const hecho = oficial ? 'Calificación oficial corregida' : 'Calificación modificada'
      return navegar('/calificaciones', { state: { aviso: `${hecho} · secuencia ${original.secuencia}` } })
    }
    if (oficial) {
      // HU-14 · P-2 y P-4: publicar devuelve cuántas filas propias quedaron como ajuste.
      const cab = cabeceraParaBase(cabecera, instrumento, true)
      const r = pestana === 'montos' ? await fuente.publicar(cab, montosBase) : await fuente.publicarPorFactores(cab, estadoFactores.factores)
      setGrabando(false)
      if (!r.ok) return mostrarErrorGrabar(r.error)
      return navegar('/calificaciones', { state: { aviso: textoPublicada(r.vinculadas) } })
    }
    const cab = cabeceraParaBase(cabecera, instrumento)
    const r = pestana === 'montos' ? await fuente.grabar(cab, montosBase) : await fuente.grabarPorFactores(cab, estadoFactores.factores)
    setGrabando(false)
    if (!r.ok) return mostrarErrorGrabar(r.error)
    navegar('/calificaciones', { state: { aviso: `Calificación grabada · secuencia ${r.secuencia}` } })
  }

  if (errorCatalogo) {
    return (
      <>
        <Encabezado original={original} copia={inicialCopia ? copia : undefined} oficial={oficial} />
        <Aviso tono="error">No se pudieron cargar los mercados y las columnas. Revisa tu conexión y vuelve a entrar.</Aviso>
      </>
    )
  }
  if (!catalogos) return <Cargando />

  const campo = (c: CampoCabecera, control: ReactNode, opciones: { ayuda?: string } = {}) => {
    const err = mostrar(c)
    return (
      <div className="campo">
        <label htmlFor={`${id}-${c}`}>{ETIQUETAS[c]}</label>
        {control}
        {err ? (
          <p className="campo-error" id={`${id}-${c}-error`}>
            {err}
          </p>
        ) : opciones.ayuda ? (
          <p className="campo-ayuda" id={`${id}-${c}-ayuda`}>
            {opciones.ayuda}
          </p>
        ) : null}
      </div>
    )
  }
  // E-2 y E-7: al modificar, la llave de negocio se muestra en modo lectura.
  const soloLectura = (c: CampoCabecera, valor: string) => (
    <input id={`${id}-${c}`} value={valor} readOnly aria-readonly="true" className="campo-fijo" />
  )
  const atributos = (c: CampoCabecera, ayuda?: boolean) => ({
    id: `${id}-${c}`,
    'aria-invalid': mostrar(c) ? true : undefined,
    'aria-describedby': mostrar(c) ? `${id}-${c}-error` : ayuda ? `${id}-${c}-ayuda` : undefined,
    onBlur: () => setTocados((t) => ({ ...t, [c]: true })),
  })

  const sumaTexto = formatearFactor(estadoFactores.sumaTexto) ?? '0,00000000'
  const errorSuma = errorBase?.destino.tipo === 'suma' ? errorBase.mensaje : null
  const sinCambio = pestana === 'montos' ? sinCambioMontos : sinCambioFactores
  // W-3: al publicar, el botón y su nota dicen «Publicar»; en los demás modos, «Grabar».
  const publicando = oficial && !original
  const verbo = publicando ? 'publicar' : 'grabar'
  const notaGrabar =
    sinCambio && !grabando
      ? 'No hay cambios que grabar: modifica algún dato.'
      : pestana === 'montos'
      ? grabable
        ? `Listo para ${verbo}.`
        : `${publicando ? 'Publicar' : 'Grabar'} se habilita después de calcular, y se deshabilita si cambias un dato.`
      : grabable
        ? `Listo para ${verbo} los factores.`
        : (motivoNoGrabarFactores(cabeceraSinErrores, estadoFactores, verbo) ?? textoBotonGrabar(publicando, true))

  return (
    <>
      <Encabezado original={original} copia={inicialCopia ? copia : undefined} oficial={oficial} />

      {original?.esOficial && !oficial && (
        <Aviso tono="info">
          Es una calificación oficial de la Bolsa: al grabar se crea un ajuste de tu corredora y la oficial no cambia.
        </Aviso>
      )}

      <form className="ingreso" onSubmit={enviar} noValidate aria-label={tituloFormulario(original !== null, inicialCopia !== null, oficial)}>
        <section className="tarjeta ingreso-seccion" aria-labelledby={`${id}-cab`}>
          <h2 className="ingreso-subtitulo" id={`${id}-cab`}>
            Cabecera
          </h2>
          {original && (
            <p className="ingreso-llave-nota">La llave (mercado, ejercicio, instrumento, fecha de pago y secuencia) no se modifica.</p>
          )}
          <div className="ingreso-cabecera">
            {campo(
              'mercado',
              original ? soloLectura('mercado', mercadoElegido?.texto ?? original.mercado) : <select {...atributos('mercado', sinCalculo)} value={cabecera.mercado} onChange={(e) => cambiar('mercado', e.target.value)}>
                {catalogos.mercados.map((m) => (
                  <option key={m.valor} value={m.valor}>
                    {m.texto}
                  </option>
                ))}
              </select>,
              { ayuda: sinCalculo ? 'Sin cálculo automático: ingresa los factores.' : undefined },
            )}
            {campo(
              'ejercicio',
              original ? soloLectura('ejercicio', original.ejercicio) : <select {...atributos('ejercicio')} value={cabecera.ejercicio} onChange={(e) => cambiar('ejercicio', e.target.value)}>
                {ejerciciosDisponibles().map((a) => (
                  <option key={a} value={String(a)}>
                    {a}
                  </option>
                ))}
              </select>,
            )}
            {campo(
              'instrumento',
              original ? soloLectura('instrumento', original.instrumento) : <input
                {...atributos('instrumento', true)}
                value={cabecera.instrumento}
                maxLength={20}
                autoCapitalize="characters"
                autoCorrect="off"
                spellCheck={false}
                autoComplete="off"
                onChange={(e) => cambiar('instrumento', e.target.value.toUpperCase().replace(/\s/g, ''))}
              />,
              {
                ayuda: original
                  ? undefined
                  : oficial
                    ? ayudaInstrumentoOficial(instrumento)
                  : instrumento.tipo === 'nuevo'
                    ? 'Instrumento no inscrito: se agrega al catálogo al grabar.'
                    : instrumento.tipo === 'no_inscrito'
                      ? 'Instrumento no inscrito (ya registrado).'
                      : instrumento.tipo === 'inscrito'
                        ? 'Instrumento inscrito.'
                        : 'Letras y números, hasta 20.',
              },
            )}
            {campo(
              'fechaPago',
              original ? soloLectura('fechaPago', original.fechaPago) : <input
                {...atributos('fechaPago', true)}
                value={cabecera.fechaPago}
                inputMode="numeric"
                placeholder="DD-MM-AAAA"
                maxLength={10}
                autoComplete="off"
                onChange={(e) => cambiar('fechaPago', e.target.value)}
              />,
              { ayuda: original ? undefined : 'Día, mes y año: DD-MM-AAAA.' },
            )}
            {campo(
              'secuencia',
              original ? soloLectura('secuencia', original.secuencia) : autoSecuencia ? (
                <input id={`${id}-secuencia`} value="Se asigna al grabar" readOnly aria-readonly="true" className="campo-fijo" tabIndex={-1} />
              ) : (
                <input
                  {...atributos('secuencia', true)}
                  value={cabecera.secuencia}
                  inputMode="numeric"
                  maxLength={9}
                  autoComplete="off"
                  disabled={instrumento.tipo === 'desconocido'}
                  onChange={(e) => cambiar('secuencia', e.target.value.replace(/\D/g, ''))}
                />
              ),
              {
                ayuda: original
                  ? undefined
                  : autoSecuencia
                  ? 'RF-04: mayor a 10.000 y sin repetirse, la asigna el sistema.'
                  : instrumento.tipo === 'desconocido'
                    ? 'Escribe primero el instrumento.'
                    : 'Número entero mayor que 0.',
              },
            )}
            {campo(
              'descripcion',
              <input
                {...atributos('descripcion')}
                className="campo-ancho"
                value={cabecera.descripcion}
                maxLength={200}
                autoComplete="off"
                onChange={(e) => cambiar('descripcion', e.target.value)}
              />,
            )}
            {campo(
              'factorActualizacion',
              <input
                {...atributos('factorActualizacion', true)}
                value={cabecera.factorActualizacion}
                inputMode="decimal"
                placeholder="0"
                autoComplete="off"
                onChange={(e) => cambiar('factorActualizacion', e.target.value)}
              />,
              { ayuda: 'Opcional. Coma decimal, hasta 8 decimales.' },
            )}
            <div className="campo campo-casilla">
              <label className="casilla">
                <input type="checkbox" checked={cabecera.isfut} onChange={(e) => cambiar('isfut', e.target.checked)} />
                <span>ISFUT</span>
              </label>
            </div>
          </div>
        </section>

        <div className="pestanas" role="tablist" aria-label="Forma de ingreso" onKeyDown={teclaPestanas}>
          {PESTANAS.map((p) => (
            <button
              key={p.clave}
              type="button"
              role="tab"
              id={`${id}-tab-${p.clave}`}
              aria-selected={pestana === p.clave}
              aria-controls={`${id}-panel-${p.clave}`}
              tabIndex={pestana === p.clave ? 0 : -1}
              className="pestana"
              onClick={() => irA(p.clave)}
            >
              {p.texto}
            </button>
          ))}
        </div>

        {/* ---------- Pestaña Montos (HU-06, sin cambios de flujo) ---------- */}
        <div
          role="tabpanel"
          id={`${id}-panel-montos`}
          aria-labelledby={`${id}-tab-montos`}
          hidden={pestana !== 'montos'}
          className="ingreso-panel"
        >
          <section className="tarjeta ingreso-seccion" aria-labelledby={`${id}-montos`}>
            <h2 className="ingreso-subtitulo" id={`${id}-montos`}>
              Montos
            </h2>
            {original && Object.keys(original.montos).length === 0 && !sinCalculo && (
              <Aviso tono="info">
                Esta calificación no tiene montos guardados (se ingresó por factores). Para modificarla por montos, escríbelos y pulsa
                Calcular.
              </Aviso>
            )}
            {sinCalculo ? (
              <Aviso tono="info">
                El mercado {mercadoElegido?.texto} no tiene cálculo automático: no se puede calcular por montos. Ingresa los factores en la pestaña
                Factores.
              </Aviso>
            ) : (
              <p className="contenido-texto">
                Escribe los montos del dividendo en pesos, con puntos de miles y coma decimal. Los vacíos valen 0. El sistema calcula los
                factores a 8 decimales.
              </p>
            )}
            {GRUPOS.map((g) => (
              <fieldset key={g.titulo} className="ingreso-grupo">
                <legend>{g.titulo}</legend>
                <div className="ingreso-montos">
                  {g.columnas.map((n) => {
                    const err =
                      (tocados[`m${n}`] || intentoEnviar ? erroresMontos[n] : undefined) ??
                      (errorBase?.destino.tipo === 'monto' && errorBase.destino.columna === n ? errorBase.mensaje : undefined)
                    return (
                      <CampoMonto
                        key={n}
                        idBase={id}
                        columna={n}
                        nombre={catalogos.columnas[n] ?? `Columna ${n} de la DJ 1949`}
                        valor={montos[n] ?? ''}
                        error={err}
                        onSalir={() => setTocados((t) => ({ ...t, [`m${n}`]: true }))}
                        onCambio={(v) => {
                          setMontos((m) => ({ ...m, [n]: v }))
                          setErrorGrabar(null)
                          if (calculo.tipo === 'error') setCalculo({ tipo: 'nada' })
                        }}
                      />
                    )
                  })}
                </div>
              </fieldset>
            ))}
          </section>

          {calculo.tipo === 'listo' && (
            <section className="tarjeta tabla-tarjeta" aria-labelledby={`${id}-fact`} tabIndex={-1} ref={resultados}>
              <div className="ingreso-resultado-encabezado">
                <div className="ingreso-resultado-titulo">
                  <h2 className="ingreso-subtitulo" id={`${id}-fact`}>
                    Factores calculados
                  </h2>
                  {calculoVigente && (
                    <button type="button" className="boton boton-secundario" onClick={corregirFactores}>
                      Corregir factores
                    </button>
                  )}
                </div>
                <p className={calculoVigente ? 'ingreso-estado' : 'ingreso-estado ingreso-estado-viejo'} role="status">
                  {calculoVigente
                    ? 'Calculados por el sistema a 8 decimales. Revisa los valores y pulsa Grabar, o corrígelos en la pestaña Factores.'
                    : 'Cambiaste un dato después de calcular: vuelve a pulsar Calcular.'}
                </p>
              </div>
              <div className="tabla-desplazable" tabIndex={0} role="region" aria-label="Factores calculados">
                <table className="tabla tabla-factores">
                  <caption className="sr-only">Monto y factor de cada columna, de la 8 a la 37</caption>
                  <thead>
                    <tr>
                      <th scope="col">Columna</th>
                      <th scope="col" className="num">
                        Monto
                      </th>
                      <th scope="col" className="num">
                        Factor
                      </th>
                    </tr>
                  </thead>
                  <tbody>
                    {calculo.factores.map((f) => (
                      <tr key={f.columna} className={f.factor !== '0.00000000' ? 'fila-con-valor' : undefined}>
                        <th scope="row">
                          <Ayuda texto={catalogos.columnas[f.columna] ?? `Columna ${f.columna}`}>F{f.columna}</Ayuda>
                        </th>
                        <td className="num tabular">{formatearMonto(f.monto) ?? '—'}</td>
                        <td className="num tabular">{celdaFactor(f.factor)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </section>
          )}
        </div>

        {/* ---------- Pestaña Factores (HU-07, D24 F-5) ---------- */}
        <div
          role="tabpanel"
          id={`${id}-panel-factores`}
          aria-labelledby={`${id}-tab-factores`}
          hidden={pestana !== 'factores'}
          className="ingreso-panel"
        >
          <section className="tarjeta ingreso-seccion" aria-labelledby={`${id}-factores`}>
            <h2 className="ingreso-subtitulo" id={`${id}-factores`}>
              Factores
            </h2>
            {hayMontos && (
              <Aviso tono="info">Al {verbo} por factores, los montos de la pestaña Montos no se guardan: solo se {publicando ? 'publican' : 'graban'} los factores.</Aviso>
            )}
            <p className="contenido-texto">
              Escribe cada factor entre 0 y 1, con coma decimal. Al salir del campo se redondea a 8 decimales. Los vacíos valen 0.
            </p>
            <p
              className={estadoFactores.excede || errorSuma ? 'ingreso-suma ingreso-suma-error' : 'ingreso-suma'}
              id={`${id}-suma`}
              aria-live="polite"
            >
              <span>Suma de factores 8 a 16 =</span> <strong className="tabular">{sumaTexto}</strong>
              {estadoFactores.excede ? <span className="ingreso-suma-nota">Supera 1: corrige los factores para poder {verbo}.</span> : null}
              {!estadoFactores.excede && errorSuma ? <span className="ingreso-suma-nota">{errorSuma}</span> : null}
            </p>
            {GRUPOS.map((g) => (
              <fieldset key={g.titulo} className="ingreso-grupo">
                <legend>{g.titulo}</legend>
                <div className="ingreso-montos">
                  {g.columnas.map((n) => {
                    const err =
                      (tocados[`f${n}`] || intentoEnviar ? estadoFactores.errores[n] : undefined) ??
                      (errorBase?.destino.tipo === 'factor' && errorBase.destino.columna === n ? errorBase.mensaje : undefined)
                    return (
                      <CampoFactor
                        key={n}
                        idBase={id}
                        columna={n}
                        nombre={catalogos.columnas[n] ?? `Columna ${n} de la DJ 1949`}
                        valor={factores[n] ?? ''}
                        error={err}
                        onSalir={() => {
                          setTocados((t) => ({ ...t, [`f${n}`]: true }))
                          // Escenario 3: al salir, el factor queda redondeado a 8 decimales.
                          setFactores((f) => (f[n] ? { ...f, [n]: factorAlSalir(f[n]) } : f))
                        }}
                        onCambio={(v) => {
                          setFactores((f) => ({ ...f, [n]: v }))
                          setErrorGrabar(null)
                        }}
                      />
                    )
                  })}
                </div>
              </fieldset>
            ))}
          </section>
        </div>

        {pestana === 'montos' && calculo.tipo === 'error' && calculo.error.destino.tipo === 'general' && (
          <Aviso tono="error">{calculo.error.mensaje}</Aviso>
        )}
        {errorGrabar && errorGrabar.destino.tipo === 'general' && (
          <div ref={avisoError} tabIndex={-1} className="ancla-aviso">
          <Aviso tono="error">
            {errorGrabar.mensaje}
            {/* E-7: con CALIFICACION_DESACTUALIZADA se ofrece recargar la fila */}
            {edicion && errorGrabar.codigo === 'CALIFICACION_DESACTUALIZADA' && (
              <>
                {' '}
                <button type="button" className="boton-texto" onClick={edicion.alRecargar}>
                  Recargar la calificación
                </button>
              </>
            )}
          </Aviso>
          </div>
        )}
        {errorBase && errorBase.destino.tipo !== 'general' && errorBase.destino.tipo !== 'suma' && (
          <Aviso tono="error">Revisa el campo marcado: {errorBase.mensaje}</Aviso>
        )}

        <div className="ingreso-acciones">
          <Link to="/calificaciones" className="boton boton-secundario">
            Cancelar
          </Link>
          {pestana === 'montos' && (
            <button
              type="button"
              className="boton boton-secundario"
              disabled={calculo.tipo === 'calculando' || sinCalculo}
              onClick={() => void calcularFactores()}
            >
              {calculo.tipo === 'calculando' ? 'Calculando…' : 'Calcular'}
            </button>
          )}
          <button
            type="button"
            className="boton boton-primario"
            disabled={!grabable}
            onClick={grabarCalificacion}
            aria-describedby={`${id}-grabar-nota`}
          >
            {textoBotonGrabar(publicando, grabando)}
          </button>
          <p className="ingreso-nota" id={`${id}-grabar-nota`}>
            {notaGrabar}
          </p>
        </div>
      </form>
    </>
  )
}

function Encabezado({
  original,
  copia,
  oficial,
}: {
  original: CalificacionCargada | null
  copia?: CalificacionCargada
  oficial: boolean
}) {
  if (original) {
    return (
      <header className="contenido-encabezado">
        <h1 className="contenido-titulo">{tituloFormulario(true, false, oficial)}</h1>
        <p className="contenido-texto">
          {original.instrumento} · {original.fechaPago} · secuencia {original.secuencia}.{' '}
          {oficial
            ? 'Corriges la oficial de la Bolsa en el mismo registro: los ajustes de las corredoras no cambian.'
            : 'Por montos, el sistema recalcula los factores; por factores, los montos quedan vacíos.'}
        </p>
        <p className="contenido-texto ingreso-modificacion tabular">{textoUltimaModificacion(original.modificadoEn)}</p>
      </header>
    )
  }
  // D28 C-7: título y texto de la copia
  if (copia) {
    return (
      <header className="contenido-encabezado">
        <h1 className="contenido-titulo">Copiar calificación</h1>
        <p className="contenido-texto">{textoCopiaDe(copia)}</p>
      </header>
    )
  }
  // HU-14 · P-2: título y texto al publicar una oficial
  if (oficial) {
    return (
      <header className="contenido-encabezado">
        <h1 className="contenido-titulo">{tituloFormulario(false, false, true)}</h1>
        <p className="contenido-texto">
          Todas las corredoras la verán como «Sistema». Solo instrumentos inscritos. Por montos, el sistema calcula los factores; por
          factores, los ingresas directamente.
        </p>
      </header>
    )
  }
  return (
    <header className="contenido-encabezado">
      <h1 className="contenido-titulo">Ingresar calificación</h1>
      <p className="contenido-texto">
        Por montos, el sistema calcula los factores de las columnas 8 a 37 (DJ 1949). Por factores, los ingresas directamente.
      </p>
    </header>
  )
}
