-- =====================================================================
-- HISTÓRICO (Z-13, adenda 15 de D31): la migración
-- 20261208120000_carga_montos_por_lotes.sql borra previsualizar_carga_montos,
-- grabar_carga_montos y privado.revisar_carga_montos. Este script queda como
-- evidencia de su adenda y ya NO corre contra la base después de ese push; no
-- se actualiza. La vista previa y el grabado de montos se prueban ahora en
-- pruebas_nube.sql (P13-C) y en rendimiento_hu13.apitest.ts.
-- ---------------------------------------------------------------------
-- HU-13 · Rendimiento de la carga de montos (D31 C-9 y adenda 1 §2.3)
--
-- 10.000 filas con el PEOR CASO de envío: los 30 montos de cada fila con
-- 19 caracteres (10 enteros, punto y 8 decimales), como una analista (rol
-- authenticated, RLS activa). Mismo procedimiento que HU11-Q5: se mide la
-- sentencia y el trabajo de los triggers diferidos (bitácora y suma F8–F16),
-- que en la API corre en el COMMIT; aquí se dispara con SET CONSTRAINTS ALL
-- IMMEDIATE.
--
--  (a) previsualizar_carga_montos de las 10.000 filas      meta: 5 s o menos
--  (b) grabar_carga_montos de 10.000 filas nuevas         meta: 35 s o menos
--  (c) la misma carga otra vez con otros montos: 10.000 filas que se
--      actualizan por su llave (el camino más pesado: cambian los 30
--      factores de cada fila y cada uno registra su bitácora)
--  Tamaños: lo que se envía (p_filas) y la respuesta de la vista previa.
--
-- Una fase por corrida: la API de administración corta cada petición a los
-- ~100 s (524) y cada sentencia a los 2 min. Se cambia la fase en la línea
-- de set_config ('a', 'b' o 'c') y se ejecuta tres veces. Para (c), las
-- 10.000 filas ya existentes se insertan directo como postgres (sin medir,
-- con sus triggers disparados antes de medir), como si se hubieran
-- ingresado por pantalla con otros montos.
--
-- NO DEJA DATOS: todo va entre BEGIN y ROLLBACK, incluido el objeto de Storage.
-- Ejecutar:  npx supabase db query --remote --yes -f supabase/pruebas/rendimiento_p13.sql
-- =====================================================================
BEGIN;

SELECT set_config('p13.fase', 'a', true);   -- 'a', 'b' o 'c'

CREATE TEMP TABLE p13_resultado (orden serial, linea text);
CREATE TEMP TABLE p13_estado (cx int, ruta text, filas jsonb, filas2 jsonb);

-- ---------- Datos: corredora, analista con sesión vigente, instrumento, archivo y filas ----
DO $datos$
DECLARE
  MARIA CONSTANT text := 'a1111111-0000-4000-8000-0000000000d3';
  cx int;
  v_ruta text;
  v_filas jsonb;
  v_envio bigint;
  v_largos text;
