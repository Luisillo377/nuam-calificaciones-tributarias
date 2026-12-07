-- =====================================================================
-- HISTÓRICO (Z-13, adenda 15 de D31): la migración
-- 20261208120000_carga_montos_por_lotes.sql borra previsualizar_carga_montos,
-- grabar_carga_montos y privado.revisar_carga_montos. Este script queda como
-- evidencia de su adenda y ya NO corre contra la base después de ese push; no
-- se actualiza. La vista previa y el grabado de montos se prueban ahora en
-- pruebas_nube.sql (P13-C) y en rendimiento_hu13.apitest.ts.
-- ---------------------------------------------------------------------
-- HU-13 · Z-8 · Equivalencia de la suma F8–F16 y de la bitácora de INSERT
-- antes y después de las migraciones Z-7 y Z-8 (adenda 6 de D31)
--   20261206120000_calculo_montos_lote.sql
--   20261206130000_suma_bitacora_por_conjunto.sql
--
-- Corre cada escenario con las funciones de hoy (PARTE 1) y con las nuevas
-- (PARTE 2) y compara, escenario por escenario:
--   · el error: SQLSTATE y mensaje completos (o que no hubo error);
--   · la bitácora completa del escenario: cada entrada, en orden de id, con
--     su usuario, corredora, acción, origen, calificación, hora y las dos
--     fotos (valor_anterior y valor_nuevo) enteras.
-- Espera «diferencias 0».
--
-- Cada escenario corre como en la API: la analista (authenticated), con los
-- triggers diferidos, y termina con SET CONSTRAINTS ALL IMMEDIATE, que
-- dispara los pendientes en el mismo orden que el COMMIT. Después se lee la
-- bitácora y se revierte el escenario entero (subtransacción), así cada uno
-- parte de la misma base. Los SAVEPOINT y ROLLBACK TO se escriben como
-- bloques BEGIN … EXCEPTION de PL/pgSQL, que son la misma subtransacción
-- (PL/pgSQL no admite la orden SAVEPOINT).
--
-- Los id que cambian entre las dos corridas (las calificaciones y cargas
-- creadas en el escenario) se comparan por su desplazamiento desde el último
-- valor de su secuencia al empezar el escenario ('n1', 'n2', …); las entradas
-- de bitácora, por su posición. La hora (now()) es la misma: todo corre en
-- una sola transacción.
--
-- Uso (todo se revierte): se arma un archivo con la PARTE 1, las dos
-- migraciones y la PARTE 2, y se ejecuta en un solo envío:
--   npx supabase db query --remote --yes -f <archivo armado>
-- Ejecutado tal cual, sin las migraciones en medio, compara la base consigo
-- misma (también da 0 diferencias). Solo datos ficticios.
-- =====================================================================
-- ---------------- PARTE 1: datos, escenarios y resultados de hoy ----------------
BEGIN;
CREATE TEMP TABLE z8_cfg (cx int, cy int, maria uuid, ruta_q text, ruta_m text);
CREATE TEMP TABLE z8_escenarios (orden int, nombre text, sentencias text[]);
CREATE TEMP TABLE z8_resultados (fase text, orden int, nombre text, error text, bitacora jsonb, cola_suma bigint, cola_bitacora bigint);

-- ---------- Datos ficticios: dos corredoras, la analista, instrumentos, una oficial y dos propias ----
DO $datos$
DECLARE
  MARIA CONSTANT text := 'a1111111-0000-4000-8000-0000000000e9';
  cx int; cy int;
