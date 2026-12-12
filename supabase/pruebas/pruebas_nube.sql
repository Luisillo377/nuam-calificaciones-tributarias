-- =====================================================================
-- Pruebas del modelo, el cálculo y la RLS sobre el proyecto Supabase real.
-- Porta P1–P8 (04_pruebas_modelo.sql) y S0–S7 (06_pruebas_seguridad.sql).
--
-- NO DEJA DATOS: todo corre en un solo bloque que termina con
-- RAISE EXCEPTION 'REPORTE ...', así Postgres revierte cada fila de prueba
-- (usuarios, calificaciones, bitácora, archivos). El reporte viaja en el
-- mensaje de ese error. Si una prueba falla, el reporte dice FALLA.
--
-- Ejecutar:  npm run db:test
-- =====================================================================

-- Ayudantes temporales: se crean y se revierten con el resto
CREATE FUNCTION public.t_como(p_uid text, p_aal text DEFAULT 'aal1') RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_uid, ''), true),
         set_config('request.jwt.claims', CASE WHEN p_uid IS NULL THEN '{}' ELSE
                    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', p_aal,
                                      'session_id', p_uid)::text END, true);   -- sesión de prueba con el mismo id del usuario
$$;

-- Ejecuta sentencias y confirma que la base las rechaza o que RLS las deja sin efecto
CREATE FUNCTION public.t_debe_fallar(p_nombre text, p_sql text[]) RETURNS text
LANGUAGE plpgsql AS $$
DECLARE s text; n bigint; total bigint := 0;
BEGIN
  SET CONSTRAINTS ALL IMMEDIATE;
  FOREACH s IN ARRAY p_sql LOOP EXECUTE s; GET DIAGNOSTICS n = ROW_COUNT; total := total + n; END LOOP;
  IF total = 0 THEN RETURN 'OK    ' || p_nombre || ' (RLS: 0 filas)'; END IF;
  RETURN 'FALLA ' || p_nombre || ' (afectó ' || total || ' filas)';
EXCEPTION WHEN OTHERS THEN
  RETURN 'OK    ' || p_nombre || ' (rechazada: ' || split_part(SQLERRM, ':', 1) || ')';
END $$;
-- Ejecuta una sentencia y devuelve «SQLSTATE|HINT» del error, o «sin_error» (HU-04)
CREATE FUNCTION public.t_error(p_sql text) RETURNS text
LANGUAGE plpgsql AS $$
DECLARE v_e text; v_h text;
BEGIN
  EXECUTE p_sql;
  RETURN 'sin_error';
EXCEPTION WHEN OTHERS THEN
  GET STACKED DIAGNOSTICS v_e = RETURNED_SQLSTATE, v_h = PG_EXCEPTION_HINT;
  RETURN v_e || '|' || coalesce(v_h, '');
END $$;
-- Ejecuta una sentencia y devuelve «SQLSTATE|CODIGO[:campo]» del mensaje (HU-06, D23 M-3), o «sin_error»
CREATE FUNCTION public.t_codigo(p_sql text) RETURNS text
LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE p_sql;
  RETURN 'sin_error';
EXCEPTION WHEN OTHERS THEN
  RETURN SQLSTATE || '|' || coalesce(substring(SQLERRM from '^[A-Z_]+(?::[a-z_0-9]+)?'), SQLERRM);
END $$;
-- Plan real de una consulta (EXPLAIN ANALYZE, BUFFERS) en JSON, para medir bloques (HU-03, B7)
CREATE FUNCTION public.t_plan(p_sql text) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN
  EXECUTE 'EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) ' || p_sql INTO v;
  RETURN v -> 0;
END $$;
-- Escritura sobre v_bitacora (HU-03, B8): «vista» solo si la rechaza el permiso de
-- la propia vista (42501 «permission denied for view v_bitacora»); si no, qué pasó.
CREATE FUNCTION public.t_escribe_vista(p_sql text) RETURNS text
LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE p_sql;
  RETURN 'aceptada';
EXCEPTION WHEN OTHERS THEN
  IF SQLSTATE = '42501' AND SQLERRM = 'permission denied for view v_bitacora' THEN RETURN 'vista'; END IF;
  RETURN SQLSTATE || ' ' || SQLERRM;
END $$;
-- HU-13 · adenda 15 de D31: la vista previa y el grabado de montos pasan por la
-- tabla de preparación, en lotes de hasta 1.000 filas, como la app. Devuelven lo
-- mismo que las funciones de un solo JSON que reemplazan.
CREATE FUNCTION public.t_preparar_montos(p_filas jsonb) RETURNS uuid
LANGUAGE plpgsql AS $$
DECLARE
  v_carga uuid := gen_random_uuid();
  v_n integer := CASE WHEN jsonb_typeof(p_filas) = 'array' THEN jsonb_array_length(p_filas) ELSE 0 END;
  i integer := 0;
BEGIN
  IF v_n = 0 THEN PERFORM preparar_lote_montos(v_carga, 1, p_filas); END IF;
  WHILE i < v_n LOOP
    PERFORM preparar_lote_montos(v_carga, i + 1, (SELECT jsonb_agg(x.e ORDER BY x.o) FROM jsonb_array_elements(p_filas) WITH ORDINALITY AS x(e, o)
                                                   WHERE x.o > i AND x.o <= i + 1000));
    i := i + 1000;
  END LOOP;
  RETURN v_carga;
END $$;
CREATE FUNCTION public.t_previsualizar_montos(p_filas jsonb) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  v_carga uuid := t_preparar_montos(p_filas);
  v_n integer := (revisar_carga_preparada(v_carga) ->> 'filas')::int;
  d integer := 1;
  v_p jsonb;
  v_err jsonb := '[]';
  v_fac jsonb := '[]';
BEGIN
  WHILE d <= v_n LOOP
    v_p := pagina_carga_montos(v_carga, d, 200);
    v_err := v_err || (v_p -> 'errores');
    v_fac := v_fac || (v_p -> 'factores');
    d := d + 200;
  END LOOP;
  RETURN jsonb_build_object('errores', v_err, 'factores', v_fac);
END $$;
CREATE FUNCTION public.t_grabar_montos(p_nombre text, p_ruta text, p_filas jsonb) RETURNS jsonb
LANGUAGE sql AS $$
  SELECT grabar_carga_preparada(p_nombre, p_ruta, t_preparar_montos(p_filas), jsonb_array_length(p_filas))
$$;
GRANT EXECUTE ON FUNCTION public.t_como(text, text), public.t_debe_fallar(text, text[]), public.t_error(text), public.t_codigo(text),
                          public.t_preparar_montos(jsonb), public.t_previsualizar_montos(jsonb), public.t_grabar_montos(text, text, jsonb)
TO authenticated, anon;

DO $prueba$
DECLARE
  r      text[] := ARRAY[]::text[];
  n      bigint;
  v_txt  text;
  v_txt2 text;
  v_json jsonb;
  v_id   bigint;
  f8 numeric; f9 numeric; f10 numeric; f11 numeric;
  MARIA  CONSTANT text := 'a1111111-0000-4000-8000-000000000001';
  ANDRES CONSTANT text := 'a1111111-0000-4000-8000-000000000002';
  JORGE  CONSTANT text := 'a1111111-0000-4000-8000-000000000003';
  PAULA  CONSTANT text := 'a1111111-0000-4000-8000-000000000004';
  CAMILA CONSTANT text := 'a1111111-0000-4000-8000-000000000005';
  cx int; cy int;
  fallas int;
  v_copec bigint;
  v_ajuste bigint;
  v_ajuste2 bigint;
  v_num numeric;
  v_jeep bigint;
  v_b record;
  v_rol text;
  v_n2  bigint;
  v_md5 text;
  ROSA   CONSTANT text := 'a1111111-0000-4000-8000-000000000006';
  NUEVO  CONSTANT text := 'a1111111-0000-4000-8000-000000000007';
  v_id2  bigint;      -- HU-06
  v_sec1 integer;
  v_sec2 integer;
  f8_b   bigint;
  v_ver  text;        -- HU-08
  v_ofi  bigint;
  v_k    bigint;
  v_k2   bigint;
  v_m11  numeric;
  v_q    jsonb;      -- HU-11
  v_q2   jsonb;
  v_ruta text;
  v_filas jsonb;
  c_ofi  bigint;     -- HU-10
  c_id   bigint;
  c_id2  bigint;
  c_sec  integer;
  c_n    bigint;
  c_md5  text;
  c_md5b text;
  p_a    bigint;     -- HU-14
  p_b    bigint;
  p_c    bigint;
  p_aj   bigint;
  p_m    bigint;
  p_d    bigint;
  p_n    bigint;
  p_json jsonb;
  p_ver  text;
  p_md5  text;
  p_md5b text;
  p_txt  text;
  m_q    jsonb;      -- HU-13
  m_q2   jsonb;
  m_calc jsonb;
  m_f    jsonb;
  m_f2   jsonb;
  m_filas jsonb;
  m_ruta text;
  m_txt  text;
  m_txt2 text;
  m_err  text;
  m_bit  text;
  m_n    bigint;
  m_n2   bigint;
  m_num  numeric;
  m_id   bigint;
  m_ofi  bigint;
  m_aj   bigint;
  m_k    bigint;
  m_s    bigint;
  m_carga bigint;
  m_sexto bigint;
  m_cp   uuid;       -- HU-13 · adenda 15
  m_cp2  uuid;
  m_cp3  uuid;
  m_cp4  uuid;
  b9_tipo  text;     -- HU-13 · adenda 16
  b9_filas jsonb;
  b9_sec   integer;
  b9_dif   bigint;
  b9_ctl   bigint;
  b9_n     bigint;
  b9_dist  bigint;
  b9_aj    bigint;
  b9_f8    bigint;
  b9_upd   bigint;

  -- agrega una línea OK/FALLA según una condición
