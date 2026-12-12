-- =====================================================================
-- NUAM-70 · Verificación de SOLO LECTURA tras ejecutar script_bd_nuam.sql
-- (34 migraciones + seed.sql) en un proyecto Supabase limpio
-- (EVA 4, ítem 5 y sección 4.2).
--
-- Comprueba: tablas, vistas, FK, RLS activa, políticas RLS (public y
-- Storage/Realtime), filas cargadas por catálogos y seed.sql, CHECK de
-- posicion en 1..3000 (migración #31), eliminación de ix_bitacora_jsonb
-- (migración #30), tope de 3.000 en privado.verificar_filas_carga
-- (migración #32), índice parcial ix_bitacora_calif_llave (migración #33)
-- y eliminación de bitacora_llave_vigente (migración #34).
-- Ejecutar en SQL Editor -> New query -> Run (Captura 2).
-- =====================================================================

WITH metricas AS (
  SELECT 1 AS orden,
         'Tablas permanentes en public' AS comprobacion,
         11::bigint AS esperado,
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
         21::bigint,
         (SELECT count(*) FROM pg_constraint c
            JOIN pg_namespace n ON n.oid = c.connamespace
           WHERE n.nspname = 'public' AND c.contype = 'f')
  UNION ALL
  SELECT 4,
         'Tablas de public con RLS activa',
         11::bigint,
         (SELECT count(*) FROM pg_class c
            JOIN pg_namespace n ON n.oid = c.relnamespace
           WHERE n.nspname = 'public' AND c.relkind = 'r' AND c.relrowsecurity)
  UNION ALL
  SELECT 5,
         'Políticas RLS en public',
         30::bigint,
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
  UNION ALL
  SELECT 15, 'Filas en carga_preparacion',      0::bigint,   (SELECT count(*) FROM public.carga_preparacion)
  UNION ALL
  SELECT 16,
         'CHECK carga_preparacion_posicion_check (1..3000)',
         1::bigint,
         (SELECT count(*) FROM pg_constraint c
            JOIN pg_namespace n ON n.oid = c.connamespace
           WHERE n.nspname = 'public'
             AND c.conname = 'carga_preparacion_posicion_check'
             AND pg_get_constraintdef(c.oid) LIKE '%>= 1%<= 3000%')
  UNION ALL
  SELECT 17,
         'Índice ix_bitacora_jsonb eliminado (0 esperados)',
         0::bigint,
         (SELECT count(*) FROM pg_indexes
           WHERE schemaname = 'public' AND indexname = 'ix_bitacora_jsonb')
  UNION ALL
  SELECT 18,
         'Tope 3.000 en privado.verificar_filas_carga',
         1::bigint,
         (SELECT count(*) FROM pg_proc p
            JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname = 'privado'
             AND p.proname = 'verificar_filas_carga'
             AND p.prosrc LIKE '%> 3000%'
             AND p.prosrc LIKE '%3.000 filas%'
             AND p.prosrc NOT LIKE '%10000%')
  UNION ALL
  SELECT 19,
         'Índice parcial ix_bitacora_calif_llave creado',
         1::bigint,
         (SELECT count(*) FROM pg_indexes
           WHERE schemaname = 'public' AND indexname = 'ix_bitacora_calif_llave')
  UNION ALL
  SELECT 20,
         'Función bitacora_llave_vigente eliminada (0 esperados)',
         0::bigint,
         (SELECT count(*) FROM pg_proc p
            JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname = 'public' AND p.proname = 'bitacora_llave_vigente')
)
SELECT comprobacion,
       esperado,
       obtenido,
       CASE WHEN obtenido = esperado THEN 'OK' ELSE 'REVISAR' END AS estado
  FROM metricas
 ORDER BY orden;
