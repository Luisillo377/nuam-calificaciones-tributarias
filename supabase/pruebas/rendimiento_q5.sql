-- =====================================================================
-- HU11-Q5 · Rendimiento del grabado de una carga CSV (D27 A-8 y Z-1)
--
-- 10.000 filas con grabar_carga_factores, como una analista (rol
-- authenticated, RLS activa), con los 30 factores de cada fila como texto.
-- Se mide el TOTAL: la sentencia más el trabajo de los triggers diferidos
-- (bitácora del INSERT y suma F8–F16), que en la API corre en el COMMIT; aquí
-- se dispara con SET CONSTRAINTS ALL IMMEDIATE, igual que el COMMIT.
--
--  (a) 10.000 filas nuevas.
--  (b) la misma carga otra vez con otros factores: 10.000 filas que se
--      actualizan por su llave (el camino más pesado: cada factor que cambia
--      registra su bitácora).
--
-- NO DEJA DATOS: todo va entre BEGIN y ROLLBACK, incluido el objeto de Storage.
-- Ejecutar:  npx supabase db query --remote --yes -f supabase/pruebas/rendimiento_q5.sql
-- (para ensayarla antes del db push, se pega la migración después de BEGIN)
-- =====================================================================
BEGIN;

CREATE TEMP TABLE q5_resultado (orden serial, linea text);

DO $q5$
DECLARE
  MARIA CONSTANT text := 'a1111111-0000-4000-8000-0000000000f5';
  cx int;
  v_ruta text;
  v_filas jsonb;
  v_filas2 jsonb;
  v_r jsonb;
  t0 timestamptz;
  v_validar numeric; v_sentencia numeric; v_commit numeric;
  v_sentencia2 numeric; v_commit2 numeric;
  v_r2 jsonb;
  v_bitacora bigint; v_avisos bigint;
BEGIN
  -- ---------- Datos: corredora, analista con sesión vigente, instrumento y archivo ----
  INSERT INTO corredores (rut, razon_social) VALUES ('99.000.001-8', 'PRUEBA Q5 Corredora X') RETURNING id INTO cx;
  INSERT INTO auth.users (id, email, aud, role) VALUES (MARIA::uuid, 'prueba.q5@nuam.test', 'authenticated', 'authenticated');
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at) VALUES (MARIA::uuid, MARIA::uuid, now(), now());
  INSERT INTO sesiones_actividad (session_id, usuario_id, navegador) VALUES (MARIA::uuid, MARIA::uuid, 'Prueba Q5');
  INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id)
  VALUES (MARIA::uuid, '9.000.001-2', 'María (prueba Q5)', 'prueba.q5@nuam.test', 'analista', cx);
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('TQ5', 'AC', 'PRUEBA Q5');
  v_ruta := cx || '/2026-12-01_q5aaaaaa_rendimiento_q5.csv';
  INSERT INTO storage.objects (bucket_id, name, owner_id) VALUES ('cargas-csv', v_ruta, MARIA);

  -- 10.000 filas con los 30 factores como texto (como las arma la pantalla)
  SELECT jsonb_agg(jsonb_build_object(
           'fila', (g + 1)::text, 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TQ5',
           'fec_pago', to_char(date '2025-01-02' + (g % 300), 'DD-MM-YYYY'), 'sec_eve', (500000 + g)::text,
           'descripcion', 'CARGA DE PRUEBA Q5 ' || g,
           'factores', (SELECT jsonb_object_agg(s.numero::text,
                                 CASE s.numero WHEN 8 THEN '0.52277431' WHEN 9 THEN '0.17400052' WHEN 11 THEN '0.30322517'
                                               WHEN 25 THEN '0.19335488' WHEN 30 THEN '0.04294924' ELSE '0.00000000' END)
                          FROM columnas_sii s)))
    INTO v_filas
    FROM generate_series(1, 10000) g;
  -- la recarga: mismas llaves, otros factores (cambian F8, F9 y F11 de cada fila)
  SELECT jsonb_agg(jsonb_set(jsonb_set(jsonb_set(e, '{factores,8}', '"0.5"'), '{factores,9}', '"0.2"'), '{factores,11}', '"0.3"'))
    INTO v_filas2 FROM jsonb_array_elements(v_filas) e;

  PERFORM set_config('request.jwt.claim.sub', MARIA, true),
          set_config('request.jwt.claims', json_build_object('sub', MARIA, 'role', 'authenticated', 'aal', 'aal1',
                                                             'session_id', MARIA)::text, true);
  SET CONSTRAINTS ALL DEFERRED;
  SET LOCAL ROLE authenticated;

  -- (a) 10.000 filas nuevas
  t0 := clock_timestamp();
  PERFORM validar_carga_factores(v_filas);
  v_validar := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  t0 := clock_timestamp();
  v_r := grabar_carga_factores('rendimiento_q5.csv', v_ruta, v_filas);
  v_sentencia := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  t0 := clock_timestamp();
  SET CONSTRAINTS ALL IMMEDIATE;   -- lo que hace el COMMIT: bitácora del INSERT y suma F8–F16
  v_commit := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  SET CONSTRAINTS ALL DEFERRED;

  -- (b) la recarga, que actualiza las 10.000 por su llave
  t0 := clock_timestamp();
  v_r2 := grabar_carga_factores('rendimiento_q5.csv', v_ruta, v_filas2);
  v_sentencia2 := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  t0 := clock_timestamp();
  SET CONSTRAINTS ALL IMMEDIATE;
  v_commit2 := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  RESET ROLE;

  SELECT count(*) INTO v_bitacora FROM bitacora WHERE corredor_id = cx;
  SELECT count(*) INTO v_avisos FROM realtime.messages WHERE topic = 'calificaciones:corredor:' || cx;

  INSERT INTO q5_resultado (linea) VALUES
    (format('Q5 (a) %s · 10.000 filas nuevas %s · validar %s ms (dentro del grabado se repite) · sentencia %s ms · triggers del COMMIT %s ms · TOTAL %s ms · límite de la API 8.000 ms; de la función 60.000 ms',
            CASE WHEN v_sentencia + v_commit < 8000 THEN 'OK (< 8 s)' ELSE 'REPORTAR (>= 8 s)' END,
            v_r, v_validar, v_sentencia, v_commit, v_sentencia + v_commit)),
    (format('Q5 (b) %s · recarga de las 10.000 con F8, F9 y F11 distintos %s · sentencia %s ms · triggers del COMMIT %s ms · TOTAL %s ms',
            CASE WHEN v_sentencia2 + v_commit2 < 8000 THEN 'OK (< 8 s)' ELSE 'REPORTAR (>= 8 s)' END,
            v_r2, v_sentencia2, v_commit2, v_sentencia2 + v_commit2)),
    (format('Contexto: bitácora de la corredora %s registros; avisos Realtime en calificaciones:corredor:<X> %s', v_bitacora, v_avisos));
END $q5$;

SELECT linea FROM q5_resultado ORDER BY orden;

ROLLBACK;
