-- =====================================================================
-- HISTÓRICO (Z-13, adenda 15 de D31): la migración
-- 20261208120000_carga_montos_por_lotes.sql borra previsualizar_carga_montos,
-- grabar_carga_montos y privado.revisar_carga_montos. Este script queda como
-- evidencia de su adenda y ya NO corre contra la base después de ese push; no
-- se actualiza. La vista previa y el grabado de montos se prueban ahora en
-- pruebas_nube.sql (P13-C) y en rendimiento_hu13.apitest.ts.
-- ---------------------------------------------------------------------
-- HU-13 · Z-9 · Perfil de la vista previa de montos por pasos (adenda 6 de D31)
--
-- No cambia nada: mide la vista previa de la migración Z-7 con las mismas
-- 10.000 filas del peor caso de rendimiento_p13.sql (semilla 0.13, los 30
-- montos de 19 caracteres), como la analista (authenticated, RLS activa).
--
--  1. La llamada completa, primero en frío (primera llamada de la sesión,
--     como la (a) de rendimiento_p13) y después tres veces seguidas más.
--  2. Por pasos, en caliente:
--     · leer p_filas: cuánto cuesta recorrer el jsonb una vez (solo «fila» y
--       «montos», y con los 8 campos de cabecera);
--     · verificar_filas_carga, errores_cabecera_carga, armar el arreglo de
--       montos, calculo_montos_lote y revisar_carga_montos (que incluye los
--       tres anteriores);
--     · armar la respuesta desde el resultado de revisar_carga_montos ya
--       guardado: «errores» y «factores» con el arreglo «f» como hoy (una
--       subconsulta con generate_series por fila) y, para comparar, «f» con
--       jsonb_build_array de las 30 columnas (se comprueba que da lo mismo).
--  3. Dos experimentos que no cambian nada fuera de esta transacción:
--     · la llamada completa con el work_mem de la base, con 64MB (SET LOCAL)
--       y otra vez con el de la base: hoy work_mem es ~2 MB y la vista previa
--       materializa y ordena 10.000 filas de jsonb.
--  4. Referencia: validar_carga_factores con 10.000 filas de factores (las
--     mismas cabeceras, F8 a F19 = 0,08333333 y F20 a F37 = 0,01).
--
-- La Z-7 no está aplicada en la nube: se arma un archivo con la PARTE 1, la
-- migración 20261206120000_calculo_montos_lote.sql y la PARTE 2, y se ejecuta
-- en un solo envío (todo se revierte):
--   npx supabase db query --remote --yes -f <archivo armado>
-- Se corre 3 veces y se informa la mediana de cada línea.
-- NO DEJA DATOS: todo va entre BEGIN y ROLLBACK. Solo datos ficticios.
-- =====================================================================
-- ---------------- PARTE 1 ----------------
BEGIN;
-- ---------------- (aquí va la migración 20261206120000_calculo_montos_lote.sql) ----------------
-- ---------------- PARTE 2 ----------------
CREATE TEMP TABLE z9_resultado (orden serial, linea text);
CREATE TEMP TABLE z9_estado (filas jsonb, filas_factores jsonb);
GRANT SELECT ON z9_estado TO authenticated;
GRANT INSERT, SELECT ON z9_resultado TO authenticated;
GRANT USAGE ON SEQUENCE z9_resultado_orden_seq TO authenticated;

DO $datos$
DECLARE
  MARIA CONSTANT text := 'a1111111-0000-4000-8000-0000000000d9';
  cx int;
  v_filas jsonb;
BEGIN
  IF to_regprocedure('privado.revisar_carga_montos(jsonb)') IS NULL THEN
    RAISE EXCEPTION 'Falta la migración 20261206120000_calculo_montos_lote.sql entre la PARTE 1 y la PARTE 2';
  END IF;
  INSERT INTO corredores (rut, razon_social) VALUES ('99.000.001-8', 'PRUEBA Z9 Corredora X') RETURNING id INTO cx;
  INSERT INTO auth.users (id, email, aud, role) VALUES (MARIA::uuid, 'prueba.z9@nuam.test', 'authenticated', 'authenticated');
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at) VALUES (MARIA::uuid, MARIA::uuid, now(), now());
  INSERT INTO sesiones_actividad (session_id, usuario_id, navegador) VALUES (MARIA::uuid, MARIA::uuid, 'Prueba Z9');
  INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id)
  VALUES (MARIA::uuid, '9.000.001-2', 'María (prueba Z9)', 'prueba.z9@nuam.test', 'analista', cx);
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('TP13', 'AC', 'PRUEBA Z9');

  -- las mismas 10.000 filas de rendimiento_p13.sql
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
  INSERT INTO z9_estado
  SELECT v_filas,
         (SELECT jsonb_agg((e - 'montos') || jsonb_build_object('factores',
                   (SELECT jsonb_object_agg(s.numero::text, CASE WHEN s.numero <= 19 THEN '0.08333333' ELSE '0.01' END) FROM columnas_sii s))
                   ORDER BY (e ->> 'fila')::int)
            FROM jsonb_array_elements(v_filas) e);

  PERFORM set_config('request.jwt.claim.sub', MARIA, true),
          set_config('request.jwt.claims', json_build_object('sub', MARIA, 'role', 'authenticated', 'aal', 'aal1',
                                                             'session_id', MARIA)::text, true);
