-- =====================================================================
-- HISTÓRICO (Z-13, adenda 15 de D31): la migración
-- 20261208120000_carga_montos_por_lotes.sql borra previsualizar_carga_montos,
-- grabar_carga_montos y privado.revisar_carga_montos. Este script queda como
-- evidencia de su adenda y ya NO corre contra la base después de ese push; no
-- se actualiza. La vista previa y el grabado de montos se prueban ahora en
-- pruebas_nube.sql (P13-C) y en rendimiento_hu13.apitest.ts.
-- ---------------------------------------------------------------------
-- HU-13 · Z-10 · ¿La meta del grabado se alcanza en esta instancia?
-- (adenda 7 de D31)
--
-- Cuatro modos, uno por corrida (línea de set_config):
--  'factores'  el grabado de factores de la HU-11 con 10.000 filas nuevas,
--              los mismos datos que HU11-Q5 (a): la sentencia y los
--              triggers del COMMIT (SET CONSTRAINTS ALL IMMEDIATE). Es el
--              control: se intercala con rendimiento_p13.sql fase 'b'.
--  'perfil'    la sentencia del grabado de montos de 10.000 filas nuevas
--              (los datos de P13, peor caso), paso por paso, con el mismo SQL
--              de grabar_carga_montos y grabar_filas_carga:
--                1 verificar_archivo_carga y verificar_filas_carga
--                2 revisar_carga_montos (a carga_revision)
--                3 cargar_filas_carga y los factores calculados a carga_filas
--                4 cargas_masivas y las dos búsquedas de llave
--                5 crear_ajustes
--                6 INSERT de calificaciones: sin triggers de usuario
--                  (revertido) y con todos (avisos y cola de la bitácora)
--                7 INSERT de los 300.000 factores con todo
--                8 los UPDATE de lo existente (0 filas con filas nuevas)
--              y después los triggers del COMMIT.
--  'partes_1' y 'partes_2'  los pasos 1 a 6 y, después, el INSERT de los
--              300.000 factores en variantes, cada una en una subtransacción
--              que se revierte (dos corridas por el límite de ~100 s):
--                partes_1  7a  a una temporal sin índices, FK ni triggers (el
--                              costo de armar y escribir las filas)
--                          7a2 a una tabla normal con la PK (índice y WAL),
--                              como postgres
--                          7b2 a factores sin triggers de usuario, como
--                              postgres (índice, WAL y FK, sin RLS)
--                partes_2  7b  a factores sin triggers de usuario, como
--                              analista (índice, WAL, FK y RLS)
--                          7c  7b + los avisos por sentencia (tabla de transición)
--                          7d  7b + las colas de la Z-8 (tabla de transición)
--              Desactivar triggers exige ALTER TABLE como postgres: toma un
--              bloqueo exclusivo de factores o calificaciones hasta el fin de
--              la subtransacción y se revierte con ella.
--
-- Z-10b (adenda 8): se usa solo el modo 'factores', con la 20261206150000
-- (Z-11) también en la marca, después de la 20261206140000. Los modos
-- 'perfil' y 'partes' reproducen el grabado de montos de antes de la Z-11
-- (pasos 2 y 3 con carga_revision); no sirven para medirla.
--
-- Va entre BEGIN y ROLLBACK, con las migraciones donde está el marcador. NO
-- DEJA DATOS. Solo datos ficticios. Cada corrida revierte más de 10.000
-- filas: antes, la base bajo 400 MB; después, VACUUM de factores,
-- calificaciones y bitacora (regla 4 de la adenda 8).
--   npx supabase db query --remote --yes -f <archivo armado>
-- =====================================================================
BEGIN;

SELECT set_config('z10.modo', 'perfil', true);   -- 'factores', 'perfil', 'partes_1' o 'partes_2'

-- ---------------- (aquí van las migraciones 20261206120000, 20261206130000 y 20261206140000) ----------------

CREATE TEMP TABLE z10_resultado (orden serial, linea text);
CREATE TEMP TABLE z10_estado (cx int, ruta text, filas jsonb);
GRANT INSERT, SELECT ON z10_resultado TO authenticated;
GRANT USAGE ON SEQUENCE z10_resultado_orden_seq TO authenticated;
GRANT SELECT ON z10_estado TO authenticated;

DO $datos$
DECLARE
  MARIA CONSTANT text := 'a1111111-0000-4000-8000-0000000000a0';
  cx int;
  v_ruta text;
  v_filas jsonb;
