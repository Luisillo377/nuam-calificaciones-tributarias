-- =====================================================================
-- HU-13 · Estimación de la variante A′ (adenda 8 de D31, punto 2). NO la
-- implementa: mide sus piezas con los datos del peor caso de P13.
--
-- A′: la vista previa guardaría el resultado de calculo_montos_lote de cada
-- fila según el hash de sus montos, y el grabado lo reutilizaría en vez de
-- recalcularlo; la cabecera se vuelve a revisar siempre. Lo que se mide,
-- tres veces cada cosa, sobre 10.000 filas con 30 montos de 19 caracteres
-- (semilla 0.13, como rendimiento_p13.sql):
--   1. calculo_montos_lote de las 10.000 filas (lo que A′ ahorraría);
--   2. el hash sha256 de los 10.000 objetos de montos, solo;
--   3. guardar hash y factores en una tabla UNLOGGED y en una normal (con
--      WAL), con su clave primaria: lo que A′ le sumaría a la vista previa;
--   4. buscar los 10.000 factores por hash: lo que A′ le sumaría al grabado.
-- Las tablas de la estimación se crean dentro de la transacción y se
-- revierten con ella (sus archivos se borran; no dejan filas muertas en
-- tablas existentes). Solo datos ficticios.
--
-- Uso (todo se revierte): se arma con las migraciones 20261206120000 a
-- 20261206150000 en la marca y se ejecuta en un solo envío:
--   npx supabase db query --remote --yes -f <archivo armado>
-- =====================================================================
BEGIN;
-- ---------------- (aquí van las migraciones 20261206120000, 20261206130000, 20261206140000 y 20261206150000) ----------------
CREATE TEMP TABLE aprima_resultado (orden serial, linea text);
CREATE TEMP TABLE aprima_montos AS
SELECT g AS posicion,
       (SELECT jsonb_object_agg(s.numero::text,
                 ((100000000000000000 + floor(random() * 899999999999999999)::numeric) / 100000000)::numeric(18,8)::text)
          FROM public.columnas_sii s WHERE g > 0) AS montos
  FROM (SELECT setseed(0.13)) semilla, generate_series(1, 10000) g;
CREATE UNLOGGED TABLE public.z_aprima_unlogged (hash bytea PRIMARY KEY, factores jsonb NOT NULL);
CREATE TABLE public.z_aprima_normal (hash bytea PRIMARY KEY, factores jsonb NOT NULL);

DO $m$
DECLARE
  v_arr jsonb[]; t0 timestamptz; v_ms numeric; n bigint; i int;
  v_calc text := ''; v_hash text := ''; v_unl text := ''; v_nor text := ''; v_bus text := ''; v_bus_n text := '';
BEGIN
  SELECT array_agg(montos ORDER BY posicion) INTO v_arr FROM aprima_montos;
  CREATE TEMP TABLE aprima_calculo AS SELECT * FROM privado.calculo_montos_lote(v_arr);
  FOR i IN 1..3 LOOP
    -- 1. el cálculo completo
    t0 := clock_timestamp();
    SELECT count(*) INTO n FROM privado.calculo_montos_lote(v_arr) c WHERE c.factores IS NOT NULL;
    v_calc := v_calc || round(extract(epoch FROM clock_timestamp() - t0) * 1000) || ' ';
    -- 2. el hash solo
    t0 := clock_timestamp();
    SELECT count(DISTINCT sha256(convert_to(u.m::text, 'UTF8'))) INTO n FROM unnest(v_arr) u(m);
    v_hash := v_hash || round(extract(epoch FROM clock_timestamp() - t0) * 1000) || ' ';
    -- 3. guardar (en la vista previa el cálculo ya está hecho; se suma el hash y el INSERT)
    TRUNCATE public.z_aprima_unlogged; TRUNCATE public.z_aprima_normal;
    t0 := clock_timestamp();
    INSERT INTO public.z_aprima_unlogged
    SELECT sha256(convert_to(u.m::text, 'UTF8')), c.factores
      FROM unnest(v_arr) WITH ORDINALITY u(m, posicion) JOIN aprima_calculo c ON c.posicion = u.posicion
    ON CONFLICT DO NOTHING;
    v_unl := v_unl || round(extract(epoch FROM clock_timestamp() - t0) * 1000) || ' ';
    t0 := clock_timestamp();
    INSERT INTO public.z_aprima_normal
    SELECT sha256(convert_to(u.m::text, 'UTF8')), c.factores
      FROM unnest(v_arr) WITH ORDINALITY u(m, posicion) JOIN aprima_calculo c ON c.posicion = u.posicion
    ON CONFLICT DO NOTHING;
    v_nor := v_nor || round(extract(epoch FROM clock_timestamp() - t0) * 1000) || ' ';
    -- 4. buscar en el grabado: los factores de cada fila por el hash de sus montos
    t0 := clock_timestamp();
    SELECT count(k.factores) INTO n
      FROM unnest(v_arr) WITH ORDINALITY u(m, posicion)
      LEFT JOIN public.z_aprima_unlogged k ON k.hash = sha256(convert_to(u.m::text, 'UTF8'));
    v_bus := v_bus || round(extract(epoch FROM clock_timestamp() - t0) * 1000) || ' ';
    v_bus_n := n::text;
  END LOOP;
  INSERT INTO aprima_resultado (linea) VALUES
    ('1 calculo_montos_lote de 10.000 filas (ms): ' || v_calc),
    ('2 sha256 de los 10.000 objetos de montos (ms): ' || v_hash),
    ('3a guardar hash y factores, tabla UNLOGGED con PK (ms): ' || v_unl),
    ('3b guardar hash y factores, tabla normal con PK y WAL (ms): ' || v_nor),
    ('4 buscar los factores por hash (ms): ' || v_bus || '· encontradas ' || v_bus_n),
    ('tamaño de lo guardado por una carga: ' || pg_size_pretty(pg_total_relation_size('public.z_aprima_normal'))
       || ' (normal) · ' || pg_size_pretty(pg_total_relation_size('public.z_aprima_unlogged')) || ' (UNLOGGED)');
END $m$;

SELECT linea FROM aprima_resultado ORDER BY orden;
ROLLBACK;
