-- =====================================================================
-- HU-05 · R4 (D22, adenda del 22-nov noche, Z-1): la grilla pivota por fila
--
-- v_grilla_calificaciones juntaba los factores con GROUP BY c.id sobre toda
-- la tabla: Postgres armaba la fila completa de TODAS las calificaciones
-- visibles antes de filtrar, ordenar y cortar la página, y lo hacía dos veces
-- (la página y el conteo exacto). Con 10.000 filas, 1,2 s (R4 pide < 1 s).
--
-- Ahora cada fila pivota sus propios factores con LEFT JOIN LATERAL. Los
-- filtros, el orden y el LIMIT se aplican antes sobre calificaciones, solo se
-- pivotan las filas de la página, y el conteo no toca factores (el LATERAL
-- de una agregación sin GROUP BY devuelve siempre una fila y se descarta).
--
-- Mismas columnas, mismo orden y mismos tipos (CREATE OR REPLACE lo exige),
-- security_invoker = true: la RLS de calificaciones y factores no cambia.
-- v_calificaciones_vigentes no se toca y hereda la mejora.
-- =====================================================================

CREATE OR REPLACE VIEW v_grilla_calificaciones WITH (security_invoker = true) AS
SELECT c.id, c.ejercicio, c.mercado, c.instrumento, to_char(c.fecha_pago, 'DD-MM-YYYY') AS fecha_pago,
       c.descripcion, c.secuencia_evento, c.origen, c.isfut, c.factor_actualizacion, c.corredor_id,
       p.f08,
       p.f09,
       p.f10,
       p.f11,
       p.f12,
       p.f13,
       p.f14,
       p.f15,
       p.f16,
       p.f17,
       p.f18,
       p.f19,
       p.f20,
       p.f21,
       p.f22,
       p.f23,
       p.f24,
       p.f25,
       p.f26,
       p.f27,
       p.f28,
       p.f29,
       p.f30,
       p.f31,
       p.f32,
       p.f33,
       p.f34,
       p.f35,
       p.f36,
       p.f37
  FROM calificaciones c
  LEFT JOIN LATERAL (
    SELECT
           max(f.factor) FILTER (WHERE f.columna = 8) AS f08,
           max(f.factor) FILTER (WHERE f.columna = 9) AS f09,
           max(f.factor) FILTER (WHERE f.columna = 10) AS f10,
           max(f.factor) FILTER (WHERE f.columna = 11) AS f11,
           max(f.factor) FILTER (WHERE f.columna = 12) AS f12,
           max(f.factor) FILTER (WHERE f.columna = 13) AS f13,
           max(f.factor) FILTER (WHERE f.columna = 14) AS f14,
           max(f.factor) FILTER (WHERE f.columna = 15) AS f15,
           max(f.factor) FILTER (WHERE f.columna = 16) AS f16,
           max(f.factor) FILTER (WHERE f.columna = 17) AS f17,
           max(f.factor) FILTER (WHERE f.columna = 18) AS f18,
           max(f.factor) FILTER (WHERE f.columna = 19) AS f19,
           max(f.factor) FILTER (WHERE f.columna = 20) AS f20,
           max(f.factor) FILTER (WHERE f.columna = 21) AS f21,
           max(f.factor) FILTER (WHERE f.columna = 22) AS f22,
           max(f.factor) FILTER (WHERE f.columna = 23) AS f23,
           max(f.factor) FILTER (WHERE f.columna = 24) AS f24,
           max(f.factor) FILTER (WHERE f.columna = 25) AS f25,
           max(f.factor) FILTER (WHERE f.columna = 26) AS f26,
           max(f.factor) FILTER (WHERE f.columna = 27) AS f27,
           max(f.factor) FILTER (WHERE f.columna = 28) AS f28,
           max(f.factor) FILTER (WHERE f.columna = 29) AS f29,
           max(f.factor) FILTER (WHERE f.columna = 30) AS f30,
           max(f.factor) FILTER (WHERE f.columna = 31) AS f31,
           max(f.factor) FILTER (WHERE f.columna = 32) AS f32,
           max(f.factor) FILTER (WHERE f.columna = 33) AS f33,
           max(f.factor) FILTER (WHERE f.columna = 34) AS f34,
           max(f.factor) FILTER (WHERE f.columna = 35) AS f35,
           max(f.factor) FILTER (WHERE f.columna = 36) AS f36,
           max(f.factor) FILTER (WHERE f.columna = 37) AS f37
      FROM factores f
     WHERE f.calificacion_id = c.id
  ) p ON true;
