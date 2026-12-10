-- =====================================================================
-- HISTÓRICO (Z-13, adenda 15 de D31): la migración
-- 20261208120000_carga_montos_por_lotes.sql borra previsualizar_carga_montos,
-- grabar_carga_montos y privado.revisar_carga_montos. Este script queda como
-- evidencia de su adenda y ya NO corre contra la base después de ese push; no
-- se actualiza. La vista previa y el grabado de montos se prueban ahora en
-- pruebas_nube.sql (P13-C) y en rendimiento_hu13.apitest.ts.
-- ---------------------------------------------------------------------
-- HU-13 · Z-7 · Medición por pasos antes de la migración (adenda 4 de D31)
--
-- Las mismas 10.000 filas del PEOR CASO de rendimiento_p13.sql (30 montos de
-- 19 caracteres, semilla 0.13), como una analista (rol authenticated, RLS
-- activa). Cada paso se mide con clock_timestamp().
--
--  'v'  grabar_carga_montos (b), primera parte:
--       la vista previa interna y armar v_filas (las mismas sentencias de la
--       función, en el mismo orden).
--  'g'  grabar_carga_montos (b), segunda parte: cada sentencia de
--       privado.grabar_filas_carga('MONTO', ...) copiada de su definición viva,
--       y el COMMIT por separado: SET CONSTRAINTS ct_bitacora_insert IMMEDIATE
--       y después SET CONSTRAINTS ct_validar_suma_factores IMMEDIATE.
--       v_filas se arma sin medir con privado.factores_de_montos, que da los
--       mismos factores que la vista previa (P13-B (11)).
--  'f'  grabar_carga_factores con las mismas filas, pero con los 30 factores
--       de cada fila (todos distintos de cero) en vez de montos: validar, la
--       sentencia y los dos triggers del COMMIT por separado.
--
-- Las fases van separadas porque la API de administración corta cada
-- petición a los ~100 s (524). Se cambia la fase en la línea de set_config y
-- se ejecuta una vez por fase. Las copias de las sentencias son solo para
-- medir; no son reglas nuevas ni se usan fuera de este archivo.
--
-- NO DEJA DATOS: todo va entre BEGIN y ROLLBACK, incluido el objeto de Storage.
-- Ejecutar:  npx supabase db query --remote --yes -f supabase/pruebas/rendimiento_z7.sql
-- =====================================================================
BEGIN;

SELECT set_config('z7.fase', 'v', true);   -- 'v', 'g' o 'f'

CREATE TEMP TABLE z7_resultado (orden serial, linea text);
CREATE TEMP TABLE z7_estado (cx int, ruta text, filas jsonb);

-- ---------- Datos: corredora, analista con sesión vigente, instrumento, archivo y filas ----
DO $datos$
DECLARE
  MARIA CONSTANT text := 'a1111111-0000-4000-8000-0000000000d7';
  cx int;
  v_ruta text;
  v_filas jsonb;
