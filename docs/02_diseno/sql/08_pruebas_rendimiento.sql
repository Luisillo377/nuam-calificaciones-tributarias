-- =====================================================================
-- 08 · Pruebas de rendimiento de la base (RNF-03)
--      Ejecutar sobre 00, 01, 02, 03 y 05 (con RLS activo).
--      Simula el núcleo de una carga masiva de 10.000 calificaciones
--      (300.000 factores) hecha por la analista María Pérez (Corredora X),
--      con políticas RLS, triggers de bitácora y validación de la suma activos.
--      Los tiempos los entrega \timing de psql.
-- =====================================================================
\pset footer off
\timing on

CREATE OR REPLACE FUNCTION public.t_como(p_uid text, p_aal text DEFAULT 'aal1') RETURNS text
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_uid, ''), false)
      || set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', p_aal)::text, false)
$$;

\echo '== R1 · calcular_factores() con el ejemplo del HDU, 10.000 veces =='
SELECT count(*) AS calculos, min(factor) FILTER (WHERE columna = 8) AS f8_min, max(factor) FILTER (WHERE columna = 8) AS f8_max
  FROM generate_series(1, 10000) g,
       LATERAL calcular_factores('{"8":192770580,"9":64161878,"10":0,"11":111812860,"25":71298705,"30":15837333}');

\echo '== R2 · Carga de 10.000 calificaciones y 300.000 factores en una sola transacción (María, Corredora X, RLS activo) =='
SELECT t_como('11111111-1111-1111-1111-111111111111') \gset
SET ROLE authenticated;
BEGIN;
INSERT INTO cargas_masivas (tipo, nombre_archivo, ruta_storage, filas_total, estado, usuario_id, corredor_id)
VALUES ('FACTOR', 'rendimiento_10000.csv', '1/2026-11-12_rendimiento_10000.csv', 10000, 'VALIDADA', auth.uid(), 1)
RETURNING id AS carga_id \gset
INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, carga_id, creado_por)
SELECT 2025, 'AC', 'ADP', date '2025-01-02' + (g % 300), 200000 + g, 1, 'CARGA DE PRUEBA ' || g, 'ARCHIVO', :carga_id, auth.uid()
  FROM generate_series(1, 10000) g;
INSERT INTO factores (calificacion_id, columna, factor)
SELECT c.id, s.numero, CASE s.numero WHEN 8 THEN 0.52277431 WHEN 9 THEN 0.17400052 WHEN 11 THEN 0.30322517
                                     WHEN 25 THEN 0.19335488 WHEN 30 THEN 0.04294924 ELSE 0 END
  FROM calificaciones c CROSS JOIN columnas_sii s
 WHERE c.carga_id = :carga_id;
COMMIT;
RESET ROLE;
SELECT (SELECT count(*) FROM calificaciones WHERE carga_id = :carga_id) AS calificaciones_grabadas,
       (SELECT count(*) FROM factores f JOIN calificaciones c ON c.id = f.calificacion_id WHERE c.carga_id = :carga_id) AS factores_grabados,
       (SELECT count(*) FROM bitacora WHERE accion = 'INSERT' AND calificacion_id IN
          (SELECT id FROM calificaciones WHERE carga_id = :carga_id)) AS registros_bitacora;

\echo '== R3 · Volver a cargar el mismo archivo (upsert por llave de negocio): no debe duplicar =='
SELECT t_como('11111111-1111-1111-1111-111111111111') \gset
SET ROLE authenticated;
INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, carga_id, creado_por)
SELECT 2025, 'AC', 'ADP', date '2025-01-02' + (g % 300), 200000 + g, 1, 'CARGA DE PRUEBA ' || g || ' (corregida)', 'ARCHIVO', :carga_id, auth.uid()
  FROM generate_series(1, 10000) g
ON CONFLICT ON CONSTRAINT uq_calificacion_llave DO UPDATE SET descripcion = EXCLUDED.descripcion;
RESET ROLE;
SELECT count(*) AS calificaciones_de_la_carga_tras_repetir FROM calificaciones WHERE carga_id = :carga_id;

\echo '== R4 · Consulta de la grilla con filtros (primera página de 50) como María, sobre 10.000 calificaciones =='
SELECT t_como('11111111-1111-1111-1111-111111111111') \gset
SET ROLE authenticated;
SELECT count(*) AS filas_visibles_maria FROM v_grilla_calificaciones WHERE mercado = 'AC' AND ejercicio = 2025;
SELECT id, instrumento, fecha_pago, f08, f09, f11 FROM v_grilla_calificaciones
 WHERE mercado = 'AC' AND ejercicio = 2025 ORDER BY id LIMIT 3;
RESET ROLE;

\echo '== R5 · Aislamiento a escala: Andrés Soto (Corredora Y) consulta lo mismo =='
SELECT t_como('22222222-2222-2222-2222-222222222222') \gset
SET ROLE authenticated;
SELECT count(*) AS filas_visibles_andres, count(*) FILTER (WHERE corredor_id = 1) AS filas_de_la_corredora_x
  FROM v_grilla_calificaciones WHERE mercado = 'AC' AND ejercicio = 2025;
RESET ROLE;

\timing off
DROP FUNCTION public.t_como(text, text);
