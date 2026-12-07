-- =====================================================================
-- HISTÓRICO (Z-13, adenda 15 de D31): la migración
-- 20261208120000_carga_montos_por_lotes.sql borra previsualizar_carga_montos,
-- grabar_carga_montos y privado.revisar_carga_montos. Este script queda como
-- evidencia de su adenda y ya NO corre contra la base después de ese push; no
-- se actualiza. La vista previa y el grabado de montos se prueban ahora en
-- pruebas_nube.sql (P13-C) y en rendimiento_hu13.apitest.ts.
-- ---------------------------------------------------------------------
-- HU-13 · Z-11 · Equivalencia del grabado de montos antes y después de la
-- migración 20261206150000_carga_filas_una_lectura.sql (adenda 8 de D31)
--
-- La Z-11 cambia solo cómo public.grabar_carga_montos llena carga_filas (con
-- la misma lectura de p_filas). Corre cada escenario con la Z-7, la Z-8 y la
-- Z-9 aplicadas (PARTE 1) y después con la Z-11 (PARTE 2), y compara,
-- escenario por escenario:
--   · el error (SQLSTATE y mensaje completos) o la respuesta de cada grabado;
--   · carga_filas completa al terminar, fila por fila (todas sus columnas);
--   · las calificaciones nuevas o tocadas por la carga (fila completa) con
--     sus 30 factores (monto y factor), y las cargas_masivas creadas;
--   · la bitácora del escenario, entrada por entrada, con las dos fotos.
-- Espera «diferencias 0».
--
-- Escenarios: el grabado de la Z-8 (nuevas, propia por llave y ajuste de la
-- oficial), cabecera con espacios, minúsculas y ceros a la izquierda, montos
-- con números JSON, decimales y espacios, errores de cabecera, de montos y
-- de llave, los rechazos de verificar_filas_carga y de
-- verificar_archivo_carga, dos grabados en la misma transacción, factores
-- (HU-11) y montos en la misma transacción, un grabado con errores atrapado
-- y luego uno válido, y AZAR: 1.000 filas válidas con montos al azar
-- (semilla 0.11) en las columnas 8 a 37.
--
-- Como en equivalencia_z8.sql, cada escenario corre como la analista
-- (authenticated), con los triggers diferidos, termina con SET CONSTRAINTS
-- ALL IMMEDIATE (lo que hace el COMMIT) y se revierte entero. Los id que
-- cambian entre corridas se comparan por su desplazamiento desde el último
-- valor de su secuencia al empezar el escenario ('n1', 'n2', …).
--
-- Uso (todo se revierte): se arma un archivo con las migraciones
-- 20261206120000, 20261206130000 y 20261206140000 en la primera marca, y la
-- 20261206150000 en la segunda, y se ejecuta en un solo envío:
--   npx supabase db query --remote --yes -f <archivo armado>
-- Ejecutado tal cual, sin las migraciones, compara la base consigo misma
-- (también da 0 diferencias). Solo datos ficticios. Escribe ~60.000 filas de
-- factores revertidas: después corre VACUUM de factores, calificaciones y
-- bitacora (regla 4 de la adenda 8).
-- =====================================================================
BEGIN;
-- ---------------- (aquí van las migraciones 20261206120000, 20261206130000 y 20261206140000) ----------------
-- ---------------- PARTE 1: datos, escenarios y resultados sin la Z-11 ----------------
CREATE TEMP TABLE z11_cfg (cx int, cy int, maria uuid, rutas jsonb);
CREATE TEMP TABLE z11_escenarios (orden int, nombre text, sentencias text[]);
CREATE TEMP TABLE z11_resultados (fase text, orden int, nombre text, error text, respuestas jsonb, carga_filas jsonb,
                                  calificaciones jsonb, cargas jsonb, bitacora jsonb);

-- ---------- Datos ficticios: dos corredoras, la analista, instrumentos, una oficial y dos propias ----
DO $datos$
DECLARE
  MARIA CONSTANT text := 'a1111111-0000-4000-8000-0000000000b1';
  cx int; cy int; v_rutas jsonb := '{}';
  t text;
