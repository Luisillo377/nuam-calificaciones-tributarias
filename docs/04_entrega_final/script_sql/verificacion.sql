-- =====================================================================
-- NUAM-70 · Verificación de SOLO LECTURA tras ejecutar script_bd_nuam.sql
-- en un proyecto Supabase nuevo (EVA 4, ítem 5 y sección 4.2).
--
-- Comprueba: tablas, vistas, FK, RLS activa, políticas RLS y filas
-- cargadas por los catálogos (20261113202957_catalogos.sql) y seed.sql.
-- Ejecutar en SQL Editor -> New query -> Run (Captura 2).
-- =====================================================================

WITH metricas AS (
  SELECT 1 AS orden,
         'Tablas permanentes en public' AS comprobacion,
         10::bigint AS esperado,
         (SELECT count(*) FROM information_schema.tables
           WHERE table_schema = 'public' AND table_type = 'BASE TABLE') AS obtenido
  UNION ALL
  SELECT 2,
         'Vistas en public',
         3::bigint,
         (SELECT count(*) FROM information_schema.views
           WHERE table_schema = 'public')
  UNION ALL
  SELECT 3,
         'Claves foráneas (FK) en public',
         19::bigint,
         (SELECT count(*) FROM pg_constraint c
            JOIN pg_namespace n ON n.oid = c.connamespace
           WHERE n.nspname = 'public' AND c.contype = 'f')
  UNION ALL
  SELECT 4,
         'Tablas de public con RLS activa',
         10::bigint,
         (SELECT count(*) FROM pg_class c
            JOIN pg_namespace n ON n.oid = c.relnamespace
           WHERE n.nspname = 'public' AND c.relkind = 'r' AND c.relrowsecurity)
  UNION ALL
  SELECT 5,
         'Políticas RLS en public',
         26::bigint,
         (SELECT count(*) FROM pg_policies
           WHERE schemaname = 'public')
  UNION ALL
  SELECT 6,
         'Políticas RLS adicionales (Storage + Realtime del proyecto)',
         3::bigint,
         (SELECT count(*) FROM pg_policies
           WHERE (schemaname = 'storage'  AND tablename = 'objects'  AND policyname IN ('csv_select', 'csv_insert'))
              OR (schemaname = 'realtime' AND tablename = 'messages' AND policyname = 'calif_aviso_select'))
  UNION ALL
  SELECT 7,  'Filas en catalogo mercados',      1::bigint,   (SELECT count(*) FROM public.mercados)
  UNION ALL
  SELECT 8,  'Filas en catalogo columnas_sii',  30::bigint,  (SELECT count(*) FROM public.columnas_sii)
  UNION ALL
  SELECT 9,  'Filas en catalogo corredores',    2::bigint,   (SELECT count(*) FROM public.corredores)
  UNION ALL
  SELECT 10, 'Filas en catalogo instrumentos',  4::bigint,   (SELECT count(*) FROM public.instrumentos)
  UNION ALL
  SELECT 11, 'Filas en usuarios (seed)',        4::bigint,   (SELECT count(*) FROM public.usuarios)
  UNION ALL
  SELECT 12, 'Filas en calificaciones (seed)',  4::bigint,   (SELECT count(*) FROM public.calificaciones)
  UNION ALL
  SELECT 13, 'Filas en factores (seed: 4 x 30)', 120::bigint, (SELECT count(*) FROM public.factores)
  UNION ALL
  SELECT 14, 'Filas en bitacora (INSERT seed)', 4::bigint,   (SELECT count(*) FROM public.bitacora)
)
SELECT comprobacion,
       esperado,
       obtenido,
       CASE WHEN obtenido = esperado THEN 'OK' ELSE 'REVISAR' END AS estado
  FROM metricas
 ORDER BY orden;