BEGIN
  INSERT INTO corredores (rut, razon_social) VALUES ('99.000.001-8', 'PRUEBA P13 Corredora X') RETURNING id INTO cx;
  INSERT INTO auth.users (id, email, aud, role) VALUES (MARIA::uuid, 'prueba.p13@nuam.test', 'authenticated', 'authenticated');
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at) VALUES (MARIA::uuid, MARIA::uuid, now(), now());
  INSERT INTO sesiones_actividad (session_id, usuario_id, navegador) VALUES (MARIA::uuid, MARIA::uuid, 'Prueba P13');
  INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id)
  VALUES (MARIA::uuid, '9.000.001-2', 'María (prueba P13)', 'prueba.p13@nuam.test', 'analista', cx);
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('TP13', 'AC', 'PRUEBA P13');
  v_ruta := cx || '/2026-12-06_p13aaaaa_rendimiento_p13.csv';
  INSERT INTO storage.objects (bucket_id, name, owner_id) VALUES ('cargas-csv', v_ruta, MARIA);

  -- 10.000 filas, cada una con los 30 montos de 19 caracteres, distintos entre sí.
  -- Todos entre 1.000.000.000 y 9.999.999.999: un crédito nunca supera la suma de 8 a 19.
  PERFORM setseed(0.13);
  SELECT jsonb_agg(jsonb_build_object(
           'fila', (g + 1)::text, 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TP13',
           'fec_pago', to_char(date '2025-01-02' + (g % 300), 'DD-MM-YYYY'), 'sec_eve', (600000 + g)::text,
           'descripcion', 'CARGA DE PRUEBA P13 ' || g,
           'montos', (SELECT jsonb_object_agg(s.numero::text,
                                ((100000000000000000 + floor(random() * 899999999999999999)::numeric) / 100000000)::numeric(18,8)::text)
                        FROM columnas_sii s WHERE g > 0)))
    INTO v_filas
    FROM generate_series(1, 10000) g;

  -- la recarga: mismas llaves, otros montos en 8, 9 y 11 (cambian sus factores de 8 a 37)
  INSERT INTO p13_estado (cx, ruta, filas, filas2)
  SELECT cx, v_ruta, v_filas,
         (SELECT jsonb_agg(jsonb_set(jsonb_set(jsonb_set(e, '{montos,8}', '"1000000000.00000001"'), '{montos,9}', '"2000000000.00000002"'),
                                     '{montos,11}', '"3000000000.00000003"'))
            FROM jsonb_array_elements(v_filas) e);

  -- (c) parte de las 10.000 filas ya grabadas por pantalla (MANUAL), con los montos del archivo
  IF current_setting('p13.fase') = 'c' THEN
    WITH ins AS (
      INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
      SELECT 2025, 'AC', 'TP13', to_date(e ->> 'fec_pago', 'DD-MM-YYYY'), (e ->> 'sec_eve')::int, cx, e ->> 'descripcion', 'MANUAL', MARIA::uuid
        FROM jsonb_array_elements(v_filas) e
      RETURNING id, secuencia_evento)
    INSERT INTO factores (calificacion_id, columna, monto, factor)
    SELECT ins.id, s.numero, (e -> 'montos' ->> s.numero::text)::numeric(18,8), (fx.f ->> s.numero::text)::numeric(18,8)
      FROM ins
      JOIN jsonb_array_elements(v_filas) e ON (e ->> 'sec_eve')::int = ins.secuencia_evento
     CROSS JOIN LATERAL (SELECT privado.factores_de_montos(e -> 'montos') AS f) fx
     CROSS JOIN columnas_sii s;
    SET CONSTRAINTS ALL IMMEDIATE;   -- los triggers de la preparación no entran en la medición
  END IF;

  v_envio := octet_length(v_filas::text);
  SELECT format('%s a %s caracteres por monto, %s montos', min(length(m.value #>> '{}')), max(length(m.value #>> '{}')), count(*))
    INTO v_largos FROM jsonb_array_elements(v_filas) e CROSS JOIN LATERAL jsonb_each(e -> 'montos') m;
  INSERT INTO p13_resultado (linea)
  VALUES (format('P13 envío del peor caso · %s · p_filas %s bytes (%s MB)', v_largos, v_envio, round(v_envio / 1e6, 2)));

  PERFORM set_config('request.jwt.claim.sub', MARIA, true),
          set_config('request.jwt.claims', json_build_object('sub', MARIA, 'role', 'authenticated', 'aal', 'aal1',
                                                             'session_id', MARIA)::text, true);
END $datos$;

SET CONSTRAINTS ALL DEFERRED;

-- ---------- (a) vista previa de las 10.000 filas ----
DO $a$
DECLARE
  v_filas jsonb := (SELECT filas FROM p13_estado);
  v_vista jsonb;
  t0 timestamptz;
  v_ms numeric;
BEGIN
  IF current_setting('p13.fase') <> 'a' THEN RETURN; END IF;
  SET LOCAL ROLE authenticated;
  t0 := clock_timestamp();
  v_vista := previsualizar_carga_montos(v_filas);
  v_ms := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  RESET ROLE;
  INSERT INTO p13_resultado (linea)
  VALUES (format('P13 (a) %s · vista previa de 10.000 filas · %s ms · errores %s · filas con factores %s · respuesta %s bytes (%s MB) · meta 5.000 ms',
                 CASE WHEN v_ms <= 5000 THEN 'OK' ELSE 'Z (> 5 s)' END, v_ms,
                 jsonb_array_length(v_vista -> 'errores'), jsonb_array_length(v_vista -> 'factores'),
                 octet_length(v_vista::text), round(octet_length(v_vista::text) / 1e6, 2)));
END $a$;

-- ---------- (b) grabado de 10.000 filas nuevas (vuelve a validar y a calcular dentro) ----
DO $b$
DECLARE
  v_filas jsonb := (SELECT filas FROM p13_estado);
  v_ruta text := (SELECT ruta FROM p13_estado);
  v_r jsonb;
  t0 timestamptz;
  v_sentencia numeric; v_commit numeric;
BEGIN
  IF current_setting('p13.fase') <> 'b' THEN RETURN; END IF;
  SET LOCAL ROLE authenticated;
  t0 := clock_timestamp();
  v_r := grabar_carga_montos('rendimiento_p13.csv', v_ruta, v_filas);
  v_sentencia := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  t0 := clock_timestamp();
  SET CONSTRAINTS ALL IMMEDIATE;   -- lo que hace el COMMIT: bitácora del INSERT y suma F8–F16
  v_commit := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  SET CONSTRAINTS ALL DEFERRED;
  RESET ROLE;
  INSERT INTO p13_resultado (linea)
  VALUES (format('P13 (b) %s · 10.000 filas nuevas %s · sentencia %s ms · triggers del COMMIT %s ms · TOTAL %s ms · meta 35.000 ms · %s',
                 CASE WHEN v_sentencia + v_commit <= 35000 THEN 'OK' ELSE 'Z (> 35 s)' END, v_r, v_sentencia, v_commit, v_sentencia + v_commit,
                 CASE WHEN v_sentencia + v_commit > 8000 THEN 'pasa de 8 s' ELSE 'bajo 8 s' END));
END $b$;

-- ---------- (c) la recarga, que actualiza las 10.000 por su llave ----
DO $c$
DECLARE
  v_filas jsonb := (SELECT filas2 FROM p13_estado);
  v_ruta text := (SELECT ruta FROM p13_estado);
  v_r jsonb;
  t0 timestamptz;
  v_sentencia numeric; v_commit numeric;
BEGIN
  IF current_setting('p13.fase') <> 'c' THEN RETURN; END IF;
  SET LOCAL ROLE authenticated;
  t0 := clock_timestamp();
  v_r := grabar_carga_montos('rendimiento_p13.csv', v_ruta, v_filas);
  v_sentencia := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  t0 := clock_timestamp();
  SET CONSTRAINTS ALL IMMEDIATE;
  v_commit := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  SET CONSTRAINTS ALL DEFERRED;
  RESET ROLE;
  INSERT INTO p13_resultado (linea)
  VALUES (format('P13 (c) %s · recarga de las 10.000 con M8, M9 y M11 distintos %s · sentencia %s ms · triggers del COMMIT %s ms · TOTAL %s ms · meta 35.000 ms · %s',
                 CASE WHEN v_sentencia + v_commit <= 35000 THEN 'OK' ELSE 'Z (> 35 s)' END, v_r, v_sentencia, v_commit, v_sentencia + v_commit,
                 CASE WHEN v_sentencia + v_commit > 8000 THEN 'pasa de 8 s' ELSE 'bajo 8 s' END));
END $c$;

INSERT INTO p13_resultado (linea)
SELECT format('Contexto: bitácora de la corredora %s registros; avisos Realtime en calificaciones:corredor:<X> %s',
              (SELECT count(*) FROM bitacora b WHERE b.corredor_id = e.cx),
              (SELECT count(*) FROM realtime.messages m WHERE m.topic = 'calificaciones:corredor:' || e.cx))
  FROM p13_estado e;

SELECT linea FROM p13_resultado ORDER BY orden;

ROLLBACK;
