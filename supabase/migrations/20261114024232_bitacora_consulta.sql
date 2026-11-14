-- =====================================================================
-- HU-03 · Consulta de la bitácora (RF-17, RNF-05) · decisiones D16 y D17
-- Encargo: docs/03_construccion/encargos/HU-03_bitacora.md (T2b)
-- D17, revisión del 14-nov: llave vigente y números exactos, sin deuda técnica.
-- =====================================================================

-- ---------- 1. TRUNCATE también queda bloqueado -------------------------
-- tr_bitacora_inalterable cubre UPDATE y DELETE fila a fila, pero TRUNCATE no
-- dispara triggers de fila: solo lo impedía el REVOKE, y el dueño de la tabla
-- podía vaciarla. Este trigger de sentencia lo bloquea para todos.
CREATE TRIGGER tr_bitacora_sin_truncate BEFORE TRUNCATE ON bitacora
  FOR EACH STATEMENT EXECUTE FUNCTION tg_bitacora_inalterable();

-- ---------- 2. Valor vigente de la llave (D17, revisión del 14-nov) ------
-- Devuelve instrumento, mercado, ejercicio o secuencia_evento tal como estaba
-- en el momento del cambio registrado en p_fila. Usa el primero que exista:
--   1) valor_nuevo de la propia fila (UPDATE de cabecera que cambia la llave, INSERT);
--   2) valor_anterior de la propia fila (DELETE);
--   3) valor_nuevo del registro anterior más reciente de la misma calificación
--      que contenga el campo (UPDATE de un factor, o de cabecera sin la llave).
-- La bitácora es autosuficiente (D16): no se une con `calificaciones`.
-- SECURITY INVOKER: la subconsulta respeta la RLS de quien consulta.
CREATE FUNCTION bitacora_llave_vigente(p_fila public.bitacora, p_campo text)
RETURNS text
LANGUAGE sql STABLE PARALLEL SAFE SECURITY INVOKER SET search_path = '' AS $$
  SELECT coalesce(
    p_fila.valor_nuevo ->> p_campo,
    p_fila.valor_anterior ->> p_campo,
    (SELECT x.valor_nuevo ->> p_campo
       FROM public.bitacora x
      WHERE x.calificacion_id = p_fila.calificacion_id
        AND x.id < p_fila.id
        AND x.valor_nuevo ? p_campo
      ORDER BY x.id DESC
      LIMIT 1))
$$;

-- ---------- 3. Números exactos dentro del JSON (RNF-02) -----------------
-- Recorre objetos y arreglos (incluido `factores`) y convierte cada número JSON
-- en un string con su texto exacto: 0.60000000 → "0.60000000". Así la app
-- recibe JSON estándar y nunca convierte un factor o monto a punto flotante.
-- Los escalares se convierten en la misma pasada; la función solo se llama a
-- sí misma para objetos y arreglos anidados (una foto con 30 factores = 2 llamadas).
CREATE FUNCTION json_numeros_exactos(p jsonb)
RETURNS jsonb
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE SET search_path = '' AS $$
  SELECT CASE jsonb_typeof(p)
    WHEN 'number' THEN to_jsonb(p #>> '{}')
    WHEN 'object' THEN (
      SELECT coalesce(jsonb_object_agg(e.key, CASE jsonb_typeof(e.value)
                                                WHEN 'number' THEN to_jsonb(e.value #>> '{}')
                                                WHEN 'object' THEN public.json_numeros_exactos(e.value)
                                                WHEN 'array'  THEN public.json_numeros_exactos(e.value)
                                                ELSE e.value END), '{}'::jsonb)
        FROM jsonb_each(p) AS e)
    WHEN 'array' THEN (
      SELECT coalesce(jsonb_agg(CASE jsonb_typeof(e.value)
                                  WHEN 'number' THEN to_jsonb(e.value #>> '{}')
                                  WHEN 'object' THEN public.json_numeros_exactos(e.value)
                                  WHEN 'array'  THEN public.json_numeros_exactos(e.value)
                                  ELSE e.value END ORDER BY e.n), '[]'::jsonb)
        FROM jsonb_array_elements(p) WITH ORDINALITY AS e(value, n))
    ELSE p
  END
$$;

REVOKE EXECUTE ON FUNCTION bitacora_llave_vigente(public.bitacora, text), json_numeros_exactos(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION bitacora_llave_vigente(public.bitacora, text), json_numeros_exactos(jsonb) TO authenticated;

-- ---------- 4. Vista de consulta (D16, opción C) ------------------------
-- No se une con `calificaciones`: la RLS le ocultaría al administrador las
-- calificaciones de corredoras y las eliminadas ya no existen (D16).
-- security_invoker: solo administrador y auditor la ven (RLS bitacora_select).
CREATE OR REPLACE VIEW v_bitacora WITH (security_invoker = true) AS
SELECT b.id,
       b.fecha_hora,
       b.accion,
       b.origen,
       b.calificacion_id,
       b.usuario_id,
       u.nombre                                                      AS usuario_nombre,
       b.corredor_id,
       c.razon_social                                                AS corredor_nombre,
       public.bitacora_llave_vigente(b, 'instrumento')               AS instrumento,
       public.bitacora_llave_vigente(b, 'mercado')                   AS mercado,
       public.bitacora_llave_vigente(b, 'ejercicio')::smallint       AS ejercicio,
       public.bitacora_llave_vigente(b, 'secuencia_evento')::integer AS secuencia_evento,
       public.json_numeros_exactos(b.valor_anterior)                 AS valor_anterior,
       public.json_numeros_exactos(b.valor_nuevo)                    AS valor_nuevo
  FROM bitacora b
  LEFT JOIN usuarios   u ON u.id = b.usuario_id
  LEFT JOIN corredores c ON c.id = b.corredor_id;

REVOKE ALL ON v_bitacora FROM PUBLIC, anon;
GRANT SELECT ON v_bitacora TO authenticated;

-- ---------- 5. Índice para el valor vigente de la llave -----------------
-- Completo (calificacion_id, id): la búsqueda del registro anterior recorre el
-- índice hacia atrás desde la fila consultada. Reemplaza a ix_bitacora_calif
-- (solo calificacion_id), que queda cubierto por este y sería redundante.
DROP INDEX IF EXISTS ix_bitacora_calif;
CREATE INDEX ix_bitacora_calif_id ON bitacora (calificacion_id, id);