BEGIN
  INSERT INTO corredores (rut, razon_social) VALUES ('99.000.001-8', 'PRUEBA Z8E Corredora X') RETURNING id INTO cx;
  INSERT INTO corredores (rut, razon_social) VALUES ('99.000.002-6', 'PRUEBA Z8E Corredora Y') RETURNING id INTO cy;
  INSERT INTO auth.users (id, email, aud, role) VALUES (MARIA::uuid, 'prueba.z8e@nuam.test', 'authenticated', 'authenticated');
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at) VALUES (MARIA::uuid, MARIA::uuid, now(), now());
  INSERT INTO sesiones_actividad (session_id, usuario_id, navegador) VALUES (MARIA::uuid, MARIA::uuid, 'Prueba Z8E');
  INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id)
  VALUES (MARIA::uuid, '9.000.001-2', 'María (prueba Z8E)', 'prueba.z8e@nuam.test', 'analista', cx);
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES
    ('TZ8E', 'AC', 'PRUEBA Z8E'), ('TZ8N', 'AC', 'PRUEBA Z8E NUEVA'), ('TZ8O', 'AC', 'PRUEBA Z8E OFICIAL'), ('TZ8P', 'AC', 'PRUEBA Z8E PROPIA');
  PERFORM set_config('request.jwt.claim.sub', MARIA, true),
          set_config('request.jwt.claims', json_build_object('sub', MARIA, 'role', 'authenticated', 'aal', 'aal1', 'session_id', MARIA)::text, true);
  -- la oficial (Sistema, sin corredora) y dos propias de María
  INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
  VALUES (2025, 'AC', 'TZ8O', '2025-07-01', 500, NULL, 'OFICIAL Z8E', 'SISTEMA', MARIA::uuid);
  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT c.id, s.numero, CASE s.numero WHEN 8 THEN 40 WHEN 11 THEN 60 ELSE 0 END, CASE s.numero WHEN 8 THEN 0.4 WHEN 11 THEN 0.6 ELSE 0 END
    FROM calificaciones c CROSS JOIN columnas_sii s WHERE c.instrumento = 'TZ8O' AND c.corredor_id IS NULL;
  SET LOCAL ROLE authenticated;
  PERFORM ingresar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TZ8P","fecha_pago":"02-01-2025","secuencia_evento":"600","descripcion":"PROPIA Z8E 600"}', '{"8":"100","9":"100"}');
  PERFORM ingresar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TZ8P","fecha_pago":"02-01-2025","secuencia_evento":"601","descripcion":"PROPIA Z8E 601"}', '{"8":"10","11":"30"}');
  RESET ROLE;
  INSERT INTO storage.objects (bucket_id, name, owner_id) VALUES
    ('cargas-csv', cx || '/2026-12-06_z8qaaaaa_z8_q.csv', MARIA), ('cargas-csv', cx || '/2026-12-06_z8maaaaa_z8_m.csv', MARIA);
  INSERT INTO z8_cfg VALUES (cx, cy, MARIA::uuid, cx || '/2026-12-06_z8qaaaaa_z8_q.csv', cx || '/2026-12-06_z8maaaaa_z8_m.csv');
  SET CONSTRAINTS ALL IMMEDIATE;   -- la bitácora y la suma de los datos quedan resueltas antes de los escenarios
  SET CONSTRAINTS ALL DEFERRED;
END $datos$;

-- ---------- Ayudantes ----------
-- Factores en orden: '[[sec, {"8": 0.4, …}], …]' → las 30 columnas de cada calificación TZ8E, en ese orden
CREATE FUNCTION pg_temp.z8_factores(p jsonb) RETURNS TABLE (calificacion_id bigint, columna smallint, factor numeric(18,8))
LANGUAGE sql STABLE AS $$
  SELECT c.id, s.numero, coalesce((x.e -> 1 ->> s.numero::text)::numeric, 0)::numeric(18,8)
    FROM jsonb_array_elements(p) WITH ORDINALITY x(e, o)
    JOIN public.calificaciones c ON c.instrumento = 'TZ8E' AND c.secuencia_evento = (x.e ->> 0)::int
   CROSS JOIN public.columnas_sii s
   ORDER BY x.o, s.numero
