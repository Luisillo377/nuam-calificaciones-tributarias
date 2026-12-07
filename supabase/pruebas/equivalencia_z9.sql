-- =====================================================================
-- HISTÓRICO (Z-13, adenda 15 de D31): la migración
-- 20261208120000_carga_montos_por_lotes.sql borra previsualizar_carga_montos,
-- grabar_carga_montos y privado.revisar_carga_montos. Este script queda como
-- evidencia de su adenda y ya NO corre contra la base después de ese push; no
-- se actualiza. La vista previa y el grabado de montos se prueban ahora en
-- pruebas_nube.sql (P13-C) y en rendimiento_hu13.apitest.ts.
-- ---------------------------------------------------------------------
-- HU-13 · Z-9 · Equivalencia de la cabecera de las cargas antes y después
-- de la migración 20261206140000_vista_previa_montos.sql (adenda 7 de D31)
--
-- errores_cabecera_carga es compartida con la HU-11. Compara lo que
-- devuelven hoy y después de la migración, como analista:
--   · public.validar_carga_factores (HU-11), la respuesta completa;
--   · privado.errores_cabecera_carga con p_exige_calculo false y true;
--   · public.previsualizar_carga_montos (que ahora usa la cabecera por lote).
-- Sobre estas cargas:
--   · HU11-Q1, Q2, Q3 y Q4 (3 y 100 filas): las filas de pruebas_nube.sql,
--     con sus instrumentos (TQ1N, TQ1P, TQ1O, TQ1Q, TQ1X no inscrito, TQ4);
--   · BORDES: cada regla de la cabecera, con NULL, vacíos, espacios,
--     minúsculas, llaves repetidas e instrumento de otro mercado;
--   · AZAR: 3.000 filas al azar (semilla 0.39) con valores válidos e
--     inválidos de cada campo, factores y montos.
-- Espera «diferencias 0» en todas las comparaciones.
--
-- Uso (todo se revierte): se arma un archivo con la PARTE 1, las migraciones
-- 20261206120000, 20261206130000 y 20261206140000, y la PARTE 2, y se
-- ejecuta en un solo envío:
--   npx supabase db query --remote --yes -f <archivo armado>
-- Ejecutado tal cual, sin las migraciones en medio, compara la base consigo
-- misma (también da 0 diferencias). Solo datos ficticios.
-- =====================================================================
-- ---------------- PARTE 1: las cargas y los resultados de hoy ----------------
BEGIN;
DO $u$
DECLARE MARIA CONSTANT text := 'a1111111-0000-4000-8000-0000000000f9'; cx int;
BEGIN
  INSERT INTO corredores (rut, razon_social) VALUES ('99.000.009-3', 'PRUEBA Z9E Corredora X') RETURNING id INTO cx;
  INSERT INTO auth.users (id, email, aud, role) VALUES (MARIA::uuid, 'prueba.z9e@nuam.test', 'authenticated', 'authenticated');
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at) VALUES (MARIA::uuid, MARIA::uuid, now(), now());
  INSERT INTO sesiones_actividad (session_id, usuario_id, navegador) VALUES (MARIA::uuid, MARIA::uuid, 'Prueba Z9E');
  INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id)
  VALUES (MARIA::uuid, '9.000.009-8', 'María (prueba Z9E)', 'prueba.z9e@nuam.test', 'analista', cx);
  -- un mercado ficticio sin cálculo, para INSTRUMENTO_OTRO_MERCADO y MERCADO_SIN_CALCULO
  INSERT INTO mercados
  SELECT (jsonb_populate_record(m, '{"codigo": "ZY", "nombre": "PRUEBA Z9E", "calculo_automatico": false}')).*
    FROM mercados m WHERE m.codigo = 'AC';
  INSERT INTO instrumentos (nemo, mercado, nombre) VALUES
    ('TQ1N', 'AC', 'PRUEBA Z9E Q1 N'), ('TQ1P', 'AC', 'PRUEBA Z9E Q1 P'), ('TQ1O', 'AC', 'PRUEBA Z9E Q1 O'),
    ('TQ1Q', 'AC', 'PRUEBA Z9E Q1 Q'), ('TQ4', 'AC', 'PRUEBA Z9E Q4'), ('TZ9A', 'AC', 'PRUEBA Z9E A'),
    ('TZ9C', 'AC', 'PRUEBA Z9E C'), ('TZ9B', 'ZY', 'PRUEBA Z9E B OTRO MERCADO');
  INSERT INTO instrumentos (nemo, mercado, nombre, inscrito) VALUES ('TQ1X', 'AC', 'PRUEBA Z9E Q1 X NO INSCRITO', false);
  PERFORM set_config('request.jwt.claim.sub', MARIA, true),
          set_config('request.jwt.claims', json_build_object('sub', MARIA, 'role', 'authenticated', 'aal', 'aal1', 'session_id', MARIA)::text, true);
