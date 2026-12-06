-- =====================================================================
-- HU-13 · Z-9, P1 a P5 (adenda 7 de D31)
--
--  · P1 · privado.calculo_montos_lote recorre cada objeto de montos una sola
--    vez: en la misma pasada saca el primer par con error, las columnas, los
--    montos y la suma de 8 a 19. Mismas reglas, mismo orden de detección y
--    mismos textos que la Z-7.
--  · P2 · El mayor resto se ordena por fila, solo con números (columna,
--    unidades y resto, a lo más 30 por fila), y el jsonb se arma después. Ya
--    no hay un orden de 300.000 filas que vaya a disco.
--  · P3 · public.previsualizar_carga_montos arma «f» con jsonb_build_array de
--    las 30 columnas. Misma respuesta.
--  · P4 · p_filas se lee una vez para los datos: revisar_carga_montos saca en
--    una pasada la cabecera y los montos de cada fila. verificar_filas_carga
--    revisa los elementos en una pasada (antes, dos). Esta lectura no se
--    puede juntar con la de los datos: debe rechazar un elemento que no es
--    objeto antes de que jsonb_to_recordset falle con otro mensaje.
--  · P5 · privado.errores_cabecera_lote: la cabecera por conjuntos sobre
--    arreglos ya leídos, con cada validador de formato llamado una vez por
--    valor distinto (ejercicio, mercado, instrumento y fecha de pago) y no
--    una vez por fila. errores_cabecera_carga queda como envoltura con su
--    firma de hoy, y validar_carga_factores (HU-11) no cambia.
--
-- Reglas que no cambian: la matriz RLS, la bitácora, los triggers, ningún
-- SECURITY DEFINER nuevo, ningún service_role, los mismos permisos.
-- =====================================================================

