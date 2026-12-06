-- =====================================================================
-- HU-13 · Z-8 · Perfil del costo compartido del grabado (adenda 5 de D31)
--
-- 10.000 calificaciones de una analista y sus 300.000 factores, con los 30
-- factores distintos de cero (el peor caso de la foto de bitácora). No cambia
-- nada: ninguna política, trigger, índice ni función se toca; lo que se
-- compara se arma en tablas temporales o con consultas de solo lectura.
--
--  'r'  INSERT de los 300.000 factores con EXPLAIN (ANALYZE, BUFFERS), como
--       authenticated (RLS y fact_insert) y como postgres (BYPASSRLS), cada
--       uno deshecho con una subtransacción. Y, para estimar una política
--       equivalente, el costo de las dos formas de la misma condición sobre
--       las 300.000 filas: EXISTS por fila (la de hoy) y IN (hash una vez).
--  't'  Con los factores grabados (como postgres, sin medir):
--       · fn_foto_calificacion: 10.000 llamadas, costo por llamada;
--       · ct_bitacora_insert: 10.000 disparos (SET CONSTRAINTS IMMEDIATE);
--       · la misma inserción en bitácora por conjunto, en dos copias
--         temporales de bitacora, con y sin el índice GIN de valor_nuevo;
--       · ct_validar_suma_factores: 90.000 disparos;
--       · su consulta sola, 90.000 veces, y la misma regla en una sola
--         consulta agrupada para las 10.000 calificaciones.
--
-- Una fase por corrida (la API corta cada petición a los ~100 s); cada fase
-- se corre 3 veces y se informa la mediana.
-- NO DEJA DATOS: todo va entre BEGIN y ROLLBACK.
-- Ejecutar:  npx supabase db query --remote --yes -f supabase/pruebas/rendimiento_z8.sql
-- =====================================================================
BEGIN;

SELECT set_config('z8.fase', 'r', true);   -- 'r' o 't'

CREATE TEMP TABLE z8_resultado (orden serial, linea text);
CREATE TEMP TABLE z8_ids (id bigint PRIMARY KEY);

-- ---------- Datos: corredora, analista con sesión vigente, instrumento y 10.000 calificaciones ----
DO $datos$
DECLARE
  MARIA CONSTANT text := 'a1111111-0000-4000-8000-0000000000d8';
  cx int;
BEGIN
  INSERT INTO corredores (rut, razon_social) VALUES ('99.000.001-8', 'PRUEBA Z8 Corredora X') RETURNING id INTO cx;
  INSERT INTO auth.users (id, email, aud, role) VALUES (MARIA::uuid, 'prueba.z8@nuam.test', 'authenticated', 'authenticated');
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at) VALUES (MARIA::uuid, MARIA::uuid, now(), now());
  INSERT INTO sesiones_actividad (session_id, usuario_id, navegador) VALUES (MARIA::uuid, MARIA::uuid, 'Prueba Z8');
  INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id)
  VALUES (MARIA::uuid, '9.000.001-2', 'María (prueba Z8)', 'prueba.z8@nuam.test', 'analista', cx);
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('TZ8', 'AC', 'PRUEBA Z8');

  WITH ins AS (
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
    SELECT 2025, 'AC', 'TZ8', date '2025-01-02' + (g % 300), 800000 + g, cx, 'PERFIL Z8 ' || g, 'MANUAL', MARIA::uuid
      FROM generate_series(1, 10000) g
    RETURNING id)
  INSERT INTO z8_ids SELECT id FROM ins;
  ANALYZE z8_ids;

  PERFORM set_config('request.jwt.claim.sub', MARIA, true),
          set_config('request.jwt.claims', json_build_object('sub', MARIA, 'role', 'authenticated', 'aal', 'aal1',
                                                             'session_id', MARIA)::text, true);
END $datos$;

GRANT SELECT ON z8_ids TO authenticated;
SET CONSTRAINTS ALL DEFERRED;

-- Los 300.000 factores: F8 a F19 = 0,08333333 (F8–F16 suman 0,75) y F20 a F37 = 0,01; los 30 distintos de cero
CREATE TEMP VIEW z8_factores AS
SELECT i.id AS calificacion_id, s.numero AS columna, NULL::numeric(18,8) AS monto,
       CASE WHEN s.numero <= 19 THEN 0.08333333 ELSE 0.01 END::numeric(18,8) AS factor
  FROM z8_ids i CROSS JOIN columnas_sii s;
GRANT SELECT ON z8_factores TO authenticated;