BEGIN
  INSERT INTO corredores (rut, razon_social) VALUES ('99.000.001-8', 'PRUEBA Z11E Corredora X') RETURNING id INTO cx;
  INSERT INTO corredores (rut, razon_social) VALUES ('99.000.002-6', 'PRUEBA Z11E Corredora Y') RETURNING id INTO cy;
  INSERT INTO auth.users (id, email, aud, role) VALUES (MARIA::uuid, 'prueba.z11e@nuam.test', 'authenticated', 'authenticated');
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at) VALUES (MARIA::uuid, MARIA::uuid, now(), now());
  INSERT INTO sesiones_actividad (session_id, usuario_id, navegador) VALUES (MARIA::uuid, MARIA::uuid, 'Prueba Z11E');
  INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id)
  VALUES (MARIA::uuid, '9.000.001-2', 'María (prueba Z11E)', 'prueba.z11e@nuam.test', 'analista', cx);
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES
    ('TZBN', 'AC', 'PRUEBA Z11E NUEVA'), ('TZBO', 'AC', 'PRUEBA Z11E OFICIAL'), ('TZBP', 'AC', 'PRUEBA Z11E PROPIA'),
    ('TZBR', 'AC', 'PRUEBA Z11E AZAR');
  PERFORM set_config('request.jwt.claim.sub', MARIA, true),
          set_config('request.jwt.claims', json_build_object('sub', MARIA, 'role', 'authenticated', 'aal', 'aal1', 'session_id', MARIA)::text, true);
  -- la oficial (Sistema, sin corredora) y dos propias de María
  INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
  VALUES (2025, 'AC', 'TZBO', '2025-07-01', 500, NULL, 'OFICIAL Z11E', 'SISTEMA', MARIA::uuid);
  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT c.id, s.numero, CASE s.numero WHEN 8 THEN 40 WHEN 11 THEN 60 ELSE 0 END, CASE s.numero WHEN 8 THEN 0.4 WHEN 11 THEN 0.6 ELSE 0 END
    FROM calificaciones c CROSS JOIN columnas_sii s WHERE c.instrumento = 'TZBO' AND c.corredor_id IS NULL;
  SET LOCAL ROLE authenticated;
  PERFORM ingresar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TZBP","fecha_pago":"02-01-2025","secuencia_evento":"600","descripcion":"PROPIA Z11E 600"}', '{"8":"100","9":"100"}');
  PERFORM ingresar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TZBP","fecha_pago":"02-01-2025","secuencia_evento":"601","descripcion":"PROPIA Z11E 601"}', '{"8":"10","11":"30"}');
  RESET ROLE;
  -- un archivo subido por grabado (la misma ruta no se usa dos veces en un escenario)
  FOREACH t IN ARRAY ARRAY['m', 'n', 'q', 'r'] LOOP
    INSERT INTO storage.objects (bucket_id, name, owner_id)
    VALUES ('cargas-csv', cx || '/2026-12-06_zb' || t || 'aaaaa_zb_' || t || '.csv', MARIA);
    v_rutas := v_rutas || jsonb_build_object(t, cx || '/2026-12-06_zb' || t || 'aaaaa_zb_' || t || '.csv');
  END LOOP;
  INSERT INTO z11_cfg VALUES (cx, cy, MARIA::uuid, v_rutas);
  SET CONSTRAINTS ALL IMMEDIATE;   -- la bitácora y la suma de los datos quedan resueltas antes de los escenarios
  SET CONSTRAINTS ALL DEFERRED;
END $datos$;