BEGIN
  INSERT INTO corredores (rut, razon_social) VALUES ('99.000.001-8', 'PRUEBA Z10 Corredora X') RETURNING id INTO cx;
  INSERT INTO auth.users (id, email, aud, role) VALUES (MARIA::uuid, 'prueba.z10@nuam.test', 'authenticated', 'authenticated');
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at) VALUES (MARIA::uuid, MARIA::uuid, now(), now());
  INSERT INTO sesiones_actividad (session_id, usuario_id, navegador) VALUES (MARIA::uuid, MARIA::uuid, 'Prueba Z10');
  INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id)
  VALUES (MARIA::uuid, '9.000.001-2', 'María (prueba Z10)', 'prueba.z10@nuam.test', 'analista', cx);
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('TZ10', 'AC', 'PRUEBA Z10');
  v_ruta := cx || '/2026-12-06_z10aaaaa_rendimiento_z10.csv';
  INSERT INTO storage.objects (bucket_id, name, owner_id) VALUES ('cargas-csv', v_ruta, MARIA);

  IF current_setting('z10.modo') = 'factores' THEN
    -- los datos de HU11-Q5: 10.000 filas con los 30 factores como texto
    SELECT jsonb_agg(jsonb_build_object(
             'fila', (g + 1)::text, 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TZ10',
             'fec_pago', to_char(date '2025-01-02' + (g % 300), 'DD-MM-YYYY'), 'sec_eve', (500000 + g)::text,
             'descripcion', 'CARGA DE PRUEBA Q5 ' || g,
             'factores', (SELECT jsonb_object_agg(s.numero::text,
                                   CASE s.numero WHEN 8 THEN '0.52277431' WHEN 9 THEN '0.17400052' WHEN 11 THEN '0.30322517'
                                                 WHEN 25 THEN '0.19335488' WHEN 30 THEN '0.04294924' ELSE '0.00000000' END)
                            FROM columnas_sii s)))
      INTO v_filas
      FROM generate_series(1, 10000) g;
  ELSE
    -- los datos de P13: 10.000 filas, 30 montos de 19 caracteres cada una
    PERFORM setseed(0.13);
    SELECT jsonb_agg(jsonb_build_object(
             'fila', (g + 1)::text, 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TZ10',
             'fec_pago', to_char(date '2025-01-02' + (g % 300), 'DD-MM-YYYY'), 'sec_eve', (600000 + g)::text,
             'descripcion', 'CARGA DE PRUEBA P13 ' || g,
             'montos', (SELECT jsonb_object_agg(s.numero::text,
                                  ((100000000000000000 + floor(random() * 899999999999999999)::numeric) / 100000000)::numeric(18,8)::text)
                          FROM columnas_sii s WHERE g > 0)))
      INTO v_filas
      FROM generate_series(1, 10000) g;
  END IF;
  INSERT INTO z10_estado VALUES (cx, v_ruta, v_filas);

  PERFORM set_config('request.jwt.claim.sub', MARIA, true),
          set_config('request.jwt.claims', json_build_object('sub', MARIA, 'role', 'authenticated', 'aal', 'aal1',
                                                             'session_id', MARIA)::text, true);
END $datos$;

SET CONSTRAINTS ALL DEFERRED;

-- ---------- 'factores': el control de la HU-11 ----------
DO $f$
DECLARE
  v_filas jsonb := (SELECT filas FROM z10_estado);
  v_ruta text := (SELECT ruta FROM z10_estado);
  v_r jsonb; t0 timestamptz; v_sentencia numeric; v_commit numeric;
BEGIN
  IF current_setting('z10.modo') <> 'factores' THEN RETURN; END IF;
  SET LOCAL ROLE authenticated;
  t0 := clock_timestamp();
  v_r := grabar_carga_factores('rendimiento_z10.csv', v_ruta, v_filas);
  v_sentencia := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  t0 := clock_timestamp();
  SET CONSTRAINTS ALL IMMEDIATE;
  v_commit := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  SET CONSTRAINTS ALL DEFERRED;
  RESET ROLE;
  INSERT INTO z10_resultado (linea)
  VALUES (format('Z10 factores %s · 10.000 filas nuevas %s · sentencia %s ms · triggers del COMMIT %s ms · TOTAL %s ms · meta 35.000 ms',
                 CASE WHEN v_sentencia + v_commit <= 35000 THEN 'OK' ELSE 'Z (> 35 s)' END, v_r, v_sentencia, v_commit, v_sentencia + v_commit));
END $f$;