BEGIN
  INSERT INTO corredores (rut, razon_social) VALUES ('99.000.001-8', 'PRUEBA Z7 Corredora X') RETURNING id INTO cx;
  INSERT INTO auth.users (id, email, aud, role) VALUES (MARIA::uuid, 'prueba.z7@nuam.test', 'authenticated', 'authenticated');
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at) VALUES (MARIA::uuid, MARIA::uuid, now(), now());
  INSERT INTO sesiones_actividad (session_id, usuario_id, navegador) VALUES (MARIA::uuid, MARIA::uuid, 'Prueba Z7');
  INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id)
  VALUES (MARIA::uuid, '9.000.001-2', 'María (prueba Z7)', 'prueba.z7@nuam.test', 'analista', cx);
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('TZ7', 'AC', 'PRUEBA Z7');
  v_ruta := cx || '/2026-12-06_z7aaaaaa_rendimiento_z7.csv';
  INSERT INTO storage.objects (bucket_id, name, owner_id) VALUES ('cargas-csv', v_ruta, MARIA);

  -- las 10.000 filas del peor caso, igual que rendimiento_p13.sql
  PERFORM setseed(0.13);
  SELECT jsonb_agg(jsonb_build_object(
           'fila', (g + 1)::text, 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TZ7',
           'fec_pago', to_char(date '2025-01-02' + (g % 300), 'DD-MM-YYYY'), 'sec_eve', (600000 + g)::text,
           'descripcion', 'CARGA DE PRUEBA Z7 ' || g,
           'montos', (SELECT jsonb_object_agg(s.numero::text,
                                ((100000000000000000 + floor(random() * 899999999999999999)::numeric) / 100000000)::numeric(18,8)::text)
                        FROM columnas_sii s WHERE g > 0)))
    INTO v_filas
    FROM generate_series(1, 10000) g;

  -- 'g': cada fila con sus factores ya calculados (lo que arma grabar_carga_montos)
  IF current_setting('z7.fase') = 'g' THEN
    SELECT jsonb_agg(e || jsonb_build_object('factores', privado.factores_de_montos(e -> 'montos')) ORDER BY (e ->> 'fila')::int)
      INTO v_filas FROM jsonb_array_elements(v_filas) e;
  END IF;

  -- 'f': las mismas filas con los 30 factores como texto y sin montos (lo que arma la pantalla de la HU-11)
  IF current_setting('z7.fase') = 'f' THEN
    SELECT jsonb_agg((e - 'montos') || jsonb_build_object('factores',
             (SELECT jsonb_object_agg(k.key, (k.value #>> '{}')::numeric(18,8)::text)
                FROM jsonb_each(privado.factores_de_montos(e -> 'montos')) k))
           ORDER BY (e ->> 'fila')::int)
      INTO v_filas FROM jsonb_array_elements(v_filas) e;
    INSERT INTO z7_resultado (linea)
    SELECT format('Z7 (f) factores distintos de cero por fila: mínimo %s, máximo %s; F8 a F19 suman 1 en %s de %s filas',
                  min(n), max(n), count(*) FILTER (WHERE s = 1), count(*))
      FROM (SELECT count(*) FILTER (WHERE (f.value #>> '{}')::numeric <> 0) AS n,
                   sum((f.value #>> '{}')::numeric) FILTER (WHERE f.key::int BETWEEN 8 AND 19) AS s
              FROM jsonb_array_elements(v_filas) e CROSS JOIN LATERAL jsonb_each(e -> 'factores') f
             GROUP BY e ->> 'fila') x;
  END IF;

  INSERT INTO z7_estado (cx, ruta, filas) VALUES (cx, v_ruta, v_filas);
  INSERT INTO z7_resultado (linea)
  VALUES (format('Z7 fase %s · p_filas %s bytes (%s MB)', current_setting('z7.fase'),
                 octet_length(v_filas::text), round(octet_length(v_filas::text) / 1e6, 2)));

  PERFORM set_config('request.jwt.claim.sub', MARIA, true),
          set_config('request.jwt.claims', json_build_object('sub', MARIA, 'role', 'authenticated', 'aal', 'aal1',
                                                             'session_id', MARIA)::text, true);
END $datos$;

SET CONSTRAINTS ALL DEFERRED;

-- ---------- 'v' · grabar_carga_montos: vista previa interna y armar v_filas ----
DO $v$
DECLARE
  p_filas jsonb := (SELECT filas FROM z7_estado);
  v_vista jsonb;
  v_filas jsonb;
  t0 timestamptz;
  v_ms_vista numeric; v_ms_armar numeric;
BEGIN
  IF current_setting('z7.fase') <> 'v' THEN RETURN; END IF;
  SET LOCAL ROLE authenticated;

  t0 := clock_timestamp();
  v_vista := previsualizar_carga_montos(p_filas);
  v_ms_vista := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);

  t0 := clock_timestamp();
  SELECT jsonb_agg(e.fila_json || jsonb_build_object('factores', fx.factores) ORDER BY fx.fila)
    INTO v_filas
    FROM jsonb_array_elements(p_filas) AS e(fila_json)
    JOIN (SELECT (v ->> 'fila')::int AS fila,
                 (SELECT jsonb_object_agg((7 + a.i)::text, a.t)
                    FROM jsonb_array_elements_text(v -> 'f') WITH ORDINALITY AS a(t, i)) AS factores
            FROM jsonb_array_elements(v_vista -> 'factores') AS v) fx
      ON fx.fila = (e.fila_json ->> 'fila')::int;
  v_ms_armar := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  RESET ROLE;

  INSERT INTO z7_resultado (linea) VALUES
    (format('Z7 (v) vista previa interna · %s ms · errores %s · filas con factores %s',
            v_ms_vista, jsonb_array_length(v_vista -> 'errores'), jsonb_array_length(v_vista -> 'factores'))),
    (format('Z7 (v) armar v_filas · %s ms · %s filas', v_ms_armar, jsonb_array_length(v_filas)));
END $v$;

-- ---------- 'g' · cada sentencia de privado.grabar_filas_carga('MONTO', ...) y el COMMIT ----
DO $g$
DECLARE
  p_tipo CONSTANT text := 'MONTO';
  p_filas jsonb := (SELECT filas FROM z7_estado);
  p_ruta text := (SELECT ruta FROM z7_estado);
  p_nombre_archivo text := 'rendimiento_z7.csv';
  v_corredor integer;
  v_carga bigint;
  v_nuevas integer; v_ajustes integer; v_actualizadas integer;
  n_fact bigint; n_upd_c bigint; n_upd_f bigint;
  t0 timestamptz;
  t_total timestamptz;
  ms numeric[] := '{}';
BEGIN
  IF current_setting('z7.fase') <> 'g' THEN RETURN; END IF;
  SET LOCAL ROLE authenticated;
  t_total := clock_timestamp();

  v_corredor := mi_corredor();
  IF v_corredor IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: la prueba no corre como analista';
  END IF;

  -- 1. INSERT en cargas_masivas
  t0 := clock_timestamp();
  INSERT INTO cargas_masivas (tipo, nombre_archivo, ruta_storage, filas_total, filas_error, estado, usuario_id, corredor_id)
  VALUES (p_tipo, p_nombre_archivo, p_ruta, jsonb_array_length(p_filas), 0, 'GRABADA', auth.uid(), v_corredor)
  RETURNING id INTO v_carga;
  ms := ms || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);

  -- 2. La tabla temporal: CREATE, TRUNCATE e INSERT de las filas
  t0 := clock_timestamp();
  CREATE TEMP TABLE IF NOT EXISTS carga_filas (
    fila integer, ejercicio smallint, mercado char(2), instrumento text, fecha_pago date, secuencia integer,
    descripcion text, factores jsonb, montos jsonb, id_propia bigint, id_oficial bigint, nueva boolean NOT NULL DEFAULT false
  ) ON COMMIT DROP;
  TRUNCATE carga_filas;
  INSERT INTO carga_filas (fila, ejercicio, mercado, instrumento, fecha_pago, secuencia, descripcion, factores, montos)
  SELECT x.fila::int, btrim(x.ejercicio)::smallint, btrim(x.mercado), upper(btrim(x.nemo)),
         make_date(substr(btrim(x.fec_pago), 7, 4)::int, substr(btrim(x.fec_pago), 4, 2)::int, substr(btrim(x.fec_pago), 1, 2)::int),
         btrim(x.sec_eve)::int, btrim(x.descripcion), coalesce(x.factores, '{}'::jsonb),
         CASE WHEN p_tipo = 'MONTO' THEN coalesce(x.montos, '{}'::jsonb) END
    FROM jsonb_to_recordset(p_filas) AS x(fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                          sec_eve text, descripcion text, factores jsonb, montos jsonb);
  ms := ms || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);

  -- 3. Búsqueda por llave: propia
  t0 := clock_timestamp();
  UPDATE carga_filas t SET id_propia = c.id
    FROM calificaciones c
   WHERE c.corredor_id = v_corredor AND c.ejercicio = t.ejercicio AND c.mercado = t.mercado
     AND c.instrumento = t.instrumento AND c.fecha_pago = t.fecha_pago AND c.secuencia_evento = t.secuencia;
  ms := ms || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);

  -- 4. Búsqueda por llave: oficial
  t0 := clock_timestamp();
  UPDATE carga_filas t SET id_oficial = c.id
    FROM calificaciones c
   WHERE t.id_propia IS NULL AND c.corredor_id IS NULL AND c.ejercicio = t.ejercicio AND c.mercado = t.mercado
     AND c.instrumento = t.instrumento AND c.fecha_pago = t.fecha_pago AND c.secuencia_evento = t.secuencia;
  ms := ms || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);

  -- 5. crear_ajustes
  t0 := clock_timestamp();
  UPDATE carga_filas t SET id_propia = a.ajuste_id, nueva = true
    FROM privado.crear_ajustes((SELECT array_agg(id_oficial) FROM carga_filas WHERE id_oficial IS NOT NULL)) a
   WHERE t.id_oficial = a.oficial_id;
  GET DIAGNOSTICS v_ajustes = ROW_COUNT;
  ms := ms || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);

  -- 6. INSERT de calificaciones (con el UPDATE de carga_filas que lo acompaña)
  t0 := clock_timestamp();
  WITH insertadas AS (
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, carga_id, creado_por)
    SELECT t.ejercicio, t.mercado, t.instrumento, t.fecha_pago, t.secuencia, v_corredor,
           t.descripcion, false, 0, 'ARCHIVO', v_carga, auth.uid()
      FROM carga_filas t
     WHERE t.id_propia IS NULL
    RETURNING id, ejercicio, mercado, instrumento, fecha_pago, secuencia_evento)
  UPDATE carga_filas t SET id_propia = i.id, nueva = true
    FROM insertadas i
   WHERE t.id_propia IS NULL AND i.ejercicio = t.ejercicio AND i.mercado = t.mercado AND i.instrumento = t.instrumento
     AND i.fecha_pago = t.fecha_pago AND i.secuencia_evento = t.secuencia;
  GET DIAGNOSTICS v_nuevas = ROW_COUNT;
  ms := ms || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);

  -- 7. INSERT de factores
  t0 := clock_timestamp();
  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT t.id_propia, s.numero,
         CASE WHEN p_tipo = 'MONTO' THEN coalesce(nullif(btrim(t.montos ->> s.numero::text), '')::numeric, 0)::numeric(18,8) END,
         coalesce(nullif(btrim(t.factores ->> s.numero::text), '')::numeric, 0)::numeric(18,8)
    FROM carga_filas t
   CROSS JOIN columnas_sii s
   WHERE t.nueva AND t.id_oficial IS NULL;
  GET DIAGNOSTICS n_fact = ROW_COUNT;
  ms := ms || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);

  -- 8. UPDATE de calificaciones que ya existían
  t0 := clock_timestamp();
  UPDATE calificaciones c
     SET descripcion = t.descripcion, origen = 'ARCHIVO', carga_id = v_carga
    FROM carga_filas t
   WHERE c.id = t.id_propia AND (t.id_oficial IS NOT NULL OR NOT t.nueva);
  GET DIAGNOSTICS n_upd_c = ROW_COUNT;
  ms := ms || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);

  -- 9. UPDATE de factores que cambian
  t0 := clock_timestamp();
  UPDATE factores f
     SET monto = n.monto, factor = n.factor
    FROM (SELECT t.id_propia AS id, s.numero AS columna,
                 CASE WHEN p_tipo = 'MONTO' THEN coalesce(nullif(btrim(t.montos ->> s.numero::text), '')::numeric, 0)::numeric(18,8) END AS monto,
                 coalesce(nullif(btrim(t.factores ->> s.numero::text), '')::numeric, 0)::numeric(18,8) AS factor
            FROM carga_filas t CROSS JOIN columnas_sii s
           WHERE t.id_oficial IS NOT NULL OR NOT t.nueva) n
   WHERE f.calificacion_id = n.id AND f.columna = n.columna
     AND (f.monto IS DISTINCT FROM n.monto OR f.factor IS DISTINCT FROM n.factor);
  GET DIAGNOSTICS n_upd_f = ROW_COUNT;
  ms := ms || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);

  -- 10. Resumen que devuelve la función
  t0 := clock_timestamp();
  SELECT count(*) FILTER (WHERE NOT nueva) INTO v_actualizadas FROM carga_filas;
  ms := ms || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);

  ms := ms || round(extract(epoch FROM clock_timestamp() - t_total) * 1000, 1);   -- [11] toda la sentencia

  -- COMMIT, trigger por trigger
  t0 := clock_timestamp();
  SET CONSTRAINTS ct_bitacora_insert IMMEDIATE;
  ms := ms || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);         -- [12]
  t0 := clock_timestamp();
  SET CONSTRAINTS ct_validar_suma_factores IMMEDIATE;
  ms := ms || round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);         -- [13]
  RESET ROLE;

  INSERT INTO z7_resultado (linea) VALUES
    (format('Z7 (g) 1 INSERT en cargas_masivas · %s ms', ms[1])),
    (format('Z7 (g) 2 tabla temporal (CREATE, TRUNCATE e INSERT de 10.000 filas) · %s ms', ms[2])),
    (format('Z7 (g) 3 búsqueda por llave propia · %s ms', ms[3])),
    (format('Z7 (g) 4 búsqueda por llave oficial · %s ms', ms[4])),
    (format('Z7 (g) 5 crear_ajustes · %s ms · ajustes %s', ms[5], v_ajustes)),
    (format('Z7 (g) 6 INSERT de calificaciones · %s ms · %s filas', ms[6], v_nuevas)),
    (format('Z7 (g) 7 INSERT de factores · %s ms · %s factores', ms[7], n_fact)),
    (format('Z7 (g) 8 UPDATE de calificaciones · %s ms · %s filas', ms[8], n_upd_c)),
    (format('Z7 (g) 9 UPDATE de factores · %s ms · %s factores', ms[9], n_upd_f)),
    (format('Z7 (g) 10 resumen · %s ms · actualizadas %s', ms[10], v_actualizadas)),
    (format('Z7 (g) sentencia de grabar_filas_carga completa · %s ms', ms[11])),
    (format('Z7 (g) COMMIT ct_bitacora_insert · %s ms', ms[12])),
    (format('Z7 (g) COMMIT ct_validar_suma_factores · %s ms', ms[13])),
    (format('Z7 (g) grabar_filas_carga + COMMIT · %s ms', ms[11] + ms[12] + ms[13]));
