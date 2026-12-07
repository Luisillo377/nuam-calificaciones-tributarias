-- =====================================================================
-- HISTÓRICO (Z-13, adenda 15 de D31): la migración
-- 20261208120000_carga_montos_por_lotes.sql borra previsualizar_carga_montos,
-- grabar_carga_montos y privado.revisar_carga_montos. Este script queda como
-- evidencia de su adenda y ya NO corre contra la base después de ese push; no
-- se actualiza. La vista previa y el grabado de montos se prueban ahora en
-- pruebas_nube.sql (P13-C) y en rendimiento_hu13.apitest.ts.
-- ---------------------------------------------------------------------
-- HU-13 · Z-7 · Equivalencia de las reglas de montos antes y después de la
-- migración 20261206120000_calculo_montos_lote.sql (adenda 5 de D31)
--
-- Compara, sobre un corpus de 48 casos borde y 3.000 objetos al azar
-- (semilla 0.77), lo que devuelven hoy y después de la migración:
--   · privado.error_montos y privado.error_calculo_montos (los 4 campos);
--   · privado.factores_de_montos (para los montos que pasan error_montos);
--   · previsualizar_carga_montos de una carga con todas esas filas, como
--     analista (incluye una fila sin «montos» y otra con «montos»: null).
-- Espera 0 distintos en los tres y «vista previa idéntica: true».
--
-- Uso (todo se revierte): se arma un archivo con la PARTE 1, la migración y
-- la PARTE 2, y se ejecuta en un solo envío:
--   npx supabase db query --remote --yes -f <archivo armado>
-- Ejecutado tal cual, sin la migración en medio, compara la base consigo
-- misma (también da 0 distintos).
-- =====================================================================
-- ---------------- PARTE 1: el corpus y los resultados de hoy ----------------
BEGIN;
CREATE TEMP TABLE corpus (id serial, m jsonb);
INSERT INTO corpus (m) VALUES
 (NULL), ('null'), ('[]'), ('"x"'), ('5'), ('{}'),
 ('{"7":"1"}'), ('{"38":"1"}'), ('{"abc":"1"}'), ('{"08":"1"}'), ('{"abcdefghijklmnop":"1"}'),
 ('{"8":null}'), ('{"8":true}'), ('{"8":{"a":1}}'), ('{"8":[1]}'),
 ('{"8":"-1"}'), ('{"8":"-0"}'), ('{"8":"-0.000"}'), ('{"8":"-1.5","9":"1"}'), ('{"8":" 5 "}'), ('{"8":"1e3"}'), ('{"8":1000}'), ('{"8":1.5}'), ('{"8":-2}'),
 ('{"8":"12345678901"}'), ('{"8":"1234567890.12345678"}'), ('{"8":"1.123456789"}'), ('{"8":""}'), ('{"8":"   "}'), ('{"8":"+1"}'), ('{"8":".5"}'), ('{"8":"5."}'),
 ('{"8":"0","9":"0"}'), ('{"8":"0","25":"5"}'), ('{"25":"5"}'), ('{"8":"1","25":"2"}'), ('{"8":"1","25":"1"}'), ('{"8":"3","25":"3.00000001","30":"4"}'),
 ('{"9":"-1","8":"x"}'), ('{"8":"x","9":"-1"}'), ('{"10":"1","9":"x","8":"-1"}'), ('{"37":"1","8":"1","38":"1"}'),
 ('{"8":"1","9":"1","10":"1","11":"1","12":"1","13":"1"}'), ('{"8":"1","9":"1","10":"1"}'), ('{"8":"2","9":"1"}'),
 ('{"8":"1","9":"1","10":"1","11":"1","12":"1","13":"1","14":"1","15":"1","16":"1","17":"1","18":"1","19":"1"}'),
 ('{"8":"0.00000001","9":"9999999999.99999999"}'), ('{"8":"192770580","9":"64166308","11":"111818264","25":"71300000","30":"15838000"}');
SELECT setseed(0.77);
INSERT INTO corpus (m)
SELECT (SELECT jsonb_object_agg(k, v) FROM (
          SELECT CASE WHEN random() < 0.01 THEN 'x' || s ELSE s::text END AS k,
                 CASE WHEN r < 0.01 THEN to_jsonb('-3'::text)
                      WHEN r < 0.015 THEN 'null'::jsonb
                      WHEN r < 0.02 THEN to_jsonb('1.123456789'::text)
                      WHEN r < 0.03 THEN to_jsonb(floor(random()*1000)::int)
                      WHEN r < 0.25 THEN to_jsonb('0'::text)
                      WHEN r < 0.6 THEN to_jsonb(floor(random()*1000)::text)
                      ELSE to_jsonb(round((random()*9999999999)::numeric, (random()*8)::int)::text) END AS v
            FROM (SELECT s, random() AS r FROM generate_series(8, 37) s WHERE random() < CASE WHEN g % 3 = 0 THEN 0.9 ELSE 0.3 END) q) z)
  FROM generate_series(1, 3000) g;

CREATE TEMP TABLE antes AS
SELECT c.id, row(em.*)::text AS em, row(ec.*)::text AS ec,
       CASE WHEN em.o_codigo IS NULL THEN privado.factores_de_montos(c.m)::text END AS f
  FROM corpus c
 CROSS JOIN LATERAL privado.error_montos(c.m) em
 CROSS JOIN LATERAL privado.error_calculo_montos(c.m) ec;

