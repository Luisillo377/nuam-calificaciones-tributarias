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
GRANT EXECUTE ON FUNCTION public.t_como(text, text), public.t_debe_fallar(text, text[]) TO authenticated, anon;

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

  -- agrega una línea OK/FALLA según una condición
BEGIN
  SET CONSTRAINTS ALL IMMEDIATE;

  -- ---------- Datos de prueba (se revierten al final) ----------------
  INSERT INTO corredores (rut, razon_social) VALUES ('99.000.001-1', 'PRUEBA Corredora X') RETURNING id INTO cx;
  INSERT INTO corredores (rut, razon_social) VALUES ('99.000.002-2', 'PRUEBA Corredora Y') RETURNING id INTO cy;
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
  INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id, activo) VALUES
    (MARIA::uuid,  '9.000.001-1', 'María (prueba)',  'prueba.maria@nuam.test',  'analista',      cx,   true),
    (ANDRES::uuid, '9.000.002-2', 'Andrés (prueba)', 'prueba.andres@nuam.test', 'analista',      cy,   true),
    (JORGE::uuid,  '9.000.003-3', 'Jorge (prueba)',  'prueba.jorge@nuam.test',  'auditor',       NULL, true),
    (PAULA::uuid,  '9.000.004-4', 'Paula (prueba)',  'prueba.paula@nuam.test',  'administrador', NULL, true),
    (CAMILA::uuid, '9.000.005-5', 'Camila (prueba)', 'prueba.camila@nuam.test', 'analista',      cx,   false);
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
  UPDATE usuarios SET activo = false WHERE id = ANDRES::uuid;
  GET DIAGNOSTICS n = ROW_COUNT;
  r := r || CASE WHEN n = 1 THEN 'OK    S5 Paula desactiva a Andrés' ELSE 'FALLA S5 Paula no pudo desactivar a Andrés' END;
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

  SELECT count(*) INTO fallas FROM unnest(r) AS x WHERE x LIKE 'FALLA%';
  -- El mensaje lleva el resumen y las fallas; DETAIL lleva una línea por prueba.
  RAISE EXCEPTION USING
    MESSAGE = format('REPORTE %s de %s pruebas OK (todo revertido)%s', array_length(r, 1) - fallas, array_length(r, 1),
                     coalesce(' | ' || (SELECT string_agg(x, ' | ') FROM unnest(r) AS x WHERE x LIKE 'FALLA%'), '')),
    DETAIL  = array_to_string(ARRAY(SELECT split_part(x, ' (', 1) FROM unnest(r) AS x), E'\n');
END $prueba$;
