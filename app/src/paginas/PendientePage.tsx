/** Secciones del menú que se construyen en historias posteriores. */
export default function PendientePage({ titulo, historia, texto }: { titulo: string; historia: string; texto: string }) {
  return (
    <>
      <header className="contenido-encabezado">
        <h1 className="contenido-titulo">{titulo}</h1>
        <p className="contenido-texto">{texto}</p>
      </header>
      <div className="tarjeta vacio">
        <p>Esta sección se construye en la {historia}.</p>
      </div>
    </>
  )
}