$$;
GRANT EXECUTE ON FUNCTION pg_temp.z8_factores(jsonb) TO authenticated;
-- Sentencias: c('1,2') inserta TZ8E 1 y 2 en una sentencia; f('[[1, {…}]]') sus factores; u(sec, col, factor) actualiza uno
CREATE FUNCTION pg_temp.c(p text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT format($q$INSERT INTO public.calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
                   SELECT 2025, 'AC', 'TZ8E', date '2025-01-02', u.s, {cx}, 'Z8E ' || u.s, 'MANUAL', '{maria}'::uuid
                     FROM unnest('{%s}'::int[]) WITH ORDINALITY u(s, o) ORDER BY u.o$q$, p)
$$;
CREATE FUNCTION pg_temp.f(p text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT format('INSERT INTO public.factores (calificacion_id, columna, factor) SELECT * FROM pg_temp.z8_factores(%L)', p)
$$;
CREATE FUNCTION pg_temp.u(p_sec int, p_col int, p_factor numeric) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT format($q$UPDATE public.factores SET factor = %s WHERE columna = %s
                    AND calificacion_id = (SELECT id FROM public.calificaciones WHERE instrumento = 'TZ8E' AND secuencia_evento = %s)$q$,
                p_factor, p_col, p_sec)
$$;
CREATE FUNCTION pg_temp.del(p_sec int) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT format($q$SELECT public.eliminar_calificacion(c.id, coalesce(c.modificado_en, c.creado_en)::text)
                     FROM public.calificaciones c WHERE c.instrumento = 'TZ8E' AND c.secuencia_evento = %s$q$, p_sec)
$$;
-- Id del escenario: desplazamiento desde la base de su secuencia
CREATE FUNCTION pg_temp.z8_i(p_id bigint, p_base bigint) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN p_id IS NULL THEN NULL WHEN p_id > p_base THEN 'n' || (p_id - p_base) ELSE p_id::text END
$$;
CREATE FUNCTION pg_temp.z8_foto(v jsonb, p_bc bigint, p_bk bigint) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN jsonb_typeof(v) = 'object' THEN
           v || jsonb_strip_nulls(jsonb_build_object(
                  'id', CASE WHEN jsonb_typeof(v -> 'id') = 'number' THEN to_jsonb(pg_temp.z8_i((v ->> 'id')::bigint, p_bc)) END,
                  'calificacion_oficial_id', CASE WHEN jsonb_typeof(v -> 'calificacion_oficial_id') = 'number'
                                                  THEN to_jsonb(pg_temp.z8_i((v ->> 'calificacion_oficial_id')::bigint, p_bc)) END,
                  'carga_id', CASE WHEN jsonb_typeof(v -> 'carga_id') = 'number' THEN to_jsonb(pg_temp.z8_i((v ->> 'carga_id')::bigint, p_bk)) END))
         ELSE v END
$$;

-- ---------- Escenarios ----------
-- Factores: válidos .4/.6, .5/.5 y 1; inválidos F8–F16 = 1,2 · 1,15 · 1,3 · 1,25
INSERT INTO z8_escenarios VALUES
 (1, 'E1a varias calificaciones válidas en una sentencia',
     ARRAY[pg_temp.c('1,2,3'), pg_temp.f('[[1,{"8":0.4,"11":0.6}],[2,{"8":0.5,"9":0.5}],[3,{"8":1}]]')]),
 (2, 'E1b válidas e inválidas en una sentencia (se informa la primera)',
     ARRAY[pg_temp.c('1,2,3,4'), pg_temp.f('[[1,{"8":0.4,"11":0.6}],[2,{"8":0.7,"9":0.5}],[3,{"8":1}],[4,{"10":0.9,"12":0.25}]]')]),
 (3, 'E1c las mismas, con las inválidas en otro orden',
     ARRAY[pg_temp.c('1,2,3,4'), pg_temp.f('[[4,{"10":0.9,"12":0.25}],[3,{"8":1}],[2,{"8":0.7,"9":0.5}],[1,{"8":0.4,"11":0.6}]]')]),
 (4, 'E2a UPDATE de un factor y de la cabecera después del INSERT, válida',
     ARRAY[pg_temp.c('1'), pg_temp.f('[[1,{"8":0.4,"11":0.6}]]'), pg_temp.u(1, 8, 0.3),
           $q$UPDATE public.calificaciones SET descripcion = 'Z8E 1 cambiada' WHERE instrumento = 'TZ8E' AND secuencia_evento = 1$q$]),
 (5, 'E2b dos UPDATE después del INSERT que dejan dos inválidas',
     ARRAY[pg_temp.c('1,2'), pg_temp.f('[[1,{"8":0.4,"11":0.6}],[2,{"8":0.5,"9":0.5}]]'), pg_temp.u(2, 9, 0.7), pg_temp.u(1, 11, 0.7)]),
 (6, 'E2c UPDATE de corredora y descripción después del INSERT (como postgres)',
     ARRAY[pg_temp.c('1'), pg_temp.f('[[1,{"8":0.4,"11":0.6}]]'), 'RESET ROLE',
           $q$UPDATE public.calificaciones SET corredor_id = {cy}, descripcion = 'Z8E 1 movida' WHERE instrumento = 'TZ8E' AND secuencia_evento = 1$q$,
           'SET LOCAL ROLE authenticated']),
 (7, 'E3a varias sentencias, válidas',
     ARRAY[pg_temp.c('1'), pg_temp.f('[[1,{"8":0.4,"11":0.6}]]'), pg_temp.c('2,3'), pg_temp.f('[[3,{"8":1}]]'), pg_temp.f('[[2,{"8":0.5,"9":0.5}]]')]),
 (8, 'E3b varias sentencias, con dos inválidas',
     ARRAY[pg_temp.c('1'), pg_temp.f('[[1,{"8":0.4,"11":0.6}]]'), pg_temp.c('2,3'), pg_temp.f('[[3,{"8":0.8,"9":0.5}]]'), pg_temp.f('[[2,{"8":0.7,"9":0.5}]]')]),
 (9, 'E4a SET CONSTRAINTS ct_validar_suma_factores IMMEDIATE a mitad y luego una inválida',
     ARRAY[pg_temp.c('1'), pg_temp.f('[[1,{"8":0.4,"11":0.6}]]'), 'SET CONSTRAINTS ct_validar_suma_factores IMMEDIATE',
           pg_temp.c('2'), pg_temp.f('[[2,{"8":0.7,"9":0.5}]]')]),
 (10, 'E4b IMMEDIATE desde el inicio, dos inválidas en una sentencia',
     ARRAY['SET CONSTRAINTS ct_validar_suma_factores IMMEDIATE', pg_temp.c('1,2'), pg_temp.f('[[1,{"8":0.75,"9":0.5}],[2,{"8":0.7,"9":0.5}]]')]),
 (11, 'E4c IMMEDIATE y luego DEFERRED, con dos inválidas',
     ARRAY['SET CONSTRAINTS ct_validar_suma_factores IMMEDIATE', pg_temp.c('1,2'), pg_temp.f('[[1,{"8":0.4,"11":0.6}],[2,{"8":0.5,"9":0.5}]]'),
           'SET CONSTRAINTS ct_validar_suma_factores DEFERRED', pg_temp.c('3'), pg_temp.f('[[3,{"8":0.8,"9":0.5}]]'), pg_temp.u(1, 11, 0.7)]),
 (12, 'E4d IMMEDIATE, válidas, con UPDATE',
     ARRAY['SET CONSTRAINTS ct_validar_suma_factores IMMEDIATE', pg_temp.c('1,2'), pg_temp.f('[[1,{"8":0.4,"11":0.6}],[2,{"8":0.5,"9":0.5}]]'),
           pg_temp.u(1, 8, 0.2)]),
 (13, 'E4e SET CONSTRAINTS ct_bitacora_insert IMMEDIATE a mitad y de vuelta a DEFERRED',
     ARRAY[pg_temp.c('1,2'), pg_temp.f('[[1,{"8":0.4,"11":0.6}],[2,{"8":0.5,"9":0.5}]]'), 'SET CONSTRAINTS ct_bitacora_insert IMMEDIATE',
           $q$UPDATE public.calificaciones SET descripcion = 'Z8E 1 cambiada' WHERE instrumento = 'TZ8E' AND secuencia_evento = 1$q$,
           pg_temp.c('3'), pg_temp.f('[[3,{"8":1}]]'), 'SET CONSTRAINTS ct_bitacora_insert DEFERRED', pg_temp.c('4'), pg_temp.f('[[4,{"8":1}]]')]),
 (14, 'E5a SAVEPOINT con una inválida y ROLLBACK TO; sigue con una válida',
     ARRAY[pg_temp.c('1'), pg_temp.f('[[1,{"8":0.4,"11":0.6}]]'),
           format('DO $d$ BEGIN BEGIN %s; %s; SET CONSTRAINTS ALL IMMEDIATE; EXCEPTION WHEN OTHERS THEN NULL; END; END $d$',
                  pg_temp.c('2'), pg_temp.f('[[2,{"8":0.7,"9":0.5}]]')),
           pg_temp.c('3'), pg_temp.f('[[3,{"8":1}]]')]),
 (15, 'E5b SAVEPOINT que dispara los pendientes y vuelve con ROLLBACK TO',
     ARRAY[pg_temp.c('1,2'), pg_temp.f('[[1,{"8":0.4,"11":0.6}],[2,{"8":0.5,"9":0.5}]]'),
           $q$DO $d$ BEGIN BEGIN SET CONSTRAINTS ALL IMMEDIATE; RAISE EXCEPTION 'volver'; EXCEPTION WHEN OTHERS THEN NULL; END; END $d$$q$,
           pg_temp.c('3'), pg_temp.f('[[3,{"8":1}]]')]),
 (16, 'E5c SAVEPOINT que se libera; después una inválida',
     ARRAY[pg_temp.c('1'),
           format('DO $d$ BEGIN BEGIN %s; %s; EXCEPTION WHEN division_by_zero THEN NULL; END; END $d$', pg_temp.c('2'), pg_temp.f('[[2,{"8":0.5,"9":0.5}]]')),
           pg_temp.f('[[1,{"8":0.6,"11":0.5}]]')]),
 (17, 'E6a ingresada (HU-06) y eliminada (HU-07) en la misma transacción',
     ARRAY[$q$SELECT public.ingresar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TZ8E","fecha_pago":"02-01-2025","secuencia_evento":"9","descripcion":"Z8E BORRADA"}', '{"8":"40","11":"60","25":"5"}')$q$,
           pg_temp.del(9)]),
 (18, 'E6b tres en una sentencia y se elimina la del medio',
     ARRAY[pg_temp.c('1,2,3'), pg_temp.f('[[1,{"8":0.4,"11":0.6}],[2,{"8":0.5,"9":0.5}],[3,{"8":1}]]'), pg_temp.del(2)]),
 (19, 'E6c inválida y eliminada antes del COMMIT',
     ARRAY[pg_temp.c('1,2'), pg_temp.f('[[1,{"8":0.7,"9":0.5}],[2,{"8":0.5,"9":0.5}]]'), pg_temp.del(1)]),
 (20, 'E7 carga de factores HU-11: dos nuevas, propia por llave y ajuste de la oficial',
     ARRAY[$q$SELECT public.grabar_carga_factores('z8_q.csv', '{ruta_q}', '[
        {"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TZ8N","fec_pago":"03-01-2025","sec_eve":"700","descripcion":"NUEVA Z8E","factores":{"8":"0.5","11":"0.5"}},
        {"fila":"3","ejercicio":"2025","mercado":"AC","nemo":"tz8p","fec_pago":"02-01-2025","sec_eve":"600","descripcion":"PROPIA Z8E POR ARCHIVO","factores":{"8":"0.3","9":"0.7"}},
        {"fila":"4","ejercicio":"2025","mercado":"AC","nemo":"TZ8O","fec_pago":"01-07-2025","sec_eve":"500","descripcion":"AJUSTE Z8E","factores":{"8":"0.25","11":"0.75"}},
        {"fila":"5","ejercicio":"2025","mercado":"AC","nemo":"TZ8N","fec_pago":"04-01-2025","sec_eve":"701","descripcion":"NUEVA Z8E 2","factores":{"8":"1"}}]')$q$]),
 (21, 'E8 carga de montos HU-13: dos nuevas, propia por llave y ajuste de la oficial',
     ARRAY[$q$SELECT public.grabar_carga_montos('z8_m.csv', '{ruta_m}', '[
        {"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TZ8N","fec_pago":"03-01-2025","sec_eve":"710","descripcion":"NUEVA Z8E M","montos":{"8":"192770580","9":"64161878","11":"111812860","25":"71298705"}},
        {"fila":"3","ejercicio":"2025","mercado":"AC","nemo":"TZ8P","fec_pago":"02-01-2025","sec_eve":"601","descripcion":"PROPIA Z8E POR MONTOS","montos":{"8":"30","9":"70"}},
        {"fila":"4","ejercicio":"2025","mercado":"AC","nemo":"TZ8O","fec_pago":"01-07-2025","sec_eve":"500","descripcion":"AJUSTE Z8E M","montos":{"8":"25","11":"75"}},
        {"fila":"5","ejercicio":"2025","mercado":"AC","nemo":"TZ8N","fec_pago":"04-01-2025","sec_eve":"711","descripcion":"NUEVA Z8E M 2","montos":{"8":"1"}}]')$q$]),
 (22, 'E9a ingreso HU-06 por montos y por factores',
     ARRAY[$q$SELECT public.ingresar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TZ8E","fecha_pago":"02-01-2025","secuencia_evento":"21","descripcion":"Z8E MONTOS"}', '{"8":"192770580","9":"64161878","11":"111812860","25":"71298705","30":"15837333"}')$q$,
           $q$SELECT public.ingresar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"TZ8E","fecha_pago":"02-01-2025","secuencia_evento":"22","descripcion":"Z8E FACTORES"}', '{"8":"0.4","11":"0.6","20":"0.5"}')$q$]),
 (23, 'E9b ingreso HU-06 por factores con la suma sobre 1',
     ARRAY[$q$SELECT public.ingresar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"TZ8E","fecha_pago":"02-01-2025","secuencia_evento":"23","descripcion":"Z8E SUMA"}', '{"8":"0.7","9":"0.5"}')$q$]),
 (24, 'E10a modificación HU-07 por montos y por factores',
     ARRAY[$q$SELECT public.modificar_por_montos(c.id, jsonb_build_object('version', coalesce(c.modificado_en, c.creado_en)::text, 'descripcion', 'PROPIA Z8E 600 MODIFICADA'), '{"8":"40","11":"60"}')
                FROM public.calificaciones c WHERE c.instrumento = 'TZ8P' AND c.secuencia_evento = 600$q$,
           $q$SELECT public.modificar_por_factores(c.id, jsonb_build_object('version', coalesce(c.modificado_en, c.creado_en)::text), '{"8":"0.2","9":"0.8"}')
                FROM public.calificaciones c WHERE c.instrumento = 'TZ8P' AND c.secuencia_evento = 601$q$]),
 (25, 'E10b modificación HU-07 por factores con la suma sobre 1',
     ARRAY[$q$SELECT public.modificar_por_factores(c.id, jsonb_build_object('version', coalesce(c.modificado_en, c.creado_en)::text), '{"8":"0.7","9":"0.5"}')
                FROM public.calificaciones c WHERE c.instrumento = 'TZ8P' AND c.secuencia_evento = 601$q$]),
 (26, 'E10c modificar la oficial crea el ajuste (INSERT y UPDATE en la misma transacción)',
     ARRAY[$q$SELECT public.ajustar_calificacion_oficial(c.id, '{"8": 0.3, "11": 0.7}'::jsonb)
                FROM public.calificaciones c WHERE c.instrumento = 'TZ8O' AND c.corredor_id IS NULL$q$,
           $q$SELECT public.modificar_por_factores(c.id, jsonb_build_object('version', coalesce(c.modificado_en, c.creado_en)::text), '{"8":"0.1","11":"0.9"}')
                FROM public.calificaciones c WHERE c.instrumento = 'TZ8O' AND c.corredor_id IS NOT NULL$q$]),
 (27, 'E10d HU-06 y HU-07 encadenadas: ingresa, modifica dos veces y elimina otra',
     ARRAY[$q$SELECT public.ingresar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TZ8E","fecha_pago":"02-01-2025","secuencia_evento":"31","descripcion":"Z8E 31"}', '{"8":"10","11":"30"}')$q$,
           $q$SELECT public.modificar_por_montos(c.id, jsonb_build_object('version', coalesce(c.modificado_en, c.creado_en)::text, 'descripcion', 'Z8E 31 B'), '{"8":"20","11":"30"}')
                FROM public.calificaciones c WHERE c.instrumento = 'TZ8E' AND c.secuencia_evento = 31$q$,
           $q$SELECT public.modificar_por_factores(c.id, jsonb_build_object('version', coalesce(c.modificado_en, c.creado_en)::text), '{"8":"0.5","9":"0.5"}')
                FROM public.calificaciones c WHERE c.instrumento = 'TZ8E' AND c.secuencia_evento = 31$q$,
           $q$SELECT public.eliminar_calificacion(c.id, coalesce(c.modificado_en, c.creado_en)::text)
                FROM public.calificaciones c WHERE c.instrumento = 'TZ8P' AND c.secuencia_evento = 601$q$]);

-- ---------- El corredor de escenarios ----------
CREATE FUNCTION pg_temp.z8_correr(p_fase text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE
  e record; g record; s text;
  v_bit jsonb; v_err text; v_estado text; v_msg text;
  v_bc bigint; v_bk bigint; v_bb bigint; v_cs bigint; v_cb bigint;
BEGIN
  SELECT * INTO g FROM z8_cfg;
  FOR e IN SELECT * FROM z8_escenarios ORDER BY orden LOOP
    EXECUTE format('SELECT last_value FROM %s', pg_get_serial_sequence('public.calificaciones', 'id')) INTO v_bc;
    EXECUTE format('SELECT last_value FROM %s', pg_get_serial_sequence('public.cargas_masivas', 'id')) INTO v_bk;
    SELECT coalesce(max(id), 0) INTO v_bb FROM public.bitacora;
    v_bit := NULL; v_err := NULL; v_cs := NULL; v_cb := NULL;
    BEGIN
      SET CONSTRAINTS ALL DEFERRED;
      SET LOCAL ROLE authenticated;
      FOREACH s IN ARRAY e.sentencias LOOP
        EXECUTE replace(replace(replace(replace(replace(s, '{cx}', g.cx::text), '{cy}', g.cy::text), '{maria}', g.maria::text),
                                '{ruta_q}', g.ruta_q), '{ruta_m}', g.ruta_m);
      END LOOP;
      -- con las funciones nuevas: lo que espera en las colas justo antes del COMMIT (no se compara)
      IF to_regclass('pg_temp.suma_factores_cola') IS NOT NULL THEN
        EXECUTE 'SELECT count(*) FROM pg_temp.suma_factores_cola' INTO v_cs;
      END IF;
      IF to_regclass('pg_temp.bitacora_insert_cola') IS NOT NULL THEN
        EXECUTE 'SELECT count(*) FROM pg_temp.bitacora_insert_cola' INTO v_cb;
      END IF;
      SET CONSTRAINTS ALL IMMEDIATE;                 -- lo que hace el COMMIT
      RESET ROLE;
      SELECT jsonb_agg(jsonb_build_object(
               'n', b.n, 'hora', b.fecha_hora, 'usuario', b.usuario_id, 'corredor', b.corredor_id, 'accion', b.accion,
               'origen', b.origen, 'calificacion', pg_temp.z8_i(b.calificacion_id, v_bc),
               'anterior', pg_temp.z8_foto(b.valor_anterior, v_bc, v_bk), 'nuevo', pg_temp.z8_foto(b.valor_nuevo, v_bc, v_bk)) ORDER BY b.n)
        INTO v_bit
        FROM (SELECT x.*, row_number() OVER (ORDER BY x.id) AS n FROM public.bitacora x WHERE x.id > v_bb) b;
      RAISE EXCEPTION USING ERRCODE = 'Z8REV', MESSAGE = 'revertir el escenario';
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_estado = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
      IF v_estado <> 'Z8REV' THEN
        v_err := v_estado || ' ' || v_msg;
        v_bit := NULL;
      END IF;
    END;
    RESET ROLE;
    INSERT INTO z8_resultados VALUES (p_fase, e.orden, e.nombre, v_err, v_bit, v_cs, v_cb);
  END LOOP;
END $f$;

SELECT pg_temp.z8_correr('hoy');

-- ---------------- (aquí van las migraciones 20261206120000 y 20261206130000) ----------------
-- ---------------- PARTE 2: los resultados con las funciones nuevas y la comparación ----------------

SELECT pg_temp.z8_correr('nuevas');

SELECT 'escenarios ' || count(*) || ' · diferencias ' || count(*) FILTER (WHERE h.error IS DISTINCT FROM n.error OR h.bitacora IS DISTINCT FROM n.bitacora)
       || ' · con error ' || count(*) FILTER (WHERE h.error IS NOT NULL)
       || ' · entradas de bitácora comparadas ' || coalesce(sum(jsonb_array_length(h.bitacora)), 0)
       || ' · triggers de la Z-8 presentes: ' || EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'tr_factores_suma_inicio')
       || ' · escenarios que llegan al COMMIT con la cola de la suma con filas ' || count(*) FILTER (WHERE n.cola_suma > 0)
       || ' y con la de la bitácora con filas ' || count(*) FILTER (WHERE n.cola_bitacora > 0) AS linea
  FROM z8_resultados h JOIN z8_resultados n ON n.orden = h.orden AND n.fase = 'nuevas'
 WHERE h.fase = 'hoy'
UNION ALL
(SELECT CASE WHEN h.error IS NOT DISTINCT FROM n.error AND h.bitacora IS NOT DISTINCT FROM n.bitacora THEN 'IGUAL ' ELSE 'DIF   ' END
        || h.nombre || ' · ' || coalesce(h.error, 'sin error') || ' · bitácora ' || coalesce(jsonb_array_length(h.bitacora), 0) || ' entradas'
        || CASE WHEN h.bitacora IS DISTINCT FROM n.bitacora OR h.error IS DISTINCT FROM n.error
                THEN E'\n   hoy: ' || coalesce(h.error, '') || ' ' || coalesce(h.bitacora::text, '') || E'\n   nuevas: ' || coalesce(n.error, '') || ' ' || coalesce(n.bitacora::text, '')
                ELSE '' END
   FROM z8_resultados h JOIN z8_resultados n ON n.orden = h.orden AND n.fase = 'nuevas'
  WHERE h.fase = 'hoy'
  ORDER BY h.orden);

ROLLBACK;
