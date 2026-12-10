-- =====================================================================
-- HU-03 · Bitácora del auditor responde 500 (defecto del 9-dic, prioridad alta)
--
-- Causa (EXPLAIN ANALYZE con el auditor y la sesión real):
--   La pantalla pide la página con count=exact y PostgREST cuenta con
--   «SELECT 1 FROM v_bitacora WHERE fecha_hora …» sobre todo el rango. Los LEFT
--   JOIN de la vista a usuarios y corredores se eliminan del plan (no aportan
--   columnas al conteo), pero el escaneo de bitacora queda pidiendo la fila
--   completa: «Index Scan using ix_bitacora_fecha», Output con las 9 columnas,
--   ~39.000 bloques del heap para 67.230 registros de la semana. Pasa igual sin
--   RLS (postgres: 39.191 bloques). Contar sobre la tabla, aun con la RLS del
--   auditor, usa «Index Only Scan» y lee 856 bloques. Con la memoria fría ese
--   recorrido de ~105 MB tardó 6–10 s y chocó con el statement_timeout de 8 s
--   de authenticated (9-dic 17:31:34 y 17:31:44 UTC).
--   No es bitacora_llave_vigente: la primera página son 50 DELETE con la llave
--   en su propia foto, y el conteo no calcula columnas.
--
-- Corrección (sin bajar metas ni tocar datos; la bitácora sigue inmutable):
--   1. v_bitacora toma el nombre del usuario y de la corredora con subconsultas
--      escalares en vez de LEFT JOIN. Mismas columnas, mismo orden, mismos tipos,
--      mismo resultado (comparado fila a fila con la vista actual), la misma RLS
--      sobre usuarios y corredores (security_invoker). El conteo ya no necesita
--      la fila: «Index Only Scan», 199 bloques.
--   2. Índice (fecha_hora DESC, id DESC) INCLUDE (accion, corredor_id,
--      usuario_id, calificacion_id), que reemplaza a ix_bitacora_fecha: el conteo
--      con los filtros de la pantalla (acción, corredora, bolsa, usuario,
--      calificación) también se resuelve sin leer el heap, y el orden de la
--      página (fecha_hora DESC, id DESC) sale del índice sin ordenar.
--      Costo: ~20 MB (2.620 páginas para 127.314 registros) contra los ~2 MB del
--      índice que reemplaza; cuenta para la regla de tamaño de la nube.
-- Prueba: B7 en supabase/pruebas/pruebas_nube.sql (falla hoy, pasa con esto).
-- =====================================================================

CREATE OR REPLACE VIEW public.v_bitacora WITH (security_invoker = true) AS
SELECT b.id,
       b.fecha_hora,
       b.accion,
       b.origen,
       b.calificacion_id,
       b.usuario_id,
       (SELECT u.nombre FROM public.usuarios u WHERE u.id = b.usuario_id)          AS usuario_nombre,
       b.corredor_id,
       (SELECT c.razon_social FROM public.corredores c WHERE c.id = b.corredor_id) AS corredor_nombre,
       public.bitacora_llave_vigente(b, 'instrumento')               AS instrumento,
       public.bitacora_llave_vigente(b, 'mercado')                   AS mercado,
       public.bitacora_llave_vigente(b, 'ejercicio')::smallint       AS ejercicio,
       public.bitacora_llave_vigente(b, 'secuencia_evento')::integer AS secuencia_evento,
       public.json_numeros_exactos(b.valor_anterior)                 AS valor_anterior,
       public.json_numeros_exactos(b.valor_nuevo)                    AS valor_nuevo
  FROM public.bitacora b;

-- Los permisos se conservan con CREATE OR REPLACE; se repiten por claridad (20261123120000).
REVOKE ALL ON public.v_bitacora FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.v_bitacora TO authenticated;

CREATE INDEX ix_bitacora_fecha_id ON public.bitacora (fecha_hora DESC, id DESC)
  INCLUDE (accion, corredor_id, usuario_id, calificacion_id);
DROP INDEX public.ix_bitacora_fecha;