END $g$;

-- ---------- 'f' · grabar_carga_factores con las mismas filas y 30 factores distintos de cero ----
DO $f$
DECLARE
  v_filas jsonb := (SELECT filas FROM z7_estado);
  v_ruta text := (SELECT ruta FROM z7_estado);
  v_r jsonb;
  v_err jsonb;
  t0 timestamptz;
  ms_validar numeric; ms_sentencia numeric; ms_bit numeric; ms_suma numeric;
BEGIN
  IF current_setting('z7.fase') <> 'f' THEN RETURN; END IF;
  SET LOCAL ROLE authenticated;

  t0 := clock_timestamp();
  v_err := validar_carga_factores(v_filas);
  ms_validar := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);

  t0 := clock_timestamp();
  v_r := grabar_carga_factores('rendimiento_z7.csv', v_ruta, v_filas);   -- vuelve a validar dentro
  ms_sentencia := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);

  t0 := clock_timestamp();
  SET CONSTRAINTS ct_bitacora_insert IMMEDIATE;
  ms_bit := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  t0 := clock_timestamp();
  SET CONSTRAINTS ct_validar_suma_factores IMMEDIATE;
  ms_suma := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  RESET ROLE;

  INSERT INTO z7_resultado (linea) VALUES
    (format('Z7 (f) validar_carga_factores · %s ms · errores %s', ms_validar, jsonb_array_length(v_err))),
    (format('Z7 (f) grabar_carga_factores (sentencia, incluye validar) · %s ms · %s', ms_sentencia, v_r)),
    (format('Z7 (f) COMMIT ct_bitacora_insert · %s ms', ms_bit)),
    (format('Z7 (f) COMMIT ct_validar_suma_factores · %s ms', ms_suma)),
    (format('Z7 (f) TOTAL sentencia + COMMIT · %s ms', ms_sentencia + ms_bit + ms_suma));
END $f$;

INSERT INTO z7_resultado (linea)
SELECT format('Contexto: bitácora de la corredora %s registros; avisos Realtime en calificaciones:corredor:<X> %s',
              (SELECT count(*) FROM bitacora b WHERE b.corredor_id = e.cx),
              (SELECT count(*) FROM realtime.messages m WHERE m.topic = 'calificaciones:corredor:' || e.cx))
  FROM z7_estado e;

SELECT linea FROM z7_resultado ORDER BY orden;

ROLLBACK;