END $u$;

CREATE TEMP TABLE cargas (nombre text PRIMARY KEY, p jsonb);
-- HU11-Q1 a Q4, tal cual en pruebas_nube.sql
INSERT INTO cargas VALUES
 ('HU11-Q1', '[{"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TQ1N","fec_pago":"03-01-2025","sec_eve":"141000","descripcion":"NUEVA Q1","factores":{"8":"0.5","11":"0.5"}},
               {"fila":"3","ejercicio":"2025","mercado":"AC","nemo":"tq1p","fec_pago":"02-01-2025","sec_eve":"141001","descripcion":"PROPIA Q1 POR ARCHIVO","factores":{"8":"0.3","9":"0.7"}},
               {"fila":"4","ejercicio":"2025","mercado":"AC","nemo":"TQ1O","fec_pago":"01-07-2025","sec_eve":"141002","descripcion":"AJUSTE Q1 POR ARCHIVO","factores":{"8":"0.25","11":"0.75"}},
               {"fila":"5","ejercicio":"2025","mercado":"AC","nemo":"TQ1X","fec_pago":"03-01-2025","sec_eve":"141004","descripcion":"NO INSCRITO Q1","factores":{"8":"1"}}]'),
 ('HU11-Q2', jsonb_build_array(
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
    jsonb_build_object('fila', '25', 'ejercicio', '1999', 'mercado', 'AC', 'nemo', 'TQ1N', 'fec_pago', '04-01-2025', 'sec_eve', '142010', 'descripcion', 'EJERCICIO', 'factores', '{"8":"1"}'::jsonb))),
 ('HU11-Q3', '[{"fila":"2","ejercicio":"2025","mercado":"AC","nemo":"TQ1N","fec_pago":"05-01-2025","sec_eve":"143000","descripcion":"Q3","factores":{"8":"1"}}]');
INSERT INTO cargas
SELECT 'HU11-Q4-' || t.filas,
       (SELECT jsonb_agg(jsonb_build_object('fila', (g + 1)::text, 'ejercicio', '2025', 'mercado', 'AC', 'nemo', 'TQ4',
                                            'fec_pago', '06-01-2025', 'sec_eve', (t.base + g)::text, 'descripcion', 'Q4 ' || g,
                                            'factores', '{"8":"0.5","11":"0.5"}'::jsonb))
          FROM generate_series(1, t.filas) g)
  FROM (VALUES (3, 144000), (100, 145000)) AS t(filas, base);

