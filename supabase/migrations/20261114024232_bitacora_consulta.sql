-- =====================================================================
-- HU-03 · Consulta de la bitácora (RF-17, RNF-05) · decisión D16
-- Encargo: docs/03_construccion/encargos/HU-03_bitacora.md (T2b)
-- =====================================================================

-- ---------- 1. TRUNCATE también queda bloqueado -------------------------
-- tr_bitacora_inalterable cubre UPDATE y DELETE fila a fila, pero TRUNCATE no
-- dispara triggers de fila: solo lo impedía el REVOKE, y el dueño de la tabla
-- podía vaciarla. Este trigger de sentencia lo bloquea para todos.
CREATE TRIGGER tr_bitacora_sin_truncate BEFORE TRUNCATE ON bitacora
  FOR EACH STATEMENT EXECUTE FUNCTION tg_bitacora_inalterable();

-- ---------- 2. Vista de consulta (D16, opción C) ------------------------
-- El instrumento, mercado, ejercicio y secuencia salen de la PROPIA bitácora (D17):
-- primero de la misma fila (valor_nuevo, luego valor_anterior), para que un
-- UPDATE de cabecera que cambia el instrumento muestre el nuevo; si la fila no
-- los trae (UPDATE de un factor), de la foto del INSERT o, si se eliminó, del DELETE.
-- No se une con `calificaciones`: la RLS le ocultaría al administrador las
-- calificaciones de corredoras y las eliminadas ya no existen (D16).
--
-- valor_anterior y valor_nuevo se entregan como TEXTO JSON (no jsonb): así la
-- app formatea los factores y montos exactamente como los guarda la base
-- (NUMERIC 18,8, RNF-02) sin pasar por números de punto flotante de JavaScript.
--
-- security_invoker: solo administrador y auditor la ven (RLS bitacora_select).
CREATE OR REPLACE VIEW v_bitacora WITH (security_invoker = true) AS
SELECT b.id,
       b.fecha_hora,
       b.accion,
       b.origen,
       b.calificacion_id,
       b.usuario_id,
       u.nombre                                   AS usuario_nombre,
       b.corredor_id,
       c.razon_social                             AS corredor_nombre,
       coalesce(b.valor_nuevo ->> 'instrumento', b.valor_anterior ->> 'instrumento',
                f.foto ->> 'instrumento')                         AS instrumento,
       coalesce(b.valor_nuevo ->> 'mercado', b.valor_anterior ->> 'mercado',
                f.foto ->> 'mercado')                             AS mercado,
       coalesce(b.valor_nuevo ->> 'ejercicio', b.valor_anterior ->> 'ejercicio',
                f.foto ->> 'ejercicio')::smallint                 AS ejercicio,
       coalesce(b.valor_nuevo ->> 'secuencia_evento', b.valor_anterior ->> 'secuencia_evento',
                f.foto ->> 'secuencia_evento')::integer           AS secuencia_evento,
       b.valor_anterior::text                     AS valor_anterior,
       b.valor_nuevo::text                        AS valor_nuevo
  FROM bitacora b
  LEFT JOIN usuarios   u ON u.id = b.usuario_id
  LEFT JOIN corredores c ON c.id = b.corredor_id
  LEFT JOIN LATERAL (
    SELECT CASE WHEN x.accion = 'INSERT' THEN x.valor_nuevo ELSE x.valor_anterior END AS foto
      FROM bitacora x
     WHERE x.calificacion_id = b.calificacion_id
       AND x.accion IN ('INSERT', 'DELETE')
     ORDER BY (x.accion = 'INSERT') DESC, x.id
     LIMIT 1
  ) f ON true;

REVOKE ALL ON v_bitacora FROM PUBLIC, anon;
GRANT SELECT ON v_bitacora TO authenticated;

-- ---------- 3. Índice para la subconsulta del instrumento ----------------
-- Sin él, cada fila de la vista recorre la bitácora completa buscando la foto.
CREATE INDEX IF NOT EXISTS ix_bitacora_foto ON bitacora (calificacion_id, id)
  WHERE accion IN ('INSERT', 'DELETE');
