-- =====================================================================
-- R4 · Rendimiento de la consulta de la grilla (HU-05, D22 C-5, RNF-03)
--
-- Criterio del informe EV2: la primera página (50 filas) con conteo exacto
-- en menos de 1 s, con 10.000 calificaciones, consultando como analista.
--
-- NO DEJA DATOS: todo va entre BEGIN y ROLLBACK. Se revierten las 10.000
-- calificaciones, sus 300.000 factores, la bitácora que generan y el usuario
-- de prueba. El resultado (tiempos y EXPLAIN ANALYZE) sale en el SELECT final.
--
-- La consulta medida es la que arma PostgREST para
--   .from('v_calificaciones_vigentes').select('*', { count: 'exact' })
--   .eq('mercado','AC').eq('ejercicio',2025).order(...).range(0, 49)
-- (una sola sentencia: la página y el conteo).
--
-- Requiere la migración 20261122150000 (fecha_pago_orden). Para ensayarla
-- antes del db push, se pega la migración después de BEGIN.
-- Ejecutar:  npm run db:r4
-- =====================================================================
BEGIN;

CREATE TEMP TABLE r4_resultado (orden serial, linea text);

DO $r4$
DECLARE
  MARIA CONSTANT text := 'a1111111-0000-4000-8000-0000000000f1';
  cx int; v_carga bigint;
  v_linea text; v_plan text[] := ARRAY[]::text[];
  t0 timestamptz; v_ms numeric; v_tiempos numeric[] := ARRAY[]::numeric[];
  v_total bigint; v_pagina bigint; v_carga_ms numeric; v_avisos bigint;
  v_sql CONSTANT text := $q$
    WITH pgrst_source AS (
      SELECT v.* FROM public.v_calificaciones_vigentes v
       WHERE v.mercado = 'AC' AND v.ejercicio = 2025
       ORDER BY v.ejercicio DESC, v.mercado, v.instrumento, v.fecha_pago_orden, v.secuencia_evento, v.id
       LIMIT 50 OFFSET 0)
    SELECT (SELECT count(*) FROM public.v_calificaciones_vigentes v
             WHERE v.mercado = 'AC' AND v.ejercicio = 2025) AS total,
           count(t) AS pagina,
           coalesce(json_agg(t), '[]') AS cuerpo
      FROM (SELECT * FROM pgrst_source) t $q$;
BEGIN
  SET CONSTRAINTS ALL IMMEDIATE;

  -- ---------- Datos: corredora, analista con sesión vigente y 10.000 filas ----
  INSERT INTO corredores (rut, razon_social) VALUES ('99.000.001-8', 'PRUEBA R4 Corredora X') RETURNING id INTO cx;
  INSERT INTO auth.users (id, email, aud, role) VALUES (MARIA::uuid, 'prueba.r4@nuam.test', 'authenticated', 'authenticated');
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at) VALUES (MARIA::uuid, MARIA::uuid, now(), now());
  INSERT INTO sesiones_actividad (session_id, usuario_id, navegador) VALUES (MARIA::uuid, MARIA::uuid, 'Prueba R4');
  INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id)
  VALUES (MARIA::uuid, '9.000.001-2', 'María (prueba R4)', 'prueba.r4@nuam.test', 'analista', cx);
  INSERT INTO instrumentos (nemo, mercado, nombre)
  SELECT 'TR' || g, 'AC', 'PRUEBA R4 ' || g FROM generate_series(1, 50) g;

  PERFORM set_config('request.jwt.claim.sub', MARIA, true),
          set_config('request.jwt.claims', json_build_object('sub', MARIA, 'role', 'authenticated', 'aal', 'aal1',
                                                             'session_id', MARIA)::text, true);
  INSERT INTO cargas_masivas (tipo, nombre_archivo, ruta_storage, filas_total, estado, usuario_id, corredor_id)
  VALUES ('FACTOR', 'rendimiento_r4.csv', cx || '/rendimiento_r4.csv', 10000, 'GRABADA', MARIA::uuid, cx)
  RETURNING id INTO v_carga;
  -- Un tercio por archivo y el resto manual; 50 instrumentos, 300 fechas de pago.
  t0 := clock_timestamp();
  INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                              descripcion, origen, carga_id, creado_por)
  SELECT 2025, 'AC', 'TR' || (1 + g % 50), date '2025-01-02' + (g % 300), 300000 + g, cx,
         'CARGA DE PRUEBA R4 ' || g,
         CASE WHEN g % 3 = 0 THEN 'ARCHIVO' ELSE 'MANUAL' END::origen_calif,
         CASE WHEN g % 3 = 0 THEN v_carga END, MARIA::uuid
    FROM generate_series(1, 10000) g;
  INSERT INTO factores (calificacion_id, columna, factor)
  SELECT c.id, s.numero, CASE s.numero WHEN 8 THEN 0.52277431 WHEN 9 THEN 0.17400052 WHEN 11 THEN 0.30322517
                                       WHEN 25 THEN 0.19335488 WHEN 30 THEN 0.04294924 ELSE 0 END
    FROM calificaciones c CROSS JOIN columnas_sii s
   WHERE c.corredor_id = cx;
  v_carga_ms := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  SELECT count(*) INTO v_avisos FROM realtime.messages WHERE topic = 'calificaciones:corredor:' || cx;
  ANALYZE calificaciones;
  ANALYZE factores;

  -- ---------- Medición como María (rol authenticated, RLS activa) ----------
  SET LOCAL ROLE authenticated;
  -- 5 ejecuciones: la primera en frío y 4 más; se informa cada una.
  FOR i IN 1..5 LOOP
    t0 := clock_timestamp();
    EXECUTE v_sql INTO v_total, v_pagina;
    v_ms := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
    v_tiempos := v_tiempos || v_ms;
  END LOOP;
  FOR v_linea IN EXECUTE 'EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT) ' || v_sql LOOP
    v_plan := v_plan || v_linea;
  END LOOP;
  RESET ROLE;

  INSERT INTO r4_resultado (linea) VALUES
    (format('R4 %s · María ve %s filas (AC, 2025) y la página trae %s · tiempos (ms): %s · máximo %s ms · criterio < 1000 ms',
            CASE WHEN (SELECT max(x) FROM unnest(v_tiempos) x) < 1000 THEN 'OK' ELSE 'FALLA' END,
            v_total, v_pagina, array_to_string(v_tiempos, ' / '), (SELECT max(x) FROM unnest(v_tiempos) x)));
  INSERT INTO r4_resultado (linea) VALUES
    (format('Contexto: cargar las 10.000 calificaciones y 300.000 factores (con bitácora y aviso Realtime) tomó %s ms; avisos guardados en calificaciones:corredor:<X>: %s', v_carga_ms, v_avisos));
  INSERT INTO r4_resultado (linea) SELECT x FROM unnest(v_plan) x;
END $r4$;

SELECT linea FROM r4_resultado ORDER BY orden;

ROLLBACK;
