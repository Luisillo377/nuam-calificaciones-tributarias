import { Ayuda } from '../componentes/Ayuda'

/**
 * Un monto del formulario de ingreso (HU-06).
 *
 * Z-7 (adenda de D23): la ayuda con el nombre oficial de la columna NO es una
 * parada de tabulación, porque Tab debe saltar de un monto al siguiente. El
 * nombre no se pierde: el `input` lo anuncia con `aria-describedby` (el id del
 * globo de la ayuda y, si hay, el del error).
 */
export function CampoMonto({
  idBase,
  columna,
  nombre,
  valor,
  error,
  onCambio,
  onSalir,
}: {
  idBase: string
  columna: number
  nombre: string
  valor: string
  error?: string
  onCambio: (valor: string) => void
  onSalir: () => void
}) {
  const idCampo = `${idBase}-m${columna}`
  const idNombre = `${idCampo}-nombre`
  const idError = `${idCampo}-error`
  return (
    <div className="campo">
      <label htmlFor={idCampo} className="etiqueta-monto">
        Columna{' '}
        <Ayuda texto={nombre} enfocable={false} idTexto={idNombre}>
          <span className="tabular">{columna}</span>
        </Ayuda>
      </label>
      <input
        id={idCampo}
        className="num tabular"
        inputMode="decimal"
        placeholder="0"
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
