-- =====================================================================
-- HISTÓRICO (Z-13, adenda 15 de D31): la migración
-- 20261208120000_carga_montos_por_lotes.sql borra previsualizar_carga_montos,
-- grabar_carga_montos y privado.revisar_carga_montos. Este script queda como
-- evidencia de su adenda y ya NO corre contra la base después de ese push; no
-- se actualiza. La vista previa y el grabado de montos se prueban ahora en
-- pruebas_nube.sql (P13-C) y en rendimiento_hu13.apitest.ts.
-- ---------------------------------------------------------------------
-- HU-13 · Z-13 · Diagnóstico de la diferencia entre la base y la API
-- (adenda 13 de D31). Sin cargas grandes por la API.
--
-- Por la API (corrida 1 de rendimiento_hu13.apitest.ts) el servidor tardó
-- 24,4 s en la vista previa y 59,2 s en el grabado de 10.000 filas. En la
-- base (rendimiento_p13.sql y Z-10b, ya como authenticated con los claims de
-- una analista y con los triggers del COMMIT) daban 4,2 s y 28,1 s.
--
-- Un modo por corrida (línea de set_config), por el corte de ~100 s:
--  'vista_api'   10.000 filas con la forma de los datos de la API (los 9
--                instrumentos reales del mercado AC, ejercicio 2024, 300
--                fechas, secuencias 950001…, 30 montos de 19 caracteres):
--                la vista previa como authenticated y como postgres (los
--                mismos claims; postgres es dueño de las tablas y se salta la
--                RLS), y después por pasos como authenticated:
--                  1 verificar_filas_carga
--                  2 la lectura de p_filas a arreglos (jsonb_to_recordset)
--                  3 calculo_montos_lote de los 30 montos de cada fila
--                  4 errores_cabecera_lote (cabecera, instrumentos, llaves)
--                  5 previsualizar_carga_montos completa (con la respuesta)
--  'vista_p13'   lo mismo con los datos de P13 (un instrumento de prueba,
--                ejercicio 2025): el control contra lo medido antes.
--  'vista_pgrst' la vista previa de 10.000 filas con la forma de la API,
--                ejecutada con la MISMA sentencia que arma PostgREST (el
--                cuerpo como json, json_to_record, la función y json_agg de la
--                respuesta), como authenticated, dos veces.
--  'pgrst_partes' la sentencia de PostgREST por partes, como authenticated,
--                dos veces, con la memoria del proceso (pg_backend_memory_contexts)
--                después de cada parte:
--                  A el cuerpo json a p_filas jsonb (json_to_record)
--                  B previsualizar_carga_montos sobre ese p_filas
--                  C json_agg de la respuesta, a texto
--                  D A + B en una sola sentencia, sin json_agg
--  'grabar_1000' grabar_carga_montos de 1.000 filas con la forma de la API,
--                como authenticated y como postgres, cada una en una
--                subtransacción que se revierte: la sentencia, la bitácora
--                del COMMIT (ct_bitacora_insert) y la suma F8–F16 del COMMIT
--                (ct_validar_suma_factores), por separado.
--
-- Datos ficticios: una corredora y una analista de prueba creadas dentro de
-- la transacción (con sesión vigente), como rendimiento_p13.sql.
-- NO DEJA DATOS: todo va entre BEGIN y ROLLBACK. 'grabar_1000' escribe y
-- revierte 1.000 calificaciones y 30.000 factores: después va VACUUM de
-- factores, calificaciones y bitácora (regla de tamaño de la adenda 8).
-- Ejecutar:  npx supabase db query --remote --yes -f supabase/pruebas/rendimiento_z13.sql
-- =====================================================================
BEGIN;
SELECT set_config('z13.modo', 'vista_api', true);   -- 'vista_api', 'vista_p13', 'vista_pgrst', 'pgrst_partes' o 'grabar_1000'
CREATE TEMP TABLE z13_resultado (orden serial, linea text);
CREATE TEMP TABLE z13_estado (cx int, ruta text, filas jsonb);
GRANT INSERT ON z13_resultado TO authenticated;   -- 'pgrst_partes' anota como authenticated
GRANT USAGE ON SEQUENCE z13_resultado_orden_seq TO authenticated;

DO $datos$
DECLARE
  MARIA CONSTANT text := 'a1111111-0000-4000-8000-0000000000d3';
  cx int;
  v_ruta text;
  v_filas jsonb;
  v_nemos text[];
  v_n int := CASE WHEN current_setting('z13.modo') = 'grabar_1000' THEN 1000 ELSE 10000 END;