-- ---------- 'r' · el INSERT de factores, con RLS y sin ella ----
DO $r$
DECLARE
  l text;
  plan_auth text[] := '{}';
  plan_pg text[] := '{}';
  t0 timestamptz;
  ms_exists numeric; ms_in numeric; n_exists bigint; n_in bigint;
  v_sql CONSTANT text := 'EXPLAIN (ANALYZE, BUFFERS) INSERT INTO factores (calificacion_id, columna, monto, factor) '
                      || 'SELECT calificacion_id, columna, monto, factor FROM z8_factores';
BEGIN
  IF current_setting('z8.fase') <> 'r' THEN RETURN; END IF;

  -- como authenticated (fact_insert revisa el EXISTS en cada fila)
  BEGIN
    SET LOCAL ROLE authenticated;
    FOR l IN EXECUTE v_sql LOOP plan_auth := plan_auth || l; END LOOP;
    RAISE EXCEPTION 'deshacer';
  EXCEPTION WHEN raise_exception THEN NULL;
  END;
  RESET ROLE;

  -- como postgres (BYPASSRLS: sin políticas)
  BEGIN
    FOR l IN EXECUTE v_sql LOOP plan_pg := plan_pg || l; END LOOP;
    RAISE EXCEPTION 'deshacer';
  EXCEPTION WHEN raise_exception THEN NULL;
  END;

  -- La misma condición de fact_insert sobre las 300.000 filas, en dos formas, como authenticated
  SET LOCAL ROLE authenticated;
  t0 := clock_timestamp();
  SELECT count(*) INTO n_exists FROM z8_factores f
   WHERE EXISTS (SELECT 1 FROM calificaciones c
                  WHERE c.id = f.calificacion_id
                    AND (((SELECT es_analista()) AND c.corredor_id = (SELECT mi_corredor()))
                         OR ((SELECT es_admin()) AND c.corredor_id IS NULL)));
  ms_exists := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  t0 := clock_timestamp();
  SELECT count(*) INTO n_in FROM z8_factores f
   WHERE f.calificacion_id IN (SELECT c.id FROM calificaciones c
                                WHERE ((SELECT es_analista()) AND c.corredor_id = (SELECT mi_corredor()))
                                   OR ((SELECT es_admin()) AND c.corredor_id IS NULL));
  ms_in := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  RESET ROLE;

  INSERT INTO z8_resultado (linea)
  SELECT 'Z8 (r) authenticated · ' || x FROM unnest(plan_auth) x
   WHERE x ~ '(Insert on|Trigger|Execution Time|Planning Time|SubPlan|InitPlan|Buffers: shared hit=\d+ read|Index)'
  UNION ALL
  SELECT 'Z8 (r) postgres · ' || x FROM unnest(plan_pg) x
   WHERE x ~ '(Insert on|Trigger|Execution Time|Planning Time|SubPlan|InitPlan|Index)';
  INSERT INTO z8_resultado (linea) VALUES
    (format('Z8 (r) condición de fact_insert con EXISTS por fila · %s ms · %s filas', ms_exists, n_exists)),
    (format('Z8 (r) la misma condición con IN (hash) · %s ms · %s filas', ms_in, n_in));
END $r$;

-- ---------- 't' · foto de bitácora y suma F8–F16 ----
DO $t$
DECLARE
  t0 timestamptz;
  ms_foto numeric; ms_bit numeric; ms_suma numeric; ms_consulta numeric; ms_grupo numeric;
  ms_bit_gin numeric; ms_bit_sin numeric; ms_fotos_conjunto numeric;
  n bigint; v_suma numeric; v_id bigint; v_largo numeric;