END $datos$;

DO $z9$
DECLARE
  p jsonb := (SELECT filas FROM z9_estado);
  pf jsonb := (SELECT filas_factores FROM z9_estado);
  a jsonb[];
  v jsonb; v2 jsonb; v3 jsonb;
  n bigint;
  t0 timestamptz;
BEGIN
  SET LOCAL ROLE authenticated;

  -- 1 · completa, en frío y en caliente
  t0 := clock_timestamp(); v := previsualizar_carga_montos(p);
  INSERT INTO z9_resultado (linea) VALUES ('1a completa en frío (primera de la sesión) · ' || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1) || ' ms');
  t0 := clock_timestamp(); v2 := previsualizar_carga_montos(p);
  INSERT INTO z9_resultado (linea) VALUES ('1b completa en caliente · ' || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1) || ' ms · misma respuesta: ' || (v = v2));
  t0 := clock_timestamp(); v2 := previsualizar_carga_montos(p);
  INSERT INTO z9_resultado (linea) VALUES ('1c completa en caliente, tercera seguida · ' || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1) || ' ms');
  t0 := clock_timestamp(); v2 := previsualizar_carga_montos(p);
  INSERT INTO z9_resultado (linea) VALUES ('1d completa en caliente, cuarta seguida · ' || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1) || ' ms');

  -- 2 · por pasos
  t0 := clock_timestamp(); SELECT jsonb_array_length(p) INTO n;
  INSERT INTO z9_resultado (linea) VALUES ('2a jsonb_array_length(p_filas) · ' || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1) || ' ms');
  t0 := clock_timestamp(); SELECT count(*) INTO n FROM jsonb_to_recordset(p) AS x(fila text, montos jsonb);
  INSERT INTO z9_resultado (linea) VALUES ('2b leer p_filas una vez (fila y montos) · ' || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1) || ' ms');
  t0 := clock_timestamp();
  SELECT count(*) INTO n FROM jsonb_to_recordset(p) AS x(fila text, ejercicio text, mercado text, nemo text, fec_pago text, sec_eve text, descripcion text, montos jsonb);
  INSERT INTO z9_resultado (linea) VALUES ('2c leer p_filas una vez (8 campos y montos) · ' || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1) || ' ms');
  t0 := clock_timestamp(); PERFORM privado.verificar_filas_carga(p);
  INSERT INTO z9_resultado (linea) VALUES ('2d verificar_filas_carga · ' || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1) || ' ms');
  t0 := clock_timestamp(); SELECT count(*) INTO n FROM privado.errores_cabecera_carga(p, true);
  INSERT INTO z9_resultado (linea) VALUES ('2e errores_cabecera_carga · ' || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1) || ' ms · ' || n || ' errores');
  t0 := clock_timestamp();
  SELECT array_agg(coalesce(x.montos, '{}'::jsonb) ORDER BY x.posicion) INTO a
    FROM ROWS FROM (jsonb_to_recordset(p) AS (fila text, montos jsonb)) WITH ORDINALITY AS x(fila, montos, posicion);
  INSERT INTO z9_resultado (linea) VALUES ('2f armar el arreglo de montos · ' || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1) || ' ms');
  t0 := clock_timestamp(); SELECT count(*) INTO n FROM privado.calculo_montos_lote(a);
  INSERT INTO z9_resultado (linea) VALUES ('2g calculo_montos_lote · ' || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1) || ' ms');
  t0 := clock_timestamp(); SELECT count(*) INTO n FROM privado.revisar_carga_montos(p);
  INSERT INTO z9_resultado (linea) VALUES ('2h revisar_carga_montos (incluye 2e, 2f y 2g) · ' || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1) || ' ms');

  -- 2i · la respuesta, desde revisar_carga_montos ya guardado
  CREATE TEMP TABLE z9_r ON COMMIT DROP AS SELECT * FROM privado.revisar_carga_montos(p);
  t0 := clock_timestamp();
  WITH errores AS (SELECT * FROM z9_r WHERE z9_r.codigo IS NOT NULL)
  SELECT jsonb_build_object(
           'errores', coalesce((SELECT jsonb_agg(jsonb_build_object('fila', er.fila, 'columna', er.columna, 'codigo', er.codigo,
                                                                    'detalle', er.detalle, 'mensaje', er.mensaje) ORDER BY er.fila, er.orden)
                                  FROM errores er), '[]'::jsonb),
           'factores', coalesce((SELECT jsonb_agg(jsonb_build_object('fila', fx.fila,
                                          'f', (SELECT jsonb_agg(fx.factores ->> g.n::text ORDER BY g.n) FROM generate_series(8, 37) AS g(n)))
                                        ORDER BY fx.fila)
                                   FROM z9_r fx
                                  WHERE fx.factores IS NOT NULL AND NOT EXISTS (SELECT 1 FROM errores er WHERE er.fila = fx.fila)), '[]'::jsonb))
    INTO v3;
  INSERT INTO z9_resultado (linea) VALUES ('2i armar la respuesta como hoy («f» con una subconsulta por fila) · ' || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1) || ' ms · igual a la completa: ' || (v3 = v));
  t0 := clock_timestamp();
  WITH errores AS (SELECT * FROM z9_r WHERE z9_r.codigo IS NOT NULL)
  SELECT jsonb_build_object(
           'errores', coalesce((SELECT jsonb_agg(jsonb_build_object('fila', er.fila, 'columna', er.columna, 'codigo', er.codigo,
                                                                    'detalle', er.detalle, 'mensaje', er.mensaje) ORDER BY er.fila, er.orden)
                                  FROM errores er), '[]'::jsonb),
           'factores', coalesce((SELECT jsonb_agg(jsonb_build_object('fila', fx.fila,
                                          'f', jsonb_build_array(
                                                 fx.factores ->> '8',  fx.factores ->> '9',  fx.factores ->> '10', fx.factores ->> '11', fx.factores ->> '12',
                                                 fx.factores ->> '13', fx.factores ->> '14', fx.factores ->> '15', fx.factores ->> '16', fx.factores ->> '17',
                                                 fx.factores ->> '18', fx.factores ->> '19', fx.factores ->> '20', fx.factores ->> '21', fx.factores ->> '22',
                                                 fx.factores ->> '23', fx.factores ->> '24', fx.factores ->> '25', fx.factores ->> '26', fx.factores ->> '27',
                                                 fx.factores ->> '28', fx.factores ->> '29', fx.factores ->> '30', fx.factores ->> '31', fx.factores ->> '32',
                                                 fx.factores ->> '33', fx.factores ->> '34', fx.factores ->> '35', fx.factores ->> '36', fx.factores ->> '37'))
                                        ORDER BY fx.fila)
                                   FROM z9_r fx
                                  WHERE fx.factores IS NOT NULL AND NOT EXISTS (SELECT 1 FROM errores er WHERE er.fila = fx.fila)), '[]'::jsonb))
    INTO v3;
  INSERT INTO z9_resultado (linea) VALUES ('2j armar la respuesta con jsonb_build_array de las 30 columnas · ' || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1) || ' ms · igual a la completa: ' || (v3 = v));

  -- 3 · experimento: la completa con el work_mem de la base, con 64MB (solo en esta transacción) y de nuevo con el de la base
  t0 := clock_timestamp(); v2 := previsualizar_carga_montos(p);
  INSERT INTO z9_resultado (linea) VALUES ('3a completa con el work_mem de la base (' || current_setting('work_mem') || ') · ' || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1) || ' ms');
  SET LOCAL work_mem = '64MB';
  t0 := clock_timestamp(); v2 := previsualizar_carga_montos(p);
  INSERT INTO z9_resultado (linea) VALUES ('3b completa con work_mem 64MB · ' || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1) || ' ms · misma respuesta: ' || (v = v2));
  RESET work_mem;
  t0 := clock_timestamp(); v2 := previsualizar_carga_montos(p);
  INSERT INTO z9_resultado (linea) VALUES ('3c completa con el work_mem de la base otra vez · ' || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1) || ' ms');

  -- 4 · referencia: validar_carga_factores con 10.000 filas
  t0 := clock_timestamp(); v2 := validar_carga_factores(pf);
  INSERT INTO z9_resultado (linea) VALUES ('4a validar_carga_factores de 10.000 filas · ' || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1) || ' ms · errores ' || jsonb_array_length(v2));
  RESET ROLE;
  INSERT INTO z9_resultado (linea) VALUES ('tamaños · p_filas ' || round(octet_length(p::text) / 1e6, 2) || ' MB · respuesta ' || round(octet_length(v::text) / 1e6, 2) || ' MB · errores ' || jsonb_array_length(v -> 'errores') || ' · filas con factores ' || jsonb_array_length(v -> 'factores'));
END $z9$;

SELECT linea FROM z9_resultado ORDER BY orden;
ROLLBACK;