BEGIN
  INSERT INTO corredores (rut, razon_social) VALUES ('99.000.001-8', 'PRUEBA Z13 Corredora X') RETURNING id INTO cx;
  INSERT INTO auth.users (id, email, aud, role) VALUES (MARIA::uuid, 'prueba.z13@nuam.test', 'authenticated', 'authenticated');
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at) VALUES (MARIA::uuid, MARIA::uuid, now(), now());
  INSERT INTO sesiones_actividad (session_id, usuario_id, navegador) VALUES (MARIA::uuid, MARIA::uuid, 'Prueba Z13');
  INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id)
  VALUES (MARIA::uuid, '9.000.001-2', 'María (prueba Z13)', 'prueba.z13@nuam.test', 'analista', cx);
  v_ruta := cx || '/2026-12-07_z13aaaaa_rendimiento_z13.csv';
  INSERT INTO storage.objects (bucket_id, name, owner_id) VALUES ('cargas-csv', v_ruta, MARIA);

  PERFORM setseed(0.13);
  IF current_setting('z13.modo') = 'vista_p13' THEN
    INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('TP13', 'AC', 'PRUEBA P13');
    SELECT jsonb_agg(jsonb_build_object(
             'fila', (g + 1)::text, 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TP13',
             'fec_pago', to_char(date '2025-01-02' + (g % 300), 'DD-MM-YYYY'), 'sec_eve', (600000 + g)::text,
             'descripcion', 'CARGA DE PRUEBA P13 ' || g,
             'montos', (SELECT jsonb_object_agg(s.numero::text,
                                  ((100000000000000000 + floor(random() * 899999999999999999)::numeric) / 100000000)::numeric(18,8)::text)
                          FROM columnas_sii s WHERE g > 0)))
      INTO v_filas FROM generate_series(1, v_n) g;
  ELSE
    -- la forma de la API: los mismos instrumentos del mercado AC que usó rendimiento_hu13.apitest.ts (hoy 9)
    SELECT array_agg(nemo ORDER BY nemo) INTO v_nemos FROM (SELECT nemo FROM instrumentos WHERE mercado = 'AC' ORDER BY nemo LIMIT 10) i;
    SELECT jsonb_agg(jsonb_build_object(
             'fila', (g + 1)::text, 'ejercicio', '2024', 'mercado', 'AC', 'nemo', v_nemos[1 + (g - 1) % array_length(v_nemos, 1)],
             'fec_pago', to_char(date '2024-01-01' + ((g - 1) % 300), 'DD-MM-YYYY'), 'sec_eve', (950000 + g)::text,
             'descripcion', 'PRUEBAZ13_RENDIMIENTO',
             'montos', (SELECT jsonb_object_agg(s.numero::text,
                                  ((100000000000000000 + floor(random() * 899999999999999999)::numeric) / 100000000)::numeric(18,8)::text)
                          FROM columnas_sii s WHERE g > 0)))
      INTO v_filas FROM generate_series(1, v_n) g;
  END IF;
  INSERT INTO z13_estado VALUES (cx, v_ruta, v_filas);
  INSERT INTO z13_resultado (linea)
  VALUES (format('Z13 modo %s · %s filas · p_filas %s MB · bitácora %s entradas · calificaciones %s',
                 current_setting('z13.modo'), v_n, round(octet_length(v_filas::text) / 1e6, 2),
                 (SELECT count(*) FROM bitacora), (SELECT count(*) FROM calificaciones)));

  PERFORM set_config('request.jwt.claim.sub', MARIA, true),
          set_config('request.jwt.claims', json_build_object('sub', MARIA, 'role', 'authenticated', 'aal', 'aal1',
                                                             'session_id', MARIA)::text, true);
END $datos$;

SET CONSTRAINTS ALL DEFERRED;

-- ---------- Vista previa: por rol y por pasos ----
DO $vista$
DECLARE
  v_filas jsonb := (SELECT filas FROM z13_estado);
  v_vista jsonb;
  t0 timestamptz;
  v_auth numeric; v_pg numeric;
  v_pasos text[] := ARRAY[]::text[];
  n bigint;
