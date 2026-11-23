import { useEffect, useId, useMemo, useRef, useState, type FormEvent, type ReactNode } from 'react'
import { Link, useNavigate } from 'react-router'
import { ejerciciosDisponibles, mercadoPorDefecto } from '../calificaciones/consulta'
import {
  cabeceraParaBase,
  cabeceraPorDefecto,
  construirMontos,
  firmaFormulario,
  puedeGrabar,
  secuenciaAutomatica,
  validarCabecera,
  type CabeceraIngreso,
  type CampoCabecera,
  type CatalogosIngreso,
  type ErrorIngreso,
  type EstadoInstrumento,
  type FactorCalculado,
} from '../calificaciones/ingreso'
import { FUENTE_INGRESO, type FuenteIngreso } from '../calificaciones/fuenteIngreso'
import { Aviso } from '../componentes/PantallaAcceso'
import { Ayuda } from '../componentes/Ayuda'
import { Cargando } from '../componentes/Cargando'
import { celdaFactor, formatearMonto } from '../lib/formato'

/**
 * HU-06 · Ingresar por montos y calcular factores (RF-04, RF-05; D23 M-5).
 * Solo el analista (la ruta usa SoloRoles y la base lo exige otra vez).
 * El cálculo lo hace la base: «Calcular» pide la vista previa y «Grabar»
 * vuelve a calcular dentro de la misma transacción (D23 M-2).
 */