-- ---------- Ayudantes ----------
-- g(archivo, filas): el grabado de montos del archivo zb_<archivo>.csv
CREATE FUNCTION pg_temp.g(p_archivo text, p_filas text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT format('SELECT public.grabar_carga_montos(%L, ''{ruta_%s}'', %L::jsonb)', 'zb_' || p_archivo || '.csv', p_archivo, p_filas)
$$;
-- Id del escenario: desplazamiento desde la base de su secuencia
CREATE FUNCTION pg_temp.z11_i(p_id bigint, p_base bigint) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN p_id IS NULL THEN NULL WHEN p_id > p_base THEN 'n' || (p_id - p_base) ELSE p_id::text END
$$;
CREATE FUNCTION pg_temp.z11_foto(v jsonb, p_bc bigint, p_bk bigint) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN jsonb_typeof(v) = 'object' THEN
           v || jsonb_strip_nulls(jsonb_build_object(
                  'id', CASE WHEN jsonb_typeof(v -> 'id') = 'number' THEN to_jsonb(pg_temp.z11_i((v ->> 'id')::bigint, p_bc)) END,
                  'calificacion_oficial_id', CASE WHEN jsonb_typeof(v -> 'calificacion_oficial_id') = 'number'
                                                  THEN to_jsonb(pg_temp.z11_i((v ->> 'calificacion_oficial_id')::bigint, p_bc)) END,
                  'carga_id', CASE WHEN jsonb_typeof(v -> 'carga_id') = 'number' THEN to_jsonb(pg_temp.z11_i((v ->> 'carga_id')::bigint, p_bk)) END))
         ELSE v END
$$;
GRANT EXECUTE ON FUNCTION pg_temp.z11_i(bigint, bigint), pg_temp.z11_foto(jsonb, bigint, bigint) TO authenticated;

-- ---------- Escenarios ----------
INSERT INTO z11_escenarios VALUES
 (1, 'M1 nuevas, propia por llave y ajuste de la oficial (el grabado de la Z-8)',
     ARRAY[pg_temp.g('m', '[
        {"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"710","descripcion":"NUEVA Z11E M","montos":{"8":"192770580","9":"64161878","11":"111812860","25":"71298705"}},
        {"fila":"3","ejercicio":"2025","mercado":"AC","nemo":"TZBP","fec_pago":"02-01-2025","sec_eve":"601","descripcion":"PROPIA Z11E POR MONTOS","montos":{"8":"30","9":"70"}},
        {"fila":"4","ejercicio":"2025","mercado":"AC","nemo":"TZBO","fec_pago":"01-07-2025","sec_eve":"500","descripcion":"AJUSTE Z11E M","montos":{"8":"25","11":"75"}},
        {"fila":"5","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"04-01-2025","sec_eve":"711","descripcion":"NUEVA Z11E M 2","montos":{"8":"1"}}]')]),
 (2, 'M2 cabecera con espacios, minúsculas y ceros a la izquierda; montos con números JSON, decimales y espacios',
     ARRAY[pg_temp.g('m', '[
        {"fila":"7","ejercicio":" 2025","mercado":"AC ","nemo":"tzbn","fec_pago":"07-01-2025 ","sec_eve":"0720","descripcion":"  CON ESPACIOS  ","montos":{"8":1234.5,"9":" 0.00000001 ","37":"10"}},
        {"fila":"8","ejercicio":"2025","mercado":"AC","nemo":" TZBN ","fec_pago":"07-01-2025","sec_eve":" 721 ","descripcion":"DECIMALES","montos":{"8":"9999999999.99999999","12":"0.5","20":"3"}},
        {"fila":"9","ejercicio":"2025","mercado":"AC","nemo":"tzbp","fec_pago":"02-01-2025","sec_eve":"600","descripcion":" PROPIA 600 POR ARCHIVO ","montos":{"9":7,"10":"3","19":"0"}},
        {"fila":"10","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"07-01-2025","sec_eve":"722","descripcion":"MAYOR RESTO","montos":{"8":"1","9":"1","10":"1","11":"1","12":"1","13":"1","14":"1"}}]')]),
 (3, 'M3 errores de cabecera con montos válidos',
     ARRAY[pg_temp.g('m', '[
        {"fila":"2","ejercicio":"2025","mercado":"ZZ","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"730","descripcion":"MERCADO","montos":{"8":"1"}},
        {"fila":"3","ejercicio":"2025","mercado":"AC","nemo":"TZBNOEXISTE","fec_pago":"03-01-2025","sec_eve":"731","descripcion":"NEMO","montos":{"8":"1"}},
        {"fila":"4","ejercicio":"1999","mercado":"AC","nemo":"TZBN","fec_pago":"31-02-2025","sec_eve":"732","descripcion":"EJERCICIO Y FECHA","montos":{"8":"1"}},
        {"fila":"5","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"733","descripcion":"VALIDA","montos":{"8":"1"}}]')]),
 (4, 'M4 errores de montos con la cabecera válida',
     ARRAY[pg_temp.g('m', '[
        {"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"740","descripcion":"NEGATIVO","montos":{"8":"-1"}},
        {"fila":"3","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"741","descripcion":"LETRA","montos":{"8":"x"}},
        {"fila":"4","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"742","descripcion":"COLUMNA 40","montos":{"40":"1"}},
        {"fila":"5","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"743","descripcion":"NO OBJETO","montos":"x"},
        {"fila":"6","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"744","descripcion":"VACIO","montos":{}},
        {"fila":"7","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"745","descripcion":"SIN MONTOS"},
        {"fila":"8","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"746","descripcion":"SOLO 25","montos":{"25":"5"}},
        {"fila":"9","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"747","descripcion":"VALIDA","montos":{"8":"5"}}]')]),
 (5, 'M5 cabecera y montos con error en la misma fila, y llave repetida',
     ARRAY[pg_temp.g('m', '[
        {"fila":"2","ejercicio":"2025","mercado":"ZZ","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"750","descripcion":"DOS ERRORES","montos":{"8":"-5"}},
        {"fila":"3","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"751","descripcion":"LLAVE 1","montos":{"8":"1"}},
        {"fila":"4","ejercicio":"2025","mercado":"AC","nemo":"tzbn","fec_pago":"03-01-2025","sec_eve":"0751","descripcion":"LLAVE 2","montos":{"8":"1"}}]')]),
 (6, 'M6a fila repetida', ARRAY[pg_temp.g('m', '[{"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"760","descripcion":"A","montos":{"8":"1"}},
                                                  {"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"761","descripcion":"B","montos":{"8":"1"}}]')]),
 (7, 'M6b elemento que no es objeto', ARRAY[pg_temp.g('m', '[{"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"762","descripcion":"A","montos":{"8":"1"}}, 5]')]),
 (8, 'M6c arreglo vacío', ARRAY[pg_temp.g('m', '[]')]),
 (9, 'M7 archivo que no está en Storage',
     ARRAY[$q$SELECT public.grabar_carga_montos('zb_x.csv', '{cx}/2026-12-06_zbxaaaaa_zb_x.csv', '[{"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"763","descripcion":"A","montos":{"8":"1"}}]')$q$]),
 (10, 'M8 dos grabados de montos en la misma transacción (el segundo actualiza)',
     ARRAY[pg_temp.g('m', '[{"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"770","descripcion":"PRIMERO","montos":{"8":"10","9":"20"}},
                            {"fila":"3","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"771","descripcion":"PRIMERO 2","montos":{"8":"1"}}]'),
           pg_temp.g('n', '[{"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"770","descripcion":"SEGUNDO","montos":{"8":"30","9":"20"}},
                            {"fila":"3","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"772","descripcion":"SEGUNDO NUEVA","montos":{"11":"4"}}]')]),
 (11, 'M9a factores (HU-11) y después montos en la misma transacción',
     ARRAY[$q$SELECT public.grabar_carga_factores('zb_q.csv', '{ruta_q}', '[{"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"780","descripcion":"FACTORES","factores":{"8":"0.5","11":"0.5"}}]')$q$,
           pg_temp.g('m', '[{"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"780","descripcion":"MONTOS SOBRE FACTORES","montos":{"8":"3","9":"1"}}]')]),
 (12, 'M9b montos y después factores (HU-11) en la misma transacción',
     ARRAY[pg_temp.g('m', '[{"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"781","descripcion":"MONTOS","montos":{"8":"3","9":"1"}}]'),
           $q$SELECT public.grabar_carga_factores('zb_q.csv', '{ruta_q}', '[{"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"781","descripcion":"FACTORES SOBRE MONTOS","factores":{"8":"1"}}]')$q$]),
 (13, 'M10 un grabado con errores atrapado y luego uno válido',
     ARRAY[format('DO $d$ BEGIN BEGIN PERFORM public.grabar_carga_montos(%L, %L, %L::jsonb); EXCEPTION WHEN OTHERS THEN NULL; END; END $d$',
                  'zb_m.csv', '{ruta_m}', '[{"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"790","descripcion":"MALA","montos":{"8":"-1"}}]'),
           pg_temp.g('n', '[{"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TZBN","fec_pago":"03-01-2025","sec_eve":"791","descripcion":"BUENA","montos":{"8":"2","9":"1"}}]')]);

-- AZAR: 1.000 filas válidas, de 1 a 4 montos en 8 a 19 y, a veces, uno en 20 a 37 que no supera la suma
SELECT setseed(0.11);
CREATE TEMP TABLE azar AS
SELECT g AS n, (SELECT jsonb_object_agg(k.col::text, k.monto) FROM (
                  SELECT DISTINCT ON (c.col) c.col,
                         CASE WHEN random() < 0.3 THEN to_jsonb((floor(random() * 1e6) / 100)::numeric)
                              ELSE to_jsonb(floor(1 + random() * 999999999)::bigint::text) END AS monto
                    FROM (SELECT 8 + floor(random() * 12)::int AS col, g AS ref FROM generate_series(1, 1 + floor(random() * 4)::int)) c) k) AS m8
  FROM generate_series(1, 1000) g;
UPDATE azar SET m8 = m8 || CASE WHEN random() < 0.5
                                THEN jsonb_build_object((20 + floor(random() * 18)::int)::text,
                                                        floor(random() * (SELECT min((v #>> '{}')::numeric) FROM jsonb_each(m8) e(k, v)))::text)
                                ELSE '{}'::jsonb END;
INSERT INTO z11_escenarios
SELECT 14, 'M11 AZAR 1.000 filas válidas con montos al azar (semilla 0.11)',
       ARRAY[pg_temp.g('r', (SELECT jsonb_agg(jsonb_build_object('fila', (a.n + 1)::text, 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TZBR',
                                                                 'fec_pago', to_char(date '2025-01-01' + (a.n % 28), 'DD-MM-YYYY'),
                                                                 'sec_eve', (800000 + a.n)::text, 'descripcion', 'Z11 AZAR ' || a.n,
                                                                 'montos', a.m8) ORDER BY a.n)
                               FROM azar a)::text)];

-- ---------- El corredor de escenarios ----------
CREATE FUNCTION pg_temp.z11_correr(p_fase text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE
  e record; g record; s text; v_r jsonb;
  v_resp jsonb; v_cf jsonb; v_cal jsonb; v_cm jsonb; v_bit jsonb; v_err text; v_estado text; v_msg text;
  v_bc bigint; v_bk bigint; v_bb bigint;
BEGIN
  SELECT * INTO g FROM z11_cfg;
  FOR e IN SELECT * FROM z11_escenarios ORDER BY orden LOOP
    EXECUTE format('SELECT last_value FROM %s', pg_get_serial_sequence('public.calificaciones', 'id')) INTO v_bc;
    EXECUTE format('SELECT last_value FROM %s', pg_get_serial_sequence('public.cargas_masivas', 'id')) INTO v_bk;
    SELECT coalesce(max(id), 0) INTO v_bb FROM public.bitacora;
    v_resp := '[]'; v_cf := NULL; v_cal := NULL; v_cm := NULL; v_bit := NULL; v_err := NULL;
    BEGIN
      SET CONSTRAINTS ALL DEFERRED;
      SET LOCAL ROLE authenticated;
      FOREACH s IN ARRAY e.sentencias LOOP
        s := replace(replace(replace(replace(replace(replace(s, '{cx}', g.cx::text), '{maria}', g.maria::text),
                     '{ruta_m}', g.rutas ->> 'm'), '{ruta_n}', g.rutas ->> 'n'), '{ruta_q}', g.rutas ->> 'q'), '{ruta_r}', g.rutas ->> 'r');
        IF s ~ '^SELECT' THEN
          EXECUTE s INTO v_r;
          v_resp := v_resp || jsonb_build_array(pg_temp.z11_foto(v_r, v_bc, v_bk));
        ELSE
          EXECUTE s;
        END IF;
      END LOOP;
      -- carga_filas tal como la deja el último grabado
      IF to_regclass('pg_temp.carga_filas') IS NOT NULL THEN
        EXECUTE $q$SELECT jsonb_agg(pg_temp.z11_foto(to_jsonb(t), $1, $2)
                                      || jsonb_build_object('id_propia', pg_temp.z11_i(t.id_propia, $1),
                                                            'id_oficial', pg_temp.z11_i(t.id_oficial, $1)) ORDER BY t.fila)
                     FROM pg_temp.carga_filas t$q$ INTO v_cf USING v_bc, v_bk;
      END IF;
      SET CONSTRAINTS ALL IMMEDIATE;                 -- lo que hace el COMMIT
      RESET ROLE;
      SELECT jsonb_agg(pg_temp.z11_foto(to_jsonb(c), v_bc, v_bk)
                       || jsonb_build_object('factores', (SELECT jsonb_object_agg(f.columna, jsonb_build_array(f.monto, f.factor))
                                                            FROM public.factores f WHERE f.calificacion_id = c.id))
                       ORDER BY c.ejercicio, c.mercado, c.instrumento, c.fecha_pago, c.secuencia_evento, c.corredor_id)
        INTO v_cal
        FROM public.calificaciones c WHERE c.id > v_bc OR c.carga_id > v_bk;
      -- el id de una carga se cuenta desde la secuencia de cargas_masivas
      SELECT jsonb_agg(pg_temp.z11_foto(to_jsonb(k), v_bk, v_bk) ORDER BY k.id) INTO v_cm
        FROM public.cargas_masivas k WHERE k.id > v_bk;
      SELECT jsonb_agg(jsonb_build_object(
               'n', b.n, 'hora', b.fecha_hora, 'usuario', b.usuario_id, 'corredor', b.corredor_id, 'accion', b.accion,
               'origen', b.origen, 'calificacion', pg_temp.z11_i(b.calificacion_id, v_bc),
               'anterior', pg_temp.z11_foto(b.valor_anterior, v_bc, v_bk), 'nuevo', pg_temp.z11_foto(b.valor_nuevo, v_bc, v_bk)) ORDER BY b.n)
        INTO v_bit
        FROM (SELECT x.*, row_number() OVER (ORDER BY x.id) AS n FROM public.bitacora x WHERE x.id > v_bb) b;
      RAISE EXCEPTION USING ERRCODE = 'Z11RV', MESSAGE = 'revertir el escenario';
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_estado = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
      IF v_estado <> 'Z11RV' THEN
        v_err := v_estado || ' ' || v_msg;
        v_resp := NULL; v_cf := NULL; v_cal := NULL; v_cm := NULL; v_bit := NULL;
      END IF;
    END;
    RESET ROLE;
    INSERT INTO z11_resultados VALUES (p_fase, e.orden, e.nombre, v_err, v_resp, v_cf, v_cal, v_cm, v_bit);
  END LOOP;
END $f$;

SELECT pg_temp.z11_correr('sin_z11');

-- ---------------- (aquí va la migración 20261206150000) ----------------
-- ---------------- PARTE 2: los resultados con la Z-11 y la comparación ----------------

SELECT pg_temp.z11_correr('con_z11');

CREATE TEMP TABLE z11_dif AS
SELECT h.orden, h.nombre, h.error,
       array_remove(ARRAY[CASE WHEN h.error IS DISTINCT FROM n.error THEN 'error' END,
                          CASE WHEN h.respuestas IS DISTINCT FROM n.respuestas THEN 'respuestas' END,
                          CASE WHEN h.carga_filas IS DISTINCT FROM n.carga_filas THEN 'carga_filas' END,
                          CASE WHEN h.calificaciones IS DISTINCT FROM n.calificaciones THEN 'calificaciones' END,
                          CASE WHEN h.cargas IS DISTINCT FROM n.cargas THEN 'cargas' END,
                          CASE WHEN h.bitacora IS DISTINCT FROM n.bitacora THEN 'bitacora' END], NULL) AS difieren,
       h.respuestas, jsonb_array_length(h.carga_filas) AS filas_cf, jsonb_array_length(h.calificaciones) AS cal,
       jsonb_array_length(h.bitacora) AS bit, n.error AS error_n, n.respuestas AS respuestas_n
  FROM z11_resultados h JOIN z11_resultados n ON n.orden = h.orden AND n.fase = 'con_z11'
 WHERE h.fase = 'sin_z11';

SELECT 'escenarios ' || count(*) || ' · diferencias ' || count(*) FILTER (WHERE cardinality(difieren) > 0)
       || ' · con error ' || count(*) FILTER (WHERE error IS NOT NULL)
       || ' · filas de carga_filas comparadas ' || coalesce(sum(filas_cf), 0)
       || ' · calificaciones comparadas ' || coalesce(sum(cal), 0)
       || ' · entradas de bitácora comparadas ' || coalesce(sum(bit), 0)
       || ' · grabar_carga_montos usa carga_revision: '
       || (SELECT prosrc LIKE '%carga_revision%' FROM pg_proc WHERE oid = 'public.grabar_carga_montos(text,text,jsonb)'::regprocedure)
       AS linea
  FROM z11_dif
UNION ALL
(SELECT CASE WHEN cardinality(difieren) = 0 THEN 'IGUAL ' ELSE 'DIF   ' END || nombre || ' · '
        || coalesce(error, 'sin error · respuestas ' || respuestas::text) || ' · carga_filas ' || coalesce(filas_cf, 0)
        || ' · calificaciones ' || coalesce(cal, 0) || ' · bitácora ' || coalesce(bit, 0)
        || CASE WHEN cardinality(difieren) > 0
                THEN ' · difieren: ' || array_to_string(difieren, ', ') || ' · con la Z-11: ' || coalesce(error_n, respuestas_n::text, '')
                ELSE '' END
   FROM z11_dif ORDER BY orden);

ROLLBACK;