BEGIN
  IF current_setting('z13.modo') NOT IN ('vista_api', 'vista_p13') THEN RETURN; END IF;

  SET LOCAL ROLE authenticated;
  t0 := clock_timestamp();
  v_vista := previsualizar_carga_montos(v_filas);
  v_auth := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  RESET ROLE;
  INSERT INTO z13_resultado (linea)
  VALUES (format('vista previa como authenticated %s ms · errores %s · filas con factores %s · respuesta %s MB',
                 v_auth, jsonb_array_length(v_vista -> 'errores'), jsonb_array_length(v_vista -> 'factores'),
                 round(octet_length(v_vista::text) / 1e6, 2)));
  INSERT INTO z13_resultado (linea)
  SELECT 'errores de la vista previa por código y columna: ' || coalesce(string_agg(x.codigo || ' en ' || x.columna || ' ' || x.n, ', ' ORDER BY x.codigo), 'ninguno')
    FROM (SELECT e ->> 'codigo' AS codigo, e ->> 'columna' AS columna, count(*) AS n
            FROM jsonb_array_elements(v_vista -> 'errores') e GROUP BY 1, 2) x;

  t0 := clock_timestamp();                       -- postgres, con los mismos claims
  v_vista := previsualizar_carga_montos(v_filas);
  v_pg := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  INSERT INTO z13_resultado (linea)
  VALUES (format('vista previa como postgres %s ms · authenticated / postgres = %s', v_pg, round(v_auth / nullif(v_pg, 0), 2)));

  SET LOCAL ROLE authenticated;
  t0 := clock_timestamp();
  PERFORM privado.verificar_filas_carga(v_filas);
  v_pasos := v_pasos || format('1 verificar_filas_carga %s ms', round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1));
  t0 := clock_timestamp();
  CREATE TEMP TABLE z13_a ON COMMIT DROP AS
  SELECT array_agg(x.fila::int ORDER BY x.posicion) AS fila, array_agg(x.ejercicio ORDER BY x.posicion) AS ejercicio,
         array_agg(x.mercado ORDER BY x.posicion) AS mercado, array_agg(x.nemo ORDER BY x.posicion) AS nemo,
         array_agg(x.fec_pago ORDER BY x.posicion) AS fec_pago, array_agg(x.sec_eve ORDER BY x.posicion) AS sec_eve,
         array_agg(x.descripcion ORDER BY x.posicion) AS descripcion,
         array_agg(coalesce(x.montos, '{}'::jsonb) ORDER BY x.posicion) AS montos
    FROM ROWS FROM (jsonb_to_recordset(v_filas) AS (fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                                    sec_eve text, descripcion text, montos jsonb))
         WITH ORDINALITY AS x(fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion, montos, posicion);
  v_pasos := v_pasos || format('2 lectura de p_filas a arreglos %s ms', round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1));
  t0 := clock_timestamp();
  SELECT count(*) INTO n FROM z13_a a CROSS JOIN LATERAL privado.calculo_montos_lote(a.montos) c;
  v_pasos := v_pasos || format('3 calculo_montos_lote %s ms (%s filas)', round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1), n);
  t0 := clock_timestamp();
  SELECT count(*) INTO n FROM z13_a a
   CROSS JOIN LATERAL privado.errores_cabecera_lote(a.fila, a.ejercicio, a.mercado, a.nemo, a.fec_pago, a.sec_eve, a.descripcion, true) c;
  v_pasos := v_pasos || format('4 errores_cabecera_lote %s ms (%s errores)', round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1), n);
  RESET ROLE;
  INSERT INTO z13_resultado (linea) SELECT 'paso como authenticated · ' || p FROM unnest(v_pasos) p;
END $vista$;

-- ---------- La misma sentencia que arma PostgREST (rpc/previsualizar_carga_montos) ----
DO $pgrst$
DECLARE
  v_cuerpo text := (SELECT json_build_object('p_filas', filas)::text FROM z13_estado);
  v_respuesta text;
  t0 timestamptz;
  i int;
BEGIN
  IF current_setting('z13.modo') <> 'vista_pgrst' THEN RETURN; END IF;
  FOR i IN 1..2 LOOP
    SET LOCAL ROLE authenticated;
    t0 := clock_timestamp();
    EXECUTE $q$
      WITH pgrst_source AS (
        SELECT pgrst_call.pgrst_scalar
          FROM (SELECT $1::json AS json_data) pgrst_payload,
               LATERAL (SELECT "p_filas" FROM json_to_record(pgrst_payload.json_data) AS _("p_filas" jsonb) LIMIT 1) pgrst_body,
               LATERAL (SELECT "public"."previsualizar_carga_montos"("p_filas" := pgrst_body."p_filas") pgrst_scalar) pgrst_call)
      SELECT coalesce(json_agg(_postgrest_t.pgrst_scalar)->0, 'null')::text
        FROM (SELECT "previsualizar_carga_montos".* FROM "pgrst_source" AS "previsualizar_carga_montos" LIMIT NULL OFFSET 0) _postgrest_t
    $q$ INTO v_respuesta USING v_cuerpo;
    RESET ROLE;
    INSERT INTO z13_resultado (linea)
    VALUES (format('sentencia de PostgREST como authenticated, vez %s: %s ms · cuerpo %s MB · respuesta %s MB', i,
                   round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1),
                   round(octet_length(v_cuerpo) / 1e6, 2), round(octet_length(v_respuesta) / 1e6, 2)));
  END LOOP;
END $pgrst$;

