-- =====================================================================
-- HU-03 · Bitácora del auditor: la página de solo UPDATE y la sesión vencida
--
-- Causa 1, la página de solo UPDATE (828 ms medidos por el Tech Lead):
--   Ningún UPDATE de la bitácora trae la llave en valor_nuevo (0 de 41.205),
--   así que bitacora_llave_vigente busca cada campo hacia atrás en la historia
--   de la calificación, leyendo el JSON de cada fila anterior hasta encontrarlo.
--   Son 4 búsquedas por fila (instrumento, mercado, ejercicio, secuencia) y su
--   costo crece con el largo de la historia (la calificación 170 tiene 72 UPDATE
--   después de su único INSERT). La función tiene SET search_path, por lo que
--   Postgres no la integra a la consulta: cada una de las 200 llamadas por página
--   es una consulta aparte que vuelve a evaluar la RLS de bitácora
--   (es_admin() y es_auditor() → mi_rol() → sesion_vigente()).
--
-- Causa 2, el 500 con la sesión vencida:
--   Si la RLS da falso, el filtro elimina cada fila del rango, pero el recorrido
--   del índice igual lee el rango completo antes de devolver 0 filas:
--   72.003 bloques y 33 s para 30 días (statement_timeout de authenticated: 8 s).
--
-- Corrección (sin tocar datos; la bitácora sigue inalterable y D17 no cambia):
--   1. Índice parcial ix_bitacora_calif_llave: solo las filas cuyo valor_nuevo
--      trae algún campo de la llave (los INSERT y los UPDATE que la cambian).
--      La búsqueda hacia atrás llega en 1 o 2 pasos en vez de recorrer la historia.
--   2. v_bitacora calcula la llave con subconsultas propias, con el mismo
--      predicado del índice, en vez de llamar a bitacora_llave_vigente: así la
--      RLS de bitácora se evalúa una vez por consulta y no 200 veces por página.
--      Mismas columnas, mismo orden, mismos tipos y misma regla D17:
--      164.648 comparaciones (41.162 UPDATE × 4 campos) contra la función
--      anterior en la copia restaurada, 0 diferencias.
--   3. v_bitacora corta al inicio si quien consulta no puede ver la bitácora:
--      «WHERE (SELECT es_admin()) OR (SELECT es_auditor())» no depende de la
--      fila, así que Postgres lo evalúa una sola vez (One-Time Filter) y, si da
--      falso, no recorre el índice. Es la misma condición de la política
--      bitacora_select, que sigue igual; la vista no agrega ni quita filas.
--   4. bitacora_llave_vigente lleva el mismo predicado del índice. Ya no la llama
--      la vista; queda como la regla de referencia de D17.
--
-- Mediciones como Jorge (auditor) en la copia restaurada (nuam-restauracion),
-- con la caché caliente, mejor de 3:
--   página de solo UPDATE (7 días)     4.350 bloques · 175 ms  →  1.122 bloques · 12,5 ms
--   UPDATE de la calificación 170      9.647 bloques · 238 ms  →  1.143 bloques · 11,3 ms
--   sesión no vigente (30 días)       72.003 bloques · 33,4 s  →      4 bloques · 1,2 ms
-- Pruebas: B3c, B3d y B3e (D17), B11 (calificación 170) y B12 (sesión no vigente)
-- en supabase/pruebas/pruebas_nube.sql.
-- =====================================================================

CREATE INDEX ix_bitacora_calif_llave ON public.bitacora (calificacion_id, id)
  WHERE valor_nuevo ?| array['instrumento', 'mercado', 'ejercicio', 'secuencia_evento'];

-- CREATE OR REPLACE conserva los permisos pero reemplaza los SET: se repite
-- SET search_path = '' (verificar proconfig después del push).
CREATE OR REPLACE FUNCTION public.bitacora_llave_vigente(p_fila public.bitacora, p_campo text)
RETURNS text
LANGUAGE sql STABLE PARALLEL SAFE SECURITY INVOKER SET search_path = '' AS $$
  SELECT coalesce(
    p_fila.valor_nuevo ->> p_campo,
    p_fila.valor_anterior ->> p_campo,
    (SELECT x.valor_nuevo ->> p_campo
       FROM public.bitacora x
      WHERE x.calificacion_id = p_fila.calificacion_id
        AND x.id < p_fila.id
        AND x.valor_nuevo ?| array['instrumento', 'mercado', 'ejercicio', 'secuencia_evento']
        AND x.valor_nuevo ? p_campo
      ORDER BY x.id DESC
      LIMIT 1))
$$;

REVOKE EXECUTE ON FUNCTION public.bitacora_llave_vigente(public.bitacora, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.bitacora_llave_vigente(public.bitacora, text) TO authenticated;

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
       coalesce(b.valor_nuevo ->> 'instrumento', b.valor_anterior ->> 'instrumento',
         (SELECT x.valor_nuevo ->> 'instrumento' FROM public.bitacora x
           WHERE x.calificacion_id = b.calificacion_id AND x.id < b.id
             AND x.valor_nuevo ?| array['instrumento', 'mercado', 'ejercicio', 'secuencia_evento']
             AND x.valor_nuevo ? 'instrumento'
           ORDER BY x.id DESC LIMIT 1))                                            AS instrumento,
       coalesce(b.valor_nuevo ->> 'mercado', b.valor_anterior ->> 'mercado',
         (SELECT x.valor_nuevo ->> 'mercado' FROM public.bitacora x
           WHERE x.calificacion_id = b.calificacion_id AND x.id < b.id
             AND x.valor_nuevo ?| array['instrumento', 'mercado', 'ejercicio', 'secuencia_evento']
             AND x.valor_nuevo ? 'mercado'
           ORDER BY x.id DESC LIMIT 1))                                            AS mercado,
       coalesce(b.valor_nuevo ->> 'ejercicio', b.valor_anterior ->> 'ejercicio',
         (SELECT x.valor_nuevo ->> 'ejercicio' FROM public.bitacora x
           WHERE x.calificacion_id = b.calificacion_id AND x.id < b.id
             AND x.valor_nuevo ?| array['instrumento', 'mercado', 'ejercicio', 'secuencia_evento']
             AND x.valor_nuevo ? 'ejercicio'
           ORDER BY x.id DESC LIMIT 1))::smallint                                  AS ejercicio,
       coalesce(b.valor_nuevo ->> 'secuencia_evento', b.valor_anterior ->> 'secuencia_evento',
         (SELECT x.valor_nuevo ->> 'secuencia_evento' FROM public.bitacora x
           WHERE x.calificacion_id = b.calificacion_id AND x.id < b.id
             AND x.valor_nuevo ?| array['instrumento', 'mercado', 'ejercicio', 'secuencia_evento']
             AND x.valor_nuevo ? 'secuencia_evento'
           ORDER BY x.id DESC LIMIT 1))::integer                                   AS secuencia_evento,
       public.json_numeros_exactos(b.valor_anterior)                               AS valor_anterior,
       public.json_numeros_exactos(b.valor_nuevo)                                  AS valor_nuevo
  FROM public.bitacora b
 WHERE (SELECT public.es_admin()) OR (SELECT public.es_auditor());

-- Los permisos se conservan con CREATE OR REPLACE; se repiten por claridad (20261209120000).
REVOKE ALL ON public.v_bitacora FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.v_bitacora TO authenticated;
