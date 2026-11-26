import { Ayuda } from '../componentes/Ayuda'

type PropsCampo = {
  idBase: string
  columna: number
  nombre: string
  valor: string
  error?: string
  onCambio: (valor: string) => void
  onSalir: () => void
}

/**
 * Un monto del formulario de ingreso (HU-06).
 *
 * Z-7 (adenda de D23): la ayuda con el nombre oficial de la columna NO es una
 * parada de tabulación, porque Tab debe saltar de un monto al siguiente. El
 * nombre no se pierde: el `input` lo anuncia con `aria-describedby` (el id del
 * globo de la ayuda y, si hay, el del error).
 *
 * HU-07 (D24 F-5) lo generaliza para los factores: `prefijo` separa los ids
 * de las dos pestañas y `etiqueta` cambia «Columna 8» por «Factor 8».
 */
export function CampoMonto({
  idBase,
  columna,
  nombre,
  valor,
  error,
  onCambio,
  onSalir,
  prefijo = 'm',
  etiqueta = 'Columna',
  placeholder = '0',
}: PropsCampo & { prefijo?: string; etiqueta?: string; placeholder?: string }) {
  const idCampo = `${idBase}-${prefijo}${columna}`
  const idNombre = `${idCampo}-nombre`
  const idError = `${idCampo}-error`
  return (
    <div className="campo">
      <label htmlFor={idCampo} className="etiqueta-monto">
        {etiqueta}{' '}
        <Ayuda texto={nombre} enfocable={false} idTexto={idNombre}>
          <span className="tabular">{columna}</span>
        </Ayuda>
      </label>
      <input
        id={idCampo}
        className="num tabular"
        inputMode="decimal"
        placeholder={placeholder}
        autoComplete="off"
        value={valor}
        aria-invalid={error ? true : undefined}
        aria-describedby={error ? `${idNombre} ${idError}` : idNombre}
        onBlur={onSalir}
        onChange={(e) => onCambio(e.target.value)}
      />
      {error && (
        <p className="campo-error" id={idError}>
          {error}
        </p>
      )}
    </div>
  )
}

/** Un factor de la pestaña Factores (HU-07): el mismo patrón Z-7, con ids `f8` a `f37`. */
export function CampoFactor(props: PropsCampo) {
  return <CampoMonto {...props} prefijo="f" etiqueta="Factor" placeholder="0,00000000" />
}