/** Grupos de columnas de la DJ 1949 (prototipo, Figura 11). */
const GRUPOS: { titulo: string; columnas: number[] }[] = [
  { titulo: 'Afectos a Impuesto Global Complementario y/o Adicional · columnas 8 a 11', columnas: [8, 9, 10, 11] },
  { titulo: 'Rentas exentas e ingresos no constitutivos de renta · columnas 12 a 19', columnas: [12, 13, 14, 15, 16, 17, 18, 19] },
  { titulo: 'Créditos · columnas 20 a 37', columnas: Array.from({ length: 18 }, (_, i) => i + 20) },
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

/** `fuente` solo se reemplaza en la ruta de desarrollo (break-ui); en la app es Supabase. */
export default function IngresoCalificacionPage({ fuente = FUENTE_INGRESO }: { fuente?: FuenteIngreso }) {
  const id = useId()
  const navegar = useNavigate()
  const [catalogos, setCatalogos] = useState<CatalogosIngreso | null>(null)
  const [errorCatalogo, setErrorCatalogo] = useState(false)
  const [cabecera, setCabecera] = useState<CabeceraIngreso>(() => cabeceraPorDefecto())
  const [montos, setMontos] = useState<Record<number, string>>({})
  // Lo que respondió la base para un instrumento escrito (se ignora si el texto ya cambió).
  const [consultado, setConsultado] = useState<{ nemo: string; estado: EstadoInstrumento } | null>(null)
  const [tocados, setTocados] = useState<Partial<Record<string, boolean>>>({})
  const [calculo, setCalculo] = useState<Calculo>({ tipo: 'nada' })
  const [grabando, setGrabando] = useState(false)
  const [errorGrabar, setErrorGrabar] = useState<ErrorIngreso | null>(null)
  const [intentoEnviar, setIntentoEnviar] = useState(false)
  const resultados = useRef<HTMLElement>(null)

  useEffect(() => {
    let vigente = true
    fuente
      .catalogos()
      .then((c) => {
        if (!vigente) return
        setCatalogos(c)
        // Z-4 de D22: AC si está en el catálogo; si no, el primero.
        setCabecera((cab) => ({ ...cab, mercado: mercadoPorDefecto(c.mercados) }))
      })
      .catch(() => vigente && setErrorCatalogo(true))
    return () => {
      vigente = false
    }
  }, [fuente])

  // El campo secuencia depende de si el instrumento está inscrito (D23 M-5).
  const nemoActual = cabecera.instrumento.trim()
  const instrumento = useMemo<EstadoInstrumento>(
    () => (nemoActual !== '' && consultado?.nemo === nemoActual ? consultado.estado : { tipo: 'desconocido' }),
    [nemoActual, consultado],
  )
  useEffect(() => {
    if (nemoActual === '') return
    let vigente = true
    const t = setTimeout(() => {
      fuente.instrumento(nemoActual).then((estado) => vigente && setConsultado({ nemo: nemoActual, estado }))
    }, 300)
    return () => {
      vigente = false
      clearTimeout(t)
    }
  }, [nemoActual, fuente])

  const errores = useMemo(() => validarCabecera(cabecera, instrumento), [cabecera, instrumento])
  const { montos: montosBase, errores: erroresMontos } = useMemo(() => construirMontos(montos), [montos])
  const firma = firmaFormulario(cabecera, montos)
  const sinErrores = Object.keys(errores).length === 0 && Object.keys(erroresMontos).length === 0
  const grabable = puedeGrabar(calculo.tipo === 'listo' ? calculo.firma : null, firma, sinErrores) && !grabando
  const calculoVigente = calculo.tipo === 'listo' && calculo.firma === firma
  const autoSecuencia = secuenciaAutomatica(instrumento)

  // Error que la base asignó a un campo (después de Calcular o Grabar)
  const errorBase = calculo.tipo === 'error' ? calculo.error : errorGrabar
  const errorDeCampo = (c: CampoCabecera) =>
    errorBase?.destino.tipo === 'cabecera' && errorBase.destino.campo === c ? errorBase.mensaje : undefined
  const mostrar = (c: CampoCabecera) => (tocados[c] || intentoEnviar ? (errores[c] ?? errorDeCampo(c)) : errorDeCampo(c))

  function cambiar<K extends keyof CabeceraIngreso>(campo: K, valor: CabeceraIngreso[K]) {
    setCabecera((c) => ({ ...c, [campo]: valor }))
    setErrorGrabar(null)
    if (calculo.tipo === 'error') setCalculo({ tipo: 'nada' })
  }

  async function calcularFactores(e?: FormEvent) {
    e?.preventDefault()
    setIntentoEnviar(true)
    setErrorGrabar(null)
    if (Object.keys(erroresMontos).length > 0) return
    const firmaPedida = firma
    setCalculo({ tipo: 'calculando' })
    const r = await fuente.calcular(montosBase)
    if (!r.ok) return setCalculo({ tipo: 'error', error: r.error })
    setCalculo({ tipo: 'listo', factores: r.factores, firma: firmaPedida })
    requestAnimationFrame(() => resultados.current?.focus())
  }

  async function grabarCalificacion() {
    setIntentoEnviar(true)
    if (!grabable) return
    setGrabando(true)
    setErrorGrabar(null)
    const r = await fuente.grabar(cabeceraParaBase(cabecera, instrumento), montosBase)
    setGrabando(false)
    if (!r.ok) return setErrorGrabar(r.error)
    navegar('/calificaciones', { state: { aviso: `Calificación grabada · secuencia ${r.secuencia}` } })
  }

  if (errorCatalogo) {
    return (
      <>
        <Encabezado />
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
  const atributos = (c: CampoCabecera, ayuda?: boolean) => ({
    id: `${id}-${c}`,
    'aria-invalid': mostrar(c) ? true : undefined,
    'aria-describedby': mostrar(c) ? `${id}-${c}-error` : ayuda ? `${id}-${c}-ayuda` : undefined,
    onBlur: () => setTocados((t) => ({ ...t, [c]: true })),
  })

  return (
    <>
      <Encabezado />

      <form className="ingreso" onSubmit={calcularFactores} noValidate aria-label="Ingresar calificación por montos">
        <section className="tarjeta ingreso-seccion" aria-labelledby={`${id}-cab`}>
          <h2 className="ingreso-subtitulo" id={`${id}-cab`}>
            Cabecera
          </h2>
          <div className="ingreso-cabecera">
            {campo(
              'mercado',
              <select {...atributos('mercado')} value={cabecera.mercado} onChange={(e) => cambiar('mercado', e.target.value)}>
                {catalogos.mercados.map((m) => (
                  <option key={m.valor} value={m.valor}>
                    {m.texto}
                  </option>
                ))}
              </select>,
            )}
            {campo(
              'ejercicio',
              <select {...atributos('ejercicio')} value={cabecera.ejercicio} onChange={(e) => cambiar('ejercicio', e.target.value)}>
                {ejerciciosDisponibles().map((a) => (
                  <option key={a} value={String(a)}>
                    {a}
                  </option>
                ))}
              </select>,
            )}
            {campo(
              'instrumento',
              <input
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
                ayuda:
                  instrumento.tipo === 'nuevo'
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
              <input
                {...atributos('fechaPago', true)}
                value={cabecera.fechaPago}
                inputMode="numeric"
                placeholder="DD-MM-AAAA"
                maxLength={10}
                autoComplete="off"
                onChange={(e) => cambiar('fechaPago', e.target.value)}
              />,
              { ayuda: 'Día, mes y año: DD-MM-AAAA.' },
            )}
            {campo(
              'secuencia',
              autoSecuencia ? (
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
                ayuda: autoSecuencia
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

        <section className="tarjeta ingreso-seccion" aria-labelledby={`${id}-montos`}>
          <h2 className="ingreso-subtitulo" id={`${id}-montos`}>
            Montos
          </h2>
          <p className="contenido-texto">
            Escribe los montos del dividendo en pesos, con puntos de miles y coma decimal. Los vacíos valen 0. El sistema calcula los
            factores a 8 decimales.
          </p>
          {GRUPOS.map((g) => (
            <fieldset key={g.titulo} className="ingreso-grupo">
              <legend>{g.titulo}</legend>
              <div className="ingreso-montos">
                {g.columnas.map((n) => {
                  const err = (tocados[`m${n}`] || intentoEnviar ? erroresMontos[n] : undefined) ?? (errorBase?.destino.tipo === 'monto' && errorBase.destino.columna === n ? errorBase.mensaje : undefined)
                  return (
                    <div className="campo" key={n}>
                      <label htmlFor={`${id}-m${n}`} className="etiqueta-monto">
                        Columna{' '}
                        <Ayuda texto={catalogos.columnas[n] ?? `Columna ${n} de la DJ 1949`}>
                          <span className="tabular">{n}</span>
                        </Ayuda>
                      </label>
                      <input
                        id={`${id}-m${n}`}
                        className="num tabular"
                        inputMode="decimal"
                        placeholder="0"
                        autoComplete="off"
                        value={montos[n] ?? ''}
                        aria-invalid={err ? true : undefined}
                        aria-describedby={err ? `${id}-m${n}-error` : undefined}
                        onBlur={() => setTocados((t) => ({ ...t, [`m${n}`]: true }))}
                        onChange={(e) => {
                          setMontos((m) => ({ ...m, [n]: e.target.value }))
                          setErrorGrabar(null)
                          if (calculo.tipo === 'error') setCalculo({ tipo: 'nada' })
                        }}
                      />
                      {err && (
                        <p className="campo-error" id={`${id}-m${n}-error`}>
                          {err}
                        </p>
                      )}
                    </div>
                  )
                })}
              </div>
            </fieldset>
          ))}
        </section>

        {calculo.tipo === 'error' && calculo.error.destino.tipo === 'general' && <Aviso tono="error">{calculo.error.mensaje}</Aviso>}
        {errorGrabar && errorGrabar.destino.tipo === 'general' && <Aviso tono="error">{errorGrabar.mensaje}</Aviso>}
        {errorBase && errorBase.destino.tipo !== 'general' && (
          <Aviso tono="error">Revisa el campo marcado: {errorBase.mensaje}</Aviso>
        )}

        {calculo.tipo === 'listo' && (
          <section className="tarjeta tabla-tarjeta" aria-labelledby={`${id}-fact`} tabIndex={-1} ref={resultados}>
            <div className="ingreso-resultado-encabezado">
              <h2 className="ingreso-subtitulo" id={`${id}-fact`}>
                Factores calculados
              </h2>
              <p className={calculoVigente ? 'ingreso-estado' : 'ingreso-estado ingreso-estado-viejo'} role="status">
                {calculoVigente
                  ? 'Calculados por el sistema a 8 decimales. Revisa los valores y pulsa Grabar.'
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

        <div className="ingreso-acciones">
          <Link to="/calificaciones" className="boton boton-secundario">
            Cancelar
          </Link>
          <button type="submit" className="boton boton-secundario" disabled={calculo.tipo === 'calculando'}>
            {calculo.tipo === 'calculando' ? 'Calculando…' : 'Calcular'}
          </button>
          <button type="button" className="boton boton-primario" disabled={!grabable} onClick={grabarCalificacion} aria-describedby={`${id}-grabar-nota`}>
            {grabando ? 'Grabando…' : 'Grabar'}
          </button>
          <p className="ingreso-nota" id={`${id}-grabar-nota`}>
            {grabable ? 'Listo para grabar.' : 'Grabar se habilita después de calcular, y se deshabilita si cambias un dato.'}
          </p>
        </div>
      </form>
    </>
  )
}

function Encabezado() {
  return (
    <header className="contenido-encabezado">
      <h1 className="contenido-titulo">Ingresar calificación</h1>
      <p className="contenido-texto">Ingreso por montos: el sistema calcula los factores de las columnas 8 a 37 (DJ 1949).</p>
    </header>
  )
}