-- vista previa como analista
DO $u$
DECLARE MARIA CONSTANT text := 'a1111111-0000-4000-8000-0000000000e7'; cx int;
BEGIN
  INSERT INTO corredores (rut, razon_social) VALUES ('99.000.001-8', 'PRUEBA Z7E Corredora X') RETURNING id INTO cx;
  INSERT INTO auth.users (id, email, aud, role) VALUES (MARIA::uuid, 'prueba.z7e@nuam.test', 'authenticated', 'authenticated');
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at) VALUES (MARIA::uuid, MARIA::uuid, now(), now());
  INSERT INTO sesiones_actividad (session_id, usuario_id, navegador) VALUES (MARIA::uuid, MARIA::uuid, 'Prueba Z7E');
  INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id)
  VALUES (MARIA::uuid, '9.000.001-2', 'María (prueba Z7E)', 'prueba.z7e@nuam.test', 'analista', cx);
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('TZ7E', 'AC', 'PRUEBA Z7E');
  PERFORM set_config('request.jwt.claim.sub', MARIA, true),
          set_config('request.jwt.claims', json_build_object('sub', MARIA, 'role', 'authenticated', 'aal', 'aal1', 'session_id', MARIA)::text, true);
END $u$;
CREATE TEMP TABLE carga AS
SELECT jsonb_agg(CASE WHEN c.id = 1 THEN f - 'montos'                       -- sin «montos»
                      WHEN c.id = 2 THEN f || '{"montos": null}'            -- «montos»: null
                      ELSE f END ORDER BY c.id) AS p
  FROM corpus c
 CROSS JOIN LATERAL (SELECT jsonb_build_object('fila', (c.id + 1)::text, 'ejercicio', '2025',
                       'mercado', CASE WHEN c.id % 97 = 0 THEN 'ZZ' ELSE 'AC' END, 'nemo', 'TZ7E',
                       'fec_pago', to_char(date '2025-01-02' + (c.id % 300), 'DD-MM-YYYY'),
                       'sec_eve', (700000 + CASE WHEN c.id % 211 = 0 THEN 1 ELSE c.id END)::text,
                       'descripcion', 'Z7E ' || c.id, 'montos', c.m) AS f) x;
CREATE TEMP TABLE vista_antes (v jsonb);
CREATE TEMP TABLE vista_despues (v jsonb);
GRANT SELECT ON carga TO authenticated;
GRANT INSERT, SELECT ON vista_antes, vista_despues TO authenticated;
SET LOCAL ROLE authenticated;
INSERT INTO vista_antes SELECT previsualizar_carga_montos((SELECT p FROM carga));
RESET ROLE;

-- ---------------- (aquí va la migración 20261206120000_calculo_montos_lote.sql) ----------------
-- ---------------- PARTE 2: los resultados después y la comparación ----------------

CREATE TEMP TABLE despues AS
SELECT c.id, row(em.*)::text AS em, row(ec.*)::text AS ec,
       CASE WHEN em.o_codigo IS NULL THEN privado.factores_de_montos(c.m)::text END AS f
  FROM corpus c
 CROSS JOIN LATERAL privado.error_montos(c.m) em
 CROSS JOIN LATERAL privado.error_calculo_montos(c.m) ec;
SET LOCAL ROLE authenticated;
INSERT INTO vista_despues SELECT previsualizar_carga_montos((SELECT p FROM carga));
RESET ROLE;

SELECT 'corpus ' || count(*) || ' · error_montos distintos ' || count(*) FILTER (WHERE a.em IS DISTINCT FROM d.em)
       || ' · error_calculo_montos distintos ' || count(*) FILTER (WHERE a.ec IS DISTINCT FROM d.ec)
       || ' · factores distintos ' || count(*) FILTER (WHERE a.f IS DISTINCT FROM d.f)
       || ' · con error de montos ' || count(*) FILTER (WHERE a.em <> '(,,,)')
       || ' · con error de cálculo ' || count(*) FILTER (WHERE a.em = '(,,,)' AND a.ec <> '(,,,)')
       || ' · sin error ' || count(*) FILTER (WHERE a.ec = '(,,,)') AS linea
  FROM antes a JOIN despues d USING (id)
UNION ALL
SELECT 'vista previa idéntica: ' || ((SELECT v FROM vista_antes) = (SELECT v FROM vista_despues))
       || ' · errores ' || jsonb_array_length((SELECT v FROM vista_despues) -> 'errores')
       || ' · filas con factores ' || jsonb_array_length((SELECT v FROM vista_despues) -> 'factores')
       || ' · errores de orden 9 antes ' || (SELECT count(*) FROM jsonb_array_elements((SELECT v FROM vista_antes) -> 'errores') e WHERE e ->> 'mensaje' LIKE 'SUMA_FACTORES%')
UNION ALL
(SELECT 'DIF ' || a.id || ' ' || coalesce((SELECT m::text FROM corpus WHERE id = a.id), 'NULL') || ' | antes ' || a.em || ' ' || a.ec || ' ' || coalesce(a.f, '-')
        || ' | después ' || d.em || ' ' || d.ec || ' ' || coalesce(d.f, '-')
   FROM antes a JOIN despues d USING (id)
  WHERE a.em IS DISTINCT FROM d.em OR a.ec IS DISTINCT FROM d.ec OR a.f IS DISTINCT FROM d.f
  ORDER BY a.id LIMIT 10)
UNION ALL
(SELECT 'filas 1 y 2 (sin montos / montos null): ' || string_agg(e::text, ' ; ')
   FROM jsonb_array_elements((SELECT v FROM vista_despues) -> 'errores') e WHERE (e ->> 'fila')::int IN (2, 3));

ROLLBACK;
