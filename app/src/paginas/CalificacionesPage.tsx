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
    supabase
      .from('calificaciones')
      .select('corredor_id')
      .then(({ data, error: e }) => {
        if (!vigente) return
        if (e) return setError('No se pudieron leer las calificaciones.')
        const filas = data ?? []
        setResumen({
          oficiales: filas.filter((f) => f.corredor_id === null).length,
          propias: corredoraId === null ? 0 : filas.filter((f) => f.corredor_id === corredoraId).length,
          otras: filas.filter((f) => f.corredor_id !== null && f.corredor_id !== corredoraId).length,
        })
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