-- ---------- La sentencia de PostgREST por partes, con la memoria del proceso ----
DO $partes$
DECLARE
  v_cuerpo text := (SELECT json_build_object('p_filas', filas)::text FROM z13_estado);
  v_filas jsonb; v_vista jsonb; v_txt text;
  t0 timestamptz;
  i int;
  mem text;
BEGIN
  IF current_setting('z13.modo') <> 'pgrst_partes' THEN RETURN; END IF;
  FOR i IN 1..2 LOOP
    SET LOCAL ROLE authenticated;
    t0 := clock_timestamp();
    SELECT _.p_filas INTO v_filas FROM json_to_record(v_cuerpo::json) AS _(p_filas jsonb);
    RESET ROLE;   -- la memoria se lee como postgres, fuera de la medición
    mem := (SELECT pg_size_pretty(sum(total_bytes)) FROM pg_backend_memory_contexts);
    SET LOCAL ROLE authenticated;
    INSERT INTO z13_resultado (linea) VALUES (format('vez %s · A json_to_record a jsonb %s ms · memoria del proceso %s', i, round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1), mem));
    t0 := clock_timestamp();
    v_vista := previsualizar_carga_montos(v_filas);
    RESET ROLE;   -- la memoria se lee como postgres, fuera de la medición
    mem := (SELECT pg_size_pretty(sum(total_bytes)) FROM pg_backend_memory_contexts);
    SET LOCAL ROLE authenticated;
    INSERT INTO z13_resultado (linea) VALUES (format('vez %s · B previsualizar_carga_montos %s ms · memoria del proceso %s', i, round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1), mem));
    t0 := clock_timestamp();
    SELECT coalesce(json_agg(x.v)->0, 'null')::text INTO v_txt FROM (SELECT v_vista AS v) x;
    RESET ROLE;   -- la memoria se lee como postgres, fuera de la medición
    mem := (SELECT pg_size_pretty(sum(total_bytes)) FROM pg_backend_memory_contexts);
    SET LOCAL ROLE authenticated;
    INSERT INTO z13_resultado (linea) VALUES (format('vez %s · C json_agg de la respuesta %s ms (%s MB) · memoria del proceso %s', i, round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1), round(octet_length(v_txt) / 1e6, 2), mem));
    t0 := clock_timestamp();
    SELECT previsualizar_carga_montos(_.p_filas) INTO v_vista FROM json_to_record(v_cuerpo::json) AS _(p_filas jsonb);
    RESET ROLE;   -- la memoria se lee como postgres, fuera de la medición
    mem := (SELECT pg_size_pretty(sum(total_bytes)) FROM pg_backend_memory_contexts);
    SET LOCAL ROLE authenticated;
    INSERT INTO z13_resultado (linea) VALUES (format('vez %s · D A + B en una sentencia %s ms · memoria del proceso %s', i, round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1), mem));
    RESET ROLE;
  END LOOP;
END $partes$;

-- ---------- Grabado de 1.000 filas: authenticated y postgres, cada uno revertido ----
DO $grabar$
DECLARE
  v_filas jsonb := (SELECT filas FROM z13_estado);
  v_ruta text := (SELECT ruta FROM z13_estado);
  v_rol text;
  v_r jsonb;
  t0 timestamptz;
  v_sent numeric; v_bit numeric; v_suma numeric;
BEGIN
  IF current_setting('z13.modo') <> 'grabar_1000' THEN RETURN; END IF;
  FOREACH v_rol IN ARRAY ARRAY['authenticated', 'postgres', 'authenticated', 'postgres'] LOOP
    BEGIN
      IF v_rol = 'authenticated' THEN SET LOCAL ROLE authenticated; END IF;
      t0 := clock_timestamp();
      v_r := grabar_carga_montos('rendimiento_z13.csv', v_ruta, v_filas);
      v_sent := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
      t0 := clock_timestamp();
      SET CONSTRAINTS ct_bitacora_insert IMMEDIATE;
      v_bit := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
      t0 := clock_timestamp();
      SET CONSTRAINTS ct_validar_suma_factores IMMEDIATE;
      v_suma := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
      RESET ROLE;
      RAISE EXCEPTION 'Z13_REVERTIR';   -- revierte el grabado; las variables conservan los tiempos
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM <> 'Z13_REVERTIR' THEN RAISE; END IF;
    END;
    INSERT INTO z13_resultado (linea)
    VALUES (format('grabar 1.000 como %s · sentencia %s ms · bitácora del COMMIT %s ms · suma F8–F16 del COMMIT %s ms · total %s ms · %s',
                   v_rol, v_sent, v_bit, v_suma, v_sent + v_bit + v_suma, v_r));
    SET CONSTRAINTS ALL DEFERRED;
  END LOOP;
END $grabar$;

SELECT linea FROM z13_resultado ORDER BY orden;
ROLLBACK;