-- ---------- 'perfil', 'partes_1' y 'partes_2': la sentencia del grabado de montos por pasos ----------
DO $p$
DECLARE
  v_modo text := current_setting('z10.modo');
  v_medir boolean := current_setting('z10.modo') = 'perfil';
  v_filas jsonb := (SELECT filas FROM z10_estado);
  v_ruta text := (SELECT ruta FROM z10_estado);
  v_corredor integer;
  v_carga bigint;
  v_n bigint;
  t0 timestamptz; t_total timestamptz;
  v_ms numeric;
  v_paso text;
  v_pasos text[] := '{}';
  v_lin text;
BEGIN
  IF v_modo NOT IN ('perfil', 'partes_1', 'partes_2') THEN RETURN; END IF;
  SET LOCAL ROLE authenticated;
  v_corredor := mi_corredor();
  t_total := clock_timestamp();

  -- 1 · entrada
  t0 := clock_timestamp();
  PERFORM privado.verificar_archivo_carga('rendimiento_z10.csv', v_ruta);
  PERFORM privado.verificar_filas_carga(v_filas);
  v_pasos := v_pasos || format('1 verificar archivo y filas %s ms', round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1));

  -- 2 · errores y factores, una vez
  t0 := clock_timestamp();
  CREATE TEMP TABLE IF NOT EXISTS carga_revision (fila integer, codigo text, factores jsonb) ON COMMIT DROP;
  TRUNCATE carga_revision;
  INSERT INTO carga_revision (fila, codigo, factores)
  SELECT r.fila, r.codigo, r.factores FROM privado.revisar_carga_montos(v_filas) r;
  SELECT count(*) INTO v_n FROM carga_revision WHERE codigo IS NOT NULL;
  IF v_n > 0 THEN RAISE EXCEPTION 'Z10: la carga de prueba tiene % errores', v_n; END IF;
  v_pasos := v_pasos || format('2 revisar_carga_montos %s ms', round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1));

  -- 3 · carga_filas con los factores calculados
  t0 := clock_timestamp();
  PERFORM privado.cargar_filas_carga('MONTO', v_filas);
  UPDATE carga_filas t SET factores = r.factores FROM carga_revision r WHERE r.fila = t.fila AND r.factores IS NOT NULL;
  v_pasos := v_pasos || format('3 cargar_filas_carga y factores a carga_filas %s ms', round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1));

  -- 4 · cargas_masivas y llaves
  t0 := clock_timestamp();
  INSERT INTO cargas_masivas (tipo, nombre_archivo, ruta_storage, filas_total, filas_error, estado, usuario_id, corredor_id)
  VALUES ('MONTO', 'rendimiento_z10.csv', v_ruta, (SELECT count(*) FROM carga_filas), 0, 'GRABADA', auth.uid(), v_corredor)
  RETURNING id INTO v_carga;
  UPDATE carga_filas t SET id_propia = c.id
    FROM calificaciones c
   WHERE c.corredor_id = v_corredor AND c.ejercicio = t.ejercicio AND c.mercado = t.mercado
     AND c.instrumento = t.instrumento AND c.fecha_pago = t.fecha_pago AND c.secuencia_evento = t.secuencia;
  UPDATE carga_filas t SET id_oficial = c.id
    FROM calificaciones c
   WHERE t.id_propia IS NULL AND c.corredor_id IS NULL AND c.ejercicio = t.ejercicio AND c.mercado = t.mercado
     AND c.instrumento = t.instrumento AND c.fecha_pago = t.fecha_pago AND c.secuencia_evento = t.secuencia;
  v_pasos := v_pasos || format('4 cargas_masivas y búsqueda de llaves %s ms', round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1));

  -- 5 · crear_ajustes
  t0 := clock_timestamp();
  UPDATE carga_filas t SET id_propia = a.ajuste_id, nueva = true
    FROM privado.crear_ajustes((SELECT array_agg(id_oficial) FROM carga_filas WHERE id_oficial IS NOT NULL)) a
   WHERE t.id_oficial = a.oficial_id;
  v_pasos := v_pasos || format('5 crear_ajustes %s ms', round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1));

  -- 6a · INSERT de calificaciones sin triggers de usuario (se revierte)
  IF v_medir THEN
    BEGIN
      RESET ROLE;
      ALTER TABLE calificaciones DISABLE TRIGGER USER;
      SET LOCAL ROLE authenticated;
      t0 := clock_timestamp();
      WITH insertadas AS (
        INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                    descripcion, isfut, factor_actualizacion, origen, carga_id, creado_por)
        SELECT t.ejercicio, t.mercado, t.instrumento, t.fecha_pago, t.secuencia, v_corredor,
               t.descripcion, false, 0, 'ARCHIVO', v_carga, auth.uid()
          FROM carga_filas t WHERE t.id_propia IS NULL
        RETURNING id, ejercicio, mercado, instrumento, fecha_pago, secuencia_evento)
      UPDATE carga_filas t SET id_propia = i.id, nueva = true
        FROM insertadas i
       WHERE t.id_propia IS NULL AND i.ejercicio = t.ejercicio AND i.mercado = t.mercado AND i.instrumento = t.instrumento
         AND i.fecha_pago = t.fecha_pago AND i.secuencia_evento = t.secuencia;
      v_ms := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
      RAISE EXCEPTION 'Z10REV';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM <> 'Z10REV' THEN RAISE; END IF;
    END;
    SET LOCAL ROLE authenticated;
    v_pasos := v_pasos || format('6a INSERT de 10.000 calificaciones sin triggers de usuario (revertido) %s ms', v_ms);
  END IF;

  -- 6 · INSERT de calificaciones con todo: avisos por sentencia y cola de la bitácora (Z-8)
  t0 := clock_timestamp();
  WITH insertadas AS (
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, carga_id, creado_por)
    SELECT t.ejercicio, t.mercado, t.instrumento, t.fecha_pago, t.secuencia, v_corredor,
           t.descripcion, false, 0, 'ARCHIVO', v_carga, auth.uid()
      FROM carga_filas t WHERE t.id_propia IS NULL
    RETURNING id, ejercicio, mercado, instrumento, fecha_pago, secuencia_evento)
  UPDATE carga_filas t SET id_propia = i.id, nueva = true
    FROM insertadas i
   WHERE t.id_propia IS NULL AND i.ejercicio = t.ejercicio AND i.mercado = t.mercado AND i.instrumento = t.instrumento
     AND i.fecha_pago = t.fecha_pago AND i.secuencia_evento = t.secuencia;
  v_pasos := v_pasos || format('6 INSERT de 10.000 calificaciones con todos sus triggers %s ms', round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1));

  -- 7a a 7d · los 300.000 factores por partes, cada variante revertida
  IF NOT v_medir THEN
    FOR v_paso IN SELECT unnest(CASE v_modo WHEN 'partes_1' THEN ARRAY['7a', '7a2', '7b2'] ELSE ARRAY['7b', '7c', '7d'] END) LOOP
      BEGIN
        RESET ROLE;
        IF v_paso = '7a' THEN
          CREATE TEMP TABLE z10_factores_sin (LIKE factores INCLUDING DEFAULTS);
          GRANT INSERT ON z10_factores_sin TO authenticated;
        ELSIF v_paso = '7a2' THEN
          CREATE TABLE public.z10_factores_pk (LIKE factores INCLUDING DEFAULTS INCLUDING CONSTRAINTS INCLUDING INDEXES);
        ELSE
          ALTER TABLE factores DISABLE TRIGGER USER;
          IF v_paso = '7c' THEN
            ALTER TABLE factores ENABLE TRIGGER tr_factores_aviso_insert;
          ELSIF v_paso = '7d' THEN
            ALTER TABLE factores ENABLE TRIGGER tr_factores_suma_inicio;
            ALTER TABLE factores ENABLE TRIGGER tr_factores_suma_cola_insert;
          END IF;
        END IF;
        IF v_paso NOT IN ('7a2', '7b2') THEN
          SET LOCAL ROLE authenticated;
        END IF;
        t0 := clock_timestamp();
        IF v_paso = '7a2' THEN
          INSERT INTO public.z10_factores_pk (calificacion_id, columna, monto, factor)
          SELECT t.id_propia, s.numero,
                 coalesce(nullif(btrim(t.montos ->> s.numero::text), '')::numeric, 0)::numeric(18,8),
                 coalesce(nullif(btrim(t.factores ->> s.numero::text), '')::numeric, 0)::numeric(18,8)
            FROM carga_filas t CROSS JOIN columnas_sii s
           WHERE t.nueva AND t.id_oficial IS NULL;
        ELSIF v_paso = '7a' THEN
          INSERT INTO z10_factores_sin (calificacion_id, columna, monto, factor)
          SELECT t.id_propia, s.numero,
                 coalesce(nullif(btrim(t.montos ->> s.numero::text), '')::numeric, 0)::numeric(18,8),
                 coalesce(nullif(btrim(t.factores ->> s.numero::text), '')::numeric, 0)::numeric(18,8)
            FROM carga_filas t CROSS JOIN columnas_sii s
           WHERE t.nueva AND t.id_oficial IS NULL;
        ELSE
          INSERT INTO factores (calificacion_id, columna, monto, factor)
          SELECT t.id_propia, s.numero,
                 coalesce(nullif(btrim(t.montos ->> s.numero::text), '')::numeric, 0)::numeric(18,8),
                 coalesce(nullif(btrim(t.factores ->> s.numero::text), '')::numeric, 0)::numeric(18,8)
            FROM carga_filas t CROSS JOIN columnas_sii s
           WHERE t.nueva AND t.id_oficial IS NULL;
        END IF;
        v_ms := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
        RAISE EXCEPTION 'Z10REV';
      EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'Z10REV' THEN RAISE; END IF;
      END;
      SET LOCAL ROLE authenticated;
      v_pasos := v_pasos || format('%s INSERT de 300.000 factores %s %s ms', v_paso,
                                   CASE v_paso WHEN '7a' THEN 'a una temporal sin índices, FK ni triggers'
                                               WHEN '7a2' THEN 'a una tabla normal con la PK, como postgres (índice y WAL)'
                                               WHEN '7b2' THEN 'sin triggers de usuario, como postgres (índice, WAL y FK, sin RLS)'
                                               WHEN '7b' THEN 'sin triggers de usuario, como analista (índice, WAL, FK y RLS)'
                                               WHEN '7c' THEN 'sin triggers de usuario + avisos por sentencia'
                                               ELSE 'sin triggers de usuario + colas de la Z-8' END, v_ms);
    END LOOP;
  END IF;

  IF NOT v_medir THEN
    RESET ROLE;
    FOREACH v_lin IN ARRAY v_pasos LOOP
      INSERT INTO z10_resultado (linea) VALUES ('Z10 ' || v_modo || ' · ' || v_lin);
    END LOOP;
    RETURN;
  END IF;

  -- 7 · INSERT de los 300.000 factores con todo (FK, RLS, avisos, colas de la Z-8 y la suma diferida en cola)
  t0 := clock_timestamp();
  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT t.id_propia, s.numero,
         coalesce(nullif(btrim(t.montos ->> s.numero::text), '')::numeric, 0)::numeric(18,8),
         coalesce(nullif(btrim(t.factores ->> s.numero::text), '')::numeric, 0)::numeric(18,8)
    FROM carga_filas t CROSS JOIN columnas_sii s
   WHERE t.nueva AND t.id_oficial IS NULL;
  v_pasos := v_pasos || format('7 INSERT de 300.000 factores con todo %s ms', round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1));

  -- 8 · lo existente (0 filas cuando todas son nuevas)
  t0 := clock_timestamp();
  UPDATE calificaciones c SET descripcion = t.descripcion, origen = 'ARCHIVO', carga_id = v_carga
    FROM carga_filas t WHERE c.id = t.id_propia AND (t.id_oficial IS NOT NULL OR NOT t.nueva);
  UPDATE factores f SET monto = n.monto, factor = n.factor
    FROM (SELECT t.id_propia AS id, s.numero AS columna,
                 coalesce(nullif(btrim(t.montos ->> s.numero::text), '')::numeric, 0)::numeric(18,8) AS monto,
                 coalesce(nullif(btrim(t.factores ->> s.numero::text), '')::numeric, 0)::numeric(18,8) AS factor
            FROM carga_filas t CROSS JOIN columnas_sii s WHERE t.id_oficial IS NOT NULL OR NOT t.nueva) n
   WHERE f.calificacion_id = n.id AND f.columna = n.columna
     AND (f.monto IS DISTINCT FROM n.monto OR f.factor IS DISTINCT FROM n.factor);
  v_pasos := v_pasos || format('8 UPDATE de lo existente %s ms', round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1));
  v_pasos := v_pasos || format('sentencia por pasos, en total %s ms', round(extract(epoch FROM clock_timestamp() - t_total) * 1000, 1));

  t0 := clock_timestamp();
  SET CONSTRAINTS ALL IMMEDIATE;
  v_pasos := v_pasos || format('triggers del COMMIT %s ms', round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1));
  SET CONSTRAINTS ALL DEFERRED;
  RESET ROLE;

  FOREACH v_lin IN ARRAY v_pasos LOOP
    INSERT INTO z10_resultado (linea) VALUES ('Z10 ' || v_modo || ' · ' || v_lin);
  END LOOP;
END $p$;

SELECT linea FROM z10_resultado ORDER BY orden;

ROLLBACK;
