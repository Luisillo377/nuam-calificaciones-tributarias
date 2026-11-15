import { Fragment, useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from 'react'
import { useAuth } from '../auth/contexto'
import { Aviso } from '../componentes/PantallaAcceso'
import { Cargando } from '../componentes/Cargando'
import { FUENTE_CUENTAS, type Corredora, type FuenteCuentas } from '../cuentas/api'
import { mensajeCierre, ordenarCuentas, ROL_TEXTO, textoCorredora, textoEstado, type Cuenta } from '../cuentas/administracion'
import {
  LIMITES,
  ROLES,
  validarCuenta,
  VIGENCIA_ENLACE,
  type CampoCuenta,
  type ErroresCuenta,
  type RolCuenta,
} from '../../../supabase/functions/_shared/cuentas.ts'

/**
 * HU-04 · Usuarios y roles del administrador (prototipo EV2, pantalla 29).
 * Registrar (Edge Function admin-crear-usuario), desactivar y cerrar sesiones
 * (funciones SQL de D19). La ruta la protege SoloRoles, pero quien manda es la
 * base: la RLS y las funciones exigen administrador con segundo factor.
 */

type Lista = { tipo: 'cargando' } | { tipo: 'error' } | { tipo: 'lista'; cuentas: Cuenta[] }
type Resultado = { tono: 'info' | 'error'; texto: string }

/** `fuente` solo se reemplaza en la ruta de desarrollo (break-ui); en la app es Supabase. */
export default function UsuariosPage({ fuente = FUENTE_CUENTAS }: { fuente?: FuenteCuentas }) {
  const { estado } = useAuth()
  const miId = estado.tipo === 'listo' ? estado.perfil.id : null
  const [lista, setLista] = useState<Lista>({ tipo: 'cargando' })
  const [resultado, setResultado] = useState<Resultado | null>(null)
  const [registrando, setRegistrando] = useState(false)
  const [porDesactivar, setPorDesactivar] = useState<Cuenta | null>(null)
  const [ocupada, setOcupada] = useState<string | null>(null)
  // Cada cambio de versión vuelve a leer la lista (tras registrar, desactivar o reintentar).
  const [version, setVersion] = useState(0)
  const recargar = () => setVersion((v) => v + 1)

  useEffect(() => {
    let vigente = true
    fuente
      .listar()
      .then((cuentas) => vigente && setLista({ tipo: 'lista', cuentas: ordenarCuentas(cuentas) }))
      .catch(() => vigente && setLista({ tipo: 'error' }))
    return () => {
      vigente = false
    }
  }, [fuente, version])

  async function cerrarSesiones(c: Cuenta) {
    setOcupada(c.id)
    setResultado(null)
    const r = await fuente.cerrarSesiones(c.id)
    setOcupada(null)
    setResultado(r.ok ? { tono: 'info', texto: mensajeCierre(r.valor, c.nombre) } : { tono: 'error', texto: r.mensaje })
  }

  return (
    <>
      <header className="contenido-encabezado encabezado-con-accion">
        <div>
          <h1 className="contenido-titulo">Usuarios y roles</h1>
          <p className="contenido-texto">
            Cada usuario tiene un rol y, si es analista, una corredora. Las cuentas no se borran: se desactivan para
            conservar la bitácora.
          </p>
        </div>
        <button type="button" className="boton boton-primario" onClick={() => setRegistrando(true)}>
          Registrar usuario
        </button>
      </header>

      <div aria-live="polite">{resultado && <Aviso tono={resultado.tono}>{resultado.texto}</Aviso>}</div>

      <section className="tarjeta tabla-tarjeta" aria-label="Cuentas de usuario">
        {lista.tipo === 'cargando' && <Cargando />}
        {lista.tipo === 'error' && (
          <div className="vacio">
            <p>No pudimos cargar las cuentas. Revisa tu conexión.</p>
            <button
              type="button"
              className="boton boton-secundario"
              onClick={() => {
                setLista({ tipo: 'cargando' })
                recargar()
              }}
            >
              Reintentar
            </button>
          </div>
        )}
        {lista.tipo === 'lista' && lista.cuentas.length === 0 && (
          <p className="vacio">Todavía no hay cuentas registradas.</p>
        )}
        {lista.tipo === 'lista' && lista.cuentas.length > 0 && (
          <>
            <p className="desliza-aviso" aria-hidden="true">
              Desliza la tabla hacia los lados para ver todas las columnas.
            </p>
            <div className="tabla-desplazable" tabIndex={0} role="region" aria-label="Tabla de cuentas">
              <table className="tabla tabla-usuarios">
                <caption className="sr-only">Cuentas de usuario, activas primero</caption>
                <thead>
                  <tr>
                    <th scope="col">Nombre</th>
                    <th scope="col">RUT</th>
                    <th scope="col">Correo</th>
                    <th scope="col">Rol</th>
                    <th scope="col">Corredora</th>
                    <th scope="col">Estado</th>
                    <th scope="col">
                      <span className="sr-only">Acciones</span>
                    </th>
                  </tr>
                </thead>
                <tbody>
                  {lista.cuentas.map((c) => {
                    const propia = c.id === miId
                    return (
                      <tr key={c.id}>
                        <th scope="row" className="col-persona">
                          {c.nombre}
                          {propia && <span className="texto-suave"> (tú)</span>}
                        </th>
                        <td className="nowrap tabular">{c.rut}</td>
                        <td className="col-correo">
                          <CorreoConCortes correo={c.correo} />
                        </td>
                        <td className="nowrap">{ROL_TEXTO[c.rol]}</td>
                        <td className="col-persona">{textoCorredora(c)}</td>
                        <td>
                          <span className={`etiqueta ${c.activo ? 'estado-activa' : 'estado-desactivada'}`}>
                            {textoEstado(c)}
                          </span>
                        </td>
                        <td>
                          {!propia && (
                            <div className="acciones-fila">
                              <button
                                type="button"
                                className="boton-texto boton-accion"
                                onClick={() => void cerrarSesiones(c)}
                                disabled={ocupada === c.id}
                                aria-label={`Cerrar sesiones de ${c.nombre}`}
                              >
                                {ocupada === c.id ? 'Cerrando…' : 'Cerrar sesiones'}
                              </button>
                              {c.activo && (
                                <button
                                  type="button"
                                  className="boton-texto boton-accion boton-texto-peligro"
                                  onClick={() => setPorDesactivar(c)}
                                  aria-label={`Desactivar a ${c.nombre}`}
                                >
                                  Desactivar
                                </button>
                              )}
                            </div>
                          )}
                        </td>
                      </tr>
                    )
                  })}
                </tbody>
              </table>
            </div>
          </>
        )}
      </section>

      <p className="contenido-nota">
        Registrar una cuenta usa una función del servidor (Edge Function), porque crear usuarios requiere la clave de
        servicio, que nunca llega al navegador.
      </p>

      {registrando && (
        <DialogoRegistro
          fuente={fuente}
          alCerrar={(creada) => {
            setRegistrando(false)
            if (creada) recargar()
          }}
        />
      )}
      {porDesactivar && (
        <DialogoDesactivar
          cuenta={porDesactivar}
          fuente={fuente}
          alCerrar={(r) => {
            setPorDesactivar(null)
            if (r) {
              setResultado(r)
              if (r.tono === 'info') recargar()
            }
          }}
        />
      )}
    </>
  )
}

/** Un correo largo se corta después de la @ o antes de un punto, nunca a mitad de palabra. */
function CorreoConCortes({ correo }: { correo: string }) {
  const partes = correo.split(/(?=\.)|(?<=@)/)
  return partes.map((p, i) => (
    <Fragment key={i}>
      {i > 0 && <wbr />}
      {p}
    </Fragment>
  ))
}

// ---------- Diálogo modal nativo: foco atrapado, Esc cierra, fondo inerte ----

function Dialogo({
  titulo,
  alCerrar,
  children,
  etiquetaId,
}: {
  titulo: string
  alCerrar: () => void
  children: ReactNode
  etiquetaId: string
}) {
  const ref = useRef<HTMLDialogElement>(null)
  useEffect(() => {
    const d = ref.current
    if (d && !d.open) d.showModal()
    return () => d?.close()
  }, [])
  return (
    <dialog
      ref={ref}
      className="dialogo tarjeta"
      aria-labelledby={etiquetaId}
      onCancel={(e) => {
        e.preventDefault()
        alCerrar()
      }}
    >
      <h2 id={etiquetaId} className="dialogo-titulo">
        {titulo}
      </h2>
      {children}
    </dialog>
  )
}

// ---------- Registrar ------------------------------------------------------

const VACIO = { nombre: '', rut: '', correo: '', rol: '' as RolCuenta | '', corredor_id: '' }

function DialogoRegistro({ fuente, alCerrar }: { fuente: FuenteCuentas; alCerrar: (creada: boolean) => void }) {
  const titulo = useId()
  const [valores, setValores] = useState(VACIO)
  const [tocados, setTocados] = useState<Partial<Record<CampoCuenta, boolean>>>({})
  const [intentado, setIntentado] = useState(false)
  const [enviando, setEnviando] = useState(false)
  const [errorServidor, setErrorServidor] = useState<string | null>(null)
  const [camposServidor, setCamposServidor] = useState<ErroresCuenta>({})
  const [enlace, setEnlace] = useState<string | null>(null)
  const [corredoras, setCorredoras] = useState<Corredora[] | null>(null)

  useEffect(() => {
    fuente
      .corredoras()
      .then(setCorredoras)
      .catch(() => setCorredoras([]))
  }, [fuente])

  const validacion = validarCuenta({
    ...valores,
    rol: valores.rol || undefined,
    corredor_id: valores.corredor_id === '' ? null : valores.corredor_id,
  })
  const errores: ErroresCuenta = validacion.ok ? {} : validacion.errores
  const errorDe = (c: CampoCuenta) => camposServidor[c] ?? (intentado || tocados[c] ? errores[c] : undefined)

  function cambiar(campo: CampoCuenta, valor: string) {
    setValores((v) => ({ ...v, [campo]: valor, ...(campo === 'rol' && valor !== 'analista' ? { corredor_id: '' } : {}) }))
    setCamposServidor((c) => ({ ...c, [campo]: undefined }))
  }
  // Validación en vivo al salir de un campo ya escrito. Un campo vacío solo se marca al enviar:
  // así no aparece en rojo antes de que la persona alcance a escribir (showModal mueve el foco).
  const tocar = (campo: CampoCuenta) => {
    if (String(valores[campo] ?? '').trim()) setTocados((t) => ({ ...t, [campo]: true }))
  }

  async function guardar(e: FormEvent<HTMLFormElement>) {
    e.preventDefault()
    if (enviando) return
    setIntentado(true)
    setErrorServidor(null)
    if (!validacion.ok) {
      const primero = (['nombre', 'rut', 'correo', 'rol', 'corredor_id'] as CampoCuenta[]).find((c) => validacion.errores[c])
      if (primero) document.getElementById(`reg-${primero}`)?.focus()
      return
    }
    setEnviando(true)
    const r = await fuente.registrar(validacion.datos)
    setEnviando(false)
    if (r.ok) {
      setEnlace(r.enlace)
      return
    }
    setErrorServidor(r.mensaje)
    setCamposServidor(r.campos ?? {})
  }

  if (enlace) {
    return (
      <Dialogo titulo="Cuenta registrada" etiquetaId={titulo} alCerrar={() => alCerrar(true)}>
        <EnlaceActivacion enlace={enlace} nombre={valores.nombre.trim()} alTerminar={() => alCerrar(true)} />
      </Dialogo>
    )
  }

  const campo = (id: CampoCuenta, etiqueta: string, control: ReactNode, ayuda?: string) => {
    const error = errorDe(id)
    return (
      <div className="campo">
        <label htmlFor={`reg-${id}`}>{etiqueta}</label>
        {control}
        {error ? (
          <p className="campo-error" id={`reg-${id}-error`}>
            {error}
          </p>
        ) : (
          ayuda && (
            <p className="campo-ayuda" id={`reg-${id}-ayuda`}>
              {ayuda}
            </p>
          )
        )}
      </div>
    )
  }
  const describir = (id: CampoCuenta, ayuda?: boolean) =>
    errorDe(id) ? `reg-${id}-error` : ayuda ? `reg-${id}-ayuda` : undefined

  return (
    <Dialogo titulo="Registrar usuario" etiquetaId={titulo} alCerrar={() => alCerrar(false)}>
      <p className="dialogo-texto">
        La persona recibirá un enlace para definir su propia contraseña. Nadie más la conocerá.
      </p>
      {errorServidor && <Aviso tono="error">{errorServidor}</Aviso>}
      <form className="formulario" onSubmit={guardar} noValidate>
        {campo(
          'nombre',
          'Nombre completo',
          <input
            id="reg-nombre"
            autoComplete="off"
            maxLength={LIMITES.nombre}
            value={valores.nombre}
            onChange={(e) => cambiar('nombre', e.target.value)}
            onBlur={() => tocar('nombre')}
            aria-invalid={errorDe('nombre') ? true : undefined}
            aria-describedby={describir('nombre')}
            disabled={enviando}
            autoFocus
          />,
        )}
        {campo(
          'rut',
          'RUT',
          <input
            id="reg-rut"
            autoComplete="off"
            inputMode="text"
            autoCapitalize="characters"
            spellCheck={false}
            maxLength={14}
            value={valores.rut}
            onChange={(e) => cambiar('rut', e.target.value)}
            onBlur={() => tocar('rut')}
            aria-invalid={errorDe('rut') ? true : undefined}
            aria-describedby={describir('rut', true)}
            disabled={enviando}
          />,
          'Con dígito verificador, por ejemplo 12.345.678-5.',
        )}
        {campo(
          'correo',
          'Correo',
          <input
            id="reg-correo"
            type="email"
            inputMode="email"
            autoComplete="off"
            autoCapitalize="none"
            spellCheck={false}
            maxLength={LIMITES.correo}
            value={valores.correo}
            onChange={(e) => cambiar('correo', e.target.value)}
            onBlur={() => tocar('correo')}
            aria-invalid={errorDe('correo') ? true : undefined}
            aria-describedby={describir('correo')}
            disabled={enviando}
          />,
        )}
        <div className="campos-par">
          {campo(
            'rol',
            'Rol',
            <select
              id="reg-rol"
              value={valores.rol}
              onChange={(e) => cambiar('rol', e.target.value)}
              onBlur={() => tocar('rol')}
              aria-invalid={errorDe('rol') ? true : undefined}
              aria-describedby={describir('rol')}
              disabled={enviando}
            >
              <option value="" disabled>
                Elige un rol
              </option>
              {ROLES.map((r) => (
                <option key={r} value={r}>
                  {ROL_TEXTO[r]}
                </option>
              ))}
            </select>,
          )}
          {campo(
            'corredor_id',
            'Corredora',
            <select
              id="reg-corredor_id"
              value={valores.corredor_id}
              onChange={(e) => cambiar('corredor_id', e.target.value)}
              onBlur={() => tocar('corredor_id')}
              aria-invalid={errorDe('corredor_id') ? true : undefined}
              aria-describedby={describir('corredor_id', true)}
              disabled={enviando || valores.rol !== 'analista' || corredoras === null}
            >
              <option value="">{valores.rol === 'analista' ? 'Elige una corredora' : 'Bolsa (sin corredora)'}</option>
              {(corredoras ?? []).map((c) => (
                <option key={c.id} value={String(c.id)}>
                  {c.nombre}
                </option>
              ))}
            </select>,
            valores.rol === 'analista' ? undefined : 'Solo los analistas pertenecen a una corredora.',
          )}
        </div>
        <div className="dialogo-acciones">
          <button type="button" className="boton boton-secundario" onClick={() => alCerrar(false)} disabled={enviando}>
            Cancelar
          </button>
          <button type="submit" className="boton boton-primario" disabled={enviando}>
            {enviando ? 'Registrando…' : 'Registrar'}
          </button>
        </div>
      </form>
    </Dialogo>
  )
}

/** El enlace se muestra una sola vez: al cerrar el diálogo no se puede volver a ver. */
function EnlaceActivacion({ enlace, nombre, alTerminar }: { enlace: string; nombre: string; alTerminar: () => void }) {
  const [copiado, setCopiado] = useState<'si' | 'no' | null>(null)
  const campo = useRef<HTMLInputElement>(null)

  async function copiar() {
    try {
      await navigator.clipboard.writeText(enlace)
      setCopiado('si')
    } catch {
      // Sin permiso de portapapeles: se deja el enlace seleccionado para copiarlo a mano.
      campo.current?.select()
      setCopiado('no')
    }
  }

  return (
    <div className="formulario">
      <p className="dialogo-texto">
        Este es el enlace de activación de <strong>{nombre}</strong>. Se muestra <strong>una sola vez</strong>.
      </p>
      <div className="campo">
        <label htmlFor="enlace-activacion">Enlace de activación</label>
        <div className="campo-con-accion">
          <input
            ref={campo}
            id="enlace-activacion"
            className="enlace-activacion"
            value={enlace}
            readOnly
            onFocus={(e) => e.currentTarget.select()}
          />
          <button type="button" className="boton-texto campo-accion" onClick={() => void copiar()}>
            {copiado === 'si' ? 'Copiado' : 'Copiar'}
          </button>
        </div>
      </div>
      <p className="sr-only" aria-live="polite">
        {copiado === 'si' ? 'Enlace copiado.' : copiado === 'no' ? 'No se pudo copiar: el enlace quedó seleccionado.' : ''}
      </p>
      <Aviso tono="info">Entrégalo por un canal seguro. Vence en {VIGENCIA_ENLACE}.</Aviso>
      <div className="dialogo-acciones">
        <button type="button" className="boton boton-primario" onClick={alTerminar}>
          Listo
        </button>
      </div>
    </div>
  )
}

// ---------- Desactivar ----------------------------------------------------

function DialogoDesactivar({
  cuenta,
  fuente,
  alCerrar,
}: {
  cuenta: Cuenta
  fuente: FuenteCuentas
  alCerrar: (r: Resultado | null) => void
}) {
  const titulo = useId()
  const [enviando, setEnviando] = useState(false)
  const [error, setError] = useState<string | null>(null)

  async function confirmar() {
    setEnviando(true)
    setError(null)
    const r = await fuente.desactivar(cuenta.id)
    setEnviando(false)
    if (r.ok) alCerrar({ tono: 'info', texto: `La cuenta de ${cuenta.nombre} quedó desactivada.` })
    else setError(r.mensaje)
  }

  return (
    <Dialogo titulo={`¿Desactivar la cuenta de ${cuenta.nombre}?`} etiquetaId={titulo} alCerrar={() => alCerrar(null)}>
      <p className="dialogo-texto">
        {cuenta.nombre} no podrá volver a entrar y sus sesiones abiertas se cerrarán ahora. Su historial y sus registros
        en la bitácora se conservan.
      </p>
      {error && <Aviso tono="error">{error}</Aviso>}
      <div className="dialogo-acciones">
        <button type="button" className="boton boton-secundario" onClick={() => alCerrar(null)} disabled={enviando} autoFocus>
          Cancelar
        </button>
        <button type="button" className="boton boton-peligro" onClick={() => void confirmar()} disabled={enviando}>
          {enviando ? 'Desactivando…' : 'Desactivar cuenta'}
        </button>
      </div>
    </Dialogo>
  )
}