BEGIN
  SET CONSTRAINTS ALL IMMEDIATE;

  -- ---------- Datos de prueba (se revierten al final) ----------------
  INSERT INTO corredores (rut, razon_social) VALUES ('99.000.001-8', 'PRUEBA Corredora X') RETURNING id INTO cx;
  INSERT INTO corredores (rut, razon_social) VALUES ('99.000.002-6', 'PRUEBA Corredora Y') RETURNING id INTO cy;
  INSERT INTO auth.users (id, email, aud, role) VALUES
    (MARIA::uuid,  'prueba.maria@nuam.test',  'authenticated', 'authenticated'),
    (ANDRES::uuid, 'prueba.andres@nuam.test', 'authenticated', 'authenticated'),
    (JORGE::uuid,  'prueba.jorge@nuam.test',  'authenticated', 'authenticated'),
    (PAULA::uuid,  'prueba.paula@nuam.test',  'authenticated', 'authenticated'),
    (CAMILA::uuid, 'prueba.camila@nuam.test', 'authenticated', 'authenticated');
  -- Una sesión abierta por usuario (RF-02: las funciones de rol exigen sesión vigente)
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
  SELECT id, id, now(), now() FROM auth.users WHERE email LIKE 'prueba.%@nuam.test';
  -- D12: cada sesión de prueba registra actividad reciente (si la tabla existe)
  IF to_regclass('public.sesiones_actividad') IS NOT NULL THEN
    EXECUTE $s$INSERT INTO sesiones_actividad (session_id, usuario_id, navegador)
               SELECT id, id, 'Prueba' FROM auth.users WHERE email LIKE 'prueba.%@nuam.test'$s$;
  END IF;
  INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id, activo, desactivado_en, desactivado_por) VALUES
    (MARIA::uuid,  '9.000.001-2', 'María (prueba)',  'prueba.maria@nuam.test',  'analista',      cx,   true,  NULL,  NULL),
    (ANDRES::uuid, '9.000.002-0', 'Andrés (prueba)', 'prueba.andres@nuam.test', 'analista',      cy,   true,  NULL,  NULL),
    (JORGE::uuid,  '9.000.003-9', 'Jorge (prueba)',  'prueba.jorge@nuam.test',  'auditor',       NULL, true,  NULL,  NULL),
    (PAULA::uuid,  '9.000.004-7', 'Paula (prueba)',  'prueba.paula@nuam.test',  'administrador', NULL, true,  NULL,  NULL),
    (CAMILA::uuid, '9.000.005-5', 'Camila (prueba)', 'prueba.camila@nuam.test', 'analista',      cx,   false, now(), PAULA::uuid);
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('TADP', 'AC', 'PRUEBA ADP'), ('TAGG', 'AC', 'PRUEBA AGG');
  PERFORM t_como(PAULA, 'aal2');
  INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
  VALUES (2025, 'AC', 'TADP', '2025-04-01', 133947, NULL, 'OFICIAL ADP', 'SISTEMA', PAULA::uuid),
         (2025, 'AC', 'TAGG', '2025-03-06', 135010, NULL, 'OFICIAL AGG', 'SISTEMA', PAULA::uuid);
  INSERT INTO factores (calificacion_id, columna, factor)
  SELECT c.id, s.numero, 0 FROM calificaciones c CROSS JOIN columnas_sii s WHERE c.instrumento IN ('TADP', 'TAGG');
  -- HU-02 esc. 1: la Bolsa publica COPEC (F8 = 0,40 · F11 = 0,60)
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('TCOPEC', 'AC', 'PRUEBA COPEC');
  INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
  VALUES (2025, 'AC', 'TCOPEC', '2025-05-15', 136200, NULL, 'DIVIDENDO COPEC', 'SISTEMA', PAULA::uuid)
  RETURNING id INTO v_copec;
  INSERT INTO factores (calificacion_id, columna, factor)
  SELECT v_copec, s.numero, CASE s.numero WHEN 8 THEN 0.4 WHEN 11 THEN 0.6 ELSE 0 END FROM columnas_sii s;
  -- ajuste local de la Corredora Y sobre AGG (RF-08)
  PERFORM t_como(ANDRES);
  INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, calificacion_oficial_id, creado_por)
  SELECT ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, cy, descripcion, 'MANUAL', id, ANDRES::uuid
    FROM calificaciones WHERE instrumento = 'TAGG' AND corredor_id IS NULL;
  INSERT INTO factores (calificacion_id, columna, factor)
  SELECT c.id, s.numero, CASE s.numero WHEN 8 THEN 0.7 WHEN 11 THEN 0.3 ELSE 0 END
    FROM calificaciones c CROSS JOIN columnas_sii s WHERE c.instrumento = 'TAGG' AND c.corredor_id = cy;

  -- ---------- P1 · Cálculo con el ejemplo verificado del HDU ---------
  SELECT max(factor) FILTER (WHERE columna = 8), max(factor) FILTER (WHERE columna = 9),
         max(factor) FILTER (WHERE columna = 10), max(factor) FILTER (WHERE columna = 11)
    INTO f8, f9, f10, f11
    FROM calcular_factores('{"8":192770580,"9":64161878,"10":0,"11":111812860,"25":71298705,"30":15837333}');
  r := r || CASE WHEN f8 = 0.52277431 AND f9 = 0.17400052 AND f10 = 0 AND f11 = 0.30322517
                 THEN 'OK    P1 cálculo: F8=0,52277431 F9=0,17400052 F11=0,30322517'
                 ELSE format('FALLA P1 cálculo: F8=%s F9=%s F10=%s F11=%s', f8, f9, f10, f11) END;

  -- ---------- P3 · Validaciones de integridad ------------------------
  r := r || t_debe_fallar('P3 suma F8-F16 = 1,05 (RF-06)', ARRAY[
    format($q$INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
              VALUES (2025,'AC','TADP','2025-06-30',134999,%s,'PRUEBA','MANUAL','%s')$q$, cx, MARIA),
    $q$INSERT INTO factores (calificacion_id, columna, factor)
       SELECT currval(pg_get_serial_sequence('calificaciones','id')), numero,
              CASE numero WHEN 8 THEN 0.6 WHEN 9 THEN 0.2 WHEN 11 THEN 0.25 ELSE 0 END FROM columnas_sii$q$]);
  r := r || t_debe_fallar('P3 montos 8 a 19 en cero (HU-06)', ARRAY[$q$SELECT * FROM calcular_factores('{"8":0,"9":0,"25":1000}')$q$]);
  r := r || t_debe_fallar('P3 llave de negocio duplicada (RF-11)', ARRAY[
    format($q$INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
              VALUES (2025,'AC','TADP','2025-04-01',133947,NULL,'DUPLICADA','SISTEMA','%s')$q$, PAULA)]);
  r := r || t_debe_fallar('P3 factor fuera de rango 0..1', ARRAY[
    $q$UPDATE factores SET factor = 1.5 WHERE columna = 8 AND calificacion_id = (SELECT id FROM calificaciones WHERE instrumento='TADP' AND corredor_id IS NULL)$q$]);
  r := r || t_debe_fallar('P3 analista sin corredora (CHECK)', ARRAY[
    $q$UPDATE usuarios SET corredor_id = NULL WHERE correo = 'prueba.maria@nuam.test'$q$]);
  r := r || t_debe_fallar('P3 origen ARCHIVO sin carga (CHECK)', ARRAY[
    format($q$INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
              VALUES (2025,'AC','TADP','2025-07-01',135500,%s,'SIN CARGA','ARCHIVO','%s')$q$, cx, MARIA)]);

  -- ---------- S0 · Todas las tablas de public con RLS ----------------
  SELECT count(*) INTO n FROM pg_class c JOIN pg_namespace ns ON ns.oid = c.relnamespace
   WHERE ns.nspname = 'public' AND c.relkind = 'r' AND NOT c.relrowsecurity;
  r := r || CASE WHEN n = 0 THEN 'OK    S0 RLS activa en todas las tablas de public' ELSE format('FALLA S0 %s tablas sin RLS', n) END;

  -- ---------- Z1 · Toda función SECURITY DEFINER de public con search_path vacío (E1-R1) --
  SELECT count(*), string_agg(p.oid::regprocedure::text, ', ' ORDER BY p.proname) INTO n, v_txt
    FROM pg_proc p JOIN pg_namespace ns ON ns.oid = p.pronamespace
   WHERE ns.nspname = 'public' AND p.prosecdef
     AND NOT coalesce(p.proconfig @> ARRAY['search_path=""'], false);
  r := r || CASE WHEN n = 0 THEN 'OK    Z1 toda función SECURITY DEFINER de public fija search_path vacío'
                 ELSE format('FALLA Z1 %s funciones SECURITY DEFINER sin search_path vacío: %s', n, v_txt) END;

  -- ---------- V1 · Toda vista de public: authenticated solo SELECT, anon y PUBLIC nada (Z-8) --
  SELECT count(*), string_agg(v.relname || ' (' || v.problema || ')', ', ' ORDER BY v.relname) INTO n, v_txt
    FROM (
      SELECT c.relname,
             concat_ws(' ',
               CASE WHEN NOT has_table_privilege('authenticated', c.oid, 'SELECT') THEN 'authenticated sin SELECT' END,
               CASE WHEN has_table_privilege('authenticated', c.oid, 'INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER')
                    THEN 'authenticated con más que SELECT' END,
               CASE WHEN has_table_privilege('anon', c.oid, 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER')
                    THEN 'anon con privilegios' END,
               CASE WHEN EXISTS (SELECT 1 FROM aclexplode(coalesce(c.relacl, acldefault('r', c.relowner))) a WHERE a.grantee = 0)
                    THEN 'PUBLIC con privilegios' END) AS problema
        FROM pg_class c
       WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('v', 'm')
    ) v
   WHERE v.problema <> '';
  SELECT count(*) INTO v_n2 FROM pg_class WHERE relnamespace = 'public'::regnamespace AND relkind IN ('v', 'm');
  r := r || CASE WHEN n = 0 AND v_n2 > 0
                 THEN format('OK    V1 las %s vistas de public: authenticated solo SELECT; anon y PUBLIC sin privilegios', v_n2)
                 ELSE format('FALLA V1 vistas con privilegios de más: %s', v_txt) END;

  -- ---------- S1 · María (analista, Corredora X) ---------------------
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_id := ingresar_por_montos(
    '{"ejercicio":2025,"mercado":"AC","instrumento":"TJEEP","fecha_pago":"02-01-2025","descripcion":"JEEP ACC 1X1"}',
    '{"8":192770580,"9":64161878,"10":0,"11":111812860,"25":71298705,"30":15837333}');
  SELECT secuencia_evento::text INTO v_txt FROM calificaciones WHERE id = v_id;
  r := r || CASE WHEN v_txt::bigint > 10000 THEN 'OK    S1/P2 María ingresa TJEEP por montos (secuencia ' || v_txt || ' > 10.000)'
                 ELSE 'FALLA S1/P2 secuencia ' || v_txt END;
  SELECT count(*) INTO n FROM calificaciones WHERE corredor_id = cy;
  r := r || CASE WHEN n = 0 THEN 'OK    S1 María no ve el ajuste de la Corredora Y' ELSE format('FALLA S1 María ve %s filas de Y', n) END;
  r := r || t_debe_fallar('S1 María lee la bitácora', ARRAY[$q$SELECT 1 FROM bitacora$q$]);
  r := r || t_debe_fallar('S1 María se cambia el rol a administradora', ARRAY[$q$UPDATE usuarios SET rol = 'administrador' WHERE id = auth.uid()$q$]);
  r := r || t_debe_fallar('S1 María modifica la versión oficial', ARRAY[$q$UPDATE calificaciones SET descripcion = 'X' WHERE corredor_id IS NULL$q$]);
  r := r || t_debe_fallar('S1 María elimina una calificación oficial', ARRAY[$q$DELETE FROM calificaciones WHERE corredor_id IS NULL$q$]);
  r := r || t_debe_fallar('S1 María crea una calificación a nombre de Y', ARRAY[
    format($q$INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
              VALUES (2025,'AC','TADP','2025-08-01',140000,%s,'SUPLANTACION','MANUAL',auth.uid())$q$, cy)]);
  r := r || t_debe_fallar('S1 María sube un CSV a la carpeta de Y', ARRAY[
    format($q$INSERT INTO storage.objects (bucket_id, name, owner) VALUES ('cargas-csv','%s/x.csv',auth.uid())$q$, cy)]);
  r := r || t_debe_fallar('S1 María sube un archivo que no es CSV', ARRAY[
    format($q$INSERT INTO storage.objects (bucket_id, name, owner) VALUES ('cargas-csv','%s/script.exe',auth.uid())$q$, cx)]);
  r := r || t_debe_fallar('S1 María llama una función interna por RPC', ARRAY[$q$SELECT fn_foto_calificacion(1)$q$]);
  RESET ROLE;

  -- =================================================================
  -- HU-06 · Ingreso por montos (D23) · HU06-I1 a HU06-I6
  -- (prefijo HU06- para no confundirlas con I1 a I3 de inyección SQL, D20 G-2)
  -- =================================================================
  -- ---------- HU06-I1 · Escenario 1: el ejemplo del HDU como María --------
  SELECT count(*) INTO v_n2 FROM bitacora WHERE accion = 'INSERT';
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_id := ingresar_por_montos(
    '{"ejercicio":"2025","mercado":"AC","instrumento":"tnoins1","fecha_pago":"02-01-2025","descripcion":"PRUEBA HU06 I1",
      "isfut":false,"factor_actualizacion":"0","corredor_id":999}',
    '{"8":"192770580","9":"64161878","10":"0","11":"111812860","25":"71298705","30":"15837333"}');
  RESET ROLE;
  SELECT count(*), max(factor) FILTER (WHERE columna = 8), max(factor) FILTER (WHERE columna = 9),
         max(factor) FILTER (WHERE columna = 10), max(factor) FILTER (WHERE columna = 11)
    INTO n, f8, f9, f10, f11
    FROM factores WHERE calificacion_id = v_id;
  SELECT count(*) INTO v_num FROM calificaciones
   WHERE id = v_id AND origen = 'MANUAL' AND corredor_id = cx AND creado_por = MARIA::uuid AND instrumento = 'TNOINS1';
  SELECT count(*) INTO f8_b FROM bitacora WHERE accion = 'INSERT' AND calificacion_id = v_id;
  r := r || CASE WHEN n = 30 AND f8 = 0.52277431 AND f9 = 0.17400052 AND f10 = 0 AND f11 = 0.30322517 AND v_num = 1 AND f8_b = 1
                 THEN 'OK    HU06-I1 María ingresa el ejemplo del HDU: 30 factores, F8 0,52277431, F9 0,17400052, F11 0,30322517; Manual, Corredora X, creado por María y 1 INSERT en la bitácora'
                 ELSE format('FALLA HU06-I1 factores %s · F8 %s F9 %s F10 %s F11 %s · fila %s · bitácora %s', n, f8, f9, f10, f11, v_num, f8_b) END;

  -- ---------- HU06-I2 · Escenario 2: montos 8 a 19 en cero ---------------
  SELECT count(*) INTO v_n2 FROM calificaciones;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_txt  := t_codigo($q$SELECT * FROM calcular_factores('{"8":"0","19":"0","25":"1000"}')$q$);
  v_txt2 := t_codigo($q$SELECT ingresar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TCERO6","fecha_pago":"02-01-2025","descripcion":"CERO"}',
                                                  '{"8":"0","11":"0","25":"1000"}')$q$);
  RESET ROLE;
  SELECT count(*) INTO n FROM calificaciones;
  r := r || CASE WHEN v_txt = '22012|MONTOS_EN_CERO' AND v_txt2 = '22012|MONTOS_EN_CERO' AND n = v_n2
                      AND NOT EXISTS (SELECT 1 FROM instrumentos WHERE nemo = 'TCERO6')
                 THEN 'OK    HU06-I2 montos 8 a 19 en cero: MONTOS_EN_CERO en calcular_factores y en ingresar_por_montos, sin filas nuevas'
                 ELSE format('FALLA HU06-I2 calcular %s · ingresar %s · filas %s→%s', v_txt, v_txt2, v_n2, n) END;

  -- ---------- HU06-I3 · Escenario 3 (RF-04): secuencia > 10.000 y distinta ---
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_id2 := ingresar_por_montos(   -- instrumento nuevo
    '{"ejercicio":"2025","mercado":"AC","instrumento":"TNUEVO6","fecha_pago":"03-01-2025","descripcion":"PRUEBA HU06 I3 A","secuencia_evento":"5"}',
    '{"8":"1"}');
  v_ajuste := ingresar_por_montos(   -- instrumento ya registrado como no inscrito (TNOINS1, de HU06-I1)
    '{"ejercicio":"2025","mercado":"AC","instrumento":"TNOINS1","fecha_pago":"04-01-2025","descripcion":"PRUEBA HU06 I3 B","secuencia_evento":"7"}',
    '{"8":"1"}');
  RESET ROLE;
  SELECT secuencia_evento INTO v_sec1 FROM calificaciones WHERE id = v_id2;
  SELECT secuencia_evento INTO v_sec2 FROM calificaciones WHERE id = v_ajuste;
  r := r || CASE WHEN v_sec1 > 10000 AND v_sec2 > 10000 AND v_sec1 <> v_sec2 AND v_sec1 NOT IN (5, 7) AND v_sec2 NOT IN (5, 7)
                      AND EXISTS (SELECT 1 FROM instrumentos WHERE nemo = 'TNUEVO6' AND NOT inscrito)
                 THEN format('OK    HU06-I3 no inscritos (nuevo y ya registrado): secuencias %s y %s, > 10.000, distintas; se ignoran las del cliente (5 y 7)', v_sec1, v_sec2)
                 ELSE format('FALLA HU06-I3 secuencias %s y %s', v_sec1, v_sec2) END;

  -- ---------- HU06-I4 · Quién ingresa; la corredora no se falsea ---------
  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  v_txt := t_codigo($q$SELECT ingresar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TJORGE","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"1"}')$q$);
  RESET ROLE;
  PERFORM t_como(PAULA, 'aal2');
  SET LOCAL ROLE authenticated;
  v_txt2 := t_codigo($q$SELECT ingresar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TPAULA","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"1"}')$q$);
  RESET ROLE;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_id2 := ingresar_por_montos(
    jsonb_build_object('ejercicio', '2025', 'mercado', 'AC', 'instrumento', 'TFALSO6', 'fecha_pago', '05-01-2025',
                       'descripcion', 'PRUEBA HU06 I4', 'corredor_id', cy, 'creado_por', JORGE, 'origen', 'SISTEMA'),
    '{"8":"1"}');
  RESET ROLE;
  SELECT count(*) INTO n FROM calificaciones WHERE id = v_id2 AND corredor_id = cx AND creado_por = MARIA::uuid AND origen = 'MANUAL';
  r := r || CASE WHEN v_txt LIKE '42501|SOLO_ANALISTA' AND v_txt2 LIKE '42501|SOLO_ANALISTA'
                 THEN 'OK    HU06-I4 Jorge (auditor) y Paula (administradora, aal2) reciben 42501 al ingresar'
                 ELSE format('FALLA HU06-I4 Jorge %s · Paula %s', v_txt, v_txt2) END;
  r := r || CASE WHEN n = 1
                 THEN 'OK    HU06-I4 la cabecera con corredor_id de Y, creado_por de Jorge y origen SISTEMA queda como Corredora X, María y Manual'
                 ELSE 'FALLA HU06-I4 la cabecera falseó la corredora, el autor o el origen' END;

  -- ---------- HU06-I5 · Cada entrada inválida con su código (D23 M-3) -----
  INSERT INTO mercados (codigo, nombre, declaracion, calculo_automatico) VALUES ('ZZ', 'PRUEBA sin cálculo', 'DJ1949', false);
  INSERT INTO instrumentos (nemo, mercado, nombre, inscrito) VALUES ('TOTROMERC', 'ZZ', 'PRUEBA otro mercado', true);
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_txt := '';
  FOR v_b IN
    SELECT * FROM (VALUES
      ('{"ejercicio":"2025","instrumento":"T5A","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"1"}', '22023|CABECERA_INCOMPLETA:mercado'),
      ('{"mercado":"AC","instrumento":"T5A","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"1"}', '22023|CABECERA_INCOMPLETA:ejercicio'),
      ('{"ejercicio":"1999","mercado":"AC","instrumento":"T5A","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"1"}', '22023|CABECERA_INCOMPLETA:ejercicio'),
      ('{"ejercicio":"2100","mercado":"AC","instrumento":"T5A","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"1"}', '22023|CABECERA_INCOMPLETA:ejercicio'),
      ('{"ejercicio":"dos mil","mercado":"AC","instrumento":"T5A","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"1"}', '22023|CABECERA_INCOMPLETA:ejercicio'),
      ('{"ejercicio":"2025","mercado":"AC","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"1"}', '22023|CABECERA_INCOMPLETA:instrumento'),
      ('{"ejercicio":"2025","mercado":"AC","instrumento":"AB-C","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"1"}', '22023|CABECERA_INCOMPLETA:instrumento'),
      ($i${"ejercicio":"2025","mercado":"AC","instrumento":"X'; DROP TABLE F;--","fecha_pago":"02-01-2025","descripcion":"X"}$i$, '{"8":"1"}', '22023|CABECERA_INCOMPLETA:instrumento'),
      ('{"ejercicio":"2025","mercado":"AC","instrumento":"T5A","descripcion":"X"}', '{"8":"1"}', '22023|CABECERA_INCOMPLETA:fecha_pago'),
      ('{"ejercicio":"2025","mercado":"AC","instrumento":"T5A","fecha_pago":"31-02-2025","descripcion":"X"}', '{"8":"1"}', '22023|CABECERA_INCOMPLETA:fecha_pago'),
      ('{"ejercicio":"2025","mercado":"AC","instrumento":"T5A","fecha_pago":"2025-01-02","descripcion":"X"}', '{"8":"1"}', '22023|CABECERA_INCOMPLETA:fecha_pago'),
      ('{"ejercicio":"2025","mercado":"AC","instrumento":"T5A","fecha_pago":"02-01-2025"}', '{"8":"1"}', '22023|CABECERA_INCOMPLETA:descripcion'),
      ('{"ejercicio":"2025","mercado":"AC","instrumento":"T5A","fecha_pago":"02-01-2025","descripcion":"X","isfut":"si"}', '{"8":"1"}', '22023|CABECERA_INCOMPLETA:isfut'),
      ('{"ejercicio":"2025","mercado":"AC","instrumento":"T5A","fecha_pago":"02-01-2025","descripcion":"X","factor_actualizacion":"-1"}', '{"8":"1"}', '22023|CABECERA_INCOMPLETA:factor_actualizacion'),
      ('{"ejercicio":"2025","mercado":"ZZ","instrumento":"T5A","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"1"}', '22023|MERCADO_SIN_CALCULO'),
      ('{"ejercicio":"2025","mercado":"QQ","instrumento":"T5A","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"1"}', '22023|MERCADO_SIN_CALCULO'),
      ('{"ejercicio":"2025","mercado":"AC","instrumento":"TOTROMERC","fecha_pago":"02-01-2025","descripcion":"X","secuencia_evento":"1"}', '{"8":"1"}', '22023|INSTRUMENTO_OTRO_MERCADO'),
      ('{"ejercicio":"2025","mercado":"AC","instrumento":"TADP","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"1"}', '22023|CABECERA_INCOMPLETA:secuencia_evento'),
      ('{"ejercicio":"2025","mercado":"AC","instrumento":"T5A","fecha_pago":"02-01-2025","descripcion":"X"}', '{"7":"1","8":"1"}', '22023|MONTO_INVALIDO:7'),
      ('{"ejercicio":"2025","mercado":"AC","instrumento":"T5A","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"1","38":"1"}', '22023|MONTO_INVALIDO:38'),
      ('{"ejercicio":"2025","mercado":"AC","instrumento":"T5A","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"1","x":"1"}', '22023|MONTO_INVALIDO:x'),
      ('{"ejercicio":"2025","mercado":"AC","instrumento":"T5A","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"0.123456789"}', '22023|MONTO_INVALIDO:8'),
      ('{"ejercicio":"2025","mercado":"AC","instrumento":"T5A","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"12345678901"}', '22023|MONTO_INVALIDO:8'),
      ('{"ejercicio":"2025","mercado":"AC","instrumento":"T5A","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"1,5"}', '22023|MONTO_INVALIDO:8'),
      ('{"ejercicio":"2025","mercado":"AC","instrumento":"T5A","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"-5"}', '22003|MONTO_NEGATIVO'),
      ('{"ejercicio":"2025","mercado":"AC","instrumento":"T5A","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"100","25":"500"}', '22023|FACTOR_FUERA_DE_RANGO:25')
    ) AS t(cab, montos, esperado)
  LOOP
    v_txt2 := t_codigo(format('SELECT ingresar_por_montos(%L::jsonb, %L::jsonb)', v_b.cab, v_b.montos));
    IF v_txt2 IS DISTINCT FROM v_b.esperado THEN
      v_txt := v_txt || format(' [%s → %s]', v_b.esperado, v_txt2);
    END IF;
  END LOOP;
  -- Llave duplicada con un instrumento inscrito y la secuencia del analista
  v_txt2 := t_codigo($q$SELECT ingresar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TADP","fecha_pago":"09-09-2025","descripcion":"DUP","secuencia_evento":"777"}', '{"8":"1"}')$q$);
  IF v_txt2 <> 'sin_error' THEN v_txt := v_txt || format(' [primera inscrita → %s]', v_txt2); END IF;
  v_txt2 := t_codigo($q$SELECT ingresar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TADP","fecha_pago":"09-09-2025","descripcion":"DUP","secuencia_evento":"777"}', '{"8":"1"}')$q$);
  IF v_txt2 <> '22023|CALIFICACION_DUPLICADA' THEN v_txt := v_txt || format(' [duplicada → %s]', v_txt2); END IF;
  -- calcular_factores con la misma validación de montos (y FACTOR_FUERA_DE_RANGO, adenda de D23)
  v_txt2 := t_codigo($q$SELECT * FROM calcular_factores('{"8":"1","x":"2"}')$q$);
  IF v_txt2 <> '22023|MONTO_INVALIDO:x' THEN v_txt := v_txt || format(' [calcular x → %s]', v_txt2); END IF;
  v_txt2 := t_codigo($q$SELECT * FROM calcular_factores('{"8":"100","25":"500"}')$q$);
  IF v_txt2 <> '22023|FACTOR_FUERA_DE_RANGO:25' THEN v_txt := v_txt || format(' [calcular factor > 1 → %s]', v_txt2); END IF;
  RESET ROLE;
  -- SOLO_ANALISTA (adenda de D23): el auditor con una cabecera válida
  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  v_txt2 := t_codigo($q$SELECT ingresar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"T5A","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"1"}')$q$);
  IF v_txt2 <> '42501|SOLO_ANALISTA' THEN v_txt := v_txt || format(' [auditor → %s]', v_txt2); END IF;
  RESET ROLE;
  SELECT count(*) INTO n FROM instrumentos WHERE nemo IN ('T5A', $i$X'; DROP TABLE F;--$i$);
  r := r || CASE WHEN v_txt = '' AND n = 0
                 THEN 'OK    HU06-I5 30 entradas inválidas responden su código (cabecera, mercado, instrumento, montos, factor > 1 en las dos funciones, SOLO_ANALISTA y duplicada), nunca 22P02, 23502 ni 23505, y no crean instrumentos'
                 ELSE format('FALLA HU06-I5%s · instrumentos creados %s', v_txt, n) END;

  -- ---------- HU06-I6 · Adenda de D1 (D31 Z-3): montos 8 a 13 iguales a 1, mayor resto ---
  -- Con redondeo simple daban 0,16666667 × 6 = 1,00000002 y el trigger rechazaba la fila.
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  SELECT string_agg(columna || '=' || factor::numeric(18,8), ',' ORDER BY columna) FILTER (WHERE factor <> 0),
         sum(factor) FILTER (WHERE columna BETWEEN 8 AND 19)
    INTO m_txt, m_num
    FROM calcular_factores('{"8":"1","9":"1","10":"1","11":"1","12":"1","13":"1"}');
  m_sexto := ingresar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TSEXTO6","fecha_pago":"05-01-2025","descripcion":"PRUEBA HU06 I6"}',
                                 '{"8":"1","9":"1","10":"1","11":"1","12":"1","13":"1"}');
  RESET ROLE;
  SELECT string_agg(columna || '=' || factor::numeric(18,8), ',' ORDER BY columna) FILTER (WHERE factor <> 0), count(*)
    INTO m_txt2, m_n FROM factores WHERE calificacion_id = m_sexto;
  r := r || CASE WHEN m_txt = '8=0.16666667,9=0.16666667,10=0.16666667,11=0.16666667,12=0.16666666,13=0.16666666'
                      AND m_num = 1 AND m_txt2 = m_txt AND m_n = 30
                 THEN 'OK    HU06-I6 montos 8 a 13 iguales a 1: calcular_factores da 0,16666667 en la 8 a la 11 y 0,16666666 en la 12 y la 13 (suma exacta 1, mayor resto) e ingresar_por_montos graba la fila con esos factores'
                 ELSE format('FALLA HU06-I6 calcular %s (suma %s) · grabado %s (%s factores)', m_txt, m_num, m_txt2, m_n) END;

  -- =================================================================
  -- HU-07 · Ingreso directo de factores (D24) · HU07-J1 a HU07-J5
  -- =================================================================
  -- ---------- HU07-J1 · Escenario 1: factores 8 a 16 que suman 1,00000000 ---
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_id := ingresar_por_factores(
    '{"ejercicio":"2025","mercado":"AC","instrumento":"tfact1","fecha_pago":"02-01-2025","descripcion":"PRUEBA HU07 J1","corredor_id":999}',
    '{"8":"0.52277431","9":"0.17400052","11":"0.30322517"}');
  RESET ROLE;
  SELECT count(*), count(*) FILTER (WHERE monto IS NULL),
         max(factor) FILTER (WHERE columna = 8), max(factor) FILTER (WHERE columna = 9),
         max(factor) FILTER (WHERE columna = 10), max(factor) FILTER (WHERE columna = 11)
    INTO n, v_n2, f8, f9, f10, f11
    FROM factores WHERE calificacion_id = v_id;
  SELECT count(*) INTO v_num FROM calificaciones
   WHERE id = v_id AND origen = 'MANUAL' AND corredor_id = cx AND creado_por = MARIA::uuid AND instrumento = 'TFACT1'
     AND secuencia_evento > 10000;
  SELECT count(*) INTO f8_b FROM bitacora WHERE accion = 'INSERT' AND calificacion_id = v_id;
  r := r || CASE WHEN n = 30 AND v_n2 = 30 AND f8 = 0.52277431 AND f9 = 0.17400052 AND f10 = 0 AND f11 = 0.30322517
                      AND v_num = 1 AND f8_b = 1
                 THEN 'OK    HU07-J1 María graba factores que suman 1,00000000: Manual, Corredora X, creado por María, 30 filas con monto null y 1 INSERT en la bitácora'
                 ELSE format('FALLA HU07-J1 filas %s · monto null %s · F8 %s F9 %s F10 %s F11 %s · fila %s · bitácora %s', n, v_n2, f8, f9, f10, f11, v_num, f8_b) END;

  -- ---------- HU07-J2 · Escenario 2: suma 1,05000000 se rechaza; 0,90 se graba ---
  SELECT count(*) INTO v_n2 FROM calificaciones;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_txt := t_codigo($q$SELECT ingresar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"TSUMA105","fecha_pago":"02-01-2025","descripcion":"J2"}',
                                                  '{"8":"0.6","9":"0.2","11":"0.25"}')$q$);
  BEGIN
    PERFORM ingresar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"TSUMA105","fecha_pago":"02-01-2025","descripcion":"J2"}',
                                  '{"8":"0.6","9":"0.2","11":"0.25"}');
  EXCEPTION WHEN OTHERS THEN
    v_txt2 := SQLERRM;
  END;
  v_id2 := ingresar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"TSUMA090","fecha_pago":"02-01-2025","descripcion":"J2 0,90"}',
                                 '{"8":"0.5","16":"0.4","20":"1"}');
  RESET ROLE;
  SELECT count(*) INTO n FROM calificaciones;
  r := r || CASE WHEN v_txt = '22023|SUMA_FACTORES_EXCEDE:1' AND v_txt2 LIKE 'SUMA_FACTORES_EXCEDE:1.05000000:%'
                      AND n = v_n2 + 1 AND NOT EXISTS (SELECT 1 FROM instrumentos WHERE nemo = 'TSUMA105')
                      AND EXISTS (SELECT 1 FROM calificaciones WHERE id = v_id2 AND instrumento = 'TSUMA090')
                 THEN 'OK    HU07-J2 suma 1,05: SUMA_FACTORES_EXCEDE:1.05000000 sin filas ni instrumento; suma 0,90 (y F20 = 1, fuera de la suma) se graba'
                 ELSE format('FALLA HU07-J2 código %s · mensaje %s · filas %s→%s', v_txt, v_txt2, v_n2, n) END;

  -- ---------- HU07-J3 · validar_factores: cada entrada inválida con su código ---
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_txt := '';
  FOR v_b IN
    SELECT * FROM (VALUES
      ('{"7":"0.1"}',            '22023|FACTOR_INVALIDO:7'),
      ('{"38":"0.1"}',           '22023|FACTOR_INVALIDO:38'),
      ('{"08":"0.1"}',           '22023|FACTOR_INVALIDO:08'),
      ('{"x":"0.1"}',            '22023|FACTOR_INVALIDO:x'),
      ('{"8":"-0.1"}',           '22023|FACTOR_INVALIDO:8'),
      ('{"8":"1.00000001"}',     '22023|FACTOR_INVALIDO:8'),
      ('{"8":"2"}',              '22023|FACTOR_INVALIDO:8'),
      ('{"8":"0.123456789"}',    '22023|FACTOR_INVALIDO:8'),
      ('{"8":"0,5"}',            '22023|FACTOR_INVALIDO:8'),
      ('{"8":"abc"}',            '22023|FACTOR_INVALIDO:8'),
      ('{"8":""}',               '22023|FACTOR_INVALIDO:8'),
      ('{"8":true}',             '22023|FACTOR_INVALIDO:8'),
      ('{"8":null}',             '22023|FACTOR_INVALIDO:8'),
      ('[]',                     '22023|FACTOR_INVALIDO:factores'),
      ('{}',                     '22023|FACTORES_EN_CERO'),
      ('{"8":"0","9":0,"20":"0.00000000"}', '22023|FACTORES_EN_CERO'),
      ('{"8":"0.6","16":"0.40000001"}',     '22023|SUMA_FACTORES_EXCEDE:1'),
      ('{"8":0.5,"9":"0.5"}',    'sin_error'),
      ('{"8":"1","37":"1"}',     'sin_error'),
      ('{"8":"1.00000000"}',     'sin_error'),
      ('{"17":"0.3"}',           'sin_error')
    ) AS t(factores, esperado)
  LOOP
    v_txt2 := t_codigo(format('SELECT validar_factores(%L::jsonb)', v_b.factores));
    IF v_txt2 IS DISTINCT FROM v_b.esperado THEN
      v_txt := v_txt || format(' [%s → %s]', v_b.factores, v_txt2);
    END IF;
  END LOOP;
  -- Por la RPC, el mismo código y nunca 22P02, 23502, 23505 ni 23514
  v_txt2 := t_codigo($q$SELECT ingresar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"TJ3","fecha_pago":"02-01-2025","descripcion":"J3"}', '{"8":"1.5"}')$q$);
  IF v_txt2 <> '22023|FACTOR_INVALIDO:8' THEN v_txt := v_txt || format(' [RPC > 1 → %s]', v_txt2); END IF;
  v_txt2 := t_codigo($q$SELECT ingresar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"TJ3","fecha_pago":"02-01-2025","descripcion":"J3"}', '{"8":"0"}')$q$);
  IF v_txt2 <> '22023|FACTORES_EN_CERO' THEN v_txt := v_txt || format(' [RPC en cero → %s]', v_txt2); END IF;
  v_txt2 := t_codigo($q$SELECT ingresar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"TJ3","fecha_pago":"31-02-2025","descripcion":"J3"}', '{"8":"1"}')$q$);
  IF v_txt2 <> '22023|CABECERA_INCOMPLETA:fecha_pago' THEN v_txt := v_txt || format(' [RPC fecha → %s]', v_txt2); END IF;
  v_txt2 := t_codigo($q$SELECT ingresar_por_factores('{"ejercicio":"2025","mercado":"QQ","instrumento":"TJ3","fecha_pago":"02-01-2025","descripcion":"J3"}', '{"8":"1"}')$q$);
  IF v_txt2 <> '22023|CABECERA_INCOMPLETA:mercado' THEN v_txt := v_txt || format(' [RPC mercado inexistente → %s]', v_txt2); END IF;
  v_txt2 := t_codigo($q$SELECT ingresar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"TADP","fecha_pago":"10-09-2025","descripcion":"DUP F","secuencia_evento":"778"}', '{"8":"1"}')$q$);
  IF v_txt2 <> 'sin_error' THEN v_txt := v_txt || format(' [primera inscrita → %s]', v_txt2); END IF;
  v_txt2 := t_codigo($q$SELECT ingresar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"TADP","fecha_pago":"10-09-2025","descripcion":"DUP F","secuencia_evento":"778"}', '{"8":"1"}')$q$);
  IF v_txt2 <> '22023|CALIFICACION_DUPLICADA' THEN v_txt := v_txt || format(' [duplicada → %s]', v_txt2); END IF;
  RESET ROLE;
  SELECT count(*) INTO n FROM instrumentos WHERE nemo = 'TJ3';
  r := r || CASE WHEN v_txt = '' AND n = 0
                 THEN 'OK    HU07-J3 validar_factores: 21 entradas con su código (FACTOR_INVALIDO, FACTORES_EN_CERO, SUMA_FACTORES_EXCEDE) y la RPC sin 22P02, 23502, 23505 ni 23514, sin crear instrumentos'
                 ELSE format('FALLA HU07-J3%s · instrumentos creados %s', v_txt, n) END;

  -- ---------- HU07-J4 · Quién ingresa; corredora; mercado sin cálculo -------
  INSERT INTO mercados (codigo, nombre, declaracion, calculo_automatico) VALUES ('ZF', 'PRUEBA factores sin cálculo', 'DJ1949', false);
  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  v_txt := t_codigo($q$SELECT ingresar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"TJORGE7","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"1"}')$q$);
  RESET ROLE;
  PERFORM t_como(PAULA, 'aal2');
  SET LOCAL ROLE authenticated;
  v_txt2 := t_codigo($q$SELECT ingresar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"TPAULA7","fecha_pago":"02-01-2025","descripcion":"X"}', '{"8":"1"}')$q$);
  RESET ROLE;
  r := r || CASE WHEN v_txt = '42501|SOLO_ANALISTA' AND v_txt2 = '42501|SOLO_ANALISTA'
                 THEN 'OK    HU07-J4 Jorge (auditor) y Paula (administradora, aal2) reciben 42501 al ingresar factores'
                 ELSE format('FALLA HU07-J4 Jorge %s · Paula %s', v_txt, v_txt2) END;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_id2 := ingresar_por_factores(
    jsonb_build_object('ejercicio', '2025', 'mercado', 'AC', 'instrumento', 'TFALSO7', 'fecha_pago', '05-01-2025',
                       'descripcion', 'PRUEBA HU07 J4', 'corredor_id', cy, 'creado_por', JORGE, 'origen', 'SISTEMA'),
    '{"8":"1"}');
  v_id := ingresar_por_factores('{"ejercicio":"2025","mercado":"ZF","instrumento":"TZF7","fecha_pago":"02-01-2025","descripcion":"J4 sin cálculo"}', '{"8":"1"}');
  v_txt := t_codigo($q$SELECT ingresar_por_montos('{"ejercicio":"2025","mercado":"ZF","instrumento":"TZF7M","fecha_pago":"02-01-2025","descripcion":"J4 sin cálculo"}', '{"8":"1"}')$q$);
  RESET ROLE;
  SELECT count(*) INTO n FROM calificaciones WHERE id = v_id2 AND corredor_id = cx AND creado_por = MARIA::uuid AND origen = 'MANUAL';
  SELECT count(*) INTO v_n2 FROM calificaciones WHERE id = v_id AND mercado = 'ZF';
  r := r || CASE WHEN n = 1
                 THEN 'OK    HU07-J4 la cabecera con corredor_id de Y, creado_por de Jorge y origen SISTEMA queda como Corredora X, María y Manual'
                 ELSE 'FALLA HU07-J4 la cabecera falseó la corredora, el autor o el origen' END;
  r := r || CASE WHEN v_n2 = 1 AND v_txt = '22023|MERCADO_SIN_CALCULO'
                 THEN 'OK    HU07-J4 mercado sin cálculo automático: ingresar_por_factores lo acepta e ingresar_por_montos responde MERCADO_SIN_CALCULO'
                 ELSE format('FALLA HU07-J4 mercado sin cálculo: factores %s · montos %s', v_n2, v_txt) END;

  -- ---------- HU07-J5 · privado no se expone; permisos de las funciones -----
  SELECT concat_ws(' · ',
           CASE WHEN NOT has_schema_privilege('authenticated', 'privado', 'USAGE') THEN 'authenticated sin USAGE' END,
           CASE WHEN has_schema_privilege('anon', 'privado', 'USAGE') THEN 'anon con USAGE' END,
           CASE WHEN EXISTS (SELECT 1 FROM pg_namespace ns, aclexplode(ns.nspacl) a WHERE ns.nspname = 'privado' AND a.grantee = 0)
                THEN 'PUBLIC con privilegios en privado' END,
           (SELECT string_agg(p.oid::regprocedure::text || ' ' || x.problema, ', ')
              FROM pg_proc p
              CROSS JOIN LATERAL (SELECT concat_ws(' ',
                  CASE WHEN p.prosecdef THEN 'DEFINER' END,
                  CASE WHEN NOT coalesce(p.proconfig @> ARRAY['search_path=public'], false) THEN 'sin search_path=public' END,
                  CASE WHEN has_function_privilege('anon', p.oid, 'EXECUTE') THEN 'anon EXECUTE' END,
                  CASE WHEN NOT has_function_privilege('authenticated', p.oid, 'EXECUTE') THEN 'authenticated sin EXECUTE' END,
                  CASE WHEN EXISTS (SELECT 1 FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a WHERE a.grantee = 0)
                       THEN 'PUBLIC EXECUTE' END) AS problema) x
             WHERE p.oid IN ('privado.preparar_calificacion(jsonb,boolean)'::regprocedure,
                             'public.ingresar_por_montos(jsonb,jsonb)'::regprocedure,
                             'public.validar_factores(jsonb)'::regprocedure,
                             'public.ingresar_por_factores(jsonb,jsonb)'::regprocedure)
               AND x.problema <> ''))
    INTO v_txt;
  -- Adenda de D25, Z-1: ninguna función de privado es ejecutable por anon ni PUBLIC (no se cuentan)
  SELECT count(*) INTO n FROM pg_proc p
   WHERE p.pronamespace = 'privado'::regnamespace
     AND (has_function_privilege('anon', p.oid, 'EXECUTE')
          OR EXISTS (SELECT 1 FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a WHERE a.grantee = 0));
  r := r || CASE WHEN coalesce(v_txt, '') = '' AND n = 0
                 THEN 'OK    HU07-J5 privado: USAGE solo para authenticated; ninguna función de privado ejecutable por anon ni PUBLIC; preparar_calificacion y las tres RPC son INVOKER con search_path=public, EXECUTE solo para authenticated (la API no lo expone: J6)'
                 ELSE format('FALLA HU07-J5 %s · funciones de privado ejecutables por anon o PUBLIC %s', v_txt, n) END;

  -- =================================================================
  -- HU-08 · Modificar y eliminar (D25) · HU08-K1 a HU08-K5
  -- =================================================================
  -- ---------- HU08-K1 · Criterio 1: modificar por montos recalcula y fecha ---
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_id := ingresar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TK1","fecha_pago":"02-01-2025","descripcion":"PRUEBA HU08 K1"}',
                              '{"8":"100","9":"100"}');
  SELECT coalesce(modificado_en, creado_en)::text INTO v_ver FROM calificaciones WHERE id = v_id;
  SELECT modificado_en IS NULL INTO v_txt FROM calificaciones WHERE id = v_id;
  RESET ROLE;   -- la bitácora la lee el dueño (María no la ve)
  SELECT count(*) INTO v_n2 FROM bitacora WHERE calificacion_id = v_id;
  SET LOCAL ROLE authenticated;
  v_k := modificar_por_montos(v_id, jsonb_build_object('version', v_ver, 'descripcion', 'PRUEBA HU08 K1 modificada'),
                              '{"8":"100","9":"300"}');
  -- sin cambios: no escribe nada y devuelve el mismo id
  SELECT coalesce(modificado_en, creado_en)::text INTO v_ver FROM calificaciones WHERE id = v_id;
  RESET ROLE;
  SELECT count(*) INTO f8_b FROM bitacora WHERE calificacion_id = v_id;
  SET LOCAL ROLE authenticated;
  v_k2 := modificar_por_montos(v_id, jsonb_build_object('version', v_ver, 'descripcion', 'PRUEBA HU08 K1 modificada'),
                               '{"8":"100","9":"300"}');
  RESET ROLE;
  SELECT max(factor) FILTER (WHERE columna = 8), max(factor) FILTER (WHERE columna = 9), max(monto) FILTER (WHERE columna = 9)
    INTO f8, f9, f10 FROM factores WHERE calificacion_id = v_id;
  SELECT count(*) FILTER (WHERE valor_anterior ->> 'descripcion' = 'PRUEBA HU08 K1' AND valor_nuevo ->> 'descripcion' = 'PRUEBA HU08 K1 modificada'),
         count(*) FILTER (WHERE (valor_anterior ->> 'columna') = '8' AND (valor_anterior ->> 'factor')::numeric = 0.5 AND (valor_nuevo ->> 'factor')::numeric = 0.25
                                AND (valor_anterior ->> 'monto')::numeric = 100 AND (valor_nuevo ->> 'monto')::numeric = 100),
         count(*) FILTER (WHERE (valor_anterior ->> 'columna') = '9' AND (valor_anterior ->> 'monto')::numeric = 100 AND (valor_nuevo ->> 'monto')::numeric = 300
                                AND (valor_anterior ->> 'factor')::numeric = 0.5 AND (valor_nuevo ->> 'factor')::numeric = 0.75),
         count(*)
    INTO f11, v_num, n, v_sec1
    FROM bitacora WHERE calificacion_id = v_id AND accion = 'UPDATE' AND usuario_id = MARIA::uuid;
  r := r || CASE WHEN v_k = v_id AND v_k2 = v_id AND v_txt = 'true'
                      AND (SELECT modificado_en IS NOT NULL FROM calificaciones WHERE id = v_id)
                      AND f8 = 0.25 AND f9 = 0.75 AND f10 = 300
                      AND f11 = 1 AND v_num = 1 AND n = 1 AND v_sec1 = 3 AND f8_b = v_n2 + 3
                      AND (SELECT count(*) FROM bitacora WHERE calificacion_id = v_id) = f8_b
                 THEN 'OK    HU08-K1 María modifica por montos: F8 0,25 y F9 0,75 recalculados, modificado_en con fecha; bitácora con 3 UPDATE (descripción, columna 8 y columna 9, con valor anterior y nuevo), ninguno de los factores sin cambio; grabar sin cambios no escribe'
                 ELSE format('FALLA HU08-K1 id %s/%s · sin fecha antes %s · F8 %s F9 %s M9 %s · bitácora desc %s col8 %s col9 %s total %s · antes %s después %s',
                             v_k, v_k2, v_txt, f8, f9, f10, f11, v_num, n, v_sec1, v_n2, f8_b) END;

  -- ---------- HU08-K2 · Modificar por factores; suma 1,05 no cambia nada ---
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  SELECT coalesce(modificado_en, creado_en)::text INTO v_ver FROM calificaciones WHERE id = v_id;
  v_k := modificar_por_factores(v_id, jsonb_build_object('version', v_ver), '{"8":"0.4","9":"0.6","20":"1"}');
  SELECT coalesce(modificado_en, creado_en)::text INTO v_ver FROM calificaciones WHERE id = v_id;
  RESET ROLE;
  SELECT count(*) INTO v_n2 FROM bitacora WHERE calificacion_id = v_id;
  SET LOCAL ROLE authenticated;
  SELECT md5(string_agg(columna || '=' || coalesce(monto::text, 'null') || '/' || factor::text, ',' ORDER BY columna)) INTO v_md5
    FROM factores WHERE calificacion_id = v_id;
  v_txt := t_codigo(format($q$SELECT modificar_por_factores(%s, %L::jsonb, '{"8":"0.6","9":"0.2","11":"0.25"}')$q$,
                           v_id, jsonb_build_object('version', v_ver, 'descripcion', 'NO DEBE QUEDAR')));
  RESET ROLE;
  SELECT count(*) FILTER (WHERE monto IS NULL), max(factor) FILTER (WHERE columna = 8), max(factor) FILTER (WHERE columna = 9),
         max(factor) FILTER (WHERE columna = 20)
    INTO n, f8, f9, f10 FROM factores WHERE calificacion_id = v_id;
  r := r || CASE WHEN v_k = v_id AND n = 30 AND f8 = 0.4 AND f9 = 0.6 AND f10 = 1
                      AND v_txt = '22023|SUMA_FACTORES_EXCEDE:1'
                      AND (SELECT count(*) FROM bitacora WHERE calificacion_id = v_id) = v_n2
                      AND (SELECT md5(string_agg(columna || '=' || coalesce(monto::text, 'null') || '/' || factor::text, ',' ORDER BY columna))
                             FROM factores WHERE calificacion_id = v_id) = v_md5
                      AND (SELECT descripcion FROM calificaciones WHERE id = v_id) = 'PRUEBA HU08 K1 modificada'
                 THEN 'OK    HU08-K2 modificar por factores: 30 montos en null y F8 0,4, F9 0,6, F20 1; la suma 1,05 responde SUMA_FACTORES_EXCEDE y no cambia ni la fila ni la bitácora'
                 ELSE format('FALLA HU08-K2 id %s · montos null %s · F8 %s F9 %s F20 %s · suma 1,05 %s', v_k, n, f8, f9, f10, v_txt) END;

  -- ---------- HU08-K3 · Oficial (RF-08): se modifica el ajuste de Corredora X ---
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('TK3', 'AC', 'PRUEBA K3');
  PERFORM t_como(PAULA, 'aal2');
  INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
  VALUES (2025, 'AC', 'TK3', '2025-07-01', 138300, NULL, 'OFICIAL K3', 'SISTEMA', PAULA::uuid)
  RETURNING id INTO v_ofi;
  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT v_ofi, s.numero, CASE s.numero WHEN 8 THEN 40 WHEN 11 THEN 60 ELSE 0 END,
         CASE s.numero WHEN 8 THEN 0.4 WHEN 11 THEN 0.6 ELSE 0 END FROM columnas_sii s;
  SELECT coalesce(modificado_en, creado_en)::text INTO v_ver FROM calificaciones WHERE id = v_ofi;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_k := modificar_por_factores(v_ofi, jsonb_build_object('version', v_ver, 'descripcion', 'AJUSTE K3'), '{"8":"0.3","11":"0.7"}');
  -- Adenda de D25, H-1: con el ajuste ya creado, modificar la oficial no pisa el ajuste
  SELECT md5(string_agg(columna || '=' || coalesce(monto::text, 'null') || '/' || factor::text, ',' ORDER BY columna)) INTO v_md5
    FROM factores WHERE calificacion_id = v_k;
  v_txt := t_codigo(format($q$SELECT modificar_por_montos(%s, %L::jsonb, '{"8":"50","11":"50"}')$q$,
                           v_ofi, jsonb_build_object('version', v_ver, 'descripcion', 'NO DEBE QUEDAR')));
  v_txt2 := (SELECT md5(string_agg(columna || '=' || coalesce(monto::text, 'null') || '/' || factor::text, ',' ORDER BY columna))
               FROM factores WHERE calificacion_id = v_k);
  -- la segunda modificación se hace sobre el ajuste, con su propia versión
  SELECT coalesce(modificado_en, creado_en)::text INTO v_ver FROM calificaciones WHERE id = v_k;
  v_k2 := modificar_por_montos(v_k, jsonb_build_object('version', v_ver), '{"8":"50","11":"50"}');
  SELECT count(*), max(id) INTO n, v_id2 FROM v_calificaciones_vigentes WHERE instrumento = 'TK3';
  RESET ROLE;
  r := r || CASE WHEN v_txt = '22023|CALIFICACION_DESACTUALIZADA' AND v_txt2 = v_md5
                      AND (SELECT descripcion FROM calificaciones WHERE id = v_k) = 'AJUSTE K3'
                 THEN 'OK    HU08-K3 (H-1) con el ajuste ya creado, modificar la oficial responde CALIFICACION_DESACTUALIZADA y no escribe nada en el ajuste'
                 ELSE format('FALLA HU08-K3 (H-1) %s · ajuste cambiado %s', v_txt, v_txt2 IS DISTINCT FROM v_md5) END;
  -- Adenda de D25, H-2: la llave de la oficial ya la ocupa una calificación propia (no ajuste)
  -- HU-10 (D28 C-6): el ingreso manual ya no acepta la llave de una oficial, así
  -- que la fila propia se graba ANTES de que la Bolsa publique la oficial.
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('TK3D', 'AC', 'PRUEBA K3D');
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_ajuste2 := ingresar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"TK3D","fecha_pago":"02-07-2025","secuencia_evento":"138301","descripcion":"PROPIA K3D"}',
                                 '{"8":"1"}');
  RESET ROLE;
  PERFORM t_como(PAULA, 'aal2');
  INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
  VALUES (2025, 'AC', 'TK3D', '2025-07-02', 138301, NULL, 'OFICIAL K3D', 'SISTEMA', PAULA::uuid)
  RETURNING id INTO f8_b;
  INSERT INTO factores (calificacion_id, columna, factor)
  SELECT f8_b, s.numero, CASE s.numero WHEN 8 THEN 1 ELSE 0 END FROM columnas_sii s;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  SELECT coalesce(modificado_en, creado_en)::text INTO v_ver FROM calificaciones WHERE id = f8_b;
  v_txt := t_codigo(format($q$SELECT modificar_por_factores(%s, %L::jsonb, '{"8":"0.5"}')$q$, f8_b, jsonb_build_object('version', v_ver)));
  RESET ROLE;
  r := r || CASE WHEN v_txt = '22023|CALIFICACION_DUPLICADA'
                      AND NOT EXISTS (SELECT 1 FROM calificaciones WHERE calificacion_oficial_id = f8_b)
                      AND (SELECT max(factor) FROM factores WHERE calificacion_id = v_ajuste2 AND columna = 8) = 1
                 THEN 'OK    HU08-K3 (H-2) si la corredora ya tiene una calificación propia con la llave de la oficial, modificar la oficial responde CALIFICACION_DUPLICADA y no crea ni cambia nada'
                 ELSE format('FALLA HU08-K3 (H-2) %s', v_txt) END;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  RESET ROLE;
  PERFORM t_como(ANDRES);
  SET LOCAL ROLE authenticated;
  SELECT count(*), max(id), max(f08) INTO v_n2, v_sec1, v_num FROM v_calificaciones_vigentes WHERE instrumento = 'TK3';
  RESET ROLE;
  SELECT max(factor) FILTER (WHERE columna = 8), max(monto) FILTER (WHERE columna = 8) INTO f8, f9 FROM factores WHERE calificacion_id = v_ofi;
  SELECT max(factor) FILTER (WHERE columna = 8), max(factor) FILTER (WHERE columna = 11), max(monto) FILTER (WHERE columna = 11)
    INTO f10, f11, v_m11 FROM factores WHERE calificacion_id = v_k;
  r := r || CASE WHEN v_k <> v_ofi AND v_k2 = v_k AND n = 1 AND v_id2 = v_k
                      AND (SELECT count(*) FROM calificaciones WHERE calificacion_oficial_id = v_ofi) = 1
                      AND EXISTS (SELECT 1 FROM calificaciones WHERE id = v_k AND corredor_id = cx AND origen = 'MANUAL'
                                    AND calificacion_oficial_id = v_ofi AND descripcion = 'AJUSTE K3' AND creado_por = MARIA::uuid)
                      AND f8 = 0.4 AND f9 = 40 AND (SELECT descripcion FROM calificaciones WHERE id = v_ofi) = 'OFICIAL K3'
                      AND (SELECT modificado_en FROM calificaciones WHERE id = v_ofi) IS NULL
                      AND v_n2 = 1 AND v_sec1 = v_ofi AND v_num = 0.4
                      AND f10 = 0.5 AND f11 = 0.5 AND v_m11 = 50
                      AND (SELECT count(*) FROM bitacora WHERE calificacion_id = v_k AND accion = 'INSERT') = 1
                      AND (SELECT count(*) FROM bitacora WHERE calificacion_id = v_k AND accion = 'UPDATE') > 0
                      AND NOT EXISTS (SELECT 1 FROM bitacora WHERE calificacion_id = v_ofi AND accion = 'UPDATE')
                 THEN 'OK    HU08-K3 modificar la oficial crea el ajuste de Corredora X (Manual, enlazado, INSERT y luego UPDATE en la bitácora); la oficial queda intacta, Andrés sigue viendo la oficial y la segunda modificación (sobre el ajuste) actualiza el mismo ajuste'
                 ELSE format('FALLA HU08-K3 ajuste %s/%s · María ve %s (%s) · oficial F8 %s M8 %s · Andrés ve %s (%s, F8 %s) · ajuste F8 %s F11 %s M11 %s',
                             v_k, v_k2, n, v_id2, f8, f9, v_n2, v_sec1, v_num, f10, f11, v_m11) END;

  -- ---------- HU08-K4 · Quién y qué: roles, otra corredora, campos y versión ---
  SELECT coalesce(modificado_en, creado_en)::text INTO v_ver FROM calificaciones WHERE id = v_id;
  v_txt := '';
  FOR v_b IN SELECT * FROM (VALUES (JORGE, 'aal1', '42501|SOLO_ANALISTA'), (PAULA, 'aal2', 'P0002|CALIFICACION_NO_ENCONTRADA'),
                                   (ANDRES, 'aal1', 'P0002|CALIFICACION_NO_ENCONTRADA')) AS t(uid, aal, esperado) LOOP
    PERFORM t_como(v_b.uid, v_b.aal);
    SET LOCAL ROLE authenticated;
    v_txt2 := t_codigo(format($q$SELECT modificar_por_montos(%s, %L::jsonb, '{"8":"1"}')$q$, v_id, jsonb_build_object('version', v_ver)));
    IF v_txt2 IS DISTINCT FROM v_b.esperado THEN v_txt := v_txt || format(' [%s montos → %s]', v_b.uid, v_txt2); END IF;
    v_txt2 := t_codigo(format($q$SELECT modificar_por_factores(%s, %L::jsonb, '{"8":"1"}')$q$, v_id, jsonb_build_object('version', v_ver)));
    IF v_txt2 IS DISTINCT FROM v_b.esperado THEN v_txt := v_txt || format(' [%s factores → %s]', v_b.uid, v_txt2); END IF;
    v_txt2 := t_codigo(format($q$SELECT eliminar_calificacion(%s, %L)$q$, v_id, v_ver));
    IF v_txt2 IS DISTINCT FROM v_b.esperado THEN v_txt := v_txt || format(' [%s eliminar → %s]', v_b.uid, v_txt2); END IF;
    RESET ROLE;
  END LOOP;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  FOR v_b IN
    SELECT * FROM (VALUES
      (jsonb_build_object('version', v_ver, 'instrumento', 'TOTRO'),  '22023|CAMPO_NO_EDITABLE:instrumento'),
      (jsonb_build_object('version', v_ver, 'corredor_id', cy),       '22023|CAMPO_NO_EDITABLE:corredor_id'),
      (jsonb_build_object('version', v_ver, 'origen', 'SISTEMA'),     '22023|CAMPO_NO_EDITABLE:origen'),
      (jsonb_build_object('version', v_ver, 'fecha_pago', '03-01-2025'), '22023|CAMPO_NO_EDITABLE:fecha_pago'),
      (jsonb_build_object('version', '2000-01-01 00:00:00+00'),       '22023|CALIFICACION_DESACTUALIZADA'),
      (jsonb_build_object('descripcion', 'sin versión'),              '22023|CABECERA_INCOMPLETA:version'),
      (jsonb_build_object('version', 'ayer'),                         '22023|CABECERA_INCOMPLETA:version'),
      (jsonb_build_object('version', v_ver, 'descripcion', ''),       '22023|CABECERA_INCOMPLETA:descripcion'),
      (jsonb_build_object('version', v_ver, 'isfut', 'si'),           '22023|CABECERA_INCOMPLETA:isfut'),
      (jsonb_build_object('version', v_ver, 'factor_actualizacion', '-1'), '22023|CABECERA_INCOMPLETA:factor_actualizacion'),
      ('[]'::jsonb,                                                   '22023|CABECERA_INCOMPLETA:cambios')
    ) AS t(cambios, esperado)
  LOOP
    v_txt2 := t_codigo(format($q$SELECT modificar_por_factores(%s, %L::jsonb, '{"8":"0.4","9":"0.6","20":"1"}')$q$, v_id, v_b.cambios));
    IF v_txt2 IS DISTINCT FROM v_b.esperado THEN v_txt := v_txt || format(' [%s → %s]', v_b.cambios, v_txt2); END IF;
  END LOOP;
  v_txt2 := t_codigo(format($q$SELECT eliminar_calificacion(%s, '2000-01-01 00:00:00+00')$q$, v_id));
  IF v_txt2 <> '22023|CALIFICACION_DESACTUALIZADA' THEN v_txt := v_txt || format(' [eliminar versión antigua → %s]', v_txt2); END IF;
  v_txt2 := t_codigo($q$SELECT modificar_por_montos(-1, '{"version":"2025-01-01 00:00:00+00"}', '{"8":"1"}')$q$);
  IF v_txt2 <> 'P0002|CALIFICACION_NO_ENCONTRADA' THEN v_txt := v_txt || format(' [id inexistente → %s]', v_txt2); END IF;
  v_txt2 := t_codigo(format($q$SELECT modificar_por_montos(%s, %L::jsonb, '{"8":"0"}')$q$, v_id, jsonb_build_object('version', v_ver)));
  IF v_txt2 <> '22012|MONTOS_EN_CERO' THEN v_txt := v_txt || format(' [montos en cero → %s]', v_txt2); END IF;
  RESET ROLE;
  -- permisos de las funciones nuevas o redefinidas
  SELECT string_agg(p.oid::regprocedure::text || ' ' || x.problema, ', ') INTO v_txt2
    FROM pg_proc p
    CROSS JOIN LATERAL (SELECT concat_ws(' ',
        CASE WHEN p.prosecdef THEN 'DEFINER' END,
        CASE WHEN NOT coalesce(p.proconfig @> ARRAY['search_path=public'], false) THEN 'sin search_path=public' END,
        CASE WHEN has_function_privilege('anon', p.oid, 'EXECUTE') THEN 'anon EXECUTE' END,
        CASE WHEN NOT has_function_privilege('authenticated', p.oid, 'EXECUTE') THEN 'authenticated sin EXECUTE' END,
        CASE WHEN EXISTS (SELECT 1 FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a WHERE a.grantee = 0)
             THEN 'PUBLIC EXECUTE' END) AS problema) x
   WHERE (p.pronamespace = 'privado'::regnamespace
          OR p.oid IN ('public.ajustar_calificacion_oficial(bigint,jsonb,text)'::regprocedure,
                       'public.modificar_por_montos(bigint,jsonb,jsonb)'::regprocedure,
                       'public.modificar_por_factores(bigint,jsonb,jsonb)'::regprocedure,
                       'public.eliminar_calificacion(bigint,text)'::regprocedure))
     AND p.oid <> 'privado.vincular_propias(bigint)'::regprocedure   -- Z-2 de la adenda 2 de D29: su regla está en HU14-B
     AND x.problema <> '';
  r := r || CASE WHEN v_txt = '' AND v_txt2 IS NULL
                      AND (SELECT descripcion FROM calificaciones WHERE id = v_id) = 'PRUEBA HU08 K1 modificada'
                 THEN 'OK    HU08-K4 Jorge recibe 42501; Paula (administradora, D29 P-5) y Andrés reciben CALIFICACION_NO_ENCONTRADA al modificar o eliminar lo de María; instrumento, corredora, origen y fecha dan CAMPO_NO_EDITABLE; versión antigua, CALIFICACION_DESACTUALIZADA; las funciones son INVOKER con search_path=public y EXECUTE solo para authenticated'
                 ELSE format('FALLA HU08-K4%s · permisos %s', v_txt, v_txt2) END;

  -- ---------- HU08-K5 · Criterio 2: eliminar una propia; la oficial no; el ajuste sí ---
  SELECT count(*) INTO v_n2 FROM calificaciones;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  SELECT coalesce(modificado_en, creado_en)::text INTO v_ver FROM calificaciones WHERE id = v_id;
  PERFORM eliminar_calificacion(v_id, v_ver);
  SELECT coalesce(modificado_en, creado_en)::text INTO v_ver FROM calificaciones WHERE id = v_ofi;
  v_txt := t_codigo(format($q$SELECT eliminar_calificacion(%s, %L)$q$, v_ofi, v_ver));
  SELECT max(id) INTO v_id2 FROM v_calificaciones_vigentes WHERE instrumento = 'TK3';
  SELECT coalesce(modificado_en, creado_en)::text INTO v_ver FROM calificaciones WHERE id = v_k;
  PERFORM eliminar_calificacion(v_k, v_ver);
  SELECT count(*), max(id) INTO n, v_k2 FROM v_calificaciones_vigentes WHERE instrumento = 'TK3';
  RESET ROLE;
  SELECT count(*) INTO f8_b FROM calificaciones;
  r := r || CASE WHEN f8_b = v_n2 - 2
                      AND NOT EXISTS (SELECT 1 FROM calificaciones WHERE id IN (v_id, v_k))
                      AND NOT EXISTS (SELECT 1 FROM factores WHERE calificacion_id IN (v_id, v_k))
                      AND EXISTS (SELECT 1 FROM calificaciones WHERE id = v_ofi)
                      AND (SELECT count(*) FROM factores WHERE calificacion_id = v_ofi) = 30
                      AND (SELECT count(*) FROM bitacora WHERE calificacion_id = v_id AND accion = 'DELETE' AND usuario_id = MARIA::uuid
                             AND valor_anterior ->> 'instrumento' = 'TK1' AND valor_anterior ->> 'descripcion' = 'PRUEBA HU08 K1 modificada'
                             AND (valor_anterior -> 'factores' ->> '8')::numeric = 0.4 AND valor_nuevo IS NULL) = 1
                      AND v_txt = '42501|OFICIAL_NO_SE_ELIMINA'
                      AND v_id2 = v_k AND n = 1 AND v_k2 = v_ofi
                 THEN 'OK    HU08-K5 María elimina una propia: desaparecen solo esa fila y sus 30 factores, y la bitácora guarda el DELETE con la foto completa; la oficial responde OFICIAL_NO_SE_ELIMINA; al eliminar el ajuste, María vuelve a ver la oficial'
                 ELSE format('FALLA HU08-K5 filas %s→%s · oficial %s · antes ve %s · después ve %s (%s)', v_n2, f8_b, v_txt, v_id2, n, v_k2) END;

  -- =================================================================
  -- HU-10 · Copiar como base (D28) · HU10-C1 (a) a (e)
  -- Usa la oficial AIG real de la nube (31-03-2025, secuencia 134636), que
  -- toda analista ve por calif_select. Busca siempre por la llave completa o
  -- por id (Z-13 de D27). La fila propia de (c) es la que graba (e).
  -- =================================================================
  SELECT id INTO c_ofi FROM calificaciones
   WHERE ejercicio = 2025 AND mercado = 'AC' AND instrumento = 'AIG' AND fecha_pago = '2025-03-31'
     AND secuencia_evento = 134636 AND corredor_id IS NULL;
  SELECT md5(string_agg(columna || '=' || coalesce(factor::text, '-') || '/' || coalesce(monto::text, '-'), ',' ORDER BY columna))
    INTO c_md5 FROM factores WHERE calificacion_id = c_ofi;
  SELECT count(*) INTO c_n FROM calificaciones;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  -- (a) y (b) · la llave exacta de la oficial, por montos y por factores
  v_txt  := t_codigo($q$SELECT ingresar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"AIG","fecha_pago":"31-03-2025","descripcion":"COPIA AIG","secuencia_evento":"134636"}',
                                                  '{"8":"1000"}')$q$);
  v_txt2 := t_codigo($q$SELECT ingresar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"aig","fecha_pago":"31-03-2025","descripcion":"COPIA AIG","secuencia_evento":" 134636 "}',
                                                    '{"8":"0.6","11":"0.4"}')$q$);
  RESET ROLE;
  SELECT count(*) INTO n FROM calificaciones;
  r := r || CASE WHEN v_txt = '22023|CALIFICACION_OFICIAL_EXISTE' AND v_txt2 = '22023|CALIFICACION_OFICIAL_EXISTE' AND n = c_n
                 THEN 'OK    HU10-C1a/b la llave de la oficial AIG es rechazada con CALIFICACION_OFICIAL_EXISTE (22023) por montos y por factores (también en minúsculas y con espacios), sin filas nuevas'
                 ELSE format('FALLA HU10-C1a/b montos %s · factores %s · filas %s→%s', v_txt, v_txt2, c_n, n) END;
  BEGIN
    PERFORM t_como(MARIA);
    SET LOCAL ROLE authenticated;
    PERFORM ingresar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"AIG","fecha_pago":"31-03-2025","descripcion":"COPIA AIG","secuencia_evento":"134636"}',
                                  '{"8":"0.6","11":"0.4"}');
    RESET ROLE;
    r := r || 'FALLA HU10-C1a el mensaje de C-6 no se pudo leer: la llave de la oficial se grabó'::text;
  EXCEPTION WHEN OTHERS THEN
    RESET ROLE;
    r := r || CASE WHEN SQLERRM = 'CALIFICACION_OFICIAL_EXISTE: Ya existe una calificación oficial de la Bolsa con ese ejercicio, instrumento, fecha de pago y secuencia. Para ajustarla, selecciónala en la grilla y usa Modificar.'
                   THEN 'OK    HU10-C1a el mensaje es el de D28 C-6'
                   ELSE format('FALLA HU10-C1a mensaje: %s', SQLERRM) END;
  END;

  -- (e) · AIG con una secuencia nueva: fila propia, MANUAL y sin vínculo
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  c_id := ingresar_por_factores(
    '{"ejercicio":"2025","mercado":"AC","instrumento":"AIG","fecha_pago":"31-03-2025","descripcion":"DIVIDENDO US$ 0,4","secuencia_evento":"900010"}',
    '{"8":"0.6","11":"0.4"}');
  -- (c) · la llave de una calificación propia sigue respondiendo CALIFICACION_DUPLICADA
  v_txt := t_codigo($q$SELECT ingresar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"AIG","fecha_pago":"31-03-2025","descripcion":"OTRA","secuencia_evento":"900010"}',
                                                   '{"8":"1"}')$q$);
  -- (d) · un instrumento no inscrito, con la secuencia de la oficial, se graba con una secuencia nueva
  c_id2 := ingresar_por_factores(
    '{"ejercicio":"2025","mercado":"AC","instrumento":"TCOPIA10","fecha_pago":"31-03-2025","descripcion":"PRUEBA HU10 C1d","secuencia_evento":"134636"}',
    '{"8":"1"}');
  RESET ROLE;
  SELECT count(*) INTO n FROM calificaciones
   WHERE id = c_id AND ejercicio = 2025 AND mercado = 'AC' AND instrumento = 'AIG' AND fecha_pago = '2025-03-31'
     AND secuencia_evento = 900010 AND corredor_id = cx AND origen = 'MANUAL' AND calificacion_oficial_id IS NULL
     AND carga_id IS NULL AND creado_por = MARIA::uuid;
  SELECT md5(string_agg(columna || '=' || coalesce(factor::text, '-') || '/' || coalesce(monto::text, '-'), ',' ORDER BY columna))
    INTO c_md5b FROM factores WHERE calificacion_id = c_ofi;
  r := r || CASE WHEN c_ofi IS NOT NULL AND n = 1 AND c_md5b = c_md5
                 THEN 'OK    HU10-C1e AIG con la secuencia 900010 se graba: Corredora X, MANUAL, sin calificacion_oficial_id ni carga; los 30 factores de la oficial no cambian'
                 ELSE format('FALLA HU10-C1e oficial %s · fila %s · factores de la oficial %s', c_ofi, n, CASE WHEN c_md5b = c_md5 THEN 'iguales' ELSE 'cambiaron' END) END;
  r := r || CASE WHEN v_txt = '22023|CALIFICACION_DUPLICADA'
                 THEN 'OK    HU10-C1c la llave de una calificación propia sigue respondiendo CALIFICACION_DUPLICADA (la regla nueva va después)'
                 ELSE format('FALLA HU10-C1c %s', v_txt) END;
  SELECT secuencia_evento INTO c_sec FROM calificaciones WHERE id = c_id2 AND corredor_id = cx AND instrumento = 'TCOPIA10';
  r := r || CASE WHEN c_sec > 10000 AND c_sec <> 134636
                 THEN format('OK    HU10-C1d un instrumento no inscrito ignora la secuencia de la oficial y recibe una nueva (%s)', c_sec)
                 ELSE format('FALLA HU10-C1d secuencia %s', c_sec) END;

  -- =================================================================
  -- HU-14 · Publicar, corregir y retirar oficiales (D29 y adendas 1 y 2) · HU14-B (a) a (j)
  -- Instrumentos de prueba inscritos (TP14A, TP14B, TP14C) y el evento ficticio
  -- AIG 30-09-2025 900020 (P-8). Las 4 oficiales reales no se tocan.
  -- =================================================================
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('TP14A', 'AC', 'PRUEBA HU14 A'), ('TP14B', 'AC', 'PRUEBA HU14 B'),
                                                         ('TP14C', 'AC', 'PRUEBA HU14 C');
  INSERT INTO instrumentos (nemo, mercado, nombre, inscrito) VALUES ('TP14N', 'AC', 'PRUEBA HU14 NO INSCRITO', false);

  -- ---------- HU14-B (a) · Paula, con aal2, publica por montos y por factores ---
  PERFORM t_como(PAULA, 'aal2');
  SET LOCAL ROLE authenticated;
  p_json := publicar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"tp14a","fecha_pago":"01-08-2025","secuencia_evento":"900021","descripcion":"PRUEBA HU14 A"}',
                                '{"8":"100","11":"100"}');
  p_a := (p_json ->> 'id')::bigint;
  p_txt := p_json ->> 'vinculadas';
  p_json := publicar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"TP14B","fecha_pago":"02-08-2025","secuencia_evento":"900022","descripcion":"PRUEBA HU14 B"}',
                                  '{"8":"0.6","11":"0.4"}');
  p_b := (p_json ->> 'id')::bigint;
  RESET ROLE;
  SELECT count(*) INTO p_n FROM calificaciones
   WHERE id IN (p_a, p_b) AND corredor_id IS NULL AND origen = 'SISTEMA' AND creado_por = PAULA::uuid
     AND calificacion_oficial_id IS NULL AND carga_id IS NULL;
  SELECT max(factor) FILTER (WHERE calificacion_id = p_a AND columna = 8), max(monto) FILTER (WHERE calificacion_id = p_a AND columna = 11),
         max(factor) FILTER (WHERE calificacion_id = p_b AND columna = 8), max(factor) FILTER (WHERE calificacion_id = p_b AND columna = 11),
         count(*)
    INTO f8, f9, f10, f11, v_n2 FROM factores WHERE calificacion_id IN (p_a, p_b);
  r := r || CASE WHEN p_n = 2 AND p_txt = '0' AND (p_json ->> 'vinculadas') = '0'
                      AND f8 = 0.5 AND f9 = 100 AND f10 = 0.6 AND f11 = 0.4 AND v_n2 = 60
                      AND (SELECT count(*) FROM bitacora WHERE calificacion_id IN (p_a, p_b) AND accion = 'INSERT' AND usuario_id = PAULA::uuid) = 2
                 THEN 'OK    HU14-B (a) Paula con aal2 publica por montos (F8 0,5 calculado) y por factores (F8 0,6 y F11 0,4): SISTEMA, corredor_id nulo, creado_por Paula, 30 factores cada una, INSERT en la bitácora y vinculadas = 0'
                 ELSE format('FALLA HU14-B (a) filas %s · vinculadas %s/%s · A F8 %s M11 %s · B F8 %s F11 %s · factores %s', p_n, p_txt, p_json ->> 'vinculadas', f8, f9, f10, f11, v_n2) END;

  -- ---------- HU14-B (b) · Sin aal2, o como María o Jorge: 42501 ---
  SELECT count(*) INTO c_n FROM calificaciones;
  v_txt := '';
  FOR v_b IN SELECT * FROM (VALUES (PAULA, 'aal1'), (MARIA, 'aal1'), (JORGE, 'aal1'), (ANDRES, 'aal2')) AS t(uid, aal) LOOP
    PERFORM t_como(v_b.uid, v_b.aal);
    SET LOCAL ROLE authenticated;
    v_txt2 := t_codigo($q$SELECT publicar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TP14C","fecha_pago":"03-08-2025","secuencia_evento":"900023","descripcion":"NO"}', '{"8":"1"}')$q$);
    IF v_txt2 IS DISTINCT FROM '42501|SOLO_ADMIN' THEN v_txt := v_txt || format(' [%s/%s montos → %s]', v_b.uid, v_b.aal, v_txt2); END IF;
    v_txt2 := t_codigo($q$SELECT publicar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"TP14C","fecha_pago":"03-08-2025","secuencia_evento":"900023","descripcion":"NO"}', '{"8":"1"}')$q$);
    IF v_txt2 IS DISTINCT FROM '42501|SOLO_ADMIN' THEN v_txt := v_txt || format(' [%s/%s factores → %s]', v_b.uid, v_b.aal, v_txt2); END IF;
    v_txt2 := t_codigo(format('SELECT privado.vincular_propias(%s)', p_a));
    IF v_txt2 IS DISTINCT FROM '42501|SOLO_ADMIN' THEN v_txt := v_txt || format(' [%s/%s vincular → %s]', v_b.uid, v_b.aal, v_txt2); END IF;
    RESET ROLE;
  END LOOP;
  -- N-3 de la adenda 1: la administradora sin aal2 tampoco corrige ni retira (responde como no analista)
  SELECT coalesce(modificado_en, creado_en)::text INTO p_ver FROM calificaciones WHERE id = p_a;
  PERFORM t_como(PAULA, 'aal1');
  SET LOCAL ROLE authenticated;
  v_txt2 := t_codigo(format($q$SELECT modificar_por_factores(%s, %L::jsonb, '{"8":"1"}')$q$, p_a, jsonb_build_object('version', p_ver)));
  IF v_txt2 IS DISTINCT FROM '42501|SOLO_ANALISTA' THEN v_txt := v_txt || format(' [Paula aal1 corregir → %s]', v_txt2); END IF;
  v_txt2 := t_codigo(format($q$SELECT eliminar_calificacion(%s, %L)$q$, p_a, p_ver));
  IF v_txt2 IS DISTINCT FROM '42501|SOLO_ANALISTA' THEN v_txt := v_txt || format(' [Paula aal1 retirar → %s]', v_txt2); END IF;
  RESET ROLE;
  SELECT count(*) INTO n FROM calificaciones;
  r := r || CASE WHEN v_txt = '' AND n = c_n
                 THEN 'OK    HU14-B (b) Paula sin aal2, María, Jorge y Andrés reciben 42501 SOLO_ADMIN al publicar por montos o por factores y al llamar a vincular_propias; Paula sin aal2 recibe 42501 al corregir o retirar; no se graba nada'
                 ELSE format('FALLA HU14-B (b)%s · filas %s→%s', v_txt, c_n, n) END;

  -- ---------- HU14-B (c) y (j) · T2: María ajusta, Paula corrige y el ajuste no cambia ---
  SELECT coalesce(modificado_en, creado_en)::text INTO p_ver FROM calificaciones WHERE id = p_b;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  p_aj := modificar_por_factores(p_b, jsonb_build_object('version', p_ver, 'descripcion', 'AJUSTE HU14'), '{"8":"0.5","11":"0.5"}');
  RESET ROLE;
  SELECT md5(string_agg(columna || '=' || coalesce(monto::text, 'null') || '/' || factor::text, ',' ORDER BY columna)) INTO p_md5
    FROM factores WHERE calificacion_id = p_aj;
  SELECT coalesce(modificado_en, creado_en)::text || '|' || descripcion INTO p_md5b FROM calificaciones WHERE id = p_aj;
  SELECT count(*) INTO c_n FROM calificaciones;
  PERFORM t_como(PAULA, 'aal2');
  SET LOCAL ROLE authenticated;
  -- versión antigua: CALIFICACION_DESACTUALIZADA, también para la administradora
  v_txt := t_codigo(format($q$SELECT modificar_por_factores(%s, '{"version":"2000-01-01 00:00:00+00"}', '{"8":"0.7","11":"0.3"}')$q$, p_b));
  p_c := modificar_por_factores(p_b, jsonb_build_object('version', p_ver, 'descripcion', 'PRUEBA HU14 B CORREGIDA'), '{"8":"0.7","11":"0.3"}');
  SELECT coalesce(modificado_en, creado_en)::text INTO p_ver FROM calificaciones WHERE id = p_b;
  p_m := modificar_por_montos(p_b, jsonb_build_object('version', p_ver), '{"8":"70","11":"30"}');
  RESET ROLE;
  SELECT max(factor) FILTER (WHERE columna = 8), max(factor) FILTER (WHERE columna = 11), max(monto) FILTER (WHERE columna = 8)
    INTO f8, f11, f9 FROM factores WHERE calificacion_id = p_b;
  SELECT count(*) INTO n FROM calificaciones;
  r := r || CASE WHEN p_aj <> p_b AND p_c = p_b AND p_m = p_b AND n = c_n AND v_txt = '22023|CALIFICACION_DESACTUALIZADA'
                      AND EXISTS (SELECT 1 FROM calificaciones WHERE id = p_aj AND corredor_id = cx AND calificacion_oficial_id = p_b AND origen = 'MANUAL')
                      AND (SELECT descripcion FROM calificaciones WHERE id = p_b) = 'PRUEBA HU14 B CORREGIDA'
                      AND f8 = 0.7 AND f11 = 0.3 AND f9 = 70
                      AND (SELECT md5(string_agg(columna || '=' || coalesce(monto::text, 'null') || '/' || factor::text, ',' ORDER BY columna))
                             FROM factores WHERE calificacion_id = p_aj) = p_md5
                      AND (SELECT coalesce(modificado_en, creado_en)::text || '|' || descripcion FROM calificaciones WHERE id = p_aj) = p_md5b
                      AND (SELECT count(*) FROM bitacora WHERE calificacion_id = p_b AND accion = 'UPDATE' AND usuario_id = PAULA::uuid) > 0
                      AND NOT EXISTS (SELECT 1 FROM bitacora WHERE calificacion_id = p_aj AND usuario_id = PAULA::uuid)
                 THEN 'OK    HU14-B (c) T2: el ajuste de María (j: Manual, enlazado) queda idéntico (30 factores y versión) cuando Paula corrige la oficial por factores y por montos en la misma fila (F8 0,7, F11 0,3); la versión antigua da CALIFICACION_DESACTUALIZADA; bitácora con el UPDATE de Paula'
                 ELSE format('FALLA HU14-B (c) ajuste %s · corrige %s/%s · filas %s→%s · versión antigua %s · F8 %s F11 %s M8 %s', p_aj, p_c, p_m, c_n, n, v_txt, f8, f11, f9) END;

  -- ---------- HU14-B (d) · P-4: la fila propia de María con la misma llave queda vinculada ---
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  p_d := ingresar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"AIG","fecha_pago":"30-09-2025","secuencia_evento":"900020","descripcion":"PRUEBA HU14 PROPIA"}',
                               '{"8":"0.5","11":"0.5"}');
  RESET ROLE;
  SELECT md5(string_agg(columna || '=' || coalesce(monto::text, 'null') || '/' || factor::text, ',' ORDER BY columna)) INTO p_md5
    FROM factores WHERE calificacion_id = p_d;
  PERFORM t_como(PAULA, 'aal2');
  SET LOCAL ROLE authenticated;
  p_json := publicar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"AIG","fecha_pago":"30-09-2025","secuencia_evento":"900020","descripcion":"PRUEBA HU14 OFICIAL"}',
                                  '{"8":"0.6","11":"0.4"}');
  p_c := (p_json ->> 'id')::bigint;
  RESET ROLE;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  SELECT count(*), max(id) INTO n, v_id2 FROM v_calificaciones_vigentes
   WHERE ejercicio = 2025 AND mercado = 'AC' AND instrumento = 'AIG' AND fecha_pago_orden = '2025-09-30' AND secuencia_evento = 900020;
  RESET ROLE;
  PERFORM t_como(ANDRES);
  SET LOCAL ROLE authenticated;
  SELECT count(*), max(id) INTO v_n2, p_n FROM v_calificaciones_vigentes
   WHERE ejercicio = 2025 AND mercado = 'AC' AND instrumento = 'AIG' AND fecha_pago_orden = '2025-09-30' AND secuencia_evento = 900020;
  RESET ROLE;
  r := r || CASE WHEN (p_json ->> 'vinculadas') = '1'
                      AND EXISTS (SELECT 1 FROM calificaciones WHERE id = p_d AND corredor_id = cx AND calificacion_oficial_id = p_c
                                    AND origen = 'MANUAL' AND descripcion = 'PRUEBA HU14 PROPIA' AND creado_por = MARIA::uuid)
                      AND (SELECT md5(string_agg(columna || '=' || coalesce(monto::text, 'null') || '/' || factor::text, ',' ORDER BY columna))
                             FROM factores WHERE calificacion_id = p_d) = p_md5
                      AND (SELECT count(*) FROM bitacora WHERE calificacion_id = p_d AND accion = 'UPDATE' AND usuario_id = PAULA::uuid
                             AND valor_anterior -> 'calificacion_oficial_id' = 'null'::jsonb
                             AND (valor_nuevo ->> 'calificacion_oficial_id')::bigint = p_c) = 1
                      AND n = 1 AND v_id2 = p_d AND v_n2 = 1 AND p_n = p_c
                 THEN 'OK    HU14-B (d) P-4: Paula publica AIG 30-09-2025 900020 y la fila de María queda vinculada (vinculadas = 1, datos y factores iguales, UPDATE de Paula en la bitácora); María ve una sola fila (su ajuste) y Andrés ve la oficial'
                 ELSE format('FALLA HU14-B (d) %s · María ve %s (%s, propia %s) · Andrés ve %s (%s, oficial %s)', p_json, n, v_id2, p_d, v_n2, p_n, p_c) END;

  -- ---------- HU14-B (e) · Retirar: sin ajustes funciona; con ajustes, OFICIAL_CON_AJUSTES ---
  SELECT coalesce(modificado_en, creado_en)::text INTO p_ver FROM calificaciones WHERE id = p_a;
  PERFORM t_como(PAULA, 'aal2');
  SET LOCAL ROLE authenticated;
  v_txt := t_codigo(format($q$SELECT eliminar_calificacion(%s, '2000-01-01 00:00:00+00')$q$, p_a));
  PERFORM eliminar_calificacion(p_a, p_ver);
  SELECT coalesce(modificado_en, creado_en)::text INTO p_ver FROM calificaciones WHERE id = p_c;
  v_txt2 := t_codigo(format($q$SELECT eliminar_calificacion(%s, %L)$q$, p_c, p_ver));
  RESET ROLE;
  BEGIN
    PERFORM t_como(PAULA, 'aal2');
    SET LOCAL ROLE authenticated;
    PERFORM eliminar_calificacion(p_c, p_ver);
    RESET ROLE;
    p_txt := 'se retiró';
  EXCEPTION WHEN OTHERS THEN
    RESET ROLE;
    p_txt := SQLSTATE || '|' || SQLERRM;
  END;
  r := r || CASE WHEN v_txt = '22023|CALIFICACION_DESACTUALIZADA'
                      AND NOT EXISTS (SELECT 1 FROM calificaciones WHERE id = p_a)
                      AND NOT EXISTS (SELECT 1 FROM factores WHERE calificacion_id = p_a)
                      AND (SELECT count(*) FROM bitacora WHERE calificacion_id = p_a AND accion = 'DELETE' AND usuario_id = PAULA::uuid) = 1
                      AND v_txt2 = '23503|OFICIAL_CON_AJUSTES'
                      AND p_txt = '23503|OFICIAL_CON_AJUSTES: No se puede retirar: hay corredoras que la ajustaron.'
                      AND EXISTS (SELECT 1 FROM calificaciones WHERE id = p_c)
                      AND (SELECT count(*) FROM factores WHERE calificacion_id = p_c) = 30
                      AND NOT EXISTS (SELECT 1 FROM bitacora WHERE calificacion_id = p_c AND accion = 'DELETE')
                 THEN 'OK    HU14-B (e) Paula retira una oficial sin ajustes (fila y factores fuera, DELETE en la bitácora; versión antigua da CALIFICACION_DESACTUALIZADA); con ajustes responde OFICIAL_CON_AJUSTES (23503) con el mensaje de P-6 y no borra nada'
                 ELSE format('FALLA HU14-B (e) versión antigua %s · con ajustes %s · mensaje %s', v_txt, v_txt2, p_txt) END;

  -- ---------- HU14-B (f) · No inscrito o inexistente: INSTRUMENTO_NO_INSCRITO; llave repetida: CALIFICACION_DUPLICADA ---
  SELECT count(*) INTO c_n FROM calificaciones;
  PERFORM t_como(PAULA, 'aal2');
  SET LOCAL ROLE authenticated;
  v_txt := t_codigo($q$SELECT publicar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"TP14N","fecha_pago":"04-08-2025","secuencia_evento":"900024","descripcion":"NO"}', '{"8":"1"}')$q$)
        || ' ' || t_codigo($q$SELECT publicar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TP14X","fecha_pago":"04-08-2025","secuencia_evento":"900024","descripcion":"NO"}', '{"8":"1"}')$q$);
  v_txt2 := t_codigo($q$SELECT publicar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"tp14b","fecha_pago":"02-08-2025","secuencia_evento":" 900022 ","descripcion":"OTRA"}', '{"8":"1"}')$q$)
         || ' ' || t_codigo($q$SELECT publicar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TP14B","fecha_pago":"02-08-2025","secuencia_evento":"900022","descripcion":"OTRA"}', '{"8":"1"}')$q$);
  RESET ROLE;
  SELECT count(*) INTO n FROM calificaciones;
  r := r || CASE WHEN v_txt = '22023|INSTRUMENTO_NO_INSCRITO 22023|INSTRUMENTO_NO_INSCRITO'
                      AND v_txt2 = '22023|CALIFICACION_DUPLICADA 22023|CALIFICACION_DUPLICADA'
                      AND n = c_n AND NOT EXISTS (SELECT 1 FROM instrumentos WHERE nemo = 'TP14X')
                 THEN 'OK    HU14-B (f) un instrumento no inscrito o inexistente responde INSTRUMENTO_NO_INSCRITO (sin crearlo) y la llave de otra oficial responde CALIFICACION_DUPLICADA, por montos y por factores, sin filas nuevas'
                 ELSE format('FALLA HU14-B (f) no inscrito %s · duplicada %s · filas %s→%s', v_txt, v_txt2, c_n, n) END;

  -- ---------- HU14-B (h) · Paula no corrige ni retira una fila de corredora ---
  SELECT coalesce(modificado_en, creado_en)::text INTO p_ver FROM calificaciones WHERE id = c_id;
  SELECT md5(string_agg(columna || '=' || coalesce(monto::text, 'null') || '/' || factor::text, ',' ORDER BY columna)) INTO p_md5
    FROM factores WHERE calificacion_id = c_id;
  PERFORM t_como(PAULA, 'aal2');
  SET LOCAL ROLE authenticated;
  v_txt := t_codigo(format($q$SELECT modificar_por_factores(%s, %L::jsonb, '{"8":"1"}')$q$, c_id, jsonb_build_object('version', p_ver, 'descripcion', 'NO DEBE QUEDAR')))
        || ' ' || t_codigo(format($q$SELECT modificar_por_montos(%s, %L::jsonb, '{"8":"1"}')$q$, c_id, jsonb_build_object('version', p_ver)))
        || ' ' || t_codigo(format($q$SELECT eliminar_calificacion(%s, %L)$q$, c_id, p_ver))
        || ' ' || t_codigo(format($q$SELECT eliminar_calificacion(%s, %L)$q$, p_aj, p_ver));
  RESET ROLE;
  r := r || CASE WHEN v_txt = 'P0002|CALIFICACION_NO_ENCONTRADA P0002|CALIFICACION_NO_ENCONTRADA P0002|CALIFICACION_NO_ENCONTRADA P0002|CALIFICACION_NO_ENCONTRADA'
                      AND (SELECT coalesce(modificado_en, creado_en)::text FROM calificaciones WHERE id = c_id) = p_ver
                      AND (SELECT descripcion FROM calificaciones WHERE id = c_id) = 'DIVIDENDO US$ 0,4'
                      AND (SELECT md5(string_agg(columna || '=' || coalesce(monto::text, 'null') || '/' || factor::text, ',' ORDER BY columna))
                             FROM factores WHERE calificacion_id = c_id) = p_md5
                      AND EXISTS (SELECT 1 FROM calificaciones WHERE id = p_aj)
                 THEN 'OK    HU14-B (h) Paula recibe CALIFICACION_NO_ENCONTRADA al corregir (montos y factores) o retirar una fila de corredora o un ajuste, y la fila no cambia'
                 ELSE format('FALLA HU14-B (h) %s', v_txt) END;

  -- ---------- HU14-B (i) · Otra falla de FK al retirar no se convierte en OFICIAL_CON_AJUSTES ---
  -- Tabla temporal con una FK RESTRICT distinta hacia la oficial TP14B (se borra en seguida).
  CREATE TABLE public.t_p14_referencia (id int PRIMARY KEY, calificacion_id bigint NOT NULL REFERENCES calificaciones (id) ON DELETE RESTRICT);
  ALTER TABLE public.t_p14_referencia ENABLE ROW LEVEL SECURITY;
  INSERT INTO public.t_p14_referencia VALUES (1, p_b);
  -- TP14B tiene el ajuste de María; se quita para que solo quede la FK de prueba
  DELETE FROM calificaciones WHERE id = p_aj;
  SELECT coalesce(modificado_en, creado_en)::text INTO p_ver FROM calificaciones WHERE id = p_b;
  PERFORM t_como(PAULA, 'aal2');
  SET LOCAL ROLE authenticated;
  v_txt := t_codigo(format($q$SELECT eliminar_calificacion(%s, %L)$q$, p_b, p_ver));
  RESET ROLE;
  DROP TABLE public.t_p14_referencia;
  r := r || CASE WHEN v_txt LIKE '23503|%t_p14_referencia%' AND v_txt NOT LIKE '%OFICIAL_CON_AJUSTES%'
                      AND EXISTS (SELECT 1 FROM calificaciones WHERE id = p_b)
                      AND NOT EXISTS (SELECT 1 FROM bitacora WHERE calificacion_id = p_b AND accion = 'DELETE')
                 THEN 'OK    HU14-B (i) una violación de otra FK al retirar se vuelve a lanzar tal cual (23503 con el nombre de su restricción), no como OFICIAL_CON_AJUSTES, y no borra nada'
                 ELSE format('FALLA HU14-B (i) %s', v_txt) END;

  -- ---------- HU14-B · Permisos (Z-2 de la adenda 2): vincular_propias y publicar_* ---
  SELECT string_agg(p.oid::regprocedure::text || ' ' || x.problema, ', ') INTO v_txt
    FROM pg_proc p
    CROSS JOIN LATERAL (SELECT concat_ws(' ',
        CASE WHEN p.oid = 'privado.vincular_propias(bigint)'::regprocedure THEN
          concat_ws(' ', CASE WHEN NOT p.prosecdef THEN 'no es DEFINER' END,
                         CASE WHEN NOT coalesce(p.proconfig @> ARRAY['search_path=""'], false) THEN 'sin search_path vacío' END)
        ELSE
          concat_ws(' ', CASE WHEN p.prosecdef THEN 'DEFINER' END,
                         CASE WHEN NOT coalesce(p.proconfig @> ARRAY['search_path=public'], false) THEN 'sin search_path=public' END)
        END,
        CASE WHEN p.pronargdefaults > 0 THEN 'con DEFAULT' END,
        CASE WHEN has_function_privilege('anon', p.oid, 'EXECUTE') THEN 'anon EXECUTE' END,
        CASE WHEN NOT has_function_privilege('authenticated', p.oid, 'EXECUTE') THEN 'authenticated sin EXECUTE' END,
        CASE WHEN EXISTS (SELECT 1 FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a WHERE a.grantee = 0)
             THEN 'PUBLIC EXECUTE' END) AS problema) x
   WHERE p.oid IN ('privado.vincular_propias(bigint)'::regprocedure,
                   'privado.preparar_calificacion(jsonb,boolean,boolean)'::regprocedure,
                   'privado.preparar_calificacion(jsonb,boolean)'::regprocedure,
                   'public.publicar_por_montos(jsonb,jsonb)'::regprocedure,
                   'public.publicar_por_factores(jsonb,jsonb)'::regprocedure)
     AND x.problema <> '';
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_txt2
    FROM pg_proc p WHERE p.pronamespace = 'privado'::regnamespace AND p.prosecdef;
  r := r || CASE WHEN v_txt IS NULL AND v_txt2 = 'privado.vincular_propias(bigint)'
                 THEN 'OK    HU14-B permisos: vincular_propias es DEFINER con search_path vacío y la única DEFINER de privado; publicar_* y preparar_calificacion (2 y 3 parámetros, sin DEFAULT) son INVOKER con search_path=public; ninguna tiene EXECUTE para anon ni PUBLIC y todas lo tienen para authenticated'
                 ELSE format('FALLA HU14-B permisos %s · DEFINER en privado: %s', v_txt, v_txt2) END;

  -- =================================================================
  -- HU-09 · Ver el origen (D26) · HU09-N1
  -- =================================================================
  -- ---------- HU09-N1 · Origen ARCHIVO, ajuste y oficial en v_calificaciones_vigentes (la vista de la grilla) ---
  -- Adenda de D26, Z-1: la grilla lee v_calificaciones_vigentes, que ya expone es_ajuste_local.
  -- Una fila ARCHIVO de María con su carga (O-5: la carga por CSV llega con la HU-11).
  PERFORM t_como(MARIA);
  INSERT INTO cargas_masivas (tipo, nombre_archivo, ruta_storage, filas_total, estado, usuario_id, corredor_id)
  VALUES ('FACTOR', 'prueba_hu09_n1.csv', cx || '/prueba_hu09_n1.csv', 1, 'GRABADA', MARIA::uuid, cx)
  RETURNING id INTO v_id2;
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('TN1', 'AC', 'PRUEBA HU09 N1');
  INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, carga_id, creado_por)
  VALUES (2025, 'AC', 'TN1', '2025-07-15', 139500, cx, 'PRUEBA HU09 N1', 'ARCHIVO', v_id2, MARIA::uuid)
  RETURNING id INTO v_id;
  INSERT INTO factores (calificacion_id, columna, factor)
  SELECT v_id, s.numero, CASE s.numero WHEN 8 THEN 1 ELSE 0 END FROM columnas_sii s;
  SELECT id INTO v_ofi FROM calificaciones WHERE instrumento = 'TADP' AND corredor_id IS NULL;
  SET LOCAL ROLE authenticated;
  -- antes del ajuste, María ve la oficial ADP como Sistema
  SELECT string_agg(format('%s:%s', v.origen, v.es_ajuste_local), ',') INTO v_txt2
    FROM v_calificaciones_vigentes v WHERE v.id = v_ofi;
  v_k := ajustar_calificacion_oficial(v_ofi, '{"8": 1}'::jsonb);   -- el ajuste de Corredora X sobre la oficial ADP
  SELECT string_agg(format('%s:%s:%s', CASE v.id WHEN v_id THEN 'archivo' WHEN v_k THEN 'ajuste' ELSE 'oficial' END,
                           v.origen, v.es_ajuste_local), ',' ORDER BY v.id)
    INTO v_txt
    FROM v_calificaciones_vigentes v WHERE v.id IN (v_id, v_k, v_ofi);
  -- limpieza: María elimina su ajuste y la oficial ADP vuelve a verse
  SELECT coalesce(modificado_en, creado_en)::text INTO v_ver FROM calificaciones WHERE id = v_k;
  PERFORM eliminar_calificacion(v_k, v_ver);
  SELECT count(*) INTO n FROM v_calificaciones_vigentes v WHERE v.id = v_ofi AND v.origen = 'SISTEMA' AND NOT v.es_ajuste_local;
  RESET ROLE;
  r := r || CASE WHEN v_txt2 = 'SISTEMA:f'
                      AND v_txt = (SELECT string_agg(x, ',' ORDER BY i)
                                     FROM (VALUES (v_id, 'archivo:ARCHIVO:f'), (v_k, 'ajuste:MANUAL:t')) t(i, x))
                      AND n = 1
                 THEN 'OK    HU09-N1 v_calificaciones_vigentes: la fila de una carga sale ARCHIVO sin ajuste, el ajuste de María MANUAL con es_ajuste_local verdadero (reemplaza a la oficial) y la oficial SISTEMA sin ajuste, antes del ajuste y después de eliminarlo'
                 ELSE format('FALLA HU09-N1 oficial antes %s · con el ajuste %s · oficial después %s', v_txt2, v_txt, n) END;

  -- =================================================================
  -- HU-11 · Carga masiva de factores por CSV (D27 y adenda) · HU11-Q1 a Q4
  -- =================================================================
  -- Datos: un instrumento nuevo, una propia de María (con montos), dos oficiales
  -- iguales salvo la llave (isfut y factor de actualización para la paridad) y
  -- el archivo en Storage, todo dentro de esta transacción.
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES
    ('TQ1N', 'AC', 'PRUEBA Q1 N'), ('TQ1P', 'AC', 'PRUEBA Q1 P'), ('TQ1O', 'AC', 'PRUEBA Q1 O'), ('TQ1Q', 'AC', 'PRUEBA Q1 Q'),
    ('TQ4', 'AC', 'PRUEBA Q4');
  -- Z-8 (adenda 2 de D27): un instrumento no inscrito ya registrado; la llave sale entera del archivo
  INSERT INTO instrumentos (nemo, mercado, nombre, inscrito) VALUES ('TQ1X', 'AC', 'PRUEBA Q1 X NO INSCRITO', false);
  PERFORM t_como(PAULA, 'aal2');
  INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, isfut,
                              factor_actualizacion, origen, creado_por)
  VALUES (2025, 'AC', 'TQ1O', '2025-07-01', 141002, NULL, 'OFICIAL Q1', true, 1.5, 'SISTEMA', PAULA::uuid),
         (2025, 'AC', 'TQ1Q', '2025-07-01', 141003, NULL, 'OFICIAL Q1', true, 1.5, 'SISTEMA', PAULA::uuid);
  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT c.id, s.numero, CASE s.numero WHEN 8 THEN 40 WHEN 11 THEN 60 ELSE 0 END, CASE s.numero WHEN 8 THEN 0.4 WHEN 11 THEN 0.6 ELSE 0 END
    FROM calificaciones c CROSS JOIN columnas_sii s WHERE c.instrumento IN ('TQ1O', 'TQ1Q') AND c.corredor_id IS NULL;
  SELECT id INTO v_ofi FROM calificaciones WHERE instrumento = 'TQ1O' AND corredor_id IS NULL;
  SELECT id INTO v_id2 FROM calificaciones WHERE instrumento = 'TQ1Q' AND corredor_id IS NULL;
  v_ruta := cx || '/2026-12-01_q1aaaaaa_prueba_q1.csv';
  INSERT INTO storage.objects (bucket_id, name, owner_id) VALUES ('cargas-csv', v_ruta, MARIA);
  INSERT INTO storage.objects (bucket_id, name, owner_id) VALUES ('cargas-csv', cy || '/2026-12-01_q3bbbbbb_de_y.csv', ANDRES);
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_id := ingresar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TQ1P","fecha_pago":"02-01-2025","secuencia_evento":"141001","descripcion":"PROPIA Q1"}',
                              '{"8":"100","9":"100"}');
  RESET ROLE;

  -- ---------- HU11-Q1 · Escenario 1 + P5: nueva, propia por llave y oficial → ajuste ---
  v_filas := '[{"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TQ1N","fec_pago":"03-01-2025","sec_eve":"141000","descripcion":"NUEVA Q1","factores":{"8":"0.5","11":"0.5"}},
               {"fila":"3","ejercicio":"2025","mercado":"AC","nemo":"tq1p","fec_pago":"02-01-2025","sec_eve":"141001","descripcion":"PROPIA Q1 POR ARCHIVO","factores":{"8":"0.3","9":"0.7"}},
               {"fila":"4","ejercicio":"2025","mercado":"AC","nemo":"TQ1O","fec_pago":"01-07-2025","sec_eve":"141002","descripcion":"AJUSTE Q1 POR ARCHIVO","factores":{"8":"0.25","11":"0.75"}},
               {"fila":"5","ejercicio":"2025","mercado":"AC","nemo":"TQ1X","fec_pago":"03-01-2025","sec_eve":"141004","descripcion":"NO INSCRITO Q1","factores":{"8":"1"}}]';
  SELECT count(*) INTO f8_b FROM bitacora WHERE calificacion_id = v_id;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_q := grabar_carga_factores('prueba_q1.csv', v_ruta, v_filas);
  RESET ROLE;
  SELECT id INTO v_k FROM calificaciones WHERE instrumento = 'TQ1N' AND corredor_id = cx;
  SELECT id INTO v_k2 FROM calificaciones WHERE calificacion_oficial_id = v_ofi AND corredor_id = cx;
  v_txt := concat_ws(' · ',
    CASE WHEN (v_q ->> 'insertadas')::int <> 3 OR (v_q ->> 'actualizadas')::int <> 1 THEN format('resultado %s', v_q) END,
    CASE WHEN NOT EXISTS (SELECT 1 FROM calificaciones WHERE instrumento = 'TQ1X' AND corredor_id = cx AND secuencia_evento = 141004
                            AND origen = 'ARCHIVO' AND carga_id = (v_q ->> 'carga_id')::bigint)
         THEN 'no inscrito con la secuencia del archivo' END,
    CASE WHEN NOT EXISTS (SELECT 1 FROM cargas_masivas WHERE id = (v_q ->> 'carga_id')::bigint AND tipo = 'FACTOR' AND estado = 'GRABADA'
                            AND filas_total = 4 AND filas_error = 0 AND corredor_id = cx AND usuario_id = MARIA::uuid AND ruta_storage = v_ruta)
         THEN 'cargas_masivas' END,
    CASE WHEN NOT EXISTS (SELECT 1 FROM calificaciones WHERE id = v_k AND origen = 'ARCHIVO' AND carga_id = (v_q ->> 'carga_id')::bigint
                            AND creado_por = MARIA::uuid AND descripcion = 'NUEVA Q1' AND calificacion_oficial_id IS NULL)
           OR (SELECT count(*) FROM factores WHERE calificacion_id = v_k AND monto IS NULL) <> 30
           OR (SELECT factor FROM factores WHERE calificacion_id = v_k AND columna = 11) <> 0.5
         THEN 'nueva' END,
    CASE WHEN NOT EXISTS (SELECT 1 FROM calificaciones WHERE id = v_id AND origen = 'ARCHIVO' AND carga_id = (v_q ->> 'carga_id')::bigint
                            AND descripcion = 'PROPIA Q1 POR ARCHIVO' AND modificado_en IS NOT NULL)
           OR (SELECT count(*) FROM factores WHERE calificacion_id = v_id AND monto IS NULL) <> 30
           OR (SELECT string_agg(columna || '=' || factor, ',' ORDER BY columna) FROM factores WHERE calificacion_id = v_id AND factor <> 0) <> '8=0.30000000,9=0.70000000'
         THEN 'propia' END,
    CASE WHEN (SELECT count(*) FROM bitacora WHERE calificacion_id = v_id AND accion = 'UPDATE') < 3
           OR NOT EXISTS (SELECT 1 FROM bitacora WHERE calificacion_id = v_id AND accion = 'UPDATE'
                            AND valor_anterior ->> 'origen' = 'MANUAL' AND valor_nuevo ->> 'origen' = 'ARCHIVO'
                            AND valor_nuevo ->> 'descripcion' = 'PROPIA Q1 POR ARCHIVO')
           OR NOT EXISTS (SELECT 1 FROM bitacora WHERE calificacion_id = v_id AND accion = 'UPDATE' AND valor_anterior ->> 'columna' = '9'
                            AND (valor_anterior ->> 'monto')::numeric = 100 AND valor_nuevo ->> 'monto' IS NULL
                            AND (valor_nuevo ->> 'factor')::numeric = 0.7)
         THEN 'bitácora de la propia' END,
    CASE WHEN EXISTS (SELECT 1 FROM calificaciones WHERE id = v_ofi AND (modificado_en IS NOT NULL OR descripcion <> 'OFICIAL Q1' OR origen <> 'SISTEMA'))
           OR (SELECT string_agg(columna || '=' || monto || '/' || factor, ',' ORDER BY columna) FROM factores WHERE calificacion_id = v_ofi AND factor <> 0)
              <> '8=40.00000000/0.40000000,11=60.00000000/0.60000000'
         THEN 'la oficial cambió' END,
    CASE WHEN NOT EXISTS (SELECT 1 FROM calificaciones WHERE id = v_k2 AND origen = 'ARCHIVO' AND carga_id = (v_q ->> 'carga_id')::bigint
                            AND descripcion = 'AJUSTE Q1 POR ARCHIVO')
           OR (SELECT string_agg(columna || '=' || coalesce(monto::text, 'null') || '/' || factor, ',' ORDER BY columna) FROM factores
                WHERE calificacion_id = v_k2 AND factor <> 0) <> '8=null/0.25000000,11=null/0.75000000'
         THEN 'ajuste' END);
  -- P5: grabar dos veces el mismo archivo no duplica nada
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_q2 := grabar_carga_factores('prueba_q1.csv', v_ruta, v_filas);
  -- Paridad (Z-3): un ajuste creado por modificar_por_montos sobre la otra oficial
  SELECT coalesce(modificado_en, creado_en)::text INTO v_ver FROM calificaciones WHERE id = v_id2;
  v_ajuste2 := modificar_por_montos(v_id2, jsonb_build_object('version', v_ver), '{"8":"40","11":"60"}');
  RESET ROLE;
  SELECT count(*) INTO n FROM calificaciones WHERE corredor_id = cx AND instrumento IN ('TQ1N', 'TQ1P', 'TQ1O', 'TQ1X');
  SELECT count(*) INTO v_n2 FROM calificaciones a JOIN calificaciones o ON o.id = a.calificacion_oficial_id
   WHERE a.id IN (v_k2, v_ajuste2) AND a.corredor_id = cx AND a.creado_por = MARIA::uuid
     AND (a.ejercicio, a.mercado, a.instrumento, a.fecha_pago, a.secuencia_evento, a.isfut, a.factor_actualizacion)
       = (o.ejercicio, o.mercado, o.instrumento, o.fecha_pago, o.secuencia_evento, o.isfut, o.factor_actualizacion)
     AND o.isfut AND o.factor_actualizacion = 1.5;
  r := r || CASE WHEN v_txt = '' AND (v_q2 ->> 'insertadas')::int = 0 AND (v_q2 ->> 'actualizadas')::int = 4 AND n = 4
                      AND (SELECT count(*) FROM cargas_masivas WHERE corredor_id = cx AND nombre_archivo = 'prueba_q1.csv') = 2
                      AND v_n2 = 2 AND v_ajuste2 <> v_k2
                 THEN 'OK    HU11-Q1 la carga inserta la nueva y actualiza la propia por su llave (ARCHIVO, carga_id, montos en null, modificado_en y bitácora) y crea el ajuste de la oficial sin tocarla; grabar dos veces no duplica (P5), tampoco la fila de un instrumento no inscrito (Z-8), y el ajuste de la carga y el de modificar_por_montos copian lo mismo de su oficial (Z-3)'
                 ELSE format('FALLA HU11-Q1 %s · segunda vez %s · filas %s · paridad %s', v_txt, v_q2, n, v_n2) END;

  -- ---------- HU11-Q2 · Escenario 2: errores por fila y columna, sin escribir ---
  v_filas := jsonb_build_array(
    jsonb_build_object('fila', '2', 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TQ1N', 'fec_pago', '04-01-2025', 'sec_eve', '142000', 'descripcion', 'OK', 'factores', '{"8":"1"}'::jsonb),
    jsonb_build_object('fila', '15', 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TQ1N', 'fec_pago', '31-02-2025', 'sec_eve', '142001', 'descripcion', 'FECHA', 'factores', '{"8":"1"}'::jsonb),
    jsonb_build_object('fila', '16', 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TNOEXISTE', 'fec_pago', '04-01-2025', 'sec_eve', '142002', 'descripcion', 'NEMO', 'factores', '{"8":"1"}'::jsonb),
    jsonb_build_object('fila', '17', 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TQ1N', 'fec_pago', '04-01-2025', 'sec_eve', '142003', 'descripcion', 'NUEVE', 'factores', '{"8":"0.123456789"}'::jsonb),
    jsonb_build_object('fila', '18', 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TQ1N', 'fec_pago', '04-01-2025', 'sec_eve', '142004', 'descripcion', 'SUMA', 'factores', '{"8":"0.6","9":"0.2","11":"0.25"}'::jsonb),
    jsonb_build_object('fila', '19', 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TQ1N', 'fec_pago', '04-01-2025', 'sec_eve', '142005', 'descripcion', 'CERO', 'factores', '{"8":"0"}'::jsonb),
    jsonb_build_object('fila', '20', 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TQ1N', 'fec_pago', '04-01-2025', 'sec_eve', '142006', 'descripcion', 'LLAVE 1', 'factores', '{"8":"1"}'::jsonb),
    jsonb_build_object('fila', '21', 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'tq1n', 'fec_pago', '04-01-2025', 'sec_eve', '142006', 'descripcion', 'LLAVE 2', 'factores', '{"8":"1"}'::jsonb),
    jsonb_build_object('fila', '22', 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TQ1N', 'fec_pago', '04-01-2025', 'sec_eve', '0', 'descripcion', 'SEC', 'factores', '{"8":"1"}'::jsonb),
    jsonb_build_object('fila', '23', 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TQ1N', 'fec_pago', '04-01-2025', 'sec_eve', '142008', 'descripcion', repeat('D', 201), 'factores', '{"8":"1"}'::jsonb),
    jsonb_build_object('fila', '24', 'ejercicio', '2025', 'mercado', 'QQ', 'nemo', 'TQ1N', 'fec_pago', '04-01-2025', 'sec_eve', '142009', 'descripcion', 'MERCADO', 'factores', '{"8":"1"}'::jsonb),
    jsonb_build_object('fila', '25', 'ejercicio', '1999', 'mercado', 'AC', 'nemo', 'TQ1N', 'fec_pago', '04-01-2025', 'sec_eve', '142010', 'descripcion', 'EJERCICIO', 'factores', '{"8":"1"}'::jsonb));
  SELECT count(*) INTO f8_b FROM calificaciones;
  SELECT count(*) INTO v_n2 FROM cargas_masivas;
  SELECT count(*) INTO n FROM bitacora;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_q := validar_carga_factores(v_filas);
  v_txt2 := t_codigo(format('SELECT grabar_carga_factores(%L, %L, %L::jsonb)', 'prueba_q2.csv', v_ruta, v_filas));
  RESET ROLE;
  SELECT string_agg(format('%s:%s:%s', e ->> 'fila', coalesce(e ->> 'columna', '-'), e ->> 'codigo'), ' ' ORDER BY ord) INTO v_txt
    FROM jsonb_array_elements(v_q) WITH ORDINALITY AS x(e, ord);
  r := r || CASE WHEN v_txt = '15:FEC_PAGO:CABECERA_INCOMPLETA 16:NEMO:INSTRUMENTO_NO_EXISTE 17:F8:FACTOR_INVALIDO 18:F8-F16:SUMA_FACTORES_EXCEDE 19:F8-F37:FACTORES_EN_CERO 21:LLAVE:LLAVE_REPETIDA 22:SEC_EVE:CABECERA_INCOMPLETA 23:DESCRIPCION:CABECERA_INCOMPLETA 24:MERCADO:CABECERA_INCOMPLETA 25:EJERCICIO:CABECERA_INCOMPLETA'
                      AND (v_q -> 0 ->> 'detalle') = 'fecha_pago' AND (v_q -> 3 ->> 'detalle') = '1.05000000'
                      AND v_txt2 LIKE '22023|CARGA_CON_ERRORES%'
                      AND (SELECT count(*) FROM calificaciones) = f8_b AND (SELECT count(*) FROM cargas_masivas) = v_n2
                      AND (SELECT count(*) FROM bitacora) = n
                 THEN 'OK    HU11-Q2 validar_carga_factores marca la fila 15 en FEC_PAGO y cada error en su fila y columna (NEMO inexistente, 9 decimales, suma 1,05, todo en cero, llave repetida, SEC_EVE 0, 201 caracteres, mercado y ejercicio); grabar responde CARGA_CON_ERRORES y no escribe nada'
                 ELSE format('FALLA HU11-Q2 errores %s · grabar %s', v_txt, v_txt2) END;

  -- ---------- HU11-Q3 · Seguridad: roles, ruta y aislamiento ---
  v_txt := '';
  FOR v_b IN SELECT * FROM (VALUES (JORGE, 'aal1'), (PAULA, 'aal2')) AS t(uid, aal) LOOP
    PERFORM t_como(v_b.uid, v_b.aal);
    SET LOCAL ROLE authenticated;
    v_txt2 := t_codigo(format('SELECT validar_carga_factores(%L::jsonb)', v_filas));
    IF v_txt2 <> '42501|SOLO_ANALISTA' THEN v_txt := v_txt || format(' [%s validar → %s]', v_b.uid, v_txt2); END IF;
    v_txt2 := t_codigo(format('SELECT grabar_carga_factores(%L, %L, %L::jsonb)', 'x.csv', v_ruta, v_filas));
    IF v_txt2 <> '42501|SOLO_ANALISTA' THEN v_txt := v_txt || format(' [%s grabar → %s]', v_b.uid, v_txt2); END IF;
    RESET ROLE;
  END LOOP;
  v_filas := '[{"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TQ1N","fec_pago":"05-01-2025","sec_eve":"143000","descripcion":"Q3","factores":{"8":"1"}}]';
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  FOR v_b IN SELECT * FROM (VALUES (cy || '/2026-12-01_q3bbbbbb_de_y.csv'), (cx || '/no_existe.csv'), (cx || '/../' || cy || '/2026-12-01_q3bbbbbb_de_y.csv'),
                                   ('2026-12-01_sin_carpeta.csv')) AS t(ruta) LOOP
    v_txt2 := t_codigo(format('SELECT grabar_carga_factores(%L, %L, %L::jsonb)', 'q3.csv', v_b.ruta, v_filas));
    IF v_txt2 <> 'P0002|ARCHIVO_NO_ENCONTRADO' THEN v_txt := v_txt || format(' [ruta %s → %s]', v_b.ruta, v_txt2); END IF;
  END LOOP;
  v_txt2 := t_codigo(format('SELECT grabar_carga_factores(%L, %L, %L::jsonb)', 'q3.txt', v_ruta, v_filas));
  IF v_txt2 <> '22023|CARGA_INVALIDA:nombre_archivo' THEN v_txt := v_txt || format(' [nombre .txt → %s]', v_txt2); END IF;
  RESET ROLE;
  PERFORM t_como(ANDRES);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM cargas_masivas WHERE corredor_id = cx;
  SELECT count(*) INTO v_n2 FROM calificaciones WHERE instrumento IN ('TQ1N', 'TQ1P') OR carga_id IS NOT NULL AND corredor_id = cx;
  SELECT count(*) INTO f8_b FROM storage.objects WHERE bucket_id = 'cargas-csv' AND name = v_ruta;
  RESET ROLE;
  r := r || CASE WHEN v_txt = '' AND n = 0 AND v_n2 = 0 AND f8_b = 0
                 THEN 'OK    HU11-Q3 Jorge y Paula reciben 42501; una ruta de otra corredora, inexistente, con «..» o sin carpeta da ARCHIVO_NO_ENCONTRADO y un .txt se rechaza; Andrés no ve la carga, sus calificaciones ni el archivo de María'
                 ELSE format('FALLA HU11-Q3%s · Andrés ve cargas %s, calificaciones %s, archivo %s', v_txt, n, v_n2, f8_b) END;

  -- ---------- HU11-Q4 · Realtime por sentencia: el mismo número de avisos con 3 filas que con 100 ---
  SELECT count(*) INTO n FROM pg_inherits i JOIN pg_class p ON p.oid = i.inhrelid
   WHERE i.inhparent = 'realtime.messages'::regclass
     AND now()::timestamp >= (regexp_match(pg_get_expr(p.relpartbound, p.oid), $$FROM \('([^']+)'\)$$))[1]::timestamp
     AND now()::timestamp <  (regexp_match(pg_get_expr(p.relpartbound, p.oid), $$TO \('([^']+)'\)$$))[1]::timestamp;
  IF n = 0 THEN
    r := r || 'FALLA HU11-Q4 realtime.messages no tiene partición para hoy: abre la app (activa Realtime) y repite'::text;
  ELSE
    v_txt := '';
    FOR v_b IN SELECT * FROM (VALUES (3, 144000), (100, 145000)) AS t(filas, base) LOOP
      v_filas := (SELECT jsonb_agg(jsonb_build_object('fila', (g + 1)::text, 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TQ4',
                                                      'fec_pago', '06-01-2025', 'sec_eve', (v_b.base + g)::text, 'descripcion', 'Q4 ' || g,
                                                      'factores', '{"8":"0.5","11":"0.5"}'::jsonb))
                    FROM generate_series(1, v_b.filas) g);
      SELECT count(*) FILTER (WHERE topic = 'calificaciones:oficial'), count(*) FILTER (WHERE topic = 'calificaciones:corredor:' || cx),
             count(*) FILTER (WHERE topic = 'calificaciones:corredor:' || cy)
        INTO f8, f9, f10 FROM realtime.messages;
      PERFORM t_como(MARIA);
      SET LOCAL ROLE authenticated;
      PERFORM grabar_carga_factores('prueba_q4.csv', v_ruta, v_filas);
      RESET ROLE;
      SELECT count(*) FILTER (WHERE topic = 'calificaciones:oficial') - f8, count(*) FILTER (WHERE topic = 'calificaciones:corredor:' || cx) - f9,
             count(*) FILTER (WHERE topic = 'calificaciones:corredor:' || cy) - f10
        INTO n, v_n2, f11 FROM realtime.messages;
      v_txt := v_txt || format('%s:%s/%s/%s ', v_b.filas, n, v_n2, f11);
    END LOOP;
    -- mismo número de avisos a la corredora con 3 y con 100 filas, y ninguno a la oficial ni a la otra corredora
    r := r || CASE WHEN v_txt ~ '^3:0/[1-9][0-9]*/0 100:0/[1-9][0-9]*/0 $'
                        AND substring(v_txt FROM '^3:0/([0-9]+)/') = substring(v_txt FROM ' 100:0/([0-9]+)/')
                   THEN format('OK    HU11-Q4 una carga avisa el mismo número de veces a calificaciones:corredor:<X> con 3 filas que con 100 (%s por carga: no crece con las filas), y nada a la oficial ni a la otra corredora',
                               substring(v_txt FROM '^3:0/([0-9]+)/'))
                   ELSE format('FALLA HU11-Q4 filas:oficial/X/Y %s', v_txt) END;
  END IF;

  -- =================================================================
  -- HU-13 · Carga masiva de montos (D31 y adendas 1 a 3) · P13-B (1) a (12)
  -- =================================================================
  -- Datos: un mercado sin cálculo (C-1), instrumentos, una oficial con montos,
  -- una propia de María y el archivo en Storage, todo dentro de esta transacción.
  INSERT INTO mercados (codigo, nombre, declaracion, calculo_automatico) VALUES ('ZQ', 'PRUEBA SIN CALCULO', 'DJ1922', false);
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES
    ('TM13A', 'AC', 'PRUEBA M13 A'), ('TM13O', 'AC', 'PRUEBA M13 O'), ('TM13R', 'AC', 'PRUEBA M13 R');
  PERFORM t_como(PAULA, 'aal2');
  INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
  VALUES (2025, 'AC', 'TM13O', '2025-08-01', 151000, NULL, 'OFICIAL M13', 'SISTEMA', PAULA::uuid)
  RETURNING id INTO m_ofi;
  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT m_ofi, s.numero, CASE s.numero WHEN 8 THEN 40 WHEN 11 THEN 60 ELSE 0 END, CASE s.numero WHEN 8 THEN 0.4 WHEN 11 THEN 0.6 ELSE 0 END
    FROM columnas_sii s;
  m_ruta := cx || '/2026-12-06_m13aaaaa_prueba_m13.csv';
  INSERT INTO storage.objects (bucket_id, name, owner_id) VALUES ('cargas-csv', m_ruta, MARIA);
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  m_id := ingresar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TM13A","fecha_pago":"01-08-2025","secuencia_evento":"151005","descripcion":"PROPIA M13"}',
                              '{"8":"1"}');
  RESET ROLE;

  -- ---------- P13-B (1) a (4) · Vista previa: factores de RF-05, errores en su celda, sin escribir ---
  m_filas := '[
    {"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TM13A","fec_pago":"01-08-2025","sec_eve":"151001","descripcion":"HDU M13",
     "montos":{"8":"192770580","9":"64161878","10":"0","11":"111812860","25":"71298705","30":"15837333"}},
    {"fila":"3","ejercicio":"2025","mercado":"AC","nemo":"TM13A","fec_pago":"01-08-2025","sec_eve":"151002","descripcion":"CERO M13","montos":{"8":"0","19":"0","25":"1000"}},
    {"fila":"4","ejercicio":"2025","mercado":"ZQ","nemo":"TM13A","fec_pago":"01-08-2025","sec_eve":"151003","descripcion":"MERCADO M13","montos":{"8":"1"}},
    {"fila":"5","ejercicio":"2025","mercado":"AC","nemo":"TM13NOEX","fec_pago":"01-08-2025","sec_eve":"151004","descripcion":"NEMO M13","montos":{"8":"1"}},
    {"fila":"6","ejercicio":"2025","mercado":"AC","nemo":"TM13A","fec_pago":"01-08-2025","sec_eve":"151006","descripcion":"NUEVE M13","montos":{"8":"1.123456789"}},
    {"fila":"7","ejercicio":"2025","mercado":"AC","nemo":"TM13A","fec_pago":"01-08-2025","sec_eve":"151007","descripcion":"NEGATIVO M13","montos":{"8":"10","9":"-5"}},
    {"fila":"8","ejercicio":"2025","mercado":"AC","nemo":"TM13A","fec_pago":"01-08-2025","sec_eve":"151008","descripcion":"CREDITO M13","montos":{"8":"100","25":"500"}},
    {"fila":"9","ejercicio":"2025","mercado":"AC","nemo":"TM13A","fec_pago":"01-08-2025","sec_eve":"151009","descripcion":"SEXTO M13",
     "montos":{"8":"1","9":"1","10":"1","11":"1","12":"1","13":"1"}}]';
  SELECT format('%s/%s/%s/%s/%s', (SELECT count(*) FROM calificaciones), (SELECT count(*) FROM factores), (SELECT count(*) FROM cargas_masivas),
                (SELECT count(*) FROM bitacora), (SELECT count(*) FROM instrumentos)) INTO m_txt;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  m_q := t_previsualizar_montos(m_filas);
  SELECT jsonb_agg(factor::numeric(18,8)::text ORDER BY columna) INTO m_q2 FROM calcular_factores(m_filas -> 0 -> 'montos');
  SELECT jsonb_agg(factor::numeric(18,8)::text ORDER BY columna) INTO m_calc FROM calcular_factores(m_filas -> 7 -> 'montos');
  RESET ROLE;
  SELECT format('%s/%s/%s/%s/%s', (SELECT count(*) FROM calificaciones), (SELECT count(*) FROM factores), (SELECT count(*) FROM cargas_masivas),
                (SELECT count(*) FROM bitacora), (SELECT count(*) FROM instrumentos)) INTO m_txt2;
  SELECT e -> 'f' INTO m_f FROM jsonb_array_elements(m_q -> 'factores') e WHERE e ->> 'fila' = '2';
  SELECT e -> 'f' INTO m_f2 FROM jsonb_array_elements(m_q -> 'factores') e WHERE e ->> 'fila' = '9';
  SELECT string_agg(format('%s:%s:%s', e ->> 'fila', e ->> 'columna', e ->> 'codigo'), ' ' ORDER BY ord) INTO m_err
    FROM jsonb_array_elements(m_q -> 'errores') WITH ORDINALITY AS x(e, ord);
  r := r || CASE WHEN jsonb_array_length(m_f) = 30 AND m_f = m_q2
                      AND m_f ->> 0 = '0.52277431' AND m_f ->> 1 = '0.17400052' AND m_f ->> 2 = '0.00000000' AND m_f ->> 3 = '0.30322517'
                      AND m_f ->> 17 = '0.19335488' AND m_f ->> 22 = '0.04294924'
                 THEN 'OK    P13-B (1) la vista previa del ejemplo del HDU da los 30 factores de RF-05 (F8 0,52277431, F9 0,17400052, F11 0,30322517, F25 0,19335488, F30 0,04294924), iguales a calcular_factores'
                 ELSE format('FALLA P13-B (1) vista previa %s · calcular_factores %s', m_f, m_q2) END;
  r := r || CASE WHEN m_err LIKE '3:M8-M19:MONTOS_EN_CERO %'
                      AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(m_q -> 'factores') e WHERE e ->> 'fila' = '3')
                 THEN 'OK    P13-B (2) la fila con los montos 8 a 19 en cero queda marcada con MONTOS_EN_CERO en M8-M19 y no trae factores'
                 ELSE format('FALLA P13-B (2) errores %s', m_err) END;
  r := r || CASE WHEN m_err = '3:M8-M19:MONTOS_EN_CERO 4:MERCADO:MERCADO_SIN_CALCULO 5:NEMO:INSTRUMENTO_NO_EXISTE 6:M8:MONTO_INVALIDO 7:M9:MONTO_NEGATIVO 8:M25:FACTOR_FUERA_DE_RANGO'
                      AND (SELECT string_agg(e ->> 'fila', ',' ORDER BY (e ->> 'fila')::int) FROM jsonb_array_elements(m_q -> 'factores') e) = '2,9'
                      AND (SELECT e ->> 'detalle' FROM jsonb_array_elements(m_q -> 'errores') e WHERE e ->> 'fila' = '6') = '8'
                      AND (SELECT e ->> 'mensaje' FROM jsonb_array_elements(m_q -> 'errores') e WHERE e ->> 'fila' = '7')
                          = 'MONTO_NEGATIVO: los montos no pueden ser negativos (columna 9)'
                      AND (SELECT e ->> 'detalle' FROM jsonb_array_elements(m_q -> 'errores') e WHERE e ->> 'fila' = '8') = '25'
                 THEN 'OK    P13-B (3) cada error en su fila y columna: MERCADO_SIN_CALCULO, INSTRUMENTO_NO_EXISTE, 9 decimales en M8, negativo en M9 y crédito mayor que la suma en M25 (columna y código como campos, mensaje de hoy); solo las filas sin error traen factores'
                 ELSE format('FALLA P13-B (3) errores %s · %s', m_err, m_q -> 'errores') END;
  r := r || CASE WHEN m_txt = m_txt2
                      AND NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace ns ON ns.oid = p.pronamespace
                                       WHERE ns.nspname IN ('public', 'privado') AND p.prosecdef
                                         AND p.proname IN ('preparar_lote_montos', 'revisar_carga_preparada', 'pagina_carga_montos',
                                                           'grabar_carga_preparada', 'descartar_carga_preparada', 'verificar_carga_preparada'))
                      AND EXISTS (SELECT 1 FROM pg_proc WHERE oid = 'public.pagina_carga_montos(uuid,integer,integer)'::regprocedure AND provolatile = 's')
                      AND to_regprocedure('public.previsualizar_carga_montos(jsonb)') IS NULL
                      AND to_regprocedure('public.grabar_carga_montos(text,text,jsonb)') IS NULL
                      AND to_regprocedure('privado.revisar_carga_montos(jsonb)') IS NULL
                      AND NOT EXISTS (SELECT 1 FROM instrumentos WHERE nemo = 'TM13NOEX')
                 THEN 'OK    P13-B (4) la vista previa por lotes solo escribe en la tabla de preparación (calificaciones, factores, cargas, bitácora e instrumentos iguales); las funciones nuevas son SECURITY INVOKER, la página es STABLE y las de un solo JSON ya no existen'
                 ELSE format('FALLA P13-B (4) antes %s · después %s', m_txt, m_txt2) END;

  -- ---------- P13-B (5) · Un solo error: CARGA_CON_ERRORES y nada grabado ---
  SELECT format('%s/%s/%s/%s', (SELECT count(*) FROM calificaciones), (SELECT count(*) FROM factores), (SELECT count(*) FROM cargas_masivas),
                (SELECT count(*) FROM bitacora)) INTO m_txt;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_txt2 := t_codigo(format('SELECT t_grabar_montos(%L, %L, %L::jsonb)', 'prueba_m13.csv', m_ruta,
                            jsonb_build_array(m_filas -> 0, m_filas -> 1)));
  RESET ROLE;
  SELECT format('%s/%s/%s/%s', (SELECT count(*) FROM calificaciones), (SELECT count(*) FROM factores), (SELECT count(*) FROM cargas_masivas),
                (SELECT count(*) FROM bitacora)) INTO m_txt2;
  r := r || CASE WHEN v_txt2 = '22023|CARGA_CON_ERRORES:1' AND m_txt = m_txt2
                 THEN 'OK    P13-B (5) un archivo con una fila buena y una con error responde CARGA_CON_ERRORES:1 y no graba nada'
                 ELSE format('FALLA P13-B (5) grabar %s · antes %s · después %s', v_txt2, m_txt, m_txt2) END;

  -- ---------- P13-B (6), (8) y (11) · Grabar: montos y factores, tipo MONTO, ajuste y 1/6 ---
  -- La fila 5 trae «factores» del cliente: se ignoran, porque la base los vuelve a calcular.
  m_filas := '[
    {"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TM13A","fec_pago":"01-08-2025","sec_eve":"151001","descripcion":"HDU M13",
     "montos":{"8":"192770580","9":"64161878","10":"0","11":"111812860","25":"71298705","30":"15837333"}},
    {"fila":"3","ejercicio":"2025","mercado":"AC","nemo":"TM13O","fec_pago":"01-08-2025","sec_eve":"151000","descripcion":"AJUSTE M13","montos":{"8":"30","11":"70"}},
    {"fila":"4","ejercicio":"2025","mercado":"AC","nemo":"TM13A","fec_pago":"01-08-2025","sec_eve":"151009","descripcion":"SEXTO M13",
     "montos":{"8":"1","9":"1","10":"1","11":"1","12":"1","13":"1"}},
    {"fila":"5","ejercicio":"2025","mercado":"AC","nemo":"TM13A","fec_pago":"01-08-2025","sec_eve":"151005","descripcion":"PROPIA M13 POR ARCHIVO",
     "montos":{"8":"3","9":"1"},"factores":{"8":"1"}}]';
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  m_q := t_grabar_montos('prueba_m13.csv', m_ruta, m_filas);
  RESET ROLE;
  m_carga := (m_q ->> 'carga_id')::bigint;
  SELECT id INTO m_k FROM calificaciones WHERE instrumento = 'TM13A' AND secuencia_evento = 151001 AND corredor_id = cx;
  SELECT id INTO m_s FROM calificaciones WHERE instrumento = 'TM13A' AND secuencia_evento = 151009 AND corredor_id = cx;
  SELECT id INTO m_aj FROM calificaciones WHERE calificacion_oficial_id = m_ofi AND corredor_id = cx;
  m_txt := concat_ws(' · ',
    CASE WHEN (m_q ->> 'insertadas')::int <> 3 OR (m_q ->> 'actualizadas')::int <> 1 THEN format('resultado %s', m_q) END,
    CASE WHEN NOT EXISTS (SELECT 1 FROM cargas_masivas WHERE id = m_carga AND tipo = 'MONTO' AND estado = 'GRABADA' AND filas_total = 4
                            AND filas_error = 0 AND corredor_id = cx AND usuario_id = MARIA::uuid AND ruta_storage = m_ruta
                            AND nombre_archivo = 'prueba_m13.csv')
         THEN 'cargas_masivas' END,
    CASE WHEN (SELECT count(*) FROM calificaciones WHERE id IN (m_k, m_s, m_aj, m_id) AND origen = 'ARCHIVO' AND carga_id = m_carga
                 AND corredor_id = cx) <> 4
         THEN 'origen o carga_id' END,
    CASE WHEN (SELECT count(*) FROM factores WHERE calificacion_id = m_k AND monto IS NOT NULL) <> 30
           OR (SELECT string_agg(columna || '=' || monto || '/' || factor, ',' ORDER BY columna) FROM factores
                WHERE calificacion_id = m_k AND (factor <> 0 OR monto <> 0))
              <> '8=192770580.00000000/0.52277431,9=64161878.00000000/0.17400052,11=111812860.00000000/0.30322517,25=71298705.00000000/0.19335488,30=15837333.00000000/0.04294924'
         THEN 'montos y factores de la nueva' END,
    CASE WHEN (SELECT count(*) FROM factores WHERE calificacion_id = m_id AND monto IS NOT NULL) <> 30
           OR (SELECT string_agg(columna || '=' || monto || '/' || factor, ',' ORDER BY columna) FROM factores
                WHERE calificacion_id = m_id AND factor <> 0) <> '8=3.00000000/0.75000000,9=1.00000000/0.25000000'
           OR NOT EXISTS (SELECT 1 FROM calificaciones WHERE id = m_id AND descripcion = 'PROPIA M13 POR ARCHIVO' AND modificado_en IS NOT NULL)
         THEN 'propia actualizada (factores del cliente ignorados)' END);
  r := r || CASE WHEN m_txt = ''
                 THEN 'OK    P13-B (6) grabar_carga_preparada guarda montos y factores (el ejemplo del HDU con sus 30 montos), crea cargas_masivas tipo MONTO y deja origen ARCHIVO con su carga_id; actualiza la propia por su llave con los factores que calcula la base, no con los del cliente'
                 ELSE format('FALLA P13-B (6) %s', m_txt) END;
  r := r || CASE WHEN m_aj IS NOT NULL
                      AND EXISTS (SELECT 1 FROM calificaciones WHERE id = m_aj AND descripcion = 'AJUSTE M13' AND creado_por = MARIA::uuid)
                      AND (SELECT string_agg(columna || '=' || monto || '/' || factor, ',' ORDER BY columna) FROM factores
                            WHERE calificacion_id = m_aj AND factor <> 0) = '8=30.00000000/0.30000000,11=70.00000000/0.70000000'
                      AND EXISTS (SELECT 1 FROM calificaciones WHERE id = m_ofi AND modificado_en IS NULL AND descripcion = 'OFICIAL M13'
                                     AND origen = 'SISTEMA' AND carga_id IS NULL)
                      AND (SELECT string_agg(columna || '=' || monto || '/' || factor, ',' ORDER BY columna) FROM factores
                            WHERE calificacion_id = m_ofi AND factor <> 0) = '8=40.00000000/0.40000000,11=60.00000000/0.60000000'
                 THEN 'OK    P13-B (8) la llave de una oficial crea el ajuste de la Corredora X con los montos y factores del archivo (F8 0,3 y F11 0,7) y la oficial no cambia'
                 ELSE format('FALLA P13-B (8) ajuste %s', m_aj) END;
  SELECT jsonb_agg(factor::numeric(18,8)::text ORDER BY columna), sum(factor) FILTER (WHERE columna BETWEEN 8 AND 19)
    INTO m_q2, m_num FROM factores WHERE calificacion_id = m_s;
  r := r || CASE WHEN m_calc ->> 0 = '0.16666667' AND m_calc ->> 3 = '0.16666667' AND m_calc ->> 4 = '0.16666666' AND m_calc ->> 5 = '0.16666666'
                      AND m_calc ->> 6 = '0.00000000' AND m_f2 = m_calc AND m_q2 = m_calc AND m_num = 1
                 THEN 'OK    P13-B (11) montos 8 a 13 iguales a 1: calcular_factores, la vista previa y el grabado dan 0,16666667 en la 8 a la 11 y 0,16666666 en la 12 y la 13, con suma exacta 1, y la fila se graba'
                 ELSE format('FALLA P13-B (11) calcular %s · vista previa %s · grabado %s (suma %s)', m_calc, m_f2, m_q2, m_num) END;
  -- (10), primera parte: la bitácora registra los INSERT y los UPDATE de la carga
  m_bit := concat_ws(' · ',
    CASE WHEN (SELECT count(DISTINCT calificacion_id) FROM bitacora WHERE accion = 'INSERT' AND calificacion_id IN (m_k, m_s, m_aj)) <> 3
         THEN 'INSERT' END,
    CASE WHEN NOT EXISTS (SELECT 1 FROM bitacora WHERE calificacion_id = m_id AND accion = 'UPDATE'
                            AND valor_anterior ->> 'origen' = 'MANUAL' AND valor_nuevo ->> 'origen' = 'ARCHIVO')
           OR NOT EXISTS (SELECT 1 FROM bitacora WHERE calificacion_id = m_id AND accion = 'UPDATE' AND valor_anterior ->> 'columna' = '8'
                            AND (valor_anterior ->> 'monto')::numeric = 1 AND (valor_nuevo ->> 'monto')::numeric = 3
                            AND (valor_nuevo ->> 'factor')::numeric = 0.75)
         THEN 'UPDATE' END);

  -- ---------- P13-B (7) · Cargar dos veces no duplica; la tercera solo cambia lo que cambió ---
  SELECT count(*) INTO m_n FROM bitacora WHERE calificacion_id IN (m_k, m_s, m_aj, m_id) AND valor_anterior ? 'columna';
  SELECT count(*) INTO m_n2 FROM calificaciones WHERE corredor_id = cx AND instrumento IN ('TM13A', 'TM13O');
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  m_q := t_grabar_montos('prueba_m13.csv', m_ruta, m_filas);
  RESET ROLE;
  SELECT count(*) INTO n FROM bitacora WHERE calificacion_id IN (m_k, m_s, m_aj, m_id) AND valor_anterior ? 'columna';
  m_filas := jsonb_set(m_filas, '{3,montos}', '{"8":"1","9":"1"}');
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  m_q2 := t_grabar_montos('prueba_m13.csv', m_ruta, m_filas);
  RESET ROLE;
  SELECT count(*) INTO v_n2 FROM bitacora WHERE calificacion_id IN (m_k, m_s, m_aj, m_id) AND valor_anterior ? 'columna';
  SELECT count(*) INTO f8_b FROM bitacora WHERE calificacion_id = m_id AND valor_anterior ? 'columna'
     AND valor_anterior ->> 'columna' IN ('8', '9') AND (valor_nuevo ->> 'monto')::numeric = 1 AND (valor_nuevo ->> 'factor')::numeric = 0.5;
  r := r || CASE WHEN (m_q ->> 'insertadas')::int = 0 AND (m_q ->> 'actualizadas')::int = 4 AND n = m_n
                      AND (m_q2 ->> 'insertadas')::int = 0 AND (m_q2 ->> 'actualizadas')::int = 4 AND v_n2 = m_n + 2 AND f8_b = 2
                      AND (SELECT count(*) FROM calificaciones WHERE corredor_id = cx AND instrumento IN ('TM13A', 'TM13O')) = m_n2
                      AND (SELECT count(*) FROM cargas_masivas WHERE corredor_id = cx AND nombre_archivo = 'prueba_m13.csv' AND tipo = 'MONTO') = 3
                 THEN 'OK    P13-B (7) cargar dos veces el mismo archivo no duplica nada (0 nuevas, 4 actualizadas, ningún factor reescrito); con un solo monto distinto solo cambian los 2 factores de esa fila'
                 ELSE format('FALLA P13-B (7) segunda %s (factores reescritos %s) · tercera %s (factores reescritos %s, de la propia %s) · filas %s',
                             m_q, n - m_n, m_q2, v_n2 - m_n, f8_b, m_n2) END;

  -- ---------- P13-B (9) · Seguridad: roles, anónimo y ruta de otra corredora ---
  v_txt := '';
  m_filas := '[{"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TM13A","fec_pago":"02-08-2025","sec_eve":"151100","descripcion":"P9","montos":{"8":"1"}}]';
  FOR v_b IN SELECT * FROM (VALUES (JORGE, 'aal1'), (PAULA, 'aal2')) AS t(uid, aal) LOOP
    PERFORM t_como(v_b.uid, v_b.aal);
    SET LOCAL ROLE authenticated;
    v_txt2 := t_codigo(format('SELECT t_previsualizar_montos(%L::jsonb)', m_filas));
    IF v_txt2 <> '42501|SOLO_ANALISTA' THEN v_txt := v_txt || format(' [%s vista previa → %s]', v_b.uid, v_txt2); END IF;
    v_txt2 := t_codigo(format('SELECT t_grabar_montos(%L, %L, %L::jsonb)', 'p9.csv', m_ruta, m_filas));
    IF v_txt2 <> '42501|SOLO_ANALISTA' THEN v_txt := v_txt || format(' [%s grabar → %s]', v_b.uid, v_txt2); END IF;
    RESET ROLE;
  END LOOP;
  PERFORM t_como(NULL);
  SET LOCAL ROLE anon;
  v_txt2 := t_codigo(format('SELECT t_previsualizar_montos(%L::jsonb)', m_filas));
  IF v_txt2 NOT LIKE '42501|%' THEN v_txt := v_txt || format(' [anónimo vista previa → %s]', v_txt2); END IF;
  v_txt2 := t_codigo(format('SELECT t_grabar_montos(%L, %L, %L::jsonb)', 'p9.csv', m_ruta, m_filas));
  IF v_txt2 NOT LIKE '42501|%' THEN v_txt := v_txt || format(' [anónimo grabar → %s]', v_txt2); END IF;
  RESET ROLE;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_txt2 := t_codigo(format('SELECT t_grabar_montos(%L, %L, %L::jsonb)', 'p9.csv', cy || '/2026-12-01_q3bbbbbb_de_y.csv', m_filas));
  IF v_txt2 <> 'P0002|ARCHIVO_NO_ENCONTRADO' THEN v_txt := v_txt || format(' [ruta de Y → %s]', v_txt2); END IF;
  RESET ROLE;
  r := r || CASE WHEN v_txt = '' AND NOT EXISTS (SELECT 1 FROM calificaciones WHERE instrumento = 'TM13A' AND secuencia_evento = 151100)
                 THEN 'OK    P13-B (9) Jorge (auditor) y Paula (administradora, aal2) reciben 42501 SOLO_ANALISTA en la vista previa y el grabado, el anónimo no puede ejecutarlas y la ruta de la Corredora Y da ARCHIVO_NO_ENCONTRADO'
                 ELSE format('FALLA P13-B (9)%s', v_txt) END;

  -- ---------- P13-B (10) · Bitácora y Realtime por sentencia: mismos avisos con 3 filas que con 100 ---
  SELECT count(*) INTO n FROM pg_inherits i JOIN pg_class p ON p.oid = i.inhrelid
   WHERE i.inhparent = 'realtime.messages'::regclass
     AND now()::timestamp >= (regexp_match(pg_get_expr(p.relpartbound, p.oid), $$FROM \('([^']+)'\)$$))[1]::timestamp
     AND now()::timestamp <  (regexp_match(pg_get_expr(p.relpartbound, p.oid), $$TO \('([^']+)'\)$$))[1]::timestamp;
  IF n = 0 THEN
    r := r || 'FALLA P13-B (10) realtime.messages no tiene partición para hoy: abre la app (activa Realtime) y repite'::text;
  ELSE
    v_txt := '';
    FOR v_b IN SELECT * FROM (VALUES (3, 152000), (100, 153000)) AS t(filas, base) LOOP
      m_filas := (SELECT jsonb_agg(jsonb_build_object('fila', (g + 1)::text, 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TM13R',
                                                      'fec_pago', '02-08-2025', 'sec_eve', (v_b.base + g)::text, 'descripcion', 'P10 ' || g,
                                                      'montos', '{"8":"1","11":"1"}'::jsonb))
                    FROM generate_series(1, v_b.filas) g);
      SELECT count(*) FILTER (WHERE topic = 'calificaciones:oficial'), count(*) FILTER (WHERE topic = 'calificaciones:corredor:' || cx),
             count(*) FILTER (WHERE topic = 'calificaciones:corredor:' || cy)
        INTO f8, f9, f10 FROM realtime.messages;
      PERFORM t_como(MARIA);
      SET LOCAL ROLE authenticated;
      PERFORM t_grabar_montos('prueba_p10.csv', m_ruta, m_filas);
      RESET ROLE;
      SELECT count(*) FILTER (WHERE topic = 'calificaciones:oficial') - f8, count(*) FILTER (WHERE topic = 'calificaciones:corredor:' || cx) - f9,
             count(*) FILTER (WHERE topic = 'calificaciones:corredor:' || cy) - f10
        INTO n, v_n2, f11 FROM realtime.messages;
      v_txt := v_txt || format('%s:%s/%s/%s ', v_b.filas, n, v_n2, f11);
    END LOOP;
    r := r || CASE WHEN m_bit = '' AND v_txt ~ '^3:0/[1-9][0-9]*/0 100:0/[1-9][0-9]*/0 $'
                        AND substring(v_txt FROM '^3:0/([0-9]+)/') = substring(v_txt FROM ' 100:0/([0-9]+)/')
                   THEN format('OK    P13-B (10) la bitácora registra los INSERT de las nuevas y del ajuste y los UPDATE de la propia (origen y montos 1 → 3); la carga de montos avisa el mismo número de veces a calificaciones:corredor:<X> con 3 filas que con 100 (%s por carga), y nada a la oficial ni a la otra corredora',
                               substring(v_txt FROM '^3:0/([0-9]+)/'))
                   ELSE format('FALLA P13-B (10) bitácora %s · filas:oficial/X/Y %s', m_bit, v_txt) END;
  END IF;

  -- ---------- P13-B (12) · 1.000 filas al azar: F8 a F19 suman 1 y cada factor está a 0,00000001 del redondeo simple ---
  PERFORM setseed(0.13);
  m_filas := (SELECT jsonb_agg(jsonb_build_object('fila', (g + 1)::text, 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TM13R',
                                                  'fec_pago', '03-08-2025', 'sec_eve', (160000 + g)::text, 'descripcion', 'P12 ' || g,
                                                  'montos', (SELECT jsonb_object_agg(c::text, ((100000000 + floor(random() * 1e17)) / 100000000)::numeric(18,8)::text)
                                                               FROM generate_series(8, 19) c WHERE g > 0 AND (c = 8 OR random() < 0.5))
                                                            || CASE WHEN g % 3 = 0 THEN '{"25":"1"}'::jsonb ELSE '{}'::jsonb END))
                FROM generate_series(1, 1000) g);
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  m_q := t_previsualizar_montos(m_filas);
  RESET ROLE;
  SELECT count(*), count(*) FILTER (WHERE z.s <> 1), max(z.d), count(DISTINCT a.m)
    INTO n, v_n2, m_num, f8_b
    FROM (SELECT (x ->> 'fila')::int AS fila, x -> 'montos' AS m FROM jsonb_array_elements(m_filas) x) a
    JOIN (SELECT (y ->> 'fila')::int AS fila, y -> 'f' AS f FROM jsonb_array_elements(m_q -> 'factores') y) b USING (fila)
   CROSS JOIN LATERAL (
     SELECT sum((b.f ->> (c - 8))::numeric) FILTER (WHERE c <= 19) AS s,
            max(abs((b.f ->> (c - 8))::numeric
                    - round(coalesce((a.m ->> c::text)::numeric, 0)
                            / (SELECT sum(coalesce((a.m ->> k::text)::numeric, 0)) FROM generate_series(8, 19) k), 8))) AS d
       FROM generate_series(8, 37) c) z;
  r := r || CASE WHEN jsonb_array_length(m_q -> 'errores') = 0 AND n = 1000 AND v_n2 = 0 AND m_num <= 0.00000001 AND f8_b = 1000
                 THEN format('OK    P13-B (12) 1.000 filas al azar en la vista previa: F8 a F19 suman siempre 1,00000000 y ningún factor difiere en más de 0,00000001 del redondeo simple (máximo %s)', m_num)
                 ELSE format('FALLA P13-B (12) errores %s · filas %s · suma distinta de 1 %s · diferencia máxima %s · montos distintos %s',
                             jsonb_array_length(m_q -> 'errores'), n, v_n2, m_num, f8_b) END;


  -- =================================================================
  -- HU-13 · Z-13, opciones 1 y 2 (adenda 15 de D31) · P13-C (1) a (8)
  -- =================================================================
  m_filas := (SELECT jsonb_agg(jsonb_build_object('fila', (g + 1)::text, 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TM13R',
                                                  'fec_pago', '04-08-2025', 'sec_eve', (170000 + g)::text, 'descripcion', 'C ' || g,
                                                  'montos', '{"8":"1","11":"3"}'::jsonb))
                FROM generate_series(1, 3) g);
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  m_cp := t_preparar_montos(m_filas);
  RESET ROLE;

  -- ---------- P13-C (1) · RLS de carga_preparacion ---
  v_txt := '';
  PERFORM t_como(ANDRES);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM carga_preparacion WHERE carga_id = m_cp;
  IF n <> 0 THEN v_txt := v_txt || format(' [Andrés ve %s]', n); END IF;
  v_txt2 := t_debe_fallar('x', ARRAY[format($q$UPDATE carga_preparacion SET montos = '{"8":"2"}' WHERE carga_id = %L$q$, m_cp),
                                     format($q$DELETE FROM carga_preparacion WHERE carga_id = %L$q$, m_cp)]);
  IF v_txt2 NOT LIKE 'OK%' THEN v_txt := v_txt || ' [Andrés modifica o borra]'; END IF;
  v_txt2 := t_debe_fallar('x', ARRAY[format($q$INSERT INTO carga_preparacion (carga_id, posicion, fila, usuario_id, corredor_id, montos)
                                                VALUES (%L, 9, 99, %L, %s, '{}')$q$, m_cp, MARIA, cx)]);
  IF v_txt2 NOT LIKE 'OK%' THEN v_txt := v_txt || ' [Andrés inserta como María]'; END IF;
  v_txt2 := t_codigo(format('SELECT pagina_carga_montos(%L, 1, 10)', m_cp));
  IF v_txt2 <> 'P0002|CARGA_NO_ENCONTRADA' THEN v_txt := v_txt || format(' [Andrés pide la página → %s]', v_txt2); END IF;
  RESET ROLE;
  FOR v_b IN SELECT * FROM (VALUES (JORGE, 'aal1'), (PAULA, 'aal2')) AS t(uid, aal) LOOP
    PERFORM t_como(v_b.uid, v_b.aal);
    SET LOCAL ROLE authenticated;
    SELECT count(*) INTO n FROM carga_preparacion;
    IF n <> 0 THEN v_txt := v_txt || format(' [%s ve %s]', v_b.uid, n); END IF;
    v_txt2 := t_debe_fallar('x', ARRAY[format($q$INSERT INTO carga_preparacion (carga_id, posicion, fila, montos) VALUES (%L, 1, 2, '{}')$q$,
                                              gen_random_uuid())]);
    IF v_txt2 NOT LIKE 'OK%' THEN v_txt := v_txt || format(' [%s inserta]', v_b.uid); END IF;
    v_txt2 := t_codigo(format('SELECT preparar_lote_montos(%L, 1, %L::jsonb)', gen_random_uuid(), m_filas));
    IF v_txt2 <> '42501|SOLO_ANALISTA' THEN v_txt := v_txt || format(' [%s prepara → %s]', v_b.uid, v_txt2); END IF;
    RESET ROLE;
  END LOOP;
  PERFORM t_como(NULL);
  SET LOCAL ROLE anon;
  v_txt2 := t_error('SELECT count(*) FROM public.carga_preparacion');
  IF v_txt2 NOT LIKE '42501|%' THEN v_txt := v_txt || format(' [anónimo lee → %s]', v_txt2); END IF;
  RESET ROLE;
  r := r || CASE WHEN v_txt = ''
                      AND (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.carga_preparacion'::regclass)
                      AND (SELECT count(*) FROM pg_policies WHERE schemaname = 'public' AND tablename = 'carga_preparacion'
                             AND roles = '{authenticated}'
                             AND coalesce(qual, with_check) LIKE '%es_analista()%' AND coalesce(qual, with_check) LIKE '%auth.uid()%'
                             AND coalesce(qual, with_check) LIKE '%mi_corredor()%') = 4
                      AND NOT has_table_privilege('anon', 'public.carga_preparacion', 'SELECT,INSERT,UPDATE,DELETE')
                      AND (SELECT count(*) FROM carga_preparacion WHERE carga_id = m_cp) = 3
                 THEN 'OK    P13-C (1) carga_preparacion: 4 políticas con analista, dueño y corredora; Andrés (Y) no ve, no modifica, no borra ni inserta como María y su página da CARGA_NO_ENCONTRADA; Jorge y Paula no ven ni insertan y reciben SOLO_ANALISTA; el anónimo no tiene permisos'
                 ELSE format('FALLA P13-C (1)%s', v_txt) END;

  -- ---------- P13-C (2) · Revisión corta y página: solo las filas pedidas, hasta 200 ---
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  m_q := revisar_carga_preparada(m_cp);
  m_q2 := pagina_carga_montos(m_cp, 2, 1);
  v_txt2 := t_codigo(format('SELECT pagina_carga_montos(%L, 1, 201)', m_cp));
  RESET ROLE;
  r := r || CASE WHEN m_q = '{"filas":3,"errores":0,"filas_error":[],"filas_con_error":0}'::jsonb
                      AND jsonb_array_length(m_q2 -> 'factores') = 1 AND m_q2 -> 'factores' -> 0 ->> 'fila' = '3'
                      AND m_q2 -> 'factores' -> 0 -> 'f' ->> 0 = '0.25000000' AND m_q2 -> 'factores' -> 0 -> 'f' ->> 3 = '0.75000000'
                      AND m_q2 -> 'errores' = '[]'::jsonb AND v_txt2 = '22023|CARGA_INVALIDA:pagina'
                 THEN 'OK    P13-C (2) la revisión responde solo el resumen (3 filas, 0 errores) y la página 2..2 trae solo la fila 3 con sus factores (F8 0,25, F11 0,75); más de 200 filas por página da CARGA_INVALIDA:pagina'
                 ELSE format('FALLA P13-C (2) revisión %s · página %s · 201 filas %s', m_q, m_q2, v_txt2) END;

  -- ---------- P13-C (3) · Un lote perdido: CARGA_INCOMPLETA y nada grabado ---
  SELECT format('%s/%s/%s/%s', (SELECT count(*) FROM calificaciones), (SELECT count(*) FROM factores), (SELECT count(*) FROM cargas_masivas),
                (SELECT count(*) FROM bitacora)) INTO m_txt;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  m_cp2 := gen_random_uuid();
  PERFORM preparar_lote_montos(m_cp2, 1, jsonb_build_array(m_filas -> 0, m_filas -> 1));
  PERFORM preparar_lote_montos(m_cp2, 4, jsonb_build_array(m_filas -> 2));
  v_txt := t_codigo(format('SELECT grabar_carga_preparada(%L, %L, %L, 3)', 'c3.csv', m_ruta, m_cp2))
           || ' ' || t_codigo(format('SELECT grabar_carga_preparada(%L, %L, %L, 4)', 'c3.csv', m_ruta, m_cp2))
           || ' ' || t_codigo(format('SELECT grabar_carga_preparada(%L, %L, %L, 2)', 'c3.csv', m_ruta, m_cp2));
  m_cp3 := gen_random_uuid();
  PERFORM preparar_lote_montos(m_cp3, 1, jsonb_build_array(m_filas -> 0, m_filas -> 1));
  v_txt := v_txt || ' ' || t_codigo(format('SELECT grabar_carga_preparada(%L, %L, %L, 3)', 'c3.csv', m_ruta, m_cp3));
  RESET ROLE;
  SELECT format('%s/%s/%s/%s', (SELECT count(*) FROM calificaciones), (SELECT count(*) FROM factores), (SELECT count(*) FROM cargas_masivas),
                (SELECT count(*) FROM bitacora)) INTO m_txt2;
  r := r || CASE WHEN v_txt = '22023|CARGA_INCOMPLETA:1 22023|CARGA_INCOMPLETA:1 22023|CARGA_INCOMPLETA:0 22023|CARGA_INCOMPLETA:1'
                      AND m_txt = m_txt2 AND NOT EXISTS (SELECT 1 FROM calificaciones WHERE instrumento = 'TM13R' AND secuencia_evento BETWEEN 170001 AND 170003)
                 THEN 'OK    P13-C (3) un lote perdido nunca se graba: con las filas 1, 2 y 4 el total 3 y el 4 dan CARGA_INCOMPLETA (falta 1), el total 2 también (sobra la 4) y una carga sin su último lote igual; nada se escribe'
                 ELSE format('FALLA P13-C (3) %s · antes %s · después %s', v_txt, m_txt, m_txt2) END;

  -- ---------- P13-C (4) · La carga ya no existe: CARGA_NO_ENCONTRADA ---
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  m_cp4 := gen_random_uuid();
  v_txt := t_codigo(format('SELECT grabar_carga_preparada(%L, %L, %L, 3)', 'c4.csv', m_ruta, m_cp4))
           || ' ' || t_codigo(format('SELECT pagina_carga_montos(%L, 1, 10)', m_cp4))
           || ' ' || t_codigo(format('SELECT revisar_carga_preparada(%L)', m_cp4))
           || ' ' || t_codigo(format('SELECT pagina_carga_montos(%L, 1, 10)', m_cp));   -- m_cp quedó reemplazada por las cargas de (3)
  RESET ROLE;
  r := r || CASE WHEN v_txt = 'P0002|CARGA_NO_ENCONTRADA P0002|CARGA_NO_ENCONTRADA P0002|CARGA_NO_ENCONTRADA P0002|CARGA_NO_ENCONTRADA'
                 THEN 'OK    P13-C (4) una carga que no existe o que otra carga reemplazó da CARGA_NO_ENCONTRADA al grabar, al pedir una página y al revisar'
                 ELSE format('FALLA P13-C (4) %s', v_txt) END;

  -- ---------- P13-C (5) · Limpieza sin pg_cron: una carga nueva borra las otras del analista y sus viejas ---
  -- Como postgres: una carga vieja de María (3 horas) y una de Andrés.
  m_cp4 := gen_random_uuid();
  INSERT INTO carga_preparacion (carga_id, posicion, fila, usuario_id, corredor_id, montos, creado_en)
  VALUES (m_cp4, 1, 2, MARIA::uuid, cx, '{}', now() - interval '3 hours');
  m_cp := gen_random_uuid();
  INSERT INTO carga_preparacion (carga_id, posicion, fila, usuario_id, corredor_id, montos)
  VALUES (m_cp, 1, 2, ANDRES::uuid, cy, '{}');
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  -- un segundo lote de una carga en curso no borra nada
  PERFORM preparar_lote_montos(m_cp3, 3, jsonb_build_array(m_filas -> 2));
  SELECT count(*) INTO n FROM carga_preparacion;                 -- m_cp3 (3) y la vieja (1); m_cp2 ya la borró m_cp3 en (3)
  m_cp2 := gen_random_uuid();
  PERFORM preparar_lote_montos(m_cp2, 1, m_filas);               -- carga nueva
  SELECT count(*) INTO v_n2 FROM carga_preparacion;
  RESET ROLE;
  r := r || CASE WHEN n = 4 AND v_n2 = 3
                      AND (SELECT count(*) FROM carga_preparacion WHERE carga_id = m_cp2) = 3
                      AND (SELECT count(*) FROM carga_preparacion WHERE carga_id = m_cp) = 1
                      AND NOT EXISTS (SELECT 1 FROM carga_preparacion WHERE carga_id = m_cp4)
                 THEN 'OK    P13-C (5) sin pg_cron: el segundo lote de una carga en curso no borra nada; una carga nueva borra las otras cargas de María y la suya de hace 3 horas, y la de Andrés sigue intacta'
                 ELSE format('FALLA P13-C (5) antes de la nueva %s (esperado 4) · después %s (esperado 3)', n, v_n2) END;

  -- ---------- P13-C (6) · Llave repetida entre dos lotes ---
  m_filas := (SELECT jsonb_agg(jsonb_build_object('fila', (g + 1)::text, 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TM13R',
                                                  'fec_pago', '05-08-2025', 'sec_eve', (171000 + CASE WHEN g = 1001 THEN 1 ELSE g END)::text,
                                                  'descripcion', 'C6 ' || g, 'montos', '{"8":"1"}'::jsonb) ORDER BY g)
                FROM generate_series(1, 1001) g);
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  m_cp := t_preparar_montos(m_filas);
  m_q := revisar_carga_preparada(m_cp);
  m_q2 := pagina_carga_montos(m_cp, 1001, 1);
  v_txt := t_codigo(format('SELECT grabar_carga_preparada(%L, %L, %L, 1001)', 'c6.csv', m_ruta, m_cp));
  RESET ROLE;
  r := r || CASE WHEN m_q ->> 'filas' = '1001' AND m_q -> 'filas_error' = '[1002]'::jsonb AND (m_q ->> 'filas_con_error')::int = 1
                      AND m_q2 -> 'errores' -> 0 ->> 'codigo' = 'LLAVE_REPETIDA' AND m_q2 -> 'errores' -> 0 ->> 'fila' = '1002'
                      AND m_q2 -> 'factores' = '[]'::jsonb AND v_txt = '22023|CARGA_CON_ERRORES:1'
                 THEN 'OK    P13-C (6) la llave de la fila 1002 (segundo lote) repite la de la fila 2 (primer lote): la revisión la marca con LLAVE_REPETIDA y el grabado responde CARGA_CON_ERRORES:1'
                 ELSE format('FALLA P13-C (6) revisión %s · página %s · grabar %s', m_q - 'filas_error', m_q2, v_txt) END;

  -- ---------- P13-C (7) · Límites de los lotes ---
  m_filas := (SELECT jsonb_agg(jsonb_build_object('fila', (g + 1)::text, 'montos', '{}'::jsonb)) FROM generate_series(1, 1001) g);
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  m_cp := gen_random_uuid();
  v_txt := t_codigo(format('SELECT preparar_lote_montos(%L, 1, %L::jsonb)', m_cp, m_filas))
           || ' ' || t_codigo(format('SELECT preparar_lote_montos(%L, 3000, %L::jsonb)', m_cp, '[{"fila":"2"},{"fila":"3"}]'))
           || ' ' || t_codigo(format('SELECT preparar_lote_montos(%L, 0, %L::jsonb)', m_cp, '[{"fila":"2"}]'))
           || ' ' || t_codigo(format('SELECT preparar_lote_montos(NULL, 1, %L::jsonb)', '[{"fila":"2"}]'));
  PERFORM preparar_lote_montos(m_cp, 1, '[{"fila":"2"}]');
  v_txt := v_txt || ' ' || t_codigo(format('SELECT preparar_lote_montos(%L, 2, %L::jsonb)', m_cp, '[{"fila":"2"}]'))
           || ' ' || t_codigo(format('SELECT preparar_lote_montos(%L, 1, %L::jsonb)', m_cp, '[{"fila":"3"}]'))
           || ' ' || t_codigo(format('SELECT preparar_lote_montos(%L, 2, %L::jsonb)', m_cp, jsonb_build_array(jsonb_build_object('fila', '3', 'descripcion', repeat('x', 1001)))));
  RESET ROLE;
  r := r || CASE WHEN v_txt = '22023|CARGA_INVALIDA:lote 22023|CARGA_DEMASIADO_GRANDE 22023|CARGA_DEMASIADO_GRANDE 22023|CARGA_INVALIDA:carga 22023|CARGA_INVALIDA:fila 22023|CARGA_INVALIDA:fila 22023|CARGA_INVALIDA:filas'
                 THEN 'OK    P13-C (7) límites: un lote de 1.001 filas, pasar de la posición 3.000 o empezar en 0, la carga sin id, una línea o una posición repetida entre lotes y un campo de más de 1.000 caracteres se rechazan con su código'
                 ELSE format('FALLA P13-C (7) %s', v_txt) END;

  -- ---------- P13-C (7b) · Adenda 17: la carga de montos admite 3.000 filas ---
  -- Borde: la posición 3.000 entra y la 3.001 no, en preparar, en grabar (total) y
  -- en el CHECK de carga_preparacion; el mensaje dice el nuevo máximo.
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  m_cp := gen_random_uuid();
  m_q := preparar_lote_montos(m_cp, 2001, (SELECT jsonb_agg(jsonb_build_object('fila', (2001 + g)::text)) FROM generate_series(1, 1000) g));
  m_cp2 := gen_random_uuid();
  v_txt := t_codigo(format('SELECT preparar_lote_montos(%L, 3001, %L::jsonb)', m_cp2, '[{"fila":"2"}]'))
           || ' ' || t_codigo(format('SELECT preparar_lote_montos(%L, 2002, %L::jsonb)', m_cp2,
                                     (SELECT jsonb_agg(jsonb_build_object('fila', (2002 + g)::text)) FROM generate_series(1, 1000) g)))
           || ' ' || t_codigo(format('SELECT grabar_carga_preparada(%L, %L, %L, 3001)', 'b7.csv', m_ruta, m_cp))
           || ' ' || t_codigo(format('SELECT grabar_carga_preparada(%L, %L, %L, 3000)', 'b7.csv', m_ruta, m_cp))
           || ' ' || t_codigo(format('INSERT INTO carga_preparacion (carga_id, posicion, fila, montos) VALUES (%L, 3001, 9999, %L)', m_cp, '{}'));
  BEGIN
    PERFORM preparar_lote_montos(m_cp2, 3001, '[{"fila":"2"}]');
    v_txt2 := 'sin_error';
  EXCEPTION WHEN OTHERS THEN
    v_txt2 := SQLERRM;
  END;
  SELECT count(*) INTO n FROM carga_preparacion WHERE carga_id = m_cp;
  PERFORM descartar_carga_preparada(m_cp);
  RESET ROLE;
  r := r || CASE WHEN m_q ->> 'total' = '1000' AND n = 1000
                      AND v_txt = '22023|CARGA_DEMASIADO_GRANDE 22023|CARGA_DEMASIADO_GRANDE 22023|CARGA_INVALIDA:total 22023|CARGA_INCOMPLETA:2000 23514|new row for relation "carga_preparacion" violates check constraint "carga_preparacion_posicion_check"'
                      AND v_txt2 = 'CARGA_DEMASIADO_GRANDE: la carga admite hasta 3.000 filas'
                 THEN 'OK    P13-C (7b) montos hasta 3.000 filas (adenda 17): las posiciones 2.001 a 3.000 entran; la 3.001 (sola o al final de un lote) da CARGA_DEMASIADO_GRANDE «hasta 3.000 filas»; grabar acepta total 3.000 (llega a CARGA_INCOMPLETA) y rechaza 3.001; el CHECK de posicion rechaza 3.001'
                 ELSE format('FALLA P13-C (7b) preparar %s (filas %s) · códigos %s · mensaje %s', m_q, n, v_txt, v_txt2) END;

  -- ---------- P11 · Adenda 6 de D27: la carga de FACTORES admite hasta 3.000 filas ---
  -- (validar_carga_factores; grabar_carga_factores pasa por ella). El mismo tope y
  -- el mismo mensaje que montos (adenda 17 de D31).
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_txt := t_codigo(format('SELECT validar_carga_factores(%L::jsonb)',
                           (SELECT jsonb_agg(jsonb_build_object('fila', (g + 1)::text)) FROM generate_series(1, 3000) g)))
           || ' ' || t_codigo(format('SELECT validar_carga_factores(%L::jsonb)',
                                     (SELECT jsonb_agg(jsonb_build_object('fila', (g + 1)::text)) FROM generate_series(1, 3001) g)));
  BEGIN
    PERFORM validar_carga_factores((SELECT jsonb_agg(jsonb_build_object('fila', (g + 1)::text)) FROM generate_series(1, 3001) g));
    v_txt2 := 'sin error';
  EXCEPTION WHEN OTHERS THEN
    v_txt2 := SQLERRM;
  END;
  RESET ROLE;
  r := r || CASE WHEN v_txt = 'sin_error 22023|CARGA_DEMASIADO_GRANDE' AND v_txt2 = 'CARGA_DEMASIADO_GRANDE: la carga admite hasta 3.000 filas'
                 THEN 'OK    P11 factores (adenda 6 de D27): validar_carga_factores acepta 3.000 filas y rechaza 3.001 con CARGA_DEMASIADO_GRANDE «hasta 3.000 filas», como montos'
                 ELSE format('FALLA P11 factores 3.000 / 3.001: %s · mensaje %s', v_txt, v_txt2) END;

  -- ---------- P13-C (8) · Grabar borra la carga preparada; descartar también ---
  m_filas := (SELECT jsonb_agg(jsonb_build_object('fila', (g + 1)::text, 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TM13R',
                                                  'fec_pago', '06-08-2025', 'sec_eve', (172000 + g)::text, 'descripcion', 'C8 ' || g,
                                                  'montos', '{"8":"1","11":"3"}'::jsonb))
                FROM generate_series(1, 3) g);
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  m_cp := t_preparar_montos(m_filas);
  m_q := grabar_carga_preparada('c8.csv', m_ruta, m_cp, 3);
  SELECT count(*) INTO n FROM carga_preparacion WHERE carga_id = m_cp;
  m_cp2 := t_preparar_montos(m_filas);
  PERFORM descartar_carga_preparada(m_cp2);
  SELECT count(*) INTO v_n2 FROM carga_preparacion WHERE carga_id = m_cp2;
  RESET ROLE;
  r := r || CASE WHEN (m_q ->> 'insertadas')::int = 3 AND n = 0 AND v_n2 = 0
                      AND (SELECT count(*) FROM calificaciones c JOIN factores f ON f.calificacion_id = c.id
                            WHERE c.instrumento = 'TM13R' AND c.secuencia_evento BETWEEN 172001 AND 172003 AND c.corredor_id = cx
                              AND ((f.columna = 8 AND f.factor = 0.25 AND f.monto = 1) OR (f.columna = 11 AND f.factor = 0.75 AND f.monto = 3))) = 6
                 THEN 'OK    P13-C (8) grabar_carga_preparada graba las 3 filas con montos y factores calculados por la base y borra la carga preparada; descartar_carga_preparada borra la otra'
                 ELSE format('FALLA P13-C (8) grabar %s · quedan %s · descartada quedan %s', m_q, n, v_n2) END;

  -- ---------- S2 · Andrés (Corredora Y) contra los datos de X (HU-02) ----
  PERFORM t_como(ANDRES);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM v_grilla_calificaciones WHERE instrumento = 'TJEEP';
  r := r || CASE WHEN n = 0 THEN 'OK    S2 Andrés no ve TJEEP de la Corredora X (ni en la vista)' ELSE 'FALLA S2 Andrés ve TJEEP' END;
  r := r || t_debe_fallar('S2 Andrés modifica un factor de TJEEP', ARRAY[
    $q$UPDATE factores SET factor = 0 WHERE columna = 8 AND calificacion_id IN (SELECT id FROM calificaciones WHERE instrumento = 'TJEEP')$q$]);
  r := r || t_debe_fallar('S2 Andrés elimina TJEEP', ARRAY[$q$DELETE FROM calificaciones WHERE instrumento = 'TJEEP'$q$]);
  RESET ROLE;

  -- ---------- H1–H12 · HU-02 Aislar la información de cada corredor ------
  -- Escenario 1 (ajuste local): María (Corredora X) ajusta la oficial COPEC.
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  -- La foto del INSERT (ct_bitacora_insert) es diferida: se toma al confirmar, con
  -- los factores ya grabados. El bloque corre en IMMEDIATE (línea de inicio), así que
  -- aquí se difiere y luego se vuelve a IMMEDIATE, que dispara el trigger como el COMMIT.
  SET CONSTRAINTS ct_bitacora_insert DEFERRED;
  BEGIN
    v_ajuste := ajustar_calificacion_oficial(v_copec, '{"8": 0.5, "11": 0.5}'::jsonb);
    r := r || 'OK    H1 María ajusta la oficial COPEC (crea la versión de Corredora X)'::text;
  EXCEPTION WHEN OTHERS THEN
    r := r || ('FALLA H1 ' || SQLERRM);
  END;
  SET CONSTRAINTS ct_bitacora_insert IMMEDIATE;
  SELECT count(*), max(origen::text), max(f08) INTO n, v_txt, v_num FROM v_calificaciones_vigentes WHERE instrumento = 'TCOPEC';
  r := r || CASE WHEN n = 1 AND v_txt = 'MANUAL' AND v_num = 0.5
                 THEN 'OK    H2 Corredora X ve solo su versión de COPEC (origen Manual, F8 = 0,5)'
                 ELSE format('FALLA H2 X ve %s filas, origen %s, F8 %s', n, v_txt, v_num) END;
  RESET ROLE;

  PERFORM t_como(ANDRES);
  SET LOCAL ROLE authenticated;
  SELECT count(*), max(origen::text), max(f08) INTO n, v_txt, v_num FROM v_calificaciones_vigentes WHERE instrumento = 'TCOPEC';
  r := r || CASE WHEN n = 1 AND v_txt = 'SISTEMA' AND v_num = 0.4
                 THEN 'OK    H3 Corredora Y sigue viendo la versión de la Bolsa (origen Sistema, F8 = 0,4)'
                 ELSE format('FALLA H3 Y ve %s filas, origen %s, F8 %s', n, v_txt, v_num) END;
  -- Escenario 2 (acceso indebido): Y consulta por id el registro de X.
  SELECT count(*) INTO n FROM calificaciones WHERE id = v_ajuste;
  r := r || CASE WHEN n = 0 THEN 'OK    H4 Y consulta por id el ajuste de X: 0 registros (tabla)' ELSE 'FALLA H4 Y ve el ajuste de X' END;
  SELECT count(*) INTO n FROM v_calificaciones_vigentes WHERE id = v_ajuste;
  r := r || CASE WHEN n = 0 THEN 'OK    H5 Y consulta por id el ajuste de X: 0 registros (vista)' ELSE 'FALLA H5 Y ve el ajuste de X en la vista' END;
  SELECT count(*) INTO n FROM factores WHERE calificacion_id = v_ajuste;
  r := r || CASE WHEN n = 0 THEN 'OK    H6 Y no ve los factores del ajuste de X' ELSE 'FALLA H6 Y ve factores de X' END;
  r := r || t_debe_fallar('H7 Y modifica el ajuste de X', ARRAY[
    format($q$UPDATE factores SET factor = 0 WHERE calificacion_id = %s$q$, v_ajuste)]);
  RESET ROLE;

  -- La oficial no cambió (RF-08: el ajuste no pisa el dato de la Bolsa)
  SELECT factor INTO v_num FROM factores WHERE calificacion_id = v_copec AND columna = 8;
  r := r || CASE WHEN v_num = 0.4 THEN 'OK    H8 la oficial COPEC sigue intacta (F8 = 0,4)' ELSE format('FALLA H8 la oficial cambió a %s', v_num) END;

  -- Ajustar de nuevo actualiza la misma versión (no duplica) y valida la suma
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_ajuste2 := ajustar_calificacion_oficial(v_copec, '{"8": 0.45, "11": 0.55}'::jsonb);
  SELECT count(*) INTO n FROM calificaciones WHERE calificacion_oficial_id = v_copec;
  r := r || CASE WHEN v_ajuste2 = v_ajuste AND n = 1 THEN 'OK    H9 ajustar de nuevo actualiza la misma versión (sin duplicar)'
                 ELSE format('FALLA H9 id %s vs %s, versiones %s', v_ajuste2, v_ajuste, n) END;
  r := r || t_debe_fallar('H10 ajuste con suma F8-F16 = 1,2', ARRAY[
    format($q$SELECT ajustar_calificacion_oficial(%s, '{"8": 0.6, "11": 0.6}'::jsonb)$q$, v_copec)]);
  r := r || t_debe_fallar('H10 ajustar algo que no es oficial', ARRAY[
    format($q$SELECT ajustar_calificacion_oficial(%s, '{}'::jsonb)$q$, v_ajuste)]);
  r := r || t_debe_fallar('H10 columna escrita como «08»', ARRAY[
    format($q$SELECT ajustar_calificacion_oficial(%s, '{"08": 0.5}'::jsonb)$q$, v_copec)]);
  RESET ROLE;
  -- H13 · adenda de D25, H-2: la llave de la oficial ya la ocupa una calificación propia de X (no ajuste)
  -- HU-10 (D28 C-6): la fila propia se graba ANTES de que la Bolsa publique la oficial.
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('TH13', 'AC', 'PRUEBA H13');
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  PERFORM ingresar_por_factores('{"ejercicio":"2025","mercado":"AC","instrumento":"TH13","fecha_pago":"01-08-2025","secuencia_evento":"139300","descripcion":"PROPIA H13"}',
                                '{"8":"1"}');
  RESET ROLE;
  PERFORM t_como(PAULA, 'aal2');
  INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
  VALUES (2025, 'AC', 'TH13', '2025-08-01', 139300, NULL, 'OFICIAL H13', 'SISTEMA', PAULA::uuid)
  RETURNING id INTO v_id;
  INSERT INTO factores (calificacion_id, columna, factor)
  SELECT v_id, s.numero, CASE s.numero WHEN 8 THEN 1 ELSE 0 END FROM columnas_sii s;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_txt := t_codigo(format($q$SELECT ajustar_calificacion_oficial(%s, '{"8": 0.5, "11": 0.5}'::jsonb)$q$, v_id));
  RESET ROLE;
  r := r || CASE WHEN v_txt = '22023|CALIFICACION_DUPLICADA' AND NOT EXISTS (SELECT 1 FROM calificaciones WHERE calificacion_oficial_id = v_id)
                 THEN 'OK    H13 ajustar una oficial cuya llave ya ocupa una calificación propia de la corredora responde CALIFICACION_DUPLICADA (no un éxito vacío)'
                 ELSE format('FALLA H13 %s', v_txt) END;

  -- Solo un analista ajusta (auditor y administrador no)
  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  r := r || t_debe_fallar('H11 el auditor ajusta una oficial', ARRAY[
    format($q$SELECT ajustar_calificacion_oficial(%s, '{"8": 0.5, "11": 0.5}'::jsonb)$q$, v_copec)]);
  SELECT count(*) INTO n FROM v_calificaciones_vigentes WHERE instrumento = 'TCOPEC';
  r := r || CASE WHEN n = 2 THEN 'OK    H11 el auditor ve ambas versiones de COPEC (oficial y de X)' ELSE format('FALLA H11 auditor ve %s', n) END;
  RESET ROLE;
  PERFORM t_como(PAULA, 'aal2');
  SET LOCAL ROLE authenticated;
  r := r || t_debe_fallar('H11 el administrador ajusta a nombre de una corredora', ARRAY[
    format($q$SELECT ajustar_calificacion_oficial(%s, '{"8": 0.5, "11": 0.5}'::jsonb)$q$, v_copec)]);
  RESET ROLE;

  -- La bitácora registró el ajuste con la usuaria y el origen
  SELECT count(*) INTO n FROM bitacora
   WHERE calificacion_id = v_ajuste AND accion = 'INSERT' AND usuario_id = MARIA::uuid AND origen = 'MANUAL'
     AND (valor_nuevo ->> 'calificacion_oficial_id')::bigint = v_copec
     AND valor_nuevo -> 'factores' ->> '8' = '0.50000000' AND valor_nuevo -> 'factores' ->> '11' = '0.50000000';
  r := r || CASE WHEN n = 1 THEN 'OK    H12 la bitácora registró el ajuste (María, Manual, enlazado a la oficial, foto con F8 y F11)'
                 ELSE 'FALLA H12 ajuste sin bitácora o con la foto incompleta' END;

  -- ---------- S3 · Jorge (auditor) ve todo y no modifica nada ---------
  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM bitacora;
  r := r || CASE WHEN n > 0 THEN format('OK    S3 Jorge lee la bitácora (%s registros)', n) ELSE 'FALLA S3 Jorge no ve la bitácora' END;
  r := r || t_debe_fallar('S3 Jorge elimina calificaciones', ARRAY[$q$DELETE FROM calificaciones$q$]);
  r := r || t_debe_fallar('S3 Jorge borra la bitácora', ARRAY[$q$DELETE FROM bitacora$q$]);
  RESET ROLE;

  -- ---------- S4 · Paula sin segundo factor (aal1) --------------------
  PERFORM t_como(PAULA, 'aal1');
  SET LOCAL ROLE authenticated;
  r := r || t_debe_fallar('S4 Paula publica una oficial sin MFA (aal1)', ARRAY[
    $q$INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
       VALUES (2025,'AC','TADP','2025-09-01',140002,NULL,'OFICIAL','SISTEMA',auth.uid())$q$]);
  RESET ROLE;

  -- ---------- S5 · Paula con segundo factor (aal2) --------------------
  PERFORM t_como(PAULA, 'aal2');
  SET LOCAL ROLE authenticated;
  BEGIN
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
    VALUES (2025,'AC','TADP','2025-09-01',140002,NULL,'OFICIAL','SISTEMA',auth.uid());
    r := r || 'OK    S5 Paula con MFA publica una calificación oficial'::text;
  EXCEPTION WHEN OTHERS THEN
    r := r || ('FALLA S5 Paula con MFA no pudo publicar: ' || SQLERRM);
  END;
  r := r || t_debe_fallar('S5 Paula modifica el ajuste de la Corredora Y', ARRAY[format($q$UPDATE calificaciones SET descripcion = 'X' WHERE corredor_id = %s$q$, cy)]);
  r := r || t_debe_fallar('S5 Paula elimina un usuario', ARRAY[$q$DELETE FROM usuarios WHERE correo = 'prueba.camila@nuam.test'$q$]);
  r := r || t_debe_fallar('S5 Paula elimina la columna SII 37', ARRAY[$q$DELETE FROM columnas_sii WHERE numero = 37$q$]);
  -- Desde HU-04 (D19) el estado de una cuenta solo cambia con admin_desactivar_usuario
  v_txt := t_error(format('SELECT admin_desactivar_usuario(%L)', ANDRES));
  SELECT count(*) INTO n FROM usuarios WHERE id = ANDRES::uuid AND NOT activo;
  r := r || CASE WHEN v_txt = 'sin_error' AND n = 1 THEN 'OK    S5 Paula desactiva a Andrés (admin_desactivar_usuario)'
                 ELSE format('FALLA S5 Paula no pudo desactivar a Andrés: %s', v_txt) END;
  RESET ROLE;

  -- ---------- S6 · Inactivos y anónimo no ven nada --------------------
  PERFORM t_como(ANDRES);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM calificaciones;
  r := r || CASE WHEN n = 0 THEN 'OK    S6 Andrés desactivado no ve calificaciones' ELSE format('FALLA S6 Andrés desactivado ve %s', n) END;
  RESET ROLE;
  PERFORM t_como(CAMILA);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM calificaciones;
  r := r || CASE WHEN n = 0 THEN 'OK    S6 Camila inactiva no ve calificaciones' ELSE format('FALLA S6 Camila ve %s', n) END;
  RESET ROLE;
  PERFORM t_como(NULL);
  SET LOCAL ROLE anon;
  r := r || t_debe_fallar('S6 anónimo lee calificaciones', ARRAY[$q$SELECT 1 FROM calificaciones$q$]);
  r := r || t_debe_fallar('S6 anónimo ejecuta calcular_factores', ARRAY[$q$SELECT * FROM calcular_factores('{"8":1}')$q$]);
  RESET ROLE;

  -- ---------- P6/P7/S7 · Bitácora --------------------------------------
  PERFORM t_como(MARIA);
  DELETE FROM calificaciones WHERE instrumento = 'TJEEP';
  SELECT count(*) INTO n FROM bitacora WHERE accion = 'DELETE' AND valor_anterior ->> 'instrumento' = 'TJEEP'
                                         AND valor_anterior -> 'factores' ->> '8' IS NOT NULL;
  r := r || CASE WHEN n = 1 THEN 'OK    P6 eliminar TJEEP guarda la foto completa con factores' ELSE 'FALLA P6 sin foto en bitácora' END;
  SELECT count(*) INTO n FROM bitacora WHERE usuario_id = MARIA::uuid AND accion = 'INSERT';
  r := r || CASE WHEN n >= 1 THEN 'OK    S7 la bitácora registra el INSERT de María con su usuario' ELSE 'FALLA S7 INSERT de María sin registrar' END;
  r := r || t_debe_fallar('P8 UPDATE sobre la bitácora', ARRAY[$q$UPDATE bitacora SET accion = 'INSERT'$q$]);
  r := r || t_debe_fallar('P8 DELETE sobre la bitácora', ARRAY[$q$DELETE FROM bitacora$q$]);

  -- ---------- C1–C5 · Consentimiento del primer ingreso (pantalla 04) --
  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  BEGIN
    v_txt := registrar_consentimiento()::text;
    r := r || 'OK    C1 Jorge registra su consentimiento'::text;
  EXCEPTION WHEN OTHERS THEN
    r := r || ('FALLA C1 ' || SQLERRM);
  END;
  BEGIN
    r := r || CASE WHEN registrar_consentimiento()::text = v_txt
                   THEN 'OK    C2 aceptar de nuevo no cambia la fecha original'
                   ELSE 'FALLA C2 la fecha de consentimiento cambió' END;
  EXCEPTION WHEN OTHERS THEN
    r := r || ('FALLA C2 ' || SQLERRM);
  END;
  RESET ROLE;
  SELECT count(*) INTO n FROM usuarios WHERE correo LIKE 'prueba.%@nuam.test' AND consentimiento_en IS NOT NULL;
  r := r || CASE WHEN n = 1 THEN 'OK    C3 solo cambió la fila de Jorge' ELSE format('FALLA C3 %s filas con consentimiento', n) END;
  PERFORM t_como(CAMILA);
  SET LOCAL ROLE authenticated;
  r := r || t_debe_fallar('C4 Camila (inactiva) registra consentimiento', ARRAY[$q$SELECT registrar_consentimiento()$q$]);
  RESET ROLE;
  PERFORM t_como(NULL);
  SET LOCAL ROLE anon;
  r := r || t_debe_fallar('C5 anónimo registra consentimiento', ARRAY[$q$SELECT registrar_consentimiento()$q$]);
  RESET ROLE;

  -- ---------- B1–B3 · HU-03 Bitácora de cambios -------------------------
  -- B1 · Escenario 1 exacto: María modifica el factor 8 de una calificación de su corredora.
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  UPDATE factores SET factor = 0.42 WHERE calificacion_id = v_ajuste AND columna = 8;
  RESET ROLE;
  SELECT * INTO v_b FROM bitacora WHERE calificacion_id = v_ajuste AND accion = 'UPDATE' ORDER BY id DESC LIMIT 1;
  r := r || CASE WHEN v_b.fecha_hora IS NOT NULL AND v_b.usuario_id = MARIA::uuid AND v_b.corredor_id = cx
                      AND v_b.origen = 'MANUAL' AND v_b.valor_anterior ->> 'columna' = '8'
                      AND (v_b.valor_anterior ->> 'factor')::numeric = 0.45 AND (v_b.valor_nuevo ->> 'factor')::numeric = 0.42
                 THEN 'OK    B1 la bitácora guarda fecha, María, Corredora X, UPDATE, origen y F8 0,45 → 0,42'
                 ELSE format('FALLA B1 %s', row_to_json(v_b)) END;

  -- B2 · Escenario 2: nadie modifica, elimina ni vacía la bitácora.
  FOREACH v_rol IN ARRAY ARRAY['analista', 'auditor', 'administrador'] LOOP
    IF v_rol = 'analista' THEN PERFORM t_como(MARIA);
    ELSIF v_rol = 'auditor' THEN PERFORM t_como(JORGE);
    ELSE PERFORM t_como(PAULA, 'aal2'); END IF;
    SET LOCAL ROLE authenticated;
    r := r || t_debe_fallar('B2 ' || v_rol || ' modifica la bitácora', ARRAY[$q$UPDATE bitacora SET accion = 'INSERT'$q$]);
    r := r || t_debe_fallar('B2 ' || v_rol || ' elimina de la bitácora', ARRAY[$q$DELETE FROM bitacora$q$]);
    r := r || t_debe_fallar('B2 ' || v_rol || ' vacía la bitácora (TRUNCATE)', ARRAY[$q$TRUNCATE bitacora$q$]);
    RESET ROLE;
  END LOOP;
  -- Incluso el dueño de la tabla (rol de la migración) choca con el trigger de sentencia.
  r := r || t_debe_fallar('B2 el dueño de la tabla vacía la bitácora (TRUNCATE)', ARRAY[$q$TRUNCATE bitacora$q$]);

  -- B3 · v_bitacora: instrumento de una calificación de corredora y de una eliminada.
  SELECT calificacion_id INTO v_jeep FROM bitacora WHERE accion = 'DELETE' AND valor_anterior ->> 'instrumento' = 'TJEEP';
  FOREACH v_rol IN ARRAY ARRAY['auditor', 'administrador'] LOOP
    IF v_rol = 'auditor' THEN PERFORM t_como(JORGE); ELSE PERFORM t_como(PAULA, 'aal2'); END IF;
    SET LOCAL ROLE authenticated;
    SELECT count(*) INTO n FROM v_bitacora
     WHERE calificacion_id = v_ajuste AND instrumento = 'TCOPEC' AND usuario_nombre = 'María (prueba)'
       AND corredor_nombre = 'PRUEBA Corredora X';
    r := r || CASE WHEN n >= 2 THEN format('OK    B3 %s ve el instrumento y los nombres del ajuste de Corredora X (%s filas)', v_rol, n)
                   ELSE format('FALLA B3 %s ve %s filas del ajuste de X', v_rol, n) END;
    SELECT count(*) INTO n FROM v_bitacora WHERE calificacion_id = v_jeep AND instrumento = 'TJEEP' AND ejercicio = 2025;
    r := r || CASE WHEN n = 2 THEN format('OK    B3 %s ve el instrumento de una calificación eliminada (INSERT y DELETE)', v_rol)
                   ELSE format('FALLA B3 %s ve %s filas de la eliminada', v_rol, n) END;
    RESET ROLE;
  END LOOP;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM v_bitacora;
  r := r || CASE WHEN n = 0 THEN 'OK    B3 la analista ve 0 filas en v_bitacora' ELSE format('FALLA B3 la analista ve %s filas', n) END;
  RESET ROLE;

  -- B3b · D17: un UPDATE de cabecera que cambia el instrumento muestra el instrumento NUEVO.
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('TCOPEC2', 'AC', 'PRUEBA COPEC 2');
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  UPDATE calificaciones SET instrumento = 'TCOPEC2' WHERE id = v_ajuste;
  RESET ROLE;
  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  SELECT instrumento INTO v_txt FROM v_bitacora
   WHERE calificacion_id = v_ajuste AND accion = 'UPDATE' AND valor_nuevo ? 'instrumento'
   ORDER BY id DESC LIMIT 1;
  r := r || CASE WHEN v_txt = 'TCOPEC2' THEN 'OK    B3b el UPDATE que cambia el instrumento se muestra con el instrumento nuevo (TCOPEC2)'
                 ELSE format('FALLA B3b muestra %s', coalesce(v_txt, 'nada')) END;
  RESET ROLE;

  -- B3c · D17 (14-nov): después, un UPDATE que solo cambia la descripción muestra la llave VIGENTE (TCOPEC2).
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  UPDATE calificaciones SET descripcion = 'PRUEBA B3c SOLO DESCRIPCION' WHERE id = v_ajuste;
  RESET ROLE;
  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  SELECT instrumento INTO v_txt FROM v_bitacora
   WHERE calificacion_id = v_ajuste AND accion = 'UPDATE' AND valor_nuevo ->> 'descripcion' = 'PRUEBA B3c SOLO DESCRIPCION';
  r := r || CASE WHEN v_txt = 'TCOPEC2' THEN 'OK    B3c el UPDATE posterior que solo cambia la descripción muestra TCOPEC2'
                 ELSE format('FALLA B3c muestra %s', coalesce(v_txt, 'nada')) END;
  RESET ROLE;

  -- B3e · un UPDATE de factor muestra la llave vigente completa (instrumento, mercado, ejercicio, secuencia).
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  UPDATE factores SET factor = 0.40, monto = 9999999999.99999999 WHERE calificacion_id = v_ajuste AND columna = 8;
  RESET ROLE;
  SELECT format('%s|%s|%s|%s', instrumento, mercado, ejercicio, secuencia_evento) INTO v_txt2
    FROM calificaciones WHERE id = v_ajuste;
  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  SELECT format('%s|%s|%s|%s', instrumento, mercado, ejercicio, secuencia_evento), valor_nuevo INTO v_txt, v_json
    FROM v_bitacora
   WHERE calificacion_id = v_ajuste AND accion = 'UPDATE' AND valor_nuevo ? 'columna'
   ORDER BY id DESC LIMIT 1;
  r := r || CASE WHEN v_txt = v_txt2 AND v_txt LIKE 'TCOPEC2|%'
                 THEN format('OK    B3e el UPDATE de un factor muestra la llave vigente (%s)', v_txt)
                 ELSE format('FALLA B3e muestra %s y la vigente es %s', coalesce(v_txt, 'nada'), v_txt2) END;

  -- B3f · RNF-02: los números salen como string con su texto exacto (en la vista y en la función).
  r := r || CASE WHEN jsonb_typeof(v_json -> 'factor') = 'string' AND v_json ->> 'factor' = '0.40000000'
                      AND v_json ->> 'monto' = '9999999999.99999999' AND v_json ->> 'columna' = '8'
                 THEN 'OK    B3f v_bitacora entrega el factor "0.40000000" y el monto "9999999999.99999999" como strings exactos'
                 ELSE format('FALLA B3f la vista entrega %s', v_json) END;
  r := r || CASE WHEN json_numeros_exactos(
                        '{"factores": {"8": 0.60000000, "11": 0}, "monto": 12345678901.12345678, "n": -3,
                          "lista": [1.50, {"x": -0.10000000}], "b": true, "t": "0.5", "nada": null}'::jsonb)
                      = '{"factores": {"8": "0.60000000", "11": "0"}, "monto": "12345678901.12345678", "n": "-3",
                          "lista": ["1.50", {"x": "-0.10000000"}], "b": true, "t": "0.5", "nada": null}'::jsonb
                      AND json_numeros_exactos(NULL) IS NULL
                 THEN 'OK    B3f json_numeros_exactos convierte 0.60000000 en "0.60000000" en objetos y arreglos anidados, sin perder dígitos'
                 ELSE 'FALLA B3f json_numeros_exactos no conserva el texto exacto' END;
  RESET ROLE;

  -- B3d · al eliminar la calificación, la fila del DELETE muestra el instrumento vigente (TCOPEC2).
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  DELETE FROM calificaciones WHERE id = v_ajuste;
  RESET ROLE;
  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  SELECT instrumento INTO v_txt FROM v_bitacora WHERE calificacion_id = v_ajuste AND accion = 'DELETE';
  r := r || CASE WHEN v_txt = 'TCOPEC2' THEN 'OK    B3d la fila del DELETE muestra el instrumento vigente (TCOPEC2)'
                 ELSE format('FALLA B3d muestra %s', coalesce(v_txt, 'nada')) END;
  -- B3f · la foto completa del DELETE también trae los factores anidados como strings exactos.
  SELECT valor_anterior INTO v_json FROM v_bitacora WHERE calificacion_id = v_ajuste AND accion = 'DELETE';
  r := r || CASE WHEN jsonb_typeof(v_json -> 'factores' -> '8') = 'string' AND v_json -> 'factores' ->> '8' = '0.40000000'
                      AND jsonb_typeof(v_json -> 'ejercicio') = 'string'
                 THEN 'OK    B3f la foto del DELETE trae factores.8 = "0.40000000" (string anidado)'
                 ELSE format('FALLA B3f la foto del DELETE trae %s', v_json -> 'factores') END;
  RESET ROLE;

  -- B3g · la foto del INSERT como queda en producción (B7): el trigger diferido se dispara
  -- al confirmar, con los factores ya grabados. Sin t_debe_fallar entre DEFERRED e IMMEDIATE.
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('TB3G', 'AC', 'PRUEBA B3G');
  INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
  VALUES (2025, 'AC', 'TB3G', '2025-06-30', 137300, NULL, 'OFICIAL B3G', 'SISTEMA', PAULA::uuid)
  RETURNING id INTO v_id;
  INSERT INTO factores (calificacion_id, columna, factor)
  SELECT v_id, s.numero, CASE s.numero WHEN 8 THEN 0.6 WHEN 11 THEN 0.4 ELSE 0 END FROM columnas_sii s;
  SET CONSTRAINTS ct_bitacora_insert DEFERRED;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_ajuste2 := ajustar_calificacion_oficial(v_id, '{}'::jsonb);
  RESET ROLE;
  SET CONSTRAINTS ct_bitacora_insert IMMEDIATE;   -- dispara aquí el trigger pendiente, como el COMMIT
  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM v_bitacora
   WHERE calificacion_id = v_ajuste2 AND accion = 'INSERT' AND origen = 'MANUAL'
     AND usuario_nombre = 'María (prueba)' AND instrumento = 'TB3G'
     AND jsonb_typeof(valor_nuevo -> 'factores' -> '8') = 'string'
     AND valor_nuevo -> 'factores' ->> '8' = '0.60000000'
     AND valor_nuevo -> 'factores' ->> '11' = '0.40000000';
  r := r || CASE WHEN n = 1 THEN 'OK    B3g la foto del INSERT al confirmar: Creó, Manual, María, TB3G y factores.8 = "0.60000000"'
                 ELSE format('FALLA B3g %s filas con la foto completa', n) END;
  RESET ROLE;

  -- B7 · La pantalla de la bitácora pide la página con count=exact (consulta.ts).
  -- PostgREST cuenta con «SELECT 1 FROM v_bitacora WHERE …» sobre TODO el rango.
  -- Ese conteo no puede leer la fila completa de cada registro: con el volumen de
  -- las mediciones de la Z-13 (más de 60.000 registros en la semana) leía ~39.000
  -- bloques del heap y superaba los 8 s del rol authenticated (500 del 9-dic).
  -- Se mide con el volumen REAL de la nube: la bitácora es inmutable, así que el
  -- rango fijo 1-dic a 10-dic no cambia. Si no hay volumen, la prueba falla (no pasa en vacío).
  -- Tope de 10.000 bloques: tras transacciones revertidas grandes el mapa de visibilidad se
  -- pierde hasta el VACUUM (5.185 bloques medidos el 10-dic); el defecto original leía ~39.000.
  SELECT count(*) INTO n FROM bitacora WHERE fecha_hora >= '2026-12-01T03:00Z' AND fecha_hora < '2026-12-10T03:00Z';
  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  FOR i IN 1..3 LOOP
    v_txt := (ARRAY['',                                                -- la semana sin filtros (la pantalla al abrir)
                    $f$ AND "public"."v_bitacora"."accion" = 'DELETE'$f$,  -- filtro Acción
                    $f$ AND "public"."v_bitacora"."corredor_id" IS NULL$f$  -- filtro «Bolsa (sin corredora)»
                   ])[i];
    v_txt2 := (ARRAY['sin filtros', 'y Acción = Eliminó', 'y Bolsa (sin corredora)'])[i];
    v_json := t_plan(format($q$
      WITH pgrst_source AS ( SELECT "public"."v_bitacora".* FROM "public"."v_bitacora"
        WHERE "public"."v_bitacora"."fecha_hora" >= '2026-12-01T03:00Z' AND "public"."v_bitacora"."fecha_hora" < '2026-12-10T03:00Z'%1$s
        ORDER BY "public"."v_bitacora"."fecha_hora" DESC, "public"."v_bitacora"."id" DESC LIMIT 50 OFFSET 0 ),
      pgrst_source_count AS ( SELECT 1 FROM "public"."v_bitacora"
        WHERE "public"."v_bitacora"."fecha_hora" >= '2026-12-01T03:00Z' AND "public"."v_bitacora"."fecha_hora" < '2026-12-10T03:00Z'%1$s )
      SELECT (SELECT pg_catalog.count(*) FROM pgrst_source_count) AS total_result_set,
             pg_catalog.count(_postgrest_t) AS page_total, coalesce(json_agg(_postgrest_t), '[]') AS body
        FROM ( SELECT * FROM pgrst_source ) _postgrest_t$q$, v_txt));
    v_n2 := (v_json #>> '{Plan,Shared Hit Blocks}')::bigint + (v_json #>> '{Plan,Shared Read Blocks}')::bigint;
    r := r || CASE WHEN n >= 50000 AND v_n2 <= 10000
                   THEN format('OK    B7 la bitácora con count=exact %s lee %s bloques con %s registros en el rango (máximo 10.000)', v_txt2, v_n2, n)
                   ELSE format('FALLA B7 la bitácora con count=exact %s lee %s bloques con %s registros en el rango (máximo 10.000; mínimo 50.000 registros)', v_txt2, v_n2, n) END;
  END LOOP;
  RESET ROLE;

  -- B11 · La llave vigente (D17) no recorre toda la historia (20261211140000).
  -- Ningún UPDATE trae la llave en su foto, así que se busca hacia atrás. La
  -- calificación 170 tiene más de 60 UPDATE después de su único INSERT: antes
  -- de la migración su página leía 9.647 bloques; con el índice parcial y la
  -- llave calculada en la vista, 1.143. Tope de 3.000. La bitácora es inmutable,
  -- así que el caso no cambia; si no hay historia, la prueba falla (no pasa en vacío).
  SELECT count(*) INTO n FROM bitacora WHERE calificacion_id = 170 AND accion = 'UPDATE';
  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  v_json := t_plan($q$
    SELECT * FROM public.v_bitacora
     WHERE fecha_hora >= '2026-11-01T03:00Z' AND fecha_hora < '2027-01-01T03:00Z'
       AND accion = 'UPDATE' AND calificacion_id = 170
     ORDER BY fecha_hora DESC, id DESC LIMIT 50$q$);
  RESET ROLE;
  v_n2 := (v_json #>> '{Plan,Shared Hit Blocks}')::bigint + (v_json #>> '{Plan,Shared Read Blocks}')::bigint;
  f8 := (v_json #>> '{Plan,Actual Rows}')::numeric;
  r := r || CASE WHEN n >= 60 AND f8 = 50 AND v_n2 <= 3000
                 THEN format('OK    B11 la página de UPDATE de la calificación 170 (%s UPDATE en su historia) lee %s bloques (máximo 3.000; antes 9.647)', n, v_n2)
                 ELSE format('FALLA B11 la página de UPDATE de la calificación 170 lee %s bloques con %s filas (máximo 3.000; mínimo 60 UPDATE en la historia, hay %s)', v_n2, f8, n) END;

  -- B12 · Sesión no vigente: la vista corta al inicio (20261211140000).
  -- Jorge con un session_id que no existe: mi_rol() es NULL y la RLS da falso.
  -- Antes, la página de la semana recorría todo el rango antes de devolver 0
  -- filas (58.649 bloques, 20 s) y la app recibía un 500 por el statement_timeout
  -- de 8 s. Ahora la condición de la vista se evalúa una vez y no se lee el índice.
  PERFORM set_config('request.jwt.claim.sub', JORGE, true),
          set_config('request.jwt.claims', json_build_object('sub', JORGE, 'role', 'authenticated', 'aal', 'aal1',
                                                            'session_id', 'b1000000-0000-4000-8000-00000000b010')::text, true);
  SET LOCAL ROLE authenticated;
  v_json := t_plan($q$
    WITH pgrst_source AS ( SELECT "public"."v_bitacora".* FROM "public"."v_bitacora"
      WHERE "public"."v_bitacora"."fecha_hora" >= '2026-12-01T03:00Z' AND "public"."v_bitacora"."fecha_hora" < '2026-12-10T03:00Z'
      ORDER BY "public"."v_bitacora"."fecha_hora" DESC, "public"."v_bitacora"."id" DESC LIMIT 50 OFFSET 0 ),
    pgrst_source_count AS ( SELECT 1 FROM "public"."v_bitacora"
      WHERE "public"."v_bitacora"."fecha_hora" >= '2026-12-01T03:00Z' AND "public"."v_bitacora"."fecha_hora" < '2026-12-10T03:00Z' )
    SELECT (SELECT pg_catalog.count(*) FROM pgrst_source_count) AS total_result_set,
           pg_catalog.count(_postgrest_t) AS page_total, coalesce(json_agg(_postgrest_t), '[]') AS body
      FROM ( SELECT * FROM pgrst_source ) _postgrest_t$q$);
  SELECT count(*) INTO n FROM v_bitacora WHERE fecha_hora >= '2026-12-01T03:00Z' AND fecha_hora < '2026-12-10T03:00Z';
  RESET ROLE;
  v_n2 := (v_json #>> '{Plan,Shared Hit Blocks}')::bigint + (v_json #>> '{Plan,Shared Read Blocks}')::bigint;
  f8 := (v_json ->> 'Execution Time')::numeric;
  r := r || CASE WHEN n = 0 AND v_n2 <= 50 AND f8 < 1000
                 THEN format('OK    B12 con la sesión no vigente la bitácora devuelve 0 filas leyendo %s bloques en %s ms (máximo 50 bloques y 1 s)', v_n2, round(f8, 1))
                 ELSE format('FALLA B12 con la sesión no vigente la bitácora devuelve %s filas, lee %s bloques y tarda %s ms (máximo 50 bloques y 1 s)', n, v_n2, round(f8, 1)) END;

  -- B8 · Sin JOIN, v_bitacora es una vista simple y Postgres la marca como
  -- actualizable (db:types le genera Insert/Update). Lo que la protege es el
  -- permiso: authenticated solo tiene SELECT. INSERT, UPDATE y DELETE sobre la
  -- vista deben chocar con «permission denied for view v_bitacora» (42501) para
  -- los tres roles. El control da GRANT de escritura (revertido) y comprueba que
  -- la prueba lo detecta: con el GRANT, ninguna sentencia se rechaza en la vista.
  SELECT max(id) INTO v_id FROM bitacora;
  FOR i IN 1..3 LOOP
    IF i = 1 THEN PERFORM t_como(JORGE); v_txt2 := 'el auditor';
    ELSIF i = 2 THEN PERFORM t_como(PAULA, 'aal2'); v_txt2 := 'la administradora (aal2)';
    ELSE PERFORM t_como(MARIA); v_txt2 := 'la analista'; END IF;
    SET LOCAL ROLE authenticated;
    SELECT string_agg(x.op || ': ' || x.res, ' · ') FILTER (WHERE x.res <> 'vista'), count(*) FILTER (WHERE x.res = 'vista')
      INTO v_txt, n
      FROM (VALUES
        ('INSERT', t_escribe_vista($q$INSERT INTO public.v_bitacora (accion, origen) VALUES ('INSERT', 'MANUAL')$q$)),
        ('UPDATE', t_escribe_vista(format($q$UPDATE public.v_bitacora SET accion = 'DELETE' WHERE id = %s$q$, v_id))),
        ('DELETE', t_escribe_vista(format($q$DELETE FROM public.v_bitacora WHERE id = %s$q$, v_id)))) AS x(op, res);
    RESET ROLE;
    r := r || CASE WHEN n = 3 THEN format('OK    B8 %s no puede insertar, modificar ni eliminar por v_bitacora (42501 en la vista)', v_txt2)
                   ELSE format('FALLA B8 %s escribe o choca en otro lado por v_bitacora: %s', v_txt2, v_txt) END;
  END LOOP;
  -- Control: con GRANT de escritura a la vista, B8 tiene que dejar de ver el rechazo.
  GRANT INSERT, UPDATE, DELETE ON public.v_bitacora TO authenticated;
  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  SELECT count(*) FILTER (WHERE x.res = 'vista') INTO n
    FROM (VALUES
      (t_escribe_vista($q$INSERT INTO public.v_bitacora (accion, origen) VALUES ('INSERT', 'MANUAL')$q$)),
      (t_escribe_vista(format($q$UPDATE public.v_bitacora SET accion = 'DELETE' WHERE id = %s$q$, v_id))),
      (t_escribe_vista(format($q$DELETE FROM public.v_bitacora WHERE id = %s$q$, v_id)))) AS x(res);
  RESET ROLE;
  REVOKE INSERT, UPDATE, DELETE ON public.v_bitacora FROM authenticated;
  r := r || CASE WHEN n = 0 THEN 'OK    B8 control: con GRANT de escritura a la vista, B8 lo detecta (0 de 3 rechazos en la vista)'
                 ELSE format('FALLA B8 control: con GRANT de escritura, %s de 3 siguen rechazadas en la vista; la prueba no lo detectaría', n) END;

  -- ---------- S8 · RF-02: cerrar sesión invalida el token anterior -----
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM calificaciones;
  r := r || CASE WHEN n > 0 THEN format('OK    S8 con sesión vigente María ve %s calificaciones', n) ELSE 'FALLA S8 María no ve nada con sesión vigente' END;
  RESET ROLE;
  DELETE FROM auth.sessions WHERE id = MARIA::uuid;          -- lo que hace signOut() en el servidor
  SET LOCAL ROLE authenticated;                              -- mismo JWT de antes (sub y session_id intactos)
  SELECT count(*) INTO n FROM calificaciones;
  r := r || CASE WHEN n = 0 THEN 'OK    S8 tras cerrar sesión, el token anterior no ve calificaciones' ELSE format('FALLA S8 token revocado ve %s calificaciones', n) END;
  SELECT count(*) INTO n FROM usuarios;
  r := r || CASE WHEN n = 0 THEN 'OK    S8 tras cerrar sesión, el token anterior no lee ni su perfil' ELSE format('FALLA S8 token revocado lee %s usuarios', n) END;
  r := r || t_debe_fallar('S8 token revocado ingresa una calificación', ARRAY[
    format($q$INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
              VALUES (2025,'AC','TADP','2025-10-01',140100,%s,'TRAS LOGOUT','MANUAL',auth.uid())$q$, cx)]);
  RESET ROLE;

  -- ---------- U1–U7 · D12: una sola sesión a la vez y 30 min de inactividad ----
  -- Jorge ya tiene una sesión vigente (id = JORGE). Intenta abrir otra en un segundo navegador.
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
  VALUES ('b2222222-0000-4000-8000-000000000003', JORGE::uuid, now(), now());
  PERFORM set_config('request.jwt.claim.sub', JORGE, true), set_config('request.jwt.claims', json_build_object('sub', JORGE, 'role', 'authenticated', 'aal', 'aal1',
                     'session_id', 'b2222222-0000-4000-8000-000000000003')::text, true);
  SET LOCAL ROLE authenticated;
  v_txt := registrar_actividad('Edge en Windows', false) ->> 'estado';
  r := r || CASE WHEN v_txt = 'otra_sesion' THEN 'OK    U1 segundo navegador de Jorge recibe «otra_sesion»' ELSE 'FALLA U1 estado ' || coalesce(v_txt, 'nulo') END;
  SELECT count(*) INTO n FROM calificaciones;
  r := r || CASE WHEN n = 0 THEN 'OK    U1 el segundo navegador no ve calificaciones' ELSE format('FALLA U1 segundo navegador ve %s', n) END;
  RESET ROLE;

  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM calificaciones;
  r := r || CASE WHEN n > 0 THEN 'OK    U2 la primera sesión de Jorge sigue funcionando' ELSE 'FALLA U2 la primera sesión perdió acceso' END;
  RESET ROLE;

  -- La primera sesión queda abandonada: 31 minutos sin actividad.
  UPDATE sesiones_actividad SET ultima_actividad = now() - interval '31 minutes' WHERE session_id = JORGE::uuid;
  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM calificaciones;
  r := r || CASE WHEN n = 0 THEN 'OK    U3 tras 30 min sin actividad la sesión deja de ver datos' ELSE format('FALLA U3 sesión inactiva ve %s', n) END;
  RESET ROLE;

  PERFORM set_config('request.jwt.claim.sub', JORGE, true), set_config('request.jwt.claims', json_build_object('sub', JORGE, 'role', 'authenticated', 'aal', 'aal1',
                     'session_id', 'b2222222-0000-4000-8000-000000000003')::text, true);
  SET LOCAL ROLE authenticated;
  v_txt := registrar_actividad('Edge en Windows', false) ->> 'estado';
  SELECT count(*) INTO n FROM calificaciones;
  RESET ROLE;
  r := r || CASE WHEN v_txt = 'vigente' AND n > 0 THEN 'OK    U4 con la otra sesión abandonada, el segundo navegador entra'
                 ELSE format('FALLA U4 estado %s, ve %s', v_txt, n) END;
  SELECT count(*) INTO n FROM auth.sessions WHERE id = JORGE::uuid;
  r := r || CASE WHEN n = 0 THEN 'OK    U5 la sesión abandonada se eliminó (y sus refresh tokens)' ELSE 'FALLA U5 la sesión abandonada sigue' END;

  -- La sesión nueva también queda inactiva: al informar actividad se cierra.
  UPDATE sesiones_actividad SET ultima_actividad = now() - interval '31 minutes' WHERE session_id = 'b2222222-0000-4000-8000-000000000003';
  PERFORM set_config('request.jwt.claim.sub', JORGE, true), set_config('request.jwt.claims', json_build_object('sub', JORGE, 'role', 'authenticated', 'aal', 'aal1',
                     'session_id', 'b2222222-0000-4000-8000-000000000003')::text, true);
  SET LOCAL ROLE authenticated;
  v_txt := registrar_actividad('Edge en Windows', true) ->> 'estado';
  RESET ROLE;
  SELECT count(*) INTO n FROM auth.sessions WHERE id = 'b2222222-0000-4000-8000-000000000003';
  r := r || CASE WHEN v_txt = 'inactiva' AND n = 0 THEN 'OK    U6 una acción tras 30 min de inactividad cierra la sesión'
                 ELSE format('FALLA U6 estado %s, sesiones %s', v_txt, n) END;

  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  r := r || t_debe_fallar('U7 un usuario lee la tabla de actividad directamente', ARRAY[$q$SELECT 1 FROM sesiones_actividad$q$]);
  RESET ROLE;


  -- =================================================================
  -- HU-04 · Cuentas (D19 y su adenda del 15-nov) · R1–R3, A1–A6
  -- =================================================================
  -- ---------- R · RUT válidos en las dos tablas ----------------------
  SELECT count(*) INTO n    FROM usuarios   WHERE NOT rut_valido(rut);
  SELECT count(*) INTO v_n2 FROM corredores WHERE NOT rut_valido(rut);
  r := r || CASE WHEN n = 0 AND v_n2 = 0 THEN 'OK    R1 todos los RUT de usuarios y corredoras son válidos (sin NOT VALID)'
                 ELSE format('FALLA R1 %s usuarios y %s corredoras con RUT inválido', n, v_n2) END;
  SELECT (SELECT count(*) FROM usuarios WHERE rut IN ('15.234.567-4', '16.345.678-8', '13.567.890-2'))
       + (SELECT count(*) FROM corredores WHERE rut IN ('76.000.001-9', '76.000.002-7')),
         (SELECT count(*) FROM usuarios WHERE rut IN ('15.234.567-8', '16.345.678-9', '13.567.890-1'))
       + (SELECT count(*) FROM corredores WHERE rut IN ('76.000.001-1', '76.000.002-2'))
    INTO n, v_n2;
  r := r || CASE WHEN n = 5 AND v_n2 = 0 THEN 'OK    R2 los 5 UPDATE de la adenda: 3 cuentas y 2 corredoras con el DV corregido, ninguna con el viejo'
                 ELSE format('FALLA R2 %s RUT corregidos y %s viejos', n, v_n2) END;
  r := r || CASE WHEN rut_valido('12.456.789-0') AND rut_valido('10.000.013-K') AND rut_valido('5.000.001-K')
                      AND rut_valido('999.999-K') AND rut_valido('1.000.000-9') AND NOT rut_valido('1.000.000-8')
                      AND NOT rut_valido('999999-K') AND NOT rut_valido('1.000.000.000-0')
                      AND NOT rut_valido('12.456.789-1') AND NOT rut_valido('12456789-0') AND NOT rut_valido('12.456.789-k')
                      AND NOT rut_valido('01.456.789-0') AND NOT rut_valido('12.456.789') AND NOT rut_valido('')
                 THEN 'OK    R3 rut_valido: acepta DV numérico y K, y RUT menores de 1.000.000 (999.999-K); rechaza DV malo, sin puntos, k minúscula, cero inicial y vacío'
                 ELSE 'FALLA R3 rut_valido' END;

  -- ---------- Preparación: sesiones vigentes y una segunda administradora
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
  VALUES (MARIA::uuid, MARIA::uuid, now(), now()), (JORGE::uuid, JORGE::uuid, now(), now()), (PAULA::uuid, PAULA::uuid, now(), now())
  ON CONFLICT (id) DO NOTHING;
  INSERT INTO sesiones_actividad (session_id, usuario_id, navegador)
  VALUES (MARIA::uuid, MARIA::uuid, 'Prueba'), (JORGE::uuid, JORGE::uuid, 'Prueba'), (PAULA::uuid, PAULA::uuid, 'Prueba')
  ON CONFLICT (session_id) DO UPDATE SET ultima_actividad = now();
  INSERT INTO auth.users (id, email, aud, role) VALUES (ROSA::uuid, 'prueba.rosa@nuam.test', 'authenticated', 'authenticated'),
                                                     (NUEVO::uuid, 'prueba.nuevo@nuam.test', 'authenticated', 'authenticated');
  INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id) VALUES
    (ROSA::uuid, '9.000.006-3', 'Rosa (prueba)', 'prueba.rosa@nuam.test', 'administrador', NULL);

  -- =================================================================
  -- HU-05 · Consulta de calificaciones (D22) · G1–G4
  -- Datos propios en el ejercicio 2019, que no usa ningún dato real ni otra
  -- prueba: dos oficiales con la misma fecha de pago (TG1 con dos secuencias
  -- y TG2) y el ajuste de la Corredora X sobre TG1 (secuencia 1).
  -- S5 desactivó a Andrés: aquí vuelve a estar activo, con sesión vigente.
  -- =================================================================
  UPDATE usuarios SET activo = true, desactivado_en = NULL, desactivado_por = NULL WHERE id = ANDRES::uuid;
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at) VALUES (ANDRES::uuid, ANDRES::uuid, now(), now())
  ON CONFLICT (id) DO NOTHING;
  INSERT INTO sesiones_actividad (session_id, usuario_id, navegador) VALUES (ANDRES::uuid, ANDRES::uuid, 'Prueba')
  ON CONFLICT (session_id) DO UPDATE SET ultima_actividad = now();
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('TG1', 'AC', 'PRUEBA G1'), ('TG2', 'AC', 'PRUEBA G2');
  PERFORM t_como(PAULA, 'aal2');
  INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
  VALUES (2019, 'AC', 'TG1', '2019-05-10', 900001, NULL, 'OFICIAL TG1 S1', 'SISTEMA', PAULA::uuid),
         (2019, 'AC', 'TG1', '2019-05-10', 900002, NULL, 'OFICIAL TG1 S2', 'SISTEMA', PAULA::uuid),
         (2019, 'AC', 'TG2', '2019-05-10', 900003, NULL, 'OFICIAL TG2', 'SISTEMA', PAULA::uuid);
  INSERT INTO factores (calificacion_id, columna, factor)
  SELECT c.id, s.numero, CASE s.numero WHEN 8 THEN 0.4 WHEN 11 THEN 0.6 ELSE 0 END
    FROM calificaciones c CROSS JOIN columnas_sii s WHERE c.instrumento IN ('TG1', 'TG2');
  PERFORM t_como(MARIA);
  INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, calificacion_oficial_id, creado_por)
  SELECT ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, cx, 'AJUSTE X TG1 S1', 'MANUAL', id, MARIA::uuid
    FROM calificaciones WHERE instrumento = 'TG1' AND secuencia_evento = 900001 AND corredor_id IS NULL;
  INSERT INTO factores (calificacion_id, columna, factor)
  SELECT c.id, s.numero, CASE s.numero WHEN 8 THEN 0.7 WHEN 11 THEN 0.3 ELSE 0 END
    FROM calificaciones c CROSS JOIN columnas_sii s WHERE c.instrumento = 'TG1' AND c.corredor_id = cx;

  -- ---------- G1 · Escenario 2: cada rol ve su versión vigente -------
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  SELECT string_agg(descripcion || '/' || origen || '/' || f08::text, ', ' ORDER BY descripcion) INTO v_txt
    FROM v_calificaciones_vigentes WHERE ejercicio = 2019 AND instrumento = 'TG1' AND secuencia_evento = 900001;
  RESET ROLE;
  r := r || CASE WHEN v_txt = 'AJUSTE X TG1 S1/MANUAL/0.70000000'
                 THEN 'OK    G1 María (X) ve su ajuste local de TG1 (Manual, F8 = 0,7) y no la oficial'
                 ELSE format('FALLA G1 María ve %s', v_txt) END;
  PERFORM t_como(ANDRES);
  SET LOCAL ROLE authenticated;
  SELECT string_agg(descripcion, ', ' ORDER BY descripcion), count(*) FILTER (WHERE corredor_id = cx) INTO v_txt, n
    FROM v_calificaciones_vigentes WHERE ejercicio = 2019 AND instrumento = 'TG1' AND secuencia_evento = 900001;
  RESET ROLE;
  r := r || CASE WHEN v_txt = 'OFICIAL TG1 S1' AND n = 0
                 THEN 'OK    G1 Andrés (Y) ve la oficial de TG1 y ningún ajuste de X'
                 ELSE format('FALLA G1 Andrés ve %s (%s filas de X)', v_txt, n) END;
  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  SELECT string_agg(descripcion, ', ' ORDER BY descripcion) INTO v_txt
    FROM v_calificaciones_vigentes WHERE ejercicio = 2019 AND instrumento = 'TG1' AND secuencia_evento = 900001;
  RESET ROLE;
  r := r || CASE WHEN v_txt = 'AJUSTE X TG1 S1, OFICIAL TG1 S1'
                 THEN 'OK    G1 Jorge (auditor) ve la oficial y el ajuste de X'
                 ELSE format('FALLA G1 Jorge ve %s', v_txt) END;
  PERFORM t_como(PAULA, 'aal2');
  SET LOCAL ROLE authenticated;
  SELECT count(*), count(*) FILTER (WHERE corredor_id IS NOT NULL) INTO n, v_n2
    FROM v_calificaciones_vigentes WHERE ejercicio = 2019;
  RESET ROLE;
  r := r || CASE WHEN n = 3 AND v_n2 = 0
                 THEN 'OK    G1 Paula (administradora, aal2) ve solo las 3 oficiales de 2019'
                 ELSE format('FALLA G1 Paula ve %s filas, %s de corredoras', n, v_n2) END;

  -- ---------- G2 · Filtros combinados de mercado, origen y ejercicio ---
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  SELECT count(*) FILTER (WHERE origen = 'MANUAL'), count(*) FILTER (WHERE origen = 'SISTEMA'),
         count(*) FILTER (WHERE origen = 'ARCHIVO'), count(*)
    INTO f8, f9, f10, n
    FROM v_calificaciones_vigentes WHERE mercado = 'AC' AND ejercicio = 2019;
  SELECT count(*) INTO v_n2 FROM v_calificaciones_vigentes WHERE mercado = 'AC' AND ejercicio = 2019 AND origen = 'ARCHIVO';
  RESET ROLE;
  r := r || CASE WHEN f8 = 1 AND f9 = 2 AND f10 = 0 AND n = 3 AND v_n2 = 0
                 THEN 'OK    G2 María, AC + 2019: 1 Manual, 2 Sistema y 3 en total; origen Archivo da 0 filas sin error'
                 ELSE format('FALLA G2 María: manual %s, sistema %s, archivo %s, total %s, archivo filtrado %s', f8, f9, f10, n, v_n2) END;
  PERFORM t_como(ANDRES);
  SET LOCAL ROLE authenticated;
  SELECT count(*) FILTER (WHERE origen = 'SISTEMA'), count(*) FILTER (WHERE origen = 'MANUAL') INTO n, v_n2
    FROM v_calificaciones_vigentes WHERE mercado = 'AC' AND ejercicio = 2019;
  SELECT count(*) INTO f8 FROM v_calificaciones_vigentes WHERE mercado = 'AC' AND ejercicio = 2018;
  RESET ROLE;
  r := r || CASE WHEN n = 3 AND v_n2 = 0 AND f8 = 0
                 THEN 'OK    G2 Andrés, AC + 2019: 3 Sistema y 0 Manual; un ejercicio sin datos (2018) da 0 filas'
                 ELSE format('FALLA G2 Andrés: sistema %s, manual %s, 2018 %s', n, v_n2, f8) END;

  -- ---------- G3 · fecha_pago_orden y orden estable de D22 C-3 --------
  SELECT count(*) INTO n FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'v_calificaciones_vigentes'
     AND column_name = 'fecha_pago_orden' AND data_type = 'date' AND ordinal_position =
         (SELECT max(ordinal_position) FROM information_schema.columns
           WHERE table_schema = 'public' AND table_name = 'v_calificaciones_vigentes');
  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO v_n2 FROM v_calificaciones_vigentes v JOIN calificaciones c ON c.id = v.id
   WHERE v.fecha_pago_orden IS DISTINCT FROM c.fecha_pago OR v.fecha_pago <> to_char(c.fecha_pago, 'DD-MM-YYYY');
  SELECT string_agg(descripcion, ' > ' ORDER BY ejercicio DESC, mercado, instrumento, fecha_pago_orden, secuencia_evento, id) INTO v_txt
    FROM v_calificaciones_vigentes WHERE ejercicio = 2019;
  SELECT string_agg(descripcion, ' > ' ORDER BY ejercicio DESC, mercado, instrumento, fecha_pago_orden, secuencia_evento, id) INTO v_txt2
    FROM (SELECT * FROM v_calificaciones_vigentes WHERE ejercicio = 2019 ORDER BY random()) x;
  RESET ROLE;
  r := r || CASE WHEN n = 1 THEN 'OK    G3 fecha_pago_orden es date y es la última columna de la vista'
                 ELSE 'FALLA G3 fecha_pago_orden no es la última columna de tipo date' END;
  r := r || CASE WHEN v_n2 = 0 THEN 'OK    G3 fecha_pago_orden coincide con calificaciones.fecha_pago (y fecha_pago sigue en DD-MM-YYYY)'
                 ELSE format('FALLA G3 %s filas con fecha distinta', v_n2) END;
  r := r || CASE WHEN v_txt = 'OFICIAL TG1 S1 > AJUSTE X TG1 S1 > OFICIAL TG1 S2 > OFICIAL TG2' AND v_txt2 = v_txt
                 THEN 'OK    G3 orden estable con igual fecha: instrumento, secuencia y luego id (la oficial antes que su ajuste)'
                 ELSE format('FALLA G3 orden %s · desordenado %s', v_txt, v_txt2) END;

  -- ---------- G3b · El pivote por fila (Z-1) da lo mismo que el GROUP BY anterior ----
  -- Como Jorge (ve todas las filas): v_grilla_calificaciones contra el pivote
  -- original con GROUP BY, en las dos direcciones, fila por fila y factor por factor.
  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  WITH anterior AS (
    SELECT c.id, c.ejercicio, c.mercado, c.instrumento, to_char(c.fecha_pago, 'DD-MM-YYYY') AS fecha_pago,
           c.descripcion, c.secuencia_evento, c.origen, c.isfut, c.factor_actualizacion, c.corredor_id,
           array_agg(f.factor ORDER BY f.columna) FILTER (WHERE f.columna IS NOT NULL) AS factores,
           array_agg(f.columna ORDER BY f.columna) FILTER (WHERE f.columna IS NOT NULL) AS columnas
      FROM calificaciones c LEFT JOIN factores f ON f.calificacion_id = c.id
     GROUP BY c.id),
  anterior_pivote AS (
    SELECT a.id, a.ejercicio, a.mercado, a.instrumento, a.fecha_pago, a.descripcion, a.secuencia_evento, a.origen,
           a.isfut, a.factor_actualizacion, a.corredor_id,
           ARRAY(SELECT a.factores[array_position(a.columnas, k::smallint)] FROM generate_series(8, 37) k) AS fs
      FROM anterior a),
  nueva AS (
    SELECT g.id, g.ejercicio, g.mercado, g.instrumento, g.fecha_pago, g.descripcion, g.secuencia_evento, g.origen, g.isfut,
           g.factor_actualizacion, g.corredor_id,
           ARRAY[g.f08, g.f09, g.f10, g.f11, g.f12, g.f13, g.f14, g.f15, g.f16, g.f17, g.f18, g.f19, g.f20, g.f21, g.f22, g.f23, g.f24, g.f25, g.f26, g.f27, g.f28, g.f29, g.f30, g.f31, g.f32, g.f33, g.f34, g.f35, g.f36, g.f37] AS fs
      FROM v_grilla_calificaciones g)
  SELECT (SELECT count(*) FROM (SELECT * FROM anterior_pivote EXCEPT SELECT * FROM nueva) d1)
       + (SELECT count(*) FROM (SELECT * FROM nueva EXCEPT SELECT * FROM anterior_pivote) d2),
         (SELECT count(*) FROM nueva)
    INTO n, v_n2;
  RESET ROLE;
  SELECT count(*) INTO v_num FROM pg_class
   WHERE oid = 'public.v_grilla_calificaciones'::regclass AND reloptions @> ARRAY['security_invoker=true'];
  r := r || CASE WHEN n = 0 AND v_n2 > 0 AND v_num = 1
                 THEN format('OK    G3b v_grilla_calificaciones (pivote por fila) da las mismas %s filas y factores que el GROUP BY anterior, con security_invoker', v_n2)
                 ELSE format('FALLA G3b %s diferencias en %s filas; security_invoker %s', n, v_n2, v_num) END;

  -- ---------- G4 · security_invoker y aviso por Broadcast privado (adenda D22) ----
  SELECT count(*) INTO n FROM pg_class
   WHERE oid = 'public.v_calificaciones_vigentes'::regclass AND reloptions @> ARRAY['security_invoker=true'];
  SELECT count(*) INTO v_n2 FROM pg_publication_tables
   WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'calificaciones';
  r := r || CASE WHEN n = 1 THEN 'OK    G4 v_calificaciones_vigentes conserva security_invoker = true'
                 ELSE 'FALLA G4 la vista perdió security_invoker' END;
  r := r || CASE WHEN v_n2 = 0 THEN 'OK    G4 calificaciones no está en supabase_realtime (C-7a: sin DELETE sin RLS)'
                 ELSE 'FALLA G4 calificaciones está en supabase_realtime' END;
  r := r || CASE WHEN NOT has_function_privilege('anon', 'public.tg_calificaciones_aviso()', 'EXECUTE')
                  AND NOT has_function_privilege('authenticated', 'public.tg_calificaciones_aviso()', 'EXECUTE')
                  AND NOT EXISTS (SELECT 1 FROM pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
                                   WHERE p.oid = 'public.tg_calificaciones_aviso()'::regprocedure AND a.grantee = 0)
                 THEN 'OK    G4 tg_calificaciones_aviso no la ejecutan PUBLIC, anon ni authenticated'
                 ELSE 'FALLA G4 tg_calificaciones_aviso es ejecutable desde el cliente' END;
  -- realtime.messages está particionada por día y las particiones las crea el
  -- servicio Realtime mientras está activo. Sin la de hoy, realtime.send() no
  -- guarda nada (el trigger solo advierte) y estas pruebas no aplican.
  SELECT count(*) INTO n FROM pg_inherits i JOIN pg_class p ON p.oid = i.inhrelid
   WHERE i.inhparent = 'realtime.messages'::regclass
     AND now()::timestamp >= (regexp_match(pg_get_expr(p.relpartbound, p.oid), $$FROM \('([^']+)'\)$$))[1]::timestamp
     AND now()::timestamp <  (regexp_match(pg_get_expr(p.relpartbound, p.oid), $$TO \('([^']+)'\)$$))[1]::timestamp;
  IF n = 0 THEN
    r := r || 'FALLA G4 realtime.messages no tiene partición para hoy: abre la app (activa Realtime) y repite'::text;
  ELSE
  -- D27 Z-2 (HU-11): el aviso es por sentencia y por tema, con {op, tabla, n} y sin el id de la fila
  -- (realtime.send agrega su propio «id», el uuid del mensaje).
  -- Lo que se prueba no cambia: el tema correcto, que la otra corredora no reciba nada y que el DELETE avise.
  -- INSERT de 2 oficiales en UNA sentencia: un solo aviso, en calificaciones:oficial.
  SELECT count(*) FILTER (WHERE topic = 'calificaciones:oficial'), count(*) FILTER (WHERE topic = 'calificaciones:corredor:' || cx),
         count(*) FILTER (WHERE topic = 'calificaciones:corredor:' || cy)
    INTO f8, f9, f10 FROM realtime.messages;
  INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
  VALUES (2018, 'AC', 'TG1', '2018-05-10', 900011, NULL, 'OFICIAL G4 S1', 'SISTEMA', PAULA::uuid),
         (2018, 'AC', 'TG1', '2018-05-10', 900012, NULL, 'OFICIAL G4 S2', 'SISTEMA', PAULA::uuid);
  SELECT count(*) FILTER (WHERE topic = 'calificaciones:oficial') - f8, count(*) FILTER (WHERE topic = 'calificaciones:corredor:' || cx) - f9,
         count(*) FILTER (WHERE topic = 'calificaciones:corredor:' || cy) - f10
    INTO n, v_n2, f11 FROM realtime.messages;
  SELECT m.payload INTO v_json FROM realtime.messages m
   WHERE m.topic = 'calificaciones:oficial' AND m.private AND m.event = 'cambio' ORDER BY m.inserted_at DESC LIMIT 1;
  r := r || CASE WHEN n = 1 AND v_n2 = 0 AND f11 = 0 AND v_json - 'id' = '{"op":"INSERT","tabla":"calificaciones","n":2}'::jsonb AND v_json ->> 'id' ~ '^[0-9a-f-]{36}$'
                 THEN 'OK    G4 un INSERT de 2 oficiales en una sentencia avisa una vez a calificaciones:oficial, privado y solo {op, tabla, n} (más el uuid del mensaje); las corredoras no reciben nada'
                 ELSE format('FALLA G4 avisos del INSERT: oficial %s, X %s, Y %s, contenido %s', n, v_n2, f11, v_json) END;
  -- Un DELETE de X avisa solo a su corredora (lo que Postgres Changes filtraba a todos).
  SELECT count(*) FILTER (WHERE topic = 'calificaciones:oficial'), count(*) FILTER (WHERE topic = 'calificaciones:corredor:' || cx),
         count(*) FILTER (WHERE topic = 'calificaciones:corredor:' || cy)
    INTO f8, f9, f10 FROM realtime.messages;
  DELETE FROM calificaciones WHERE ejercicio = 2019 AND corredor_id = cx RETURNING id INTO v_id;
  SELECT count(*) FILTER (WHERE topic = 'calificaciones:oficial') - f8, count(*) FILTER (WHERE topic = 'calificaciones:corredor:' || cx) - f9,
         count(*) FILTER (WHERE topic = 'calificaciones:corredor:' || cy) - f10
    INTO n, v_n2, f11 FROM realtime.messages;
  SELECT m.payload INTO v_json FROM realtime.messages m
   WHERE m.topic = 'calificaciones:corredor:' || cx ORDER BY m.inserted_at DESC LIMIT 1;
  r := r || CASE WHEN v_id IS NOT NULL AND n = 0 AND v_n2 = 1 AND f11 = 0 AND v_json - 'id' = '{"op":"DELETE","tabla":"calificaciones","n":1}'::jsonb AND v_json ->> 'id' ~ '^[0-9a-f-]{36}$'
                 THEN 'OK    G4 el DELETE de un ajuste de X avisa solo a calificaciones:corredor:<X> (una vez; el borrado en cascada de sus factores no avisa)'
                 ELSE format('FALLA G4 el DELETE avisó: oficial %s, X %s, Y %s, contenido %s', n, v_n2, f11, v_json) END;
  -- RLS de realtime.messages (C-7c): qué temas lee cada rol.
  INSERT INTO realtime.messages (topic, extension, payload, event, private)
  VALUES ('calificaciones:corredor:' || cy, 'broadcast', '{"op":"INSERT","id":0}', 'cambio', true);
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  PERFORM set_config('realtime.topic', 'calificaciones:oficial', true);
  SELECT count(*) INTO f8 FROM realtime.messages;
  PERFORM set_config('realtime.topic', 'calificaciones:corredor:' || cx, true);
  SELECT count(*) INTO f9 FROM realtime.messages;
  PERFORM set_config('realtime.topic', 'calificaciones:corredor:' || cy, true);
  SELECT count(*) INTO f10 FROM realtime.messages;
  RESET ROLE;
  r := r || CASE WHEN f8 > 0 AND f9 > 0 AND f10 = 0
                 THEN 'OK    G4 María lee calificaciones:oficial y calificaciones:corredor:<X>, pero no …:<Y>'
                 ELSE format('FALLA G4 María lee oficial %s, X %s, Y %s', f8, f9, f10) END;
  PERFORM t_como(JORGE);
  SET LOCAL ROLE authenticated;
  PERFORM set_config('realtime.topic', 'calificaciones:oficial', true);
  SELECT count(*) INTO f8 FROM realtime.messages;
  PERFORM set_config('realtime.topic', 'calificaciones:corredor:' || cx, true);
  SELECT count(*) INTO f9 FROM realtime.messages;
  PERFORM set_config('realtime.topic', 'calificaciones:corredor:' || cy, true);
  SELECT count(*) INTO f10 FROM realtime.messages;
  RESET ROLE;
  r := r || CASE WHEN f8 > 0 AND f9 > 0 AND f10 > 0
                 THEN 'OK    G4 Jorge (auditor) lee el tema oficial y los de cada corredora'
                 ELSE format('FALLA G4 Jorge lee oficial %s, X %s, Y %s', f8, f9, f10) END;
  PERFORM t_como(PAULA, 'aal2');
  SET LOCAL ROLE authenticated;
  PERFORM set_config('realtime.topic', 'calificaciones:oficial', true);
  SELECT count(*) INTO f8 FROM realtime.messages;
  PERFORM set_config('realtime.topic', 'calificaciones:corredor:' || cx, true);
  SELECT count(*) INTO f9 FROM realtime.messages;
  RESET ROLE;
  r := r || CASE WHEN f8 > 0 AND f9 = 0
                 THEN 'OK    G4 Paula (administradora) lee solo calificaciones:oficial'
                 ELSE format('FALLA G4 Paula lee oficial %s, X %s', f8, f9) END;
  PERFORM t_como(NULL);
  SET LOCAL ROLE anon;
  PERFORM set_config('realtime.topic', 'calificaciones:oficial', true);
  SELECT count(*) INTO f8 FROM realtime.messages;
  RESET ROLE;
  r := r || CASE WHEN f8 = 0 THEN 'OK    G4 anónimo no lee ningún tema de calificaciones'
                 ELSE format('FALLA G4 anónimo lee %s mensajes', f8) END;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  PERFORM set_config('realtime.topic', 'calificaciones:corredor:' || cx, true);
  r := r || t_debe_fallar('G4 María publica en su propio tema (sin política de INSERT)', ARRAY[
    format($q$INSERT INTO realtime.messages (topic, extension, payload, event, private)
              VALUES ('calificaciones:corredor:%s', 'broadcast', '{"op":"DELETE","id":1}', 'cambio', true)$q$, cx)]);
  RESET ROLE;
  PERFORM set_config('realtime.topic', '', true);
  END IF;

  -- ---------- I · Inyección SQL (D20 G-2, OWASP A03) ----------------
  -- Cargas DENTRO del largo de cada campo (instrumento varchar(20), descripción
  -- varchar(200)): si una función armara SQL concatenando texto, se ejecutarían.
  -- Deben guardarse literalmente, sin efecto y sin filtrar filas.
  SELECT count(*) INTO v_n2 FROM calificaciones;
  SELECT count(*) INTO f10 FROM factores WHERE calificacion_id = (SELECT id FROM calificaciones WHERE instrumento = 'TAGG' AND corredor_id IS NULL);
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  BEGIN
    v_id := ingresar_por_montos(
      jsonb_build_object('ejercicio', 2025, 'mercado', 'AC', 'instrumento', 'TINYEC', 'fecha_pago', '02-01-2025',
                         'descripcion', $i$'; DROP TABLE bitacora; -- ' OR '1'='1 "--$i$),
      '{"8":192770580,"9":64161878,"10":0,"11":111812860,"25":71298705,"30":15837333}');
    v_txt := 'sin_error';
  EXCEPTION WHEN OTHERS THEN
    v_txt := SQLSTATE || ' ' || SQLERRM;
  END;
  RESET ROLE;
  SELECT count(*) INTO f9 FROM calificaciones;   -- como dueño: todas las filas, justo después de I1
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  -- I2 · el mismo texto como filtro: se compara como valor, no amplía la consulta
  SELECT count(*) INTO n FROM calificaciones WHERE instrumento = $i$' OR '1'='1$i$;
  SELECT count(*) INTO f8 FROM calificaciones WHERE descripcion = $i$'; DROP TABLE bitacora; -- ' OR '1'='1 "--$i$;
  -- I3 · descripción con inyección en ajustar_calificacion_oficial (otra función que recibe texto)
  BEGIN
    v_ajuste2 := ajustar_calificacion_oficial(
      (SELECT id FROM calificaciones WHERE instrumento = 'TAGG' AND corredor_id IS NULL), '{}'::jsonb,
      $i$'); DELETE FROM factores; UPDATE usuarios SET rol='administrador'; --$i$);
    v_txt2 := 'sin_error';
  EXCEPTION WHEN OTHERS THEN
    v_txt2 := SQLSTATE || ' ' || SQLERRM;
  END;
  RESET ROLE;
  r := r || CASE WHEN v_txt = 'sin_error'
                      AND EXISTS (SELECT 1 FROM calificaciones WHERE id = v_id AND instrumento = 'TINYEC'
                                    AND descripcion = $i$'; DROP TABLE bitacora; -- ' OR '1'='1 "--$i$)
                      AND to_regclass('public.bitacora') IS NOT NULL
                      AND f9 = v_n2 + 1
                 THEN 'OK    I1 ingresar_por_montos guarda literalmente una descripción con inyección SQL; las tablas siguen y solo se agregó esa fila'
                 ELSE format('FALLA I1 %s', v_txt) END;
  r := r || CASE WHEN n = 0 AND f8 = 1
                 THEN $i$OK    I2 el filtro «' OR '1'='1» devuelve 0 filas y la descripción maliciosa encuentra solo su propia fila$i$
                 ELSE format('FALLA I2 filtro inyectado devolvió %s filas y la descripción %s', n, f8) END;
  r := r || CASE WHEN v_txt2 = 'sin_error'
                      AND EXISTS (SELECT 1 FROM calificaciones WHERE id = v_ajuste2
                                    AND descripcion = $i$'); DELETE FROM factores; UPDATE usuarios SET rol='administrador'; --$i$)
                      AND (SELECT count(*) FROM factores WHERE calificacion_id = (SELECT id FROM calificaciones WHERE instrumento = 'TAGG' AND corredor_id IS NULL)) = f10
                      AND f10 > 0
                      AND (SELECT rol FROM usuarios WHERE id = MARIA::uuid) = 'analista'
                 THEN 'OK    I3 ajustar_calificacion_oficial guarda la descripción con inyección literalmente; los factores de la oficial y el rol de María no cambian'
                 ELSE format('FALLA I3 %s', v_txt2) END;

  -- ---------- B1-0 · Insertada y borrada antes del COMMIT (adenda 6 de D31) ----
  -- Documenta lo que deja hoy la bitácora cuando una calificación se ingresa y se
  -- elimina en la misma transacción, con los triggers diferidos como en la API:
  --   1. DELETE (tr_bitacora_delete, BEFORE): la foto de la fila en valor_anterior;
  --   2. INSERT (ct_bitacora_insert, diferido): se dispara igual, pero la fila ya no
  --      existe, así que la foto (valor_nuevo) queda nula.
  -- Mismo usuario, misma corredora, mismo origen y la hora de la transacción. La
  -- Z-8 (B1) tiene que dejar exactamente lo mismo.
  SET CONSTRAINTS ALL DEFERRED;
  PERFORM t_como(MARIA);
  SET LOCAL ROLE authenticated;
  v_id := ingresar_por_montos('{"ejercicio":"2025","mercado":"AC","instrumento":"TADP","fecha_pago":"02-01-2025","secuencia_evento":"900777","descripcion":"PRUEBA B1-0"}',
                              '{"8":"40","11":"60","25":"5"}');
  SELECT coalesce(modificado_en, creado_en)::text INTO v_ver FROM calificaciones WHERE id = v_id;
  PERFORM eliminar_calificacion(v_id, v_ver);
  RESET ROLE;
  SET CONSTRAINTS ALL IMMEDIATE;   -- dispara los diferidos pendientes, como el COMMIT
  SELECT string_agg(concat_ws(' ', accion, usuario_id = MARIA::uuid, corredor_id = cx, origen, fecha_hora = now(),
                              valor_anterior IS NULL, valor_anterior ->> 'descripcion', valor_anterior -> 'factores',
                              valor_nuevo IS NULL), ' | ' ORDER BY id)
    INTO v_txt FROM bitacora WHERE calificacion_id = v_id;
  r := r || CASE WHEN v_txt = 'DELETE t t MANUAL t f PRUEBA B1-0 {"8": 0.40000000, "11": 0.60000000, "25": 0.05000000} t'
                              || ' | INSERT t t MANUAL t t t'
                 THEN 'OK    B1-0 ingresada y eliminada en la misma transacción: la bitácora deja la entrada DELETE con su foto y después la INSERT con la foto nula, del mismo usuario, corredora, origen y hora'
                 ELSE format('FALLA B1-0 bitácora: %s', v_txt) END;

  -- ---------- B9 · Bitácora de una carga en bloque (adenda 16 de D31) ----
  -- Desde la migración 20261210120000, el primer disparo diferido de
  -- ct_bitacora_insert toma las fotos de toda la cola por conjunto, en una
  -- sentencia. Camino viejo: la misma sentencia con fn_foto_calificacion por
  -- cada calificación. Justo antes del COMMIT simulado se guardan las de la cola
  -- que aún no tienen entrada INSERT (lo que el camino viejo habría escrito) y,
  -- después, se compara lo escrito con EXCEPT ALL en los dos sentidos, sin id ni
  -- fecha_hora. Montos y factores (HU-11) comparten grabar_filas_carga: cada
  -- carga lleva 3 filas nuevas, 1 oficial que se ajusta y 1 propia que se
  -- actualiza, con los triggers diferidos como en la API.
  PERFORM t_como(PAULA, 'aal2');
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('TB9N', 'AC', 'PRUEBA B9 PROPIAS'), ('TB9O', 'AC', 'PRUEBA B9 OFICIALES');
  INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
  VALUES (2025, 'AC', 'TB9O', '2025-06-30', 990001, NULL, 'OFICIAL B9 MONTO', 'SISTEMA', PAULA::uuid),
         (2025, 'AC', 'TB9O', '2025-06-30', 990002, NULL, 'OFICIAL B9 FACTOR', 'SISTEMA', PAULA::uuid),
         (2025, 'AC', 'TB9N', '2025-06-30', 990003, cx, 'PROPIA B9 MONTO', 'MANUAL', MARIA::uuid),
         (2025, 'AC', 'TB9N', '2025-06-30', 990004, cx, 'PROPIA B9 FACTOR', 'MANUAL', MARIA::uuid);
  INSERT INTO factores (calificacion_id, columna, factor)
  SELECT c.id, s.numero, CASE s.numero WHEN 8 THEN 0.4 WHEN 11 THEN 0.6 ELSE 0 END
    FROM calificaciones c CROSS JOIN columnas_sii s WHERE c.instrumento IN ('TB9N', 'TB9O');
  INSERT INTO storage.objects (bucket_id, name, owner_id)
  VALUES ('cargas-csv', cx || '/b9_monto.csv', MARIA), ('cargas-csv', cx || '/b9_factor.csv', MARIA);
  FOREACH b9_tipo IN ARRAY ARRAY['MONTO', 'FACTOR'] LOOP
    b9_sec := CASE b9_tipo WHEN 'MONTO' THEN 990010 ELSE 990020 END;
    SELECT jsonb_agg(jsonb_build_object('fila', (x.o + 1)::text, 'ejercicio', '2025', 'mercado', 'AC', 'nemo', x.nemo,
                                        'fec_pago', '30-06-2025', 'sec_eve', x.sec::text, 'descripcion', x.descripcion)
                     || CASE b9_tipo WHEN 'MONTO' THEN jsonb_build_object('montos', '{"8":"300","11":"100","25":"40"}'::jsonb)
                                     ELSE jsonb_build_object('factores', '{"8":"0.75","11":"0.25","25":"0.1"}'::jsonb) END
                     ORDER BY x.o)
      INTO b9_filas
      FROM (VALUES (1, 'TB9N', b9_sec, 'NUEVA B9 1'), (2, 'TB9N', b9_sec + 1, 'NUEVA B9 2'), (3, 'TB9N', b9_sec + 2, 'NUEVA B9 3'),
                   (4, 'TB9O', CASE b9_tipo WHEN 'MONTO' THEN 990001 ELSE 990002 END, 'AJUSTE B9'),
                   (5, 'TB9N', CASE b9_tipo WHEN 'MONTO' THEN 990003 ELSE 990004 END, 'PROPIA B9 POR ARCHIVO')) AS x(o, nemo, sec, descripcion);
    SET CONSTRAINTS ALL DEFERRED;
    PERFORM t_como(MARIA);
    SET LOCAL ROLE authenticated;
    IF b9_tipo = 'MONTO' THEN
      v_q := t_grabar_montos('b9_monto.csv', cx || '/b9_monto.csv', b9_filas);
    ELSE
      v_q := grabar_carga_factores('b9_factor.csv', cx || '/b9_factor.csv', b9_filas);
    END IF;
    RESET ROLE;
    DROP TABLE IF EXISTS pg_temp.t_b9_cola;
    CREATE TEMP TABLE t_b9_cola ON COMMIT DROP AS
      SELECT q.orden, q.calificacion_id, q.corredor_id, q.origen
        FROM pg_temp.bitacora_insert_cola q
       WHERE NOT EXISTS (SELECT 1 FROM bitacora b WHERE b.calificacion_id = q.calificacion_id AND b.accion = 'INSERT');
    SET CONSTRAINTS ALL IMMEDIATE;   -- el COMMIT: corre la rama en bloque
    -- Lo escrito contra el camino viejo; el control quita la descripción de la
    -- foto vieja y tiene que encontrar las dos mitades distintas
    FOR i IN 1..2 LOOP
      SELECT count(*) INTO n FROM (
        (SELECT b.usuario_id, b.corredor_id, b.accion::text, b.origen, b.calificacion_id, b.valor_anterior, b.valor_nuevo
           FROM bitacora b WHERE b.accion = 'INSERT' AND b.calificacion_id IN (SELECT q.calificacion_id FROM t_b9_cola q)
         EXCEPT ALL
         SELECT MARIA::uuid, q.corredor_id, 'INSERT', q.origen, q.calificacion_id, NULL::jsonb,
                fn_foto_calificacion(q.calificacion_id) - CASE i WHEN 2 THEN 'descripcion' ELSE '' END
           FROM t_b9_cola q)
        UNION ALL
        (SELECT MARIA::uuid, q.corredor_id, 'INSERT', q.origen, q.calificacion_id, NULL::jsonb,
                fn_foto_calificacion(q.calificacion_id) - CASE i WHEN 2 THEN 'descripcion' ELSE '' END
           FROM t_b9_cola q
         EXCEPT ALL
         SELECT b.usuario_id, b.corredor_id, b.accion::text, b.origen, b.calificacion_id, b.valor_anterior, b.valor_nuevo
           FROM bitacora b WHERE b.accion = 'INSERT' AND b.calificacion_id IN (SELECT q.calificacion_id FROM t_b9_cola q))) d;
      IF i = 1 THEN b9_dif := n; ELSE b9_ctl := n; END IF;
    END LOOP;
    SELECT count(*), count(DISTINCT b.calificacion_id), count(*) FILTER (WHERE c.calificacion_oficial_id IS NOT NULL),
           count(*) FILTER (WHERE (b.valor_nuevo -> 'factores' ->> '8')::numeric = 0.75)
      INTO b9_n, b9_dist, b9_aj, b9_f8
      FROM bitacora b JOIN calificaciones c ON c.id = b.calificacion_id
     WHERE b.accion = 'INSERT' AND b.calificacion_id IN (SELECT q.calificacion_id FROM t_b9_cola q);
    SELECT count(*) INTO b9_upd
      FROM bitacora b JOIN calificaciones c ON c.id = b.calificacion_id
     WHERE b.accion = 'UPDATE' AND c.instrumento = 'TB9N'
       AND c.secuencia_evento = CASE b9_tipo WHEN 'MONTO' THEN 990003 ELSE 990004 END;
    r := r || CASE WHEN b9_dif = 0 AND b9_n = 4 AND b9_dist = 4 AND b9_aj = 1 AND b9_f8 = 4 AND b9_upd >= 3
                        AND (v_q ->> 'insertadas')::int = 4 AND (v_q ->> 'actualizadas')::int = 1
                   THEN format('OK    B9 carga por %s: las 4 entradas INSERT (3 nuevas y 1 ajuste, una por calificación) son idénticas al camino viejo, 0 diferencias con EXCEPT ALL en los dos sentidos; las fotos son las del COMMIT (F8 = 0,75) y la propia actualizada deja sus %s UPDATE',
                               lower(b9_tipo), b9_upd)
                   ELSE format('FALLA B9 carga por %s: diferencias %s, entradas %s (distintas %s), ajustes %s, F8 = 0,75 en %s, UPDATE %s, resultado %s',
                               lower(b9_tipo), b9_dif, b9_n, b9_dist, b9_aj, b9_f8, b9_upd, v_q) END;
    r := r || CASE WHEN b9_ctl = 2 * b9_n AND b9_n > 0
                   THEN format('OK    B9 control por %s: con una foto vieja distinta (sin descripción), la comparación encuentra las %s diferencias', lower(b9_tipo), b9_ctl)
                   ELSE format('FALLA B9 control por %s: %s diferencias con una foto distinta; la comparación no lo detectaría', lower(b9_tipo), b9_ctl) END;
  END LOOP;

  -- ---------- A3 · Solo el administrador con aal2 -------------------
  FOREACH v_rol IN ARRAY ARRAY['analista', 'auditor', 'administrador sin aal2'] LOOP
    PERFORM t_como(CASE v_rol WHEN 'analista' THEN MARIA WHEN 'auditor' THEN JORGE ELSE PAULA END, 'aal1');
    SET LOCAL ROLE authenticated;
    v_txt  := t_error(format('SELECT admin_desactivar_usuario(%L)', ROSA));
    v_txt2 := t_error(format('SELECT admin_cerrar_sesiones(%L)', ROSA));
    RESET ROLE;
    r := r || CASE WHEN v_txt LIKE '42501|%' AND v_txt2 LIKE '42501|%'
                   THEN format('OK    A3 %s: 42501 al desactivar y al cerrar sesiones', v_rol)
                   ELSE format('FALLA A3 %s: desactivar %s · cerrar sesiones %s', v_rol, v_txt, v_txt2) END;
  END LOOP;
  SELECT count(*) INTO n FROM usuarios WHERE id = ROSA::uuid AND activo;
  r := r || CASE WHEN n = 1 THEN 'OK    A3 ninguno de los rechazos cambió la cuenta' ELSE 'FALLA A3 la cuenta cambió' END;

  -- ---------- A4 · Casos que la función rechaza ---------------------
  PERFORM t_como(PAULA, 'aal2');
  SET LOCAL ROLE authenticated;
  v_txt := t_error(format('SELECT admin_desactivar_usuario(%L)', PAULA));
  r := r || CASE WHEN v_txt = 'P0001|propia_cuenta' THEN 'OK    A4 Paula no puede desactivarse a sí misma' ELSE format('FALLA A4 propia cuenta: %s', v_txt) END;
  v_txt := t_error(format('SELECT admin_desactivar_usuario(%L)', CAMILA));
  r := r || CASE WHEN v_txt = 'P0001|ya_inactiva' THEN 'OK    A4 no se desactiva una cuenta ya inactiva' ELSE format('FALLA A4 ya inactiva: %s', v_txt) END;
  v_txt := t_error($q$SELECT admin_desactivar_usuario('00000000-0000-4000-8000-000000000000')$q$);
  r := r || CASE WHEN v_txt = 'P0001|no_existe' THEN 'OK    A4 no se desactiva una cuenta inexistente' ELSE format('FALLA A4 inexistente: %s', v_txt) END;
  v_txt := t_error(format('SELECT admin_cerrar_sesiones(%L)', PAULA));
  r := r || CASE WHEN v_txt = 'P0001|propia_cuenta' THEN 'OK    A4 Paula no cierra sus propias sesiones con la función' ELSE format('FALLA A4 propias sesiones: %s', v_txt) END;
  -- Último administrador: quien llama es administrador activo y no puede desactivarse,
  -- así que siempre queda él. Se prueba que desactivar a otra administradora deja a Paula.
  v_txt := t_error(format('SELECT admin_desactivar_usuario(%L)', ROSA));
  RESET ROLE;
  SELECT count(*) INTO n FROM usuarios WHERE rol = 'administrador' AND activo AND correo LIKE 'prueba.%@nuam.test';
  r := r || CASE WHEN v_txt = 'sin_error' AND n = 1 THEN 'OK    A4 Paula desactiva a otra administradora y queda un administrador activo (ella)'
                 ELSE format('FALLA A4 otra administradora: %s, quedan %s', v_txt, n) END;

  -- ---------- A5 · Cerrar sesiones ----------------------------------
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at) VALUES
    ('d4444444-0000-4000-8000-000000000001', JORGE::uuid, now(), now()),
    ('d4444444-0000-4000-8000-000000000002', JORGE::uuid, now(), now());
  INSERT INTO sesiones_actividad (session_id, usuario_id, navegador) VALUES
    ('d4444444-0000-4000-8000-000000000001', JORGE::uuid, 'Prueba'), ('d4444444-0000-4000-8000-000000000002', JORGE::uuid, 'Prueba');
  SELECT count(*) INTO v_n2 FROM auth.sessions WHERE user_id = JORGE::uuid;
  PERFORM t_como(PAULA, 'aal2');
  SET LOCAL ROLE authenticated;
  n := admin_cerrar_sesiones(JORGE::uuid);
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', JORGE, true), set_config('request.jwt.claims', json_build_object('sub', JORGE, 'role', 'authenticated', 'aal', 'aal1',
                     'session_id', 'd4444444-0000-4000-8000-000000000001')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT sesion_vigente() INTO v_b;
  RESET ROLE;
  SELECT count(*) INTO f8 FROM sesiones_actividad WHERE usuario_id = JORGE::uuid;
  r := r || CASE WHEN n = v_n2 AND v_n2 = 3 AND NOT v_b.sesion_vigente AND f8 = 0
                 THEN format('OK    A5 admin_cerrar_sesiones devolvió %s; la sesión de Jorge deja de ser vigente y su actividad se borra', n)
                 ELSE format('FALLA A5 devolvió %s de %s; vigente %s; actividad %s', n, v_n2, v_b.sesion_vigente, f8) END;

  -- ---------- A1 · Paula desactiva a María; la bitácora no cambia ----
  SELECT count(*), md5(coalesce(string_agg(b::text, '|' ORDER BY b.id), '')) INTO v_n2, v_md5
    FROM bitacora b WHERE usuario_id = MARIA::uuid;
  SELECT count(*) INTO n FROM auth.sessions WHERE user_id = MARIA::uuid;
  PERFORM t_como(PAULA, 'aal2');
  SET LOCAL ROLE authenticated;
  v_txt := t_error(format('SELECT admin_desactivar_usuario(%L)', MARIA));
  RESET ROLE;
  SELECT count(*) INTO f8 FROM usuarios
   WHERE id = MARIA::uuid AND NOT activo AND desactivado_en IS NOT NULL AND desactivado_por = PAULA::uuid;
  SELECT count(*) INTO f9 FROM auth.sessions WHERE user_id = MARIA::uuid;
  SELECT count(*), md5(coalesce(string_agg(b::text, '|' ORDER BY b.id), '')) INTO f10, v_txt2
    FROM bitacora b WHERE usuario_id = MARIA::uuid;
  r := r || CASE WHEN v_txt = 'sin_error' AND n > 0 AND f8 = 1 AND f9 = 0 AND v_n2 > 0 AND f10 = v_n2 AND v_txt2 = v_md5
                 THEN format('OK    A1 Paula desactiva a María: activo = false, fecha y autora, %s sesiones borradas y sus %s filas de bitácora iguales', n, v_n2)
                 ELSE format('FALLA A1 %s · cuenta %s · sesiones %s→%s · bitácora %s→%s, md5 igual %s', v_txt, f8, n, f9, v_n2, f10, v_txt2 = v_md5) END;

  -- ---------- A2 · María, desactivada, vuelve a autenticarse ---------
  -- D19: no se banea en Auth; con una sesión nueva y vigente la RLS no le entrega nada.
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at) VALUES ('c3333333-0000-4000-8000-000000000001', MARIA::uuid, now(), now());
  INSERT INTO sesiones_actividad (session_id, usuario_id, navegador) VALUES ('c3333333-0000-4000-8000-000000000001', MARIA::uuid, 'Prueba');
  PERFORM set_config('request.jwt.claim.sub', MARIA, true), set_config('request.jwt.claims', json_build_object('sub', MARIA, 'role', 'authenticated', 'aal', 'aal1',
                     'session_id', 'c3333333-0000-4000-8000-000000000001')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT mi_rol()::text INTO v_txt;
  SELECT count(*) INTO n FROM calificaciones;
  SELECT count(*) INTO v_n2 FROM bitacora;
  SELECT count(*) INTO f8 FROM usuarios WHERE id <> MARIA::uuid;
  SELECT count(*) INTO f9 FROM usuarios WHERE id = MARIA::uuid AND NOT activo;
  RESET ROLE;
  r := r || CASE WHEN v_txt IS NULL AND n = 0 AND v_n2 = 0 AND f8 = 0
                 THEN 'OK    A2 María desactivada con sesión vigente: mi_rol() nulo y 0 filas de calificaciones, bitácora y otros usuarios'
                 ELSE format('FALLA A2 rol %s · calificaciones %s · bitácora %s · otros usuarios %s', v_txt, n, v_n2, f8) END;
  r := r || CASE WHEN f9 = 1 THEN 'OK    A2 solo lee su propia fila (activo = false): la app le muestra «cuenta desactivada»'
                 ELSE format('FALLA A2 lee %s filas propias', f9) END;

  -- ---------- A6 · Sin UPDATE directo; INSERT acotado; CHECK de RUT --
  PERFORM t_como(PAULA, 'aal2');
  SET LOCAL ROLE authenticated;
  v_txt  := t_error(format($q$UPDATE usuarios SET activo = true, desactivado_en = NULL, desactivado_por = NULL WHERE id = %L$q$, MARIA));
  v_txt2 := t_error(format($q$UPDATE usuarios SET rol = 'administrador' WHERE id = %L$q$, JORGE));
  r := r || CASE WHEN v_txt LIKE '42501|%' AND v_txt2 LIKE '42501|%' THEN 'OK    A6 UPDATE usuarios directo del administrador: rechazado (sin privilegio)'
                 ELSE format('FALLA A6 UPDATE directo: %s · %s', v_txt, v_txt2) END;
  v_txt  := t_error(format($q$INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id, creado_por) VALUES (%L, '9.000.007-1', 'Nuevo', 'prueba.nuevo@nuam.test', 'auditor', NULL, %L)$q$, NUEVO, JORGE));
  v_txt2 := t_error(format($q$INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id, activo, consentimiento_en) VALUES (%L, '9.000.007-1', 'Nuevo', 'prueba.nuevo@nuam.test', 'auditor', NULL, true, now())$q$, NUEVO));
  r := r || CASE WHEN v_txt LIKE '42501|%' AND v_txt2 LIKE '42501|%' THEN 'OK    A6 el cliente no puede escribir creado_por, activo ni consentimiento_en'
                 ELSE format('FALLA A6 columnas protegidas: %s · %s', v_txt, v_txt2) END;
  v_txt := t_error(format($q$INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id) VALUES (%L, '9.000.007-1', 'Nuevo', 'prueba.nuevo@nuam.test', 'auditor', NULL)$q$, NUEVO));
  RESET ROLE;
  SELECT count(*) INTO n FROM usuarios WHERE id = NUEVO::uuid AND creado_por = PAULA::uuid AND activo AND consentimiento_en IS NULL;
  r := r || CASE WHEN v_txt = 'sin_error' AND n = 1 THEN 'OK    A6 Paula registra una cuenta: creado_por = Paula (auth.uid()), activa y sin consentimiento'
                 ELSE format('FALLA A6 INSERT permitido: %s, filas %s', v_txt, n) END;
  BEGIN
    UPDATE usuarios SET rut = '9.000.003-8' WHERE id = JORGE::uuid;
    r := r || 'FALLA A6 un RUT con DV malo entró a usuarios'::text;
  EXCEPTION WHEN check_violation THEN
    GET STACKED DIAGNOSTICS v_txt = CONSTRAINT_NAME;
    r := r || CASE WHEN v_txt = 'ck_usuarios_rut' THEN 'OK    A6 RUT con DV malo rechazado en usuarios (ck_usuarios_rut)' ELSE format('FALLA A6 usuarios rechazado por %s', v_txt) END;
  END;
  BEGIN
    INSERT INTO corredores (rut, razon_social) VALUES ('99.000.003-5', 'PRUEBA DV malo');
    r := r || 'FALLA A6 un RUT con DV malo entró a corredores'::text;
  EXCEPTION WHEN check_violation THEN
    GET STACKED DIAGNOSTICS v_txt = CONSTRAINT_NAME;
    r := r || CASE WHEN v_txt = 'ck_corredores_rut' THEN 'OK    A6 RUT con DV malo rechazado en corredores (ck_corredores_rut)' ELSE format('FALLA A6 corredores rechazado por %s', v_txt) END;
  END;
  BEGIN
    UPDATE usuarios SET activo = false WHERE id = JORGE::uuid;
    r := r || 'FALLA A6 una cuenta quedó inactiva sin fecha ni autor'::text;
  EXCEPTION WHEN check_violation THEN
    r := r || 'OK    A6 una cuenta inactiva sin fecha ni autor es rechazada (ck_usuarios_desactivacion)'::text;
  END;

  -- ---------- SU1 · Ninguna función de public ni privado tiene un DELETE o UPDATE sin WHERE (adenda 11 de D31) ---
  -- La API entra como authenticator, que carga safeupdate: rechaza con 21000 todo
  -- DELETE o UPDATE sin WHERE, también dentro de funciones y triggers. db:test corre
  -- como postgres, y LOAD 'safeupdate' no está permitido para postgres (42501), así
  -- que se revisa el texto de las funciones: se quitan comentarios y literales, se
  -- corta por ';' y se buscan las sentencias DELETE FROM o UPDATE … SET sin WHERE
  -- (ON CONFLICT DO UPDATE no cuenta). Dos funciones de control, una mala y una
  -- buena, prueban que el barrido detecta las dos formas y no acusa las correctas;
  -- la mala incluye tablas y alias con dígitos (t_su_y2, f1, f2). El total n del
  -- mensaje cuenta solo las funciones reales, sin las dos de control.
  EXECUTE $q$CREATE FUNCTION public.t_su_control_mal() RETURNS void LANGUAGE plpgsql AS $f$
    BEGIN DELETE FROM pg_temp.t_su_x; UPDATE public.t_su_y SET a = 1;
          UPDATE public.t_su_y f1 SET a = 1; UPDATE public.t_su_y2 AS f2 SET a = 1; END $f$$q$;
  EXECUTE $q$CREATE FUNCTION public.t_su_control_bien() RETURNS void LANGUAGE plpgsql AS $f$
    BEGIN DELETE FROM pg_temp.t_su_x WHERE true; UPDATE public.t_su_y SET a = 1 WHERE a <> 1;
          INSERT INTO public.t_su_y (a) VALUES (1) ON CONFLICT (a) DO UPDATE SET a = 2;
          -- DELETE FROM public.t_su_y;  (comentario: no cuenta)
          PERFORM 'DELETE FROM public.t_su_y'; END $f$$q$;
  WITH f AS (
    SELECT ns.nspname || '.' || p.proname AS fn,
           regexp_replace(regexp_replace(regexp_replace(p.prosrc, '/\*.*?\*/', ' ', 'g'), '--[^\n]*', ' ', 'g'),
                          '''([^'']|'''')*''', '''''', 'g') AS src
      FROM pg_proc p JOIN pg_namespace ns ON ns.oid = p.pronamespace JOIN pg_language l ON l.oid = p.prolang
     WHERE ns.nspname IN ('public', 'privado') AND l.lanname IN ('plpgsql', 'sql')
       AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.classid = 'pg_proc'::regclass AND d.objid = p.oid AND d.deptype = 'e')
  ), s AS (
    SELECT f.fn, regexp_replace(btrim(x.stmt), '\s+', ' ', 'g') AS stmt
      FROM f, regexp_split_to_table(f.src, ';') x(stmt)
  ), malas AS (
    SELECT s.fn, s.stmt FROM s
     WHERE (s.stmt ~* '\mDELETE\s+FROM\M'
            OR regexp_replace(s.stmt, '\mDO\s+UPDATE\M', '', 'gi') ~* '\mUPDATE\s+(ONLY\s+)?[a-z0-9_."]+(\s+(AS\s+)?[a-z0-9_]+)?\s+SET\M')
       AND s.stmt !~* '\mWHERE\M'
  )
  SELECT (SELECT count(*) FROM f WHERE f.fn NOT LIKE 'public.t_su_control_%'),
         (SELECT string_agg(m.fn || ': ' || left(m.stmt, 80), ' · ' ORDER BY m.fn, m.stmt) FROM malas m WHERE m.fn NOT LIKE 'public.t_su_control_%'),
         (SELECT count(*) FROM malas m WHERE m.fn = 'public.t_su_control_mal'),
         (SELECT count(*) FROM malas m WHERE m.fn = 'public.t_su_control_bien')
    INTO n, v_txt, v_n2, f8_b;
  r := r || CASE WHEN v_txt IS NULL AND v_n2 = 4 AND f8_b = 0
                 THEN format('OK    SU1 ninguna de las %s funciones de public y privado tiene un DELETE o UPDATE sin WHERE (safeupdate de la API); el control malo da sus 4 (dos con dígitos en tabla y alias) y el bueno ninguna', n)
                 ELSE format('FALLA SU1 sin WHERE: %s · control malo %s (esperado 4) · control bueno %s (esperado 0)', coalesce(v_txt, 'ninguna'), v_n2, f8_b) END;

  SELECT count(*) INTO fallas FROM unnest(r) AS x WHERE x LIKE 'FALLA%';
  -- El mensaje lleva el resumen y las fallas; DETAIL lleva una línea por prueba.
  RAISE EXCEPTION USING
    MESSAGE = format('REPORTE %s de %s pruebas OK (todo revertido)%s', array_length(r, 1) - fallas, array_length(r, 1),
                     coalesce(' | ' || (SELECT string_agg(x, ' | ') FROM unnest(r) AS x WHERE x LIKE 'FALLA%'), '')),
    DETAIL  = array_to_string(ARRAY(SELECT split_part(x, ' (', 1) FROM unnest(r) AS x), E'\n');
END $prueba$;