-- BORDES: una regla por fila; las filas 40 a 47 repiten llaves con espacios, minúsculas y ceros a la izquierda
INSERT INTO cargas
SELECT 'BORDES', jsonb_agg(jsonb_strip_nulls(jsonb_build_object('fila', (b.n + 1)::text)) || b.f ORDER BY b.n)
  FROM (VALUES
    (1,  '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"910001","descripcion":"VALIDA","factores":{"8":"1"},"montos":{"8":"10"}}'::jsonb),
    (2,  '{"mercado":"AC","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"910002","descripcion":"SIN EJERCICIO"}'),
    (3,  '{"ejercicio":null,"mercado":"AC","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"910003","descripcion":"EJERCICIO NULL"}'),
    (4,  '{"ejercicio":"","mercado":"AC","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"910004","descripcion":"EJERCICIO VACIO"}'),
    (5,  '{"ejercicio":" 2025 ","mercado":"AC","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"910005","descripcion":"EJERCICIO CON ESPACIOS"}'),
    (6,  '{"ejercicio":"2099","mercado":"AC","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"910006","descripcion":"EJERCICIO FUTURO"}'),
    (7,  '{"ejercicio":"20a5","mercado":"AC","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"910007","descripcion":"EJERCICIO LETRA"}'),
    (8,  '{"ejercicio":"2000","mercado":"AC","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"910008","descripcion":"EJERCICIO 2000"}'),
    (9,  '{"ejercicio":"2025","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"910009","descripcion":"SIN MERCADO"}'),
    (10, '{"ejercicio":"2025","mercado":"","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"910010","descripcion":"MERCADO VACIO"}'),
    (11, '{"ejercicio":"2025","mercado":" AC ","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"910011","descripcion":"MERCADO CON ESPACIOS"}'),
    (12, '{"ejercicio":"2025","mercado":"ac","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"910012","descripcion":"MERCADO MINUSCULAS"}'),
    (13, '{"ejercicio":"2025","mercado":"ZZ","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"910013","descripcion":"MERCADO NO EXISTE"}'),
    (14, '{"ejercicio":"2025","mercado":"ZY","nemo":"TZ9B","fec_pago":"04-01-2025","sec_eve":"910014","descripcion":"MERCADO SIN CALCULO"}'),
    (15, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9B","fec_pago":"04-01-2025","sec_eve":"910015","descripcion":"INSTRUMENTO OTRO MERCADO"}'),
    (16, '{"ejercicio":"2025","mercado":"AC","fec_pago":"04-01-2025","sec_eve":"910016","descripcion":"SIN NEMO"}'),
    (17, '{"ejercicio":"2025","mercado":"AC","nemo":" tz9a ","fec_pago":"04-01-2025","sec_eve":"910017","descripcion":"NEMO MINUSCULAS Y ESPACIOS"}'),
    (18, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ-9","fec_pago":"04-01-2025","sec_eve":"910018","descripcion":"NEMO CON GUION"}'),
    (19, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9NOEXISTE","fec_pago":"04-01-2025","sec_eve":"910019","descripcion":"NEMO NO EXISTE"}'),
    (20, '{"ejercicio":"2025","mercado":"AC","nemo":"ABCDEFGHIJKLMNOPQRSTU","fec_pago":"04-01-2025","sec_eve":"910020","descripcion":"NEMO 21"}'),
    (21, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9A","sec_eve":"910021","descripcion":"SIN FECHA"}'),
    (22, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9A","fec_pago":"29-02-2024","sec_eve":"910022","descripcion":"BISIESTO"}'),
    (23, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9A","fec_pago":"29-02-2025","sec_eve":"910023","descripcion":"NO BISIESTO"}'),
    (24, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9A","fec_pago":"4-1-2025","sec_eve":"910024","descripcion":"FECHA CORTA"}'),
    (25, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9A","fec_pago":"04/01/2025","sec_eve":"910025","descripcion":"FECHA BARRAS"}'),
    (26, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9A","fec_pago":"00-01-2025","sec_eve":"910026","descripcion":"DIA CERO"}'),
    (27, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9A","fec_pago":" 05-01-2025 ","sec_eve":"910027","descripcion":"FECHA CON ESPACIOS"}'),
    (28, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9A","fec_pago":"31-04-2025","sec_eve":"910028","descripcion":"31 DE ABRIL"}'),
    (29, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9A","fec_pago":"04-01-2025","descripcion":"SIN SECUENCIA"}'),
    (30, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"-1","descripcion":"SECUENCIA NEGATIVA"}'),
    (31, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"abc","descripcion":"SECUENCIA LETRAS"}'),
    (32, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"1234567890","descripcion":"SECUENCIA 10"}'),
    (33, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"910033"}'),
    (34, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"910034","descripcion":"   "}'),
    (35, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"910035","descripcion":"200 + espacios                                                                                                                                                                                         "}'),
    (36, '{}'),
    (37, '{"ejercicio":"2025","mercado":"ZY","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":"910037","descripcion":"MERCADO ZY CON NEMO AC"}'),
    (38, '{"ejercicio":2025,"mercado":"AC","nemo":"TZ9A","fec_pago":"04-01-2025","sec_eve":910038,"descripcion":"NUMEROS JSON"}'),
    (39, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9C","fec_pago":"04-01-2025","sec_eve":"910039","descripcion":"VALIDA C","montos":{"8":"x"}}'),
    (40, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9A","fec_pago":"07-01-2025","sec_eve":"910100","descripcion":"LLAVE A1"}'),
    (41, '{"ejercicio":" 2025","mercado":"AC ","nemo":"tz9a","fec_pago":"07-01-2025 ","sec_eve":"0910100","descripcion":"LLAVE A2"}'),
    (42, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9A","fec_pago":"07-01-2025","sec_eve":" 910100 ","descripcion":"LLAVE A3"}'),
    (43, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9A","fec_pago":"07-01-2025","sec_eve":"910101","descripcion":"LLAVE B1"}'),
    (44, '{"ejercicio":"2024","mercado":"AC","nemo":"TZ9A","fec_pago":"07-01-2025","sec_eve":"910101","descripcion":"OTRO EJERCICIO"}'),
    (45, '{"ejercicio":"2025","mercado":"ZZ","nemo":"TZ9A","fec_pago":"07-01-2025","sec_eve":"910101","descripcion":"LLAVE B CON MERCADO INVALIDO"}'),
    (46, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9B","fec_pago":"07-01-2025","sec_eve":"910101","descripcion":"LLAVE B OTRO MERCADO"}'),
    (47, '{"ejercicio":"2025","mercado":"AC","nemo":"TZ9NOEXISTE","fec_pago":"07-01-2025","sec_eve":"910101","descripcion":"LLAVE B NEMO NO EXISTE"}')
  ) AS b(n, f);

-- AZAR: 3.000 filas, cada campo con valores válidos (los más) e inválidos; secuencias de un rango corto para repetir llaves
SELECT setseed(0.39);
CREATE TEMP TABLE azar AS
SELECT g AS n,
       (ARRAY['2025','2025','2025','2024','2000',' 2025 ','1999','2099','abcd','',NULL])[1 + floor(random() * 11)::int] AS ejercicio,
       (ARRAY['AC','AC','AC','AC',' AC','ac','ZZ','ZY','A','',NULL])[1 + floor(random() * 11)::int] AS mercado,
       (ARRAY['TZ9A','TZ9A','TZ9C','TQ1N','tz9a',' TZ9C ','TZ9B','TZ9NOEXISTE','T-9','',NULL])[1 + floor(random() * 11)::int] AS nemo,
       CASE WHEN random() < 0.85 THEN to_char(date '2025-01-01' + floor(random() * 5)::int, 'DD-MM-YYYY')
            ELSE (ARRAY['31-02-2025','29-02-2024','4-1-2025','04/01/2025',' 05-01-2025 ','00-01-2025','',NULL])[1 + floor(random() * 8)::int] END AS fec_pago,
       CASE WHEN random() < 0.9 THEN (920000 + floor(random() * 30)::int)::text
            ELSE (ARRAY['0','-1','abc','0920001',' 920002 ','1234567890','',NULL])[1 + floor(random() * 8)::int] END AS sec_eve,
       CASE WHEN random() < 0.92 THEN 'Z9 AZAR ' || g
            ELSE (ARRAY['','   ',repeat('D', 201),NULL])[1 + floor(random() * 4)::int] END AS descripcion,
       (ARRAY['{"8":"0.5","11":"0.5"}','{"8":"1"}','{"8":"0.123456789"}','{"8":"0.6","9":"0.2","11":"0.25"}','{"8":"0"}','{"40":"1"}',NULL])[1 + floor(random() * 7)::int]::jsonb AS factores,
       (ARRAY['{"8":"40","11":"60"}','{"8":"1","25":"2"}','{"8":"0"}','{"8":"-1"}','{"8":"x"}',NULL])[1 + floor(random() * 6)::int]::jsonb AS montos
  FROM generate_series(1, 3000) g;
INSERT INTO cargas
SELECT 'AZAR', jsonb_agg(jsonb_strip_nulls(jsonb_build_object('fila', (a.n + 1)::text, 'ejercicio', a.ejercicio, 'mercado', a.mercado,
                                                              'nemo', a.nemo, 'fec_pago', a.fec_pago, 'sec_eve', a.sec_eve,
                                                              'descripcion', a.descripcion, 'factores', a.factores, 'montos', a.montos))
                 ORDER BY a.n)
  FROM azar a;

-- Lo que devuelve cada función, como texto, para comparar
CREATE TEMP TABLE salidas (fase text, carga text, funcion text, salida text, PRIMARY KEY (fase, carga, funcion));
GRANT SELECT ON cargas TO authenticated;
GRANT INSERT, SELECT ON salidas TO authenticated;
CREATE FUNCTION pg_temp.z9_correr(p_fase text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE c record;
BEGIN
  SET LOCAL ROLE authenticated;
  FOR c IN SELECT * FROM cargas ORDER BY nombre LOOP
    INSERT INTO salidas VALUES (p_fase, c.nombre, 'validar_carga_factores', validar_carga_factores(c.p)::text);
    INSERT INTO salidas
    SELECT p_fase, c.nombre, 'errores_cabecera_carga(' || x.exige || ')',
           coalesce((SELECT string_agg(concat_ws('|', e.fila, e.orden, e.columna, e.codigo, e.detalle, e.mensaje), E'\n' ORDER BY e.fila, e.orden)
                       FROM privado.errores_cabecera_carga(c.p, x.exige) e), '')
      FROM (VALUES (false), (true)) AS x(exige);
    INSERT INTO salidas VALUES (p_fase, c.nombre, 'previsualizar_carga_montos', previsualizar_carga_montos(c.p)::text);
  END LOOP;
  RESET ROLE;
END $f$;
SELECT pg_temp.z9_correr('antes');

-- ---------------- (aquí van las migraciones 20261206120000, 20261206130000 y 20261206140000) ----------------
-- ---------------- PARTE 2: los resultados después y la comparación ----------------

SELECT pg_temp.z9_correr('despues');

SELECT 'comparaciones ' || count(*) || ' · diferencias ' || count(*) FILTER (WHERE a.salida IS DISTINCT FROM d.salida)
       || ' · cargas ' || count(DISTINCT a.carga) || ' · filas ' || (SELECT sum(jsonb_array_length(p)) FROM cargas)
       || ' · errores de validar_carga_factores en AZAR ' || (SELECT jsonb_array_length(d2.salida::jsonb) FROM salidas d2
                                                             WHERE d2.fase = 'despues' AND d2.carga = 'AZAR' AND d2.funcion = 'validar_carga_factores')
       || ' · errores de cabecera en AZAR ' || (SELECT count(*) FROM regexp_split_to_table((SELECT d3.salida FROM salidas d3
                                                  WHERE d3.fase = 'despues' AND d3.carga = 'AZAR' AND d3.funcion = 'errores_cabecera_carga(true)'), E'\n'))
       || ' · errores_cabecera_lote presente: ' || (to_regprocedure('privado.errores_cabecera_lote(integer[],text[],text[],text[],text[],text[],text[],boolean)') IS NOT NULL)
       AS linea
  FROM salidas a JOIN salidas d ON d.carga = a.carga AND d.funcion = a.funcion AND d.fase = 'despues'
 WHERE a.fase = 'antes'
UNION ALL
(SELECT 'códigos en AZAR y BORDES: ' || string_agg(x.codigo || ' ' || x.n, ' · ' ORDER BY x.codigo)
   FROM (SELECT e ->> 'codigo' AS codigo, count(*) AS n
           FROM salidas s CROSS JOIN jsonb_array_elements(s.salida::jsonb) e
          WHERE s.fase = 'despues' AND s.funcion = 'validar_carga_factores' AND s.carga IN ('AZAR', 'BORDES')
          GROUP BY 1) x)
UNION ALL
(SELECT 'IGUAL ' || a.carga || ' · ' || a.funcion || ' · ' || length(a.salida) || ' caracteres'
   FROM salidas a JOIN salidas d ON d.carga = a.carga AND d.funcion = a.funcion AND d.fase = 'despues'
  WHERE a.fase = 'antes' AND a.salida IS NOT DISTINCT FROM d.salida
  ORDER BY a.carga, a.funcion)
UNION ALL
(SELECT 'DIF ' || a.carga || ' · ' || a.funcion || ' | antes ' || left(a.salida, 300) || ' | después ' || left(d.salida, 300)
   FROM salidas a JOIN salidas d ON d.carga = a.carga AND d.funcion = a.funcion AND d.fase = 'despues'
  WHERE a.fase = 'antes' AND a.salida IS DISTINCT FROM d.salida
  ORDER BY a.carga, a.funcion);

ROLLBACK;