BEGIN
  IF current_setting('z8.fase') <> 't' THEN RETURN; END IF;

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT calificacion_id, columna, monto, factor FROM z8_factores;   -- sin medir; deja 90.000 disparos de la suma

  -- fn_foto_calificacion: 10.000 llamadas, una por calificación (como la llama el trigger)
  t0 := clock_timestamp();
  SELECT count(*), avg(length(fn_foto_calificacion(i.id)::text)) INTO n, v_largo FROM z8_ids i;
  ms_foto := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);

  -- Las mismas 10.000 fotos por conjunto, insertadas en dos copias temporales de bitacora
  CREATE TEMP TABLE z8_bit_gin (LIKE bitacora INCLUDING DEFAULTS INCLUDING IDENTITY INCLUDING INDEXES);
  CREATE TEMP TABLE z8_bit_sin (LIKE bitacora INCLUDING DEFAULTS INCLUDING IDENTITY);
  CREATE INDEX ON z8_bit_sin (usuario_id); CREATE INDEX ON z8_bit_sin (corredor_id);
  CREATE INDEX ON z8_bit_sin (fecha_hora DESC); CREATE INDEX ON z8_bit_sin (calificacion_id, id);
  t0 := clock_timestamp();
  CREATE TEMP TABLE z8_fotos AS
  SELECT c.id, c.corredor_id, c.origen,
         to_jsonb(c) - 'creado_en' - 'modificado_en'
         || jsonb_build_object('factores', coalesce(fx.f, '{}'::jsonb)) AS foto
    FROM calificaciones c
    JOIN z8_ids i ON i.id = c.id
    LEFT JOIN (SELECT f.calificacion_id, jsonb_object_agg(f.columna, f.factor ORDER BY f.columna) FILTER (WHERE f.factor <> 0) AS f
                 FROM factores f JOIN z8_ids i2 ON i2.id = f.calificacion_id
                GROUP BY f.calificacion_id) fx ON fx.calificacion_id = c.id;
  ms_fotos_conjunto := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  t0 := clock_timestamp();
  INSERT INTO z8_bit_gin (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
  SELECT auth.uid(), corredor_id, 'INSERT', origen, id, NULL, foto FROM z8_fotos;
  ms_bit_gin := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);
  t0 := clock_timestamp();
  INSERT INTO z8_bit_sin (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
  SELECT auth.uid(), corredor_id, 'INSERT', origen, id, NULL, foto FROM z8_fotos;
  ms_bit_sin := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);

  -- ct_bitacora_insert: los 10.000 disparos que dejó el INSERT de calificaciones
  t0 := clock_timestamp();
  SET CONSTRAINTS ct_bitacora_insert IMMEDIATE;
  ms_bit := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);

  -- ct_validar_suma_factores: 90.000 disparos (F8 a F16 de cada calificación)
  t0 := clock_timestamp();
  SET CONSTRAINTS ct_validar_suma_factores IMMEDIATE;
  ms_suma := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);

  -- su consulta sola, 90.000 veces (9 por calificación, como los disparos)
  t0 := clock_timestamp();
  FOR v_id IN SELECT i.id FROM z8_ids i CROSS JOIN generate_series(8, 16) LOOP
    SELECT coalesce(sum(f.factor), 0) INTO v_suma
      FROM public.factores f JOIN public.columnas_sii c ON c.numero = f.columna AND c.en_suma_validacion
     WHERE f.calificacion_id = v_id;
  END LOOP;
  ms_consulta := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);

  -- la misma regla una sola vez para las 10.000, agrupada
  t0 := clock_timestamp();
  SELECT count(*) INTO n FROM (
    SELECT f.calificacion_id
      FROM public.factores f JOIN public.columnas_sii c ON c.numero = f.columna AND c.en_suma_validacion
     WHERE f.calificacion_id IN (SELECT id FROM z8_ids)
     GROUP BY f.calificacion_id
    HAVING coalesce(sum(f.factor), 0) > 1) x;
  ms_grupo := round(extract(epoch FROM clock_timestamp() - t0) * 1000, 1);

  INSERT INTO z8_resultado (linea) VALUES
    (format('Z8 (t) fn_foto_calificacion · 10.000 llamadas %s ms · %s ms por llamada · foto de %s caracteres', ms_foto, round(ms_foto / 10000, 4), round(v_largo))),
    (format('Z8 (t) las 10.000 fotos por conjunto (una consulta) · %s ms', ms_fotos_conjunto)),
    (format('Z8 (t) INSERT de 10.000 filas en copia de bitacora con sus 6 índices (incluye GIN) · %s ms', ms_bit_gin)),
    (format('Z8 (t) INSERT de 10.000 filas en copia de bitacora sin el GIN de valor_nuevo · %s ms', ms_bit_sin)),
    (format('Z8 (t) ct_bitacora_insert · 10.000 disparos %s ms · %s ms por disparo', ms_bit, round(ms_bit / 10000, 4))),
    (format('Z8 (t) ct_validar_suma_factores · 90.000 disparos %s ms · %s ms por disparo', ms_suma, round(ms_suma / 90000, 4))),
    (format('Z8 (t) su consulta sola 90.000 veces · %s ms · %s ms por consulta', ms_consulta, round(ms_consulta / 90000, 4))),
    (format('Z8 (t) la regla agrupada una vez para 10.000 · %s ms · %s calificaciones sobre 1', ms_grupo, n));
END $t$;

SELECT linea FROM z8_resultado ORDER BY orden;

ROLLBACK;
