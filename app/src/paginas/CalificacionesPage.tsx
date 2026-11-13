import { useEffect, useState } from 'react'
import { useAuth } from '../auth/contexto'
import { supabase } from '../lib/supabase'
import { Aviso } from '../componentes/PantallaAcceso'

type Resumen = { oficiales: number; propias: number; otras: number }

/**
 * Inicio provisorio después del login. La grilla completa es HU-05 (Sprint 3).
 * Muestra lo que la RLS deja ver al usuario: así se comprueba el criterio de
 * HU-01 «el analista ve solo las calificaciones de su corredora».
 */
export default function CalificacionesPage() {
  const { estado } = useAuth()
  const [resumen, setResumen] = useState<Resumen | null>(null)
  const [error, setError] = useState<string | null>(null)
  const perfil = estado.tipo === 'listo' ? estado.perfil : null
  const corredoraId = perfil?.corredora?.id ?? null

  useEffect(() => {
    let vigente = true
    // Conteos en la base (head: true): no traen filas ni chocan con el límite de 1.000 de la API.
    const contar = () => supabase.from('calificaciones').select('id', { count: 'exact', head: true })
    Promise.all([
      contar().is('corredor_id', null),
      corredoraId === null ? Promise.resolve({ count: 0, error: null }) : contar().eq('corredor_id', corredoraId),
      corredoraId === null ? contar().not('corredor_id', 'is', null) : contar().not('corredor_id', 'is', null).neq('corredor_id', corredoraId),
    ]).then(([oficiales, propias, otras]) => {
      if (!vigente) return
      if (oficiales.error || propias.error || otras.error) return setError('No se pudieron leer las calificaciones.')
      setResumen({ oficiales: oficiales.count ?? 0, propias: propias.count ?? 0, otras: otras.count ?? 0 })
    })
    return () => {
      vigente = false
    }
  }, [corredoraId])

  if (!perfil) return null
  const esAnalista = perfil.rol === 'analista'

  return (
    <>
      <header className="contenido-encabezado">
        <h1 className="contenido-titulo">Calificaciones tributarias</h1>
        <p className="contenido-texto">
          {perfil.rol === 'auditor'
            ? 'Vista de solo lectura de todas las calificaciones (oficiales y de cada corredora).'
            : esAnalista
              ? `Ves la versión oficial de la Bolsa y los ajustes de ${perfil.corredora?.razonSocial ?? 'tu corredora'}.`
              : 'Administras la versión oficial de la Bolsa.'}
        </p>
      </header>

      {error && <Aviso tono="error">{error}</Aviso>}

      <section className="resumen" aria-busy={!resumen && !error}>
        <Dato etiqueta="Oficiales de la Bolsa" valor={resumen?.oficiales} />
        {esAnalista && <Dato etiqueta={`De ${perfil.corredora?.razonSocial ?? 'tu corredora'}`} valor={resumen?.propias} />}
        {perfil.rol === 'auditor' && <Dato etiqueta="De corredoras" valor={resumen?.otras} />}
      </section>

      <p className="contenido-nota">La grilla con filtros, ingreso y carga masiva llega en el Sprint 3 (HU-05 en adelante).</p>
    </>
  )
}

function Dato({ etiqueta, valor }: { etiqueta: string; valor: number | undefined }) {
  return (
    <div className="tarjeta dato">
      <p className="dato-etiqueta">{etiqueta}</p>
      <p className="dato-valor">{valor === undefined ? '—' : valor.toLocaleString('es-CL')}</p>
    </div>
  )
}