-- ---------------------------------------------------------------------
-- P1 y P2 · Reglas de montos por conjuntos, una pasada por objeto.
-- Misma firma, mismo contrato y mismos resultados que la Z-7.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.calculo_montos_lote(p_montos jsonb[])
RETURNS TABLE (posicion integer, etapa text, codigo text, columna smallint, detalle text, mensaje text, factores jsonb)
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  WITH filas AS MATERIALIZED (
    SELECT u.posicion::int AS posicion,
           coalesce(jsonb_typeof(u.montos) = 'object', false) AS es_objeto,
           r.regla, r.clave, r.columnas, r.montos, nullif(r.total, 0) AS total
      FROM unnest(p_montos) WITH ORDINALITY AS u(montos, posicion)
      LEFT JOIN LATERAL (
        -- Etapa MONTOS: cada par leído una sola vez; la primera regla que no cumple
        -- (en el orden de jsonb_each) y, de los pares sin error, columna y monto
        SELECT (array_agg(p.regla ORDER BY p.orden) FILTER (WHERE p.regla IS NOT NULL))[1] AS regla,
               (array_agg(p.clave ORDER BY p.orden) FILTER (WHERE p.regla IS NOT NULL))[1] AS clave,
               array_agg(p.columna) FILTER (WHERE p.regla IS NULL) AS columnas,
               array_agg(p.monto) FILTER (WHERE p.regla IS NULL) AS montos,
               sum(p.monto) FILTER (WHERE p.regla IS NULL AND p.columna <= 19) AS total
          FROM (SELECT q.orden, q.clave, q.regla,
                       CASE WHEN q.regla IS NULL THEN q.clave::int END AS columna,
                       CASE WHEN q.regla IS NULL THEN q.texto::numeric END AS monto
                  FROM (SELECT t.orden, t.clave, t.texto,
                               CASE
                                 -- atajo del caso común: columna válida y monto positivo con formato
                                 WHEN t.clave ~ '^(8|9|[12][0-9]|3[0-7])$' AND t.texto ~ '^[0-9]{1,10}(\.[0-9]{1,8})?$' THEN NULL
                                 WHEN t.clave !~ '^(8|9|[12][0-9]|3[0-7])$' THEN 1
                                 WHEN t.tipo NOT IN ('string', 'number') THEN 2
                                 WHEN t.texto ~ '^-[0-9]+(\.[0-9]+)?$' AND t.texto !~ '^-0+(\.0+)?$' THEN 3
                                 WHEN t.texto !~ '^-?[0-9]{1,10}(\.[0-9]{1,8})?$' THEN 4
                               END AS regla
                          FROM (SELECT j.orden, j.key AS clave, jsonb_typeof(j.value) AS tipo, btrim(j.value #>> '{}') AS texto
                                  -- jsonb_each solo sobre objetos: con NULL no devuelve pares
                                  FROM jsonb_each(CASE WHEN jsonb_typeof(u.montos) = 'object' THEN u.montos END)
                                       WITH ORDINALITY AS j(key, value, orden)
                                OFFSET 0) t   -- OFFSET 0: texto y tipo se calculan una vez por par
                        OFFSET 0) q) p        -- y la regla, una vez por par
      ) r ON true
  ),
  error_montos AS (
    SELECT f.posicion,
           CASE WHEN NOT f.es_objeto THEN 'MONTO_INVALIDO'
                WHEN f.regla = 3 THEN 'MONTO_NEGATIVO'
                WHEN f.regla IS NOT NULL THEN 'MONTO_INVALIDO' END AS codigo,
           CASE WHEN f.es_objeto AND f.regla IN (2, 3, 4) THEN f.clave::smallint END AS columna,
           CASE WHEN NOT f.es_objeto THEN 'montos'
                WHEN f.regla = 1 THEN left(f.clave, 10)
                WHEN f.regla IN (2, 4) THEN f.clave END AS detalle,
           f.regla, f.columnas, f.montos, f.total
      FROM filas f
  ),
  -- Los factores de cada fila que pasa la etapa MONTOS y cuya suma de 8 a 19
  -- no es 0. El mayor resto se ordena dentro de la fila y solo con números
  -- (una columna ausente tiene resto 0 y nunca recibe una unidad).
  factores AS MATERIALIZED (
    SELECT em.posicion, k.presentes, k.calculados, k.fuera_de_rango
      FROM error_montos em
     CROSS JOIN LATERAL (
       SELECT count(*) AS presentes,
              jsonb_object_agg(
                z.columna::text,
                (CASE WHEN z.columna <= 19
                      THEN (z.unidades + CASE WHEN z.puesto <= z.faltan THEN 1 ELSE 0 END) / 100000000.0
                      ELSE round(z.monto / em.total, 8) END)::numeric(18,8)::text) AS calculados,
              min(z.columna) FILTER (WHERE round(z.monto / em.total, 8) > 1) AS fuera_de_rango
         FROM (SELECT y.*,
                      100000000 - sum(y.unidades) OVER () AS faltan,
                      row_number() OVER (ORDER BY y.resto DESC NULLS LAST, y.columna) AS puesto
                 FROM (SELECT c.columna, c.monto,
                              CASE WHEN c.columna <= 19 THEN div(c.monto * 100000000, em.total) END AS unidades,
                              CASE WHEN c.columna <= 19 THEN mod(c.monto * 100000000, em.total) END AS resto
                         FROM unnest(em.columnas, em.montos) AS c(columna, monto)
                       OFFSET 0) y) z
     ) k
     WHERE em.codigo IS NULL AND em.total IS NOT NULL
  ),
  errores AS (
    SELECT em.posicion,
           CASE WHEN em.codigo IS NOT NULL THEN 'MONTOS'
                WHEN f.posicion IS NULL OR f.fuera_de_rango IS NOT NULL THEN 'CALCULO' END AS etapa,
           coalesce(em.codigo,
                    CASE WHEN f.posicion IS NULL THEN 'MONTOS_EN_CERO'
                         WHEN f.fuera_de_rango IS NOT NULL THEN 'FACTOR_FUERA_DE_RANGO' END) AS codigo,
           CASE WHEN em.codigo IS NOT NULL THEN em.columna
                WHEN f.posicion IS NOT NULL THEN f.fuera_de_rango::smallint END AS columna,
           CASE WHEN em.codigo IS NOT NULL THEN em.detalle
                WHEN f.posicion IS NOT NULL THEN f.fuera_de_rango::text END AS detalle,
           em.regla,
           f.posicion AS con_factores, f.presentes, f.calculados
      FROM error_montos em
      LEFT JOIN factores f ON f.posicion = em.posicion
  )
  SELECT er.posicion, er.etapa, er.codigo, er.columna, er.detalle,
         CASE
           WHEN er.codigo = 'MONTO_INVALIDO' AND er.regla IS NULL
             THEN format('%s:%s: se espera un objeto {"columna": "monto"}', er.codigo, er.detalle)
           WHEN er.regla = 1 THEN format('%s:%s: la columna no existe (8 a 37)', er.codigo, er.detalle)
           WHEN er.regla = 2 THEN format('%s:%s: el monto debe ser un número', er.codigo, er.detalle)
           WHEN er.regla = 3 THEN format('%s: los montos no pueden ser negativos (columna %s)', er.codigo, er.columna)
           WHEN er.regla = 4 THEN format('%s:%s: hasta 10 dígitos enteros y 8 decimales, sin signo', er.codigo, er.detalle)
           WHEN er.codigo = 'MONTOS_EN_CERO'
             THEN format('%s: los montos de las columnas 8 a 19 suman cero; no se pueden calcular los factores', er.codigo)
           WHEN er.codigo = 'FACTOR_FUERA_DE_RANGO'
             THEN format('%s:%s: el monto supera la suma de las columnas 8 a 19 (factor mayor que 1)', er.codigo, er.detalle)
         END,
         -- las 30 columnas: si faltan (montos ausentes), van en 0
         CASE WHEN er.presentes = 30 THEN er.calculados
              WHEN er.con_factores IS NOT NULL THEN '{"8": "0.00000000", "9": "0.00000000", "10": "0.00000000", "11": "0.00000000", "12": "0.00000000", "13": "0.00000000", "14": "0.00000000", "15": "0.00000000", "16": "0.00000000", "17": "0.00000000", "18": "0.00000000", "19": "0.00000000", "20": "0.00000000", "21": "0.00000000", "22": "0.00000000", "23": "0.00000000", "24": "0.00000000", "25": "0.00000000", "26": "0.00000000", "27": "0.00000000", "28": "0.00000000", "29": "0.00000000", "30": "0.00000000", "31": "0.00000000", "32": "0.00000000", "33": "0.00000000", "34": "0.00000000", "35": "0.00000000", "36": "0.00000000", "37": "0.00000000"}'::jsonb || er.calculados END
    FROM errores er
   ORDER BY er.posicion
$$;

-- ---------------------------------------------------------------------
-- P4 · Los elementos de p_filas se revisan en una pasada. Mismo orden de
-- comprobaciones, mismos códigos y textos.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.verificar_filas_carga(p_filas jsonb)
RETURNS void
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
  v_malas     boolean;
  v_distintas bigint;
BEGIN
  IF mi_corredor() IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede cargar calificaciones' USING ERRCODE = '42501';
  END IF;
  IF p_filas IS NULL OR jsonb_typeof(p_filas) <> 'array' OR jsonb_array_length(p_filas) = 0 THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:filas: se espera un arreglo con al menos una fila' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(p_filas) > 10000 THEN
    RAISE EXCEPTION 'CARGA_DEMASIADO_GRANDE: la carga admite hasta 10.000 filas' USING ERRCODE = '22023';
  END IF;
  SELECT bool_or(jsonb_typeof(e) <> 'object' OR coalesce(e ->> 'fila', '') !~ '^[1-9][0-9]{0,5}$'),
         count(DISTINCT e ->> 'fila')
    INTO v_malas, v_distintas
    FROM jsonb_array_elements(p_filas) e;
  IF v_malas OR v_distintas <> jsonb_array_length(p_filas) THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:fila: cada fila lleva su número de línea, sin repetir' USING ERRCODE = '22023';
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- P5 · Errores de la cabecera sobre arreglos ya leídos (uno por campo, en el
-- mismo orden). Mismas reglas y textos que errores_cabecera_carga; cada
-- validador de formato del ejercicio, el mercado, el instrumento y la fecha
-- de pago corre una vez por valor distinto (y una vez para NULL).
-- ---------------------------------------------------------------------
CREATE FUNCTION privado.errores_cabecera_lote(
  p_fila integer[], p_ejercicio text[], p_mercado text[], p_nemo text[],
  p_fec_pago text[], p_sec_eve text[], p_descripcion text[], p_exige_calculo boolean)
RETURNS TABLE (fila integer, orden integer, columna text, codigo text, detalle text, mensaje text)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
  WITH f AS MATERIALIZED (
    SELECT u.fila, u.ejercicio, u.mercado, u.nemo, u.fec_pago, u.sec_eve, u.descripcion
      FROM unnest(p_fila, p_ejercicio, p_mercado, p_nemo, p_fec_pago, p_sec_eve, p_descripcion)
           AS u(fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion)
  ),
  v_ejercicio AS (SELECT d.v, privado.error_ejercicio(d.v) AS e
                    FROM (SELECT DISTINCT f.ejercicio AS v FROM f WHERE f.ejercicio IS NOT NULL) d),
  v_mercado AS (SELECT d.v, privado.error_mercado(d.v) AS e
                  FROM (SELECT DISTINCT f.mercado AS v FROM f WHERE f.mercado IS NOT NULL) d),
  v_nemo AS (SELECT d.v, privado.error_instrumento(d.v) AS e
               FROM (SELECT DISTINCT f.nemo AS v FROM f WHERE f.nemo IS NOT NULL) d),
  v_fecha AS (SELECT d.v, privado.error_fecha_pago(d.v) AS e
                FROM (SELECT DISTINCT f.fec_pago AS v FROM f WHERE f.fec_pago IS NOT NULL) d),
  -- formato de cada celda (reglas de D23 M-3)
  celdas AS (
    SELECT f.*,
           CASE WHEN f.mercado IS NULL THEN (SELECT privado.error_mercado(NULL::text)) ELSE vm.e END AS e_mercado,
           CASE WHEN f.ejercicio IS NULL THEN (SELECT privado.error_ejercicio(NULL::text)) ELSE ve.e END AS e_ejercicio,
           CASE WHEN f.nemo IS NULL THEN (SELECT privado.error_instrumento(NULL::text)) ELSE vn.e END AS e_nemo,
           CASE WHEN f.fec_pago IS NULL THEN (SELECT privado.error_fecha_pago(NULL::text)) ELSE vf.e END AS e_fecha,
           privado.error_secuencia(f.sec_eve) AS e_sec,
           privado.error_descripcion(f.descripcion) AS e_desc
      FROM f
      LEFT JOIN v_mercado vm ON vm.v = f.mercado
      LEFT JOIN v_ejercicio ve ON ve.v = f.ejercicio
      LEFT JOIN v_nemo vn ON vn.v = f.nemo
      LEFT JOIN v_fecha vf ON vf.v = f.fec_pago
  ),
  -- lo que solo sabe la base: el mercado y el instrumento existen (sin crear instrumentos),
  -- una vez por cada mercado distinto del archivo, no por fila (Z-6 de D27)
  mercados_archivo AS (
    SELECT m.mercado, privado.error_mercado_existe(m.mercado, p_exige_calculo) AS e_mercado_existe
      FROM (SELECT DISTINCT btrim(c.mercado) AS mercado FROM celdas c WHERE c.e_mercado IS NULL) m
  ),
  base AS (
    SELECT c.*,
           ma.e_mercado_existe,
           i.mercado AS mercado_instrumento
      FROM celdas c
      LEFT JOIN mercados_archivo ma ON c.e_mercado IS NULL AND ma.mercado = btrim(c.mercado)
      LEFT JOIN instrumentos i ON c.e_nemo IS NULL AND i.nemo = upper(btrim(c.nemo))
  ),
  -- llaves repetidas dentro del archivo (solo entre filas con la llave válida)
  llaves AS (
    SELECT b.fila,
           min(b.fila) OVER w AS primera,
           row_number() OVER w AS n
      FROM base b
     WHERE b.e_mercado IS NULL AND b.e_ejercicio IS NULL AND b.e_nemo IS NULL AND b.e_fecha IS NULL AND b.e_sec IS NULL
    WINDOW w AS (PARTITION BY btrim(b.ejercicio), btrim(b.mercado), upper(btrim(b.nemo)), btrim(b.fec_pago),
                              btrim(b.sec_eve)::int ORDER BY b.fila)
  )
  SELECT b.fila, e.orden, e.columna,
         substring(e.mensaje FROM '^[A-Z_]+'),
         nullif(split_part(split_part(e.mensaje, ': ', 1), ':', 2), ''),
         e.mensaje
    FROM base b
    LEFT JOIN llaves l ON l.fila = b.fila
   CROSS JOIN LATERAL (VALUES
     (1, 'EJERCICIO', b.e_ejercicio),
     (2, 'MERCADO', coalesce(b.e_mercado, b.e_mercado_existe)),
     (3, 'NEMO', CASE WHEN b.e_nemo IS NOT NULL THEN b.e_nemo
                      WHEN b.e_mercado IS NOT NULL OR b.e_mercado_existe IS NOT NULL THEN NULL
                      WHEN b.mercado_instrumento IS NULL
                        THEN format('INSTRUMENTO_NO_EXISTE:nemo: el instrumento %s no existe; la carga no crea instrumentos',
                                    upper(btrim(b.nemo)))
                      ELSE privado.error_instrumento_otro_mercado(upper(btrim(b.nemo)), b.mercado_instrumento, btrim(b.mercado)) END),
     (4, 'FEC_PAGO', b.e_fecha),
     (5, 'SEC_EVE', b.e_sec),
     (6, 'DESCRIPCION', b.e_desc),
     (8, 'LLAVE', CASE WHEN l.n > 1
                       THEN format('LLAVE_REPETIDA:llave: la misma llave ya está en la fila %s', l.primera) END)
   ) AS e(orden, columna, mensaje)
   WHERE e.mensaje IS NOT NULL
$$;

-- errores_cabecera_carga: misma firma; lee p_filas una vez y usa la de arriba.
-- La usan validar_carga_factores (HU-11) y quien necesite la cabecera sola.
CREATE OR REPLACE FUNCTION privado.errores_cabecera_carga(p_filas jsonb, p_exige_calculo boolean)
RETURNS TABLE (fila integer, orden integer, columna text, codigo text, detalle text, mensaje text)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
  SELECT c.*
    FROM (SELECT array_agg(x.fila::int) AS fila, array_agg(x.ejercicio) AS ejercicio, array_agg(x.mercado) AS mercado,
                 array_agg(x.nemo) AS nemo, array_agg(x.fec_pago) AS fec_pago, array_agg(x.sec_eve) AS sec_eve,
                 array_agg(x.descripcion) AS descripcion
            FROM jsonb_to_recordset(p_filas) AS x(fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                                  sec_eve text, descripcion text)) a
   CROSS JOIN LATERAL privado.errores_cabecera_lote(a.fila, a.ejercicio, a.mercado, a.nemo, a.fec_pago, a.sec_eve,
                                                    a.descripcion, p_exige_calculo) c
$$;

-- ---------------------------------------------------------------------
-- P4 · Errores y factores de una carga de montos con una sola lectura de
-- p_filas: la cabecera y los montos salen de la misma pasada. Misma firma y
-- mismo resultado que la Z-7.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.revisar_carga_montos(p_filas jsonb)
RETURNS TABLE (fila integer, orden integer, columna text, codigo text, detalle text, mensaje text, factores jsonb)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
  WITH a AS MATERIALIZED (
    SELECT array_agg(x.fila::int ORDER BY x.posicion) AS fila,
           array_agg(x.ejercicio ORDER BY x.posicion) AS ejercicio,
           array_agg(x.mercado ORDER BY x.posicion) AS mercado,
           array_agg(x.nemo ORDER BY x.posicion) AS nemo,
           array_agg(x.fec_pago ORDER BY x.posicion) AS fec_pago,
           array_agg(x.sec_eve ORDER BY x.posicion) AS sec_eve,
           array_agg(x.descripcion ORDER BY x.posicion) AS descripcion,
           array_agg(coalesce(x.montos, '{}'::jsonb) ORDER BY x.posicion) AS montos
      FROM ROWS FROM (jsonb_to_recordset(p_filas) AS (fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                                      sec_eve text, descripcion text, montos jsonb))
           WITH ORDINALITY AS x(fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion, montos, posicion)
  ),
  l AS MATERIALIZED (
    SELECT a.fila[c.posicion] AS fila, c.*
      FROM a CROSS JOIN LATERAL privado.calculo_montos_lote(a.montos) c
  )
  SELECT c.fila, c.orden, c.columna, c.codigo, c.detalle, c.mensaje, NULL::jsonb
    FROM a CROSS JOIN LATERAL privado.errores_cabecera_lote(a.fila, a.ejercicio, a.mercado, a.nemo, a.fec_pago,
                                                            a.sec_eve, a.descripcion, true) c
  UNION ALL
  SELECT l.fila, 7,
         CASE WHEN l.columna IS NOT NULL THEN 'M' || l.columna
              WHEN l.codigo = 'MONTOS_EN_CERO' THEN 'M8-M19'
              ELSE 'MONTOS' END,
         l.codigo, l.detalle, l.mensaje, NULL::jsonb
    FROM l
   WHERE l.codigo IS NOT NULL
  UNION ALL
  SELECT l.fila, NULL, NULL, NULL, NULL, NULL, l.factores
    FROM l
   WHERE l.codigo IS NULL
$$;

-- ---------------------------------------------------------------------
-- P3 · Vista previa de la carga de montos: misma firma y misma respuesta;
-- «f» se arma con jsonb_build_array de las 30 columnas, F8 a F37.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.previsualizar_carga_montos(p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_resultado jsonb;
BEGIN
  PERFORM privado.verificar_filas_carga(p_filas);

  WITH r AS MATERIALIZED (
    SELECT * FROM privado.revisar_carga_montos(p_filas)
  ),
  errores AS (
    SELECT * FROM r WHERE r.codigo IS NOT NULL
  )
  SELECT jsonb_build_object(
           'errores', coalesce((SELECT jsonb_agg(jsonb_build_object(
                                         'fila', er.fila, 'columna', er.columna, 'codigo', er.codigo,
                                         'detalle', er.detalle, 'mensaje', er.mensaje)
                                       ORDER BY er.fila, er.orden)
                                  FROM errores er), '[]'::jsonb),
           'factores', coalesce((SELECT jsonb_agg(jsonb_build_object(
                                          'fila', fx.fila,
                                          'f', jsonb_build_array(
                                                 fx.factores ->> '8',  fx.factores ->> '9',  fx.factores ->> '10',
                                                 fx.factores ->> '11', fx.factores ->> '12', fx.factores ->> '13',
                                                 fx.factores ->> '14', fx.factores ->> '15', fx.factores ->> '16',
                                                 fx.factores ->> '17', fx.factores ->> '18', fx.factores ->> '19',
                                                 fx.factores ->> '20', fx.factores ->> '21', fx.factores ->> '22',
                                                 fx.factores ->> '23', fx.factores ->> '24', fx.factores ->> '25',
                                                 fx.factores ->> '26', fx.factores ->> '27', fx.factores ->> '28',
                                                 fx.factores ->> '29', fx.factores ->> '30', fx.factores ->> '31',
                                                 fx.factores ->> '32', fx.factores ->> '33', fx.factores ->> '34',
                                                 fx.factores ->> '35', fx.factores ->> '36', fx.factores ->> '37'))
                                        ORDER BY fx.fila)
                                   FROM r fx
                                  WHERE fx.factores IS NOT NULL
                                    AND NOT EXISTS (SELECT 1 FROM errores er WHERE er.fila = fx.fila)), '[]'::jsonb))
    INTO v_resultado;
  RETURN v_resultado;
END $$;

-- ---------------------------------------------------------------------
-- Permisos: los mismos. La función nueva sigue el patrón de la Z-7: nada
-- para PUBLIC ni anon, EXECUTE para authenticated. CREATE OR REPLACE
-- conserva los permisos de las que ya existían.
-- ---------------------------------------------------------------------
REVOKE ALL ON FUNCTION
  privado.errores_cabecera_lote(integer[], text[], text[], text[], text[], text[], text[], boolean)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION
  privado.errores_cabecera_lote(integer[], text[], text[], text[], text[], text[], text[], boolean)
TO authenticated;
