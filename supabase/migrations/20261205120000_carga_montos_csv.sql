-- =====================================================================
-- HU-13 · Carga masiva de montos (D31 y su adenda 1; adenda de D1)
--
--  · Z-1 · Dos validadores de montos que se componen, sin parámetro booleano:
--      privado.error_montos          reglas de validar_montos
--      privado.error_calculo_montos  error_montos, luego MONTOS_EN_CERO y
--                                    FACTOR_FUERA_DE_RANGO:<columna mínima>
--    Z-5 · Entregan código, columna y detalle como campos separados; el
--    mensaje se arma a partir de ellos, letra por letra igual que hoy.
--  · Z-2 · privado.sqlstate_montos: la única tabla código → SQLSTATE.
--    validar_montos y calcular_factores levantan el mismo SQLSTATE de hoy.
--  · Z-3 · privado.factores_de_montos: mayor resto para F8 a F19 (suman
--    exactamente 1) y redondeo simple para F20 a F37. calcular_factores la
--    usa: es el único cambio de comportamiento en las funciones existentes.
--  · C-5 · previsualizar_carga_montos: errores {fila, columna, codigo,
--    detalle, mensaje} y los 30 factores de cada fila sin errores. No escribe.
--  · C-6 · La grabación de la HU-11 pasa a privado.grabar_filas_carga, que
--    recibe el tipo y las filas con sus factores (y sus montos, si son de
--    montos). grabar_carga_factores y grabar_carga_montos la llaman.
--  · Sin duplicar la validación de la cabecera: privado.verificar_filas_carga,
--    privado.errores_cabecera_carga y privado.verificar_archivo_carga salen
--    de validar_carga_factores y grabar_carga_factores, con el mismo orden,
--    los mismos códigos y los mismos textos.
--
-- Reglas que no cambian: la matriz RLS, las políticas de Storage, ningún
-- SECURITY DEFINER nuevo, ningún service_role.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Z-2 · Única tabla código → SQLSTATE de los errores de montos.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.sqlstate_montos(p_codigo text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = public AS $$
  SELECT CASE p_codigo
           WHEN 'MONTO_NEGATIVO' THEN '22003'
           WHEN 'MONTOS_EN_CERO' THEN '22012'
           ELSE '22023'
         END
$$;

-- ---------------------------------------------------------------------
-- Z-1 y Z-5 · Reglas de validar_montos, devolviendo el primer error o NULL
-- en los cuatro campos. Mismo recorrido que hoy (orden de jsonb_each) y, en
-- cada columna, el mismo orden: columna, tipo, negativo y formato.
--  o_codigo   MONTO_INVALIDO | MONTO_NEGATIVO
--  o_columna  número de la columna (8 a 37) cuando la columna existe
--  o_detalle  lo que va entre «CODIGO:» y «: » en el mensaje (NULL si no hay)
--  o_mensaje  el texto de hoy, armado desde los campos anteriores
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.error_montos(
  p_montos jsonb,
  OUT o_codigo text,
  OUT o_columna smallint,
  OUT o_detalle text,
  OUT o_mensaje text)
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public
AS $$
DECLARE
  v_clave text;
  v_valor jsonb;
  v_texto text;
BEGIN
  IF p_montos IS NULL OR jsonb_typeof(p_montos) <> 'object' THEN
    o_codigo  := 'MONTO_INVALIDO';
    o_detalle := 'montos';
    o_mensaje := format('%s:%s: se espera un objeto {"columna": "monto"}', o_codigo, o_detalle);
    RETURN;
  END IF;
  FOR v_clave, v_valor IN SELECT key, value FROM jsonb_each(p_montos) LOOP
    IF v_clave !~ '^(8|9|[12][0-9]|3[0-7])$' THEN
      o_codigo  := 'MONTO_INVALIDO';
      o_detalle := left(v_clave, 10);
      o_mensaje := format('%s:%s: la columna no existe (8 a 37)', o_codigo, o_detalle);
      RETURN;
    END IF;
    IF jsonb_typeof(v_valor) NOT IN ('string', 'number') THEN
      o_codigo  := 'MONTO_INVALIDO';
      o_columna := v_clave::smallint;
      o_detalle := v_clave;
      o_mensaje := format('%s:%s: el monto debe ser un número', o_codigo, o_detalle);
      RETURN;
    END IF;
    v_texto := btrim(v_valor #>> '{}');
    IF v_texto ~ '^-[0-9]+(\.[0-9]+)?$' AND v_texto !~ '^-0+(\.0+)?$' THEN
      o_codigo  := 'MONTO_NEGATIVO';
      o_columna := v_clave::smallint;
      o_mensaje := format('%s: los montos no pueden ser negativos (columna %s)', o_codigo, o_columna);
      RETURN;
    END IF;
    IF v_texto !~ '^-?[0-9]{1,10}(\.[0-9]{1,8})?$' THEN
      o_codigo  := 'MONTO_INVALIDO';
      o_columna := v_clave::smallint;
      o_detalle := v_clave;
      o_mensaje := format('%s:%s: hasta 10 dígitos enteros y 8 decimales, sin signo', o_codigo, o_detalle);
      RETURN;
    END IF;
  END LOOP;
END $$;

-- ---------------------------------------------------------------------
-- Z-1 · Reglas de calcular_factores: primero error_montos, después la suma
-- de 8 a 19 en cero y, al final, un crédito que daría un factor mayor que 1
-- (la misma expresión de hoy). Mismos campos que error_montos.
--  o_codigo  además MONTOS_EN_CERO (sin columna) | FACTOR_FUERA_DE_RANGO
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.error_calculo_montos(
  p_montos jsonb,
  OUT o_codigo text,
  OUT o_columna smallint,
  OUT o_detalle text,
  OUT o_mensaje text)
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public
AS $$
DECLARE
  v_total numeric;
  v_col   int;
BEGIN
  SELECT e.o_codigo, e.o_columna, e.o_detalle, e.o_mensaje
    INTO o_codigo, o_columna, o_detalle, o_mensaje
    FROM privado.error_montos(p_montos) e;
  IF o_codigo IS NOT NULL THEN
    RETURN;
  END IF;

  SELECT coalesce(sum((value #>> '{}')::numeric), 0) INTO v_total
    FROM jsonb_each(p_montos) WHERE key::int BETWEEN 8 AND 19;
  IF v_total = 0 THEN
    o_codigo  := 'MONTOS_EN_CERO';
    o_mensaje := format('%s: los montos de las columnas 8 a 19 suman cero; no se pueden calcular los factores', o_codigo);
    RETURN;
  END IF;

  SELECT min(key::int) INTO v_col
    FROM jsonb_each(p_montos)
   WHERE round((value #>> '{}')::numeric / v_total, 8) > 1;
  IF v_col IS NOT NULL THEN
    o_codigo  := 'FACTOR_FUERA_DE_RANGO';
    o_columna := v_col;
    o_detalle := v_col::text;
    o_mensaje := format('%s:%s: el monto supera la suma de las columnas 8 a 19 (factor mayor que 1)', o_codigo, o_detalle);
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- Z-3 (adenda de D1) · Los 30 factores como texto exacto, {"8": "0.52277431", …}.
--  · F8 a F19: cada factor se trunca a 8 decimales con aritmética exacta
--    (div y mod sobre monto × 10^8 y la suma) y las unidades de 0,00000001
--    que faltan para sumar 1 van, una por columna, a las de mayor resto;
--    con restos iguales, primero la columna de número menor.
--  · F20 a F37: round(monto / suma, 8), la misma expresión de hoy.
-- Devuelve NULL si la suma de 8 a 19 es 0 (nunca divide por cero). Solo se
-- llama con montos que ya pasaron error_calculo_montos: es SQL, sin EXCEPTION,
-- y un texto que no sea número haría fallar la conversión.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.factores_de_montos(p_montos jsonb)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = public AS $$
  SELECT jsonb_object_agg(
           b.columna::text,
           (CASE WHEN b.columna <= 19
                 THEN (b.unidades + CASE WHEN b.puesto <= b.faltan THEN 1 ELSE 0 END) / 100000000.0
                 ELSE round(b.monto / b.total, 8) END)::numeric(18,8)::text)
    FROM (SELECT m.columna, m.monto, t.total, d.unidades,
                 100000000 - sum(d.unidades) OVER () AS faltan,
                 row_number() OVER (ORDER BY d.resto DESC NULLS LAST, m.columna) AS puesto
            FROM (SELECT g.n AS columna, coalesce(btrim(p_montos ->> g.n::text)::numeric, 0) AS monto
                    FROM generate_series(8, 37) AS g(n)) m
           CROSS JOIN (SELECT nullif(sum(coalesce(btrim(p_montos ->> g.n::text)::numeric, 0)), 0) AS total
                         FROM generate_series(8, 19) AS g(n)) t
           CROSS JOIN LATERAL (SELECT CASE WHEN m.columna <= 19 THEN div(m.monto * 100000000, t.total) END AS unidades,
                                      CASE WHEN m.columna <= 19 THEN mod(m.monto * 100000000, t.total) END AS resto) d) b
   WHERE b.total IS NOT NULL
$$;

-- ---------------------------------------------------------------------
-- validar_montos (HU-06): misma firma, mismos códigos, textos y SQLSTATE.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.validar_montos(p_montos jsonb)
RETURNS void
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public
AS $$
DECLARE e record;
BEGIN
  SELECT * INTO e FROM privado.error_montos(p_montos);
  IF e.o_codigo IS NOT NULL THEN
    RAISE EXCEPTION '%', e.o_mensaje USING ERRCODE = privado.sqlstate_montos(e.o_codigo);
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- calcular_factores (HU-06): misma firma, mismos errores y SQLSTATE; los
-- factores salen de factores_de_montos (mayor resto, Z-3).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.calcular_factores(p_montos jsonb)
RETURNS TABLE(columna smallint, monto numeric, factor numeric)
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
  e    record;
  v_f  jsonb;
BEGIN
  SELECT * INTO e FROM privado.error_calculo_montos(p_montos);
  IF e.o_codigo IS NOT NULL THEN
    RAISE EXCEPTION '%', e.o_mensaje USING ERRCODE = privado.sqlstate_montos(e.o_codigo);
  END IF;
  v_f := privado.factores_de_montos(p_montos);
  RETURN QUERY
    SELECT c.numero,
           coalesce((p_montos #>> ARRAY[c.numero::text])::numeric, 0)::numeric(18,8),
           (v_f ->> c.numero::text)::numeric(18,8)
      FROM columnas_sii c
     ORDER BY c.numero;
END $$;

-- ---------------------------------------------------------------------
-- Comprobaciones de entrada de una carga, sacadas de validar_carga_factores
-- con el mismo orden, códigos y textos: solo el analista, un arreglo de 1 a
-- 10.000 objetos y cada uno con su número de línea, sin repetir.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.verificar_filas_carga(p_filas jsonb)
RETURNS void
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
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
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_filas) e
              WHERE jsonb_typeof(e) <> 'object' OR coalesce(e ->> 'fila', '') !~ '^[1-9][0-9]{0,5}$')
     OR (SELECT count(DISTINCT e ->> 'fila') FROM jsonb_array_elements(p_filas) e) <> jsonb_array_length(p_filas) THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:fila: cada fila lleva su número de línea, sin repetir' USING ERRCODE = '22023';
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- Errores de la cabecera de una carga, por conjuntos y sin escribir, sacados
-- de validar_carga_factores (orden 1 a 6 y 8; el 7 lo pone quien llama con
-- los valores de la fila). p_exige_calculo: el mercado debe admitir el
-- cálculo por montos (MERCADO_SIN_CALCULO), igual que en el ingreso.
-- El código y el detalle salen del texto de los validadores de cabecera,
-- como hoy en validar_carga_factores.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.errores_cabecera_carga(p_filas jsonb, p_exige_calculo boolean)
RETURNS TABLE (fila integer, orden integer, columna text, codigo text, detalle text, mensaje text)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
  WITH f AS (
    SELECT x.fila::int AS fila, x.ejercicio, x.mercado, x.nemo, x.fec_pago, x.sec_eve, x.descripcion
      FROM jsonb_to_recordset(p_filas) AS x(fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                            sec_eve text, descripcion text)
  ),
  -- formato de cada celda (reglas de D23 M-3)
  celdas AS (
    SELECT f.*,
           privado.error_mercado(f.mercado) AS e_mercado,
           privado.error_ejercicio(f.ejercicio) AS e_ejercicio,
           privado.error_instrumento(f.nemo) AS e_nemo,
           privado.error_fecha_pago(f.fec_pago) AS e_fecha,
           privado.error_secuencia(f.sec_eve) AS e_sec,
           privado.error_descripcion(f.descripcion) AS e_desc
      FROM f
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

-- ---------------------------------------------------------------------
-- validar_carga_factores (HU-11): misma firma, mismas respuestas. La entrada
-- y la cabecera vienen de las dos funciones anteriores; los factores, de
-- error_factores, con el mismo mapeo de columna de hoy.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.validar_carga_factores(p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = public
SET statement_timeout = '60s'   -- el cliente la llama directo en la vista previa (adenda 2 de D27, Z-6)
AS $$
DECLARE
  v_errores jsonb;
  v_suma    smallint[];
BEGIN
  PERFORM privado.verificar_filas_carga(p_filas);
  -- Las columnas de la suma F8–F16 se leen una vez para todas las filas (Z-6)
  SELECT array_agg(numero ORDER BY numero) INTO v_suma FROM columnas_sii WHERE en_suma_validacion;

  WITH errores AS (
    SELECT c.fila, c.orden, c.columna, c.codigo, c.detalle, c.mensaje
      FROM privado.errores_cabecera_carga(p_filas, false) c
    UNION ALL
    SELECT x.fila::int, 7,
           CASE WHEN e.mensaje LIKE 'FACTOR_INVALIDO:%' AND split_part(split_part(e.mensaje, ': ', 1), ':', 2) ~ '^(8|9|[12][0-9]|3[0-7])$'
                  THEN 'F' || split_part(split_part(e.mensaje, ': ', 1), ':', 2)
                WHEN e.mensaje LIKE 'SUMA_FACTORES_EXCEDE:%' THEN 'F8-F16'
                WHEN e.mensaje LIKE 'FACTORES_EN_CERO%' THEN 'F8-F37'
                ELSE 'FACTORES' END,
           substring(e.mensaje FROM '^[A-Z_]+'),
           nullif(split_part(split_part(e.mensaje, ': ', 1), ':', 2), ''),
           e.mensaje
      FROM jsonb_to_recordset(p_filas) AS x(fila text, factores jsonb)
     CROSS JOIN LATERAL (SELECT privado.error_factores(coalesce(x.factores, '{}'::jsonb), v_suma) AS mensaje) e
     WHERE e.mensaje IS NOT NULL
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'fila', er.fila, 'columna', er.columna, 'codigo', er.codigo, 'detalle', er.detalle, 'mensaje', er.mensaje)
         ORDER BY er.fila, er.orden), '[]'::jsonb)
    INTO v_errores
    FROM errores er;
  RETURN v_errores;
END $$;

-- ---------------------------------------------------------------------
-- C-5 (T1, NUAM-63) · Vista previa de la carga de montos. No escribe nada.
-- p_filas: [{fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion,
--            montos: {"8": "192770580", …}}], todo como texto; un monto
--            ausente vale 0 (Z-6).
-- Devuelve {errores: [{fila, columna, codigo, detalle, mensaje}],
--           factores: [{fila, f: [30 textos, F8 a F37]}]}; solo las filas sin
-- ningún error traen factores. Orden de los errores de una fila: cabecera
-- (1 a 6), montos (7), llave (8) y la defensa de D1 (9).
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
  v_suma      smallint[];
  v_resultado jsonb;
BEGIN
  PERFORM privado.verificar_filas_carga(p_filas);
  SELECT array_agg(numero ORDER BY numero) INTO v_suma FROM columnas_sii WHERE en_suma_validacion;

  WITH m AS (
    SELECT x.fila::int AS fila, coalesce(x.montos, '{}'::jsonb) AS montos
      FROM jsonb_to_recordset(p_filas) AS x(fila text, montos jsonb)
  ),
  -- Z-1 y Z-5 · error de montos de cada fila, con código y columna como campos
  em AS (
    SELECT m.fila, m.montos, e.o_codigo, e.o_columna, e.o_detalle, e.o_mensaje
      FROM m CROSS JOIN LATERAL privado.error_calculo_montos(m.montos) e
  ),
  -- Z-3 · factores de las filas con montos válidos y, como defensa, la regla de D1
  ef AS (
    SELECT x.fila, x.factores, privado.error_factores(x.factores, v_suma) AS mensaje
      FROM (SELECT em.fila, privado.factores_de_montos(em.montos) AS factores FROM em WHERE em.o_codigo IS NULL) x
  ),
  errores AS (
    SELECT c.fila, c.orden, c.columna, c.codigo, c.detalle, c.mensaje
      FROM privado.errores_cabecera_carga(p_filas, true) c
    UNION ALL
    SELECT em.fila, 7,
           CASE WHEN em.o_columna IS NOT NULL THEN 'M' || em.o_columna
                WHEN em.o_codigo = 'MONTOS_EN_CERO' THEN 'M8-M19'
                ELSE 'MONTOS' END,
           em.o_codigo, em.o_detalle, em.o_mensaje
      FROM em
     WHERE em.o_codigo IS NOT NULL
    UNION ALL
    SELECT ef.fila, 9,
           CASE WHEN ef.mensaje LIKE 'SUMA_FACTORES_EXCEDE:%' THEN 'M8-M16' ELSE 'MONTOS' END,
           substring(ef.mensaje FROM '^[A-Z_]+'),
           nullif(split_part(split_part(ef.mensaje, ': ', 1), ':', 2), ''),
           ef.mensaje
      FROM ef
     WHERE ef.mensaje IS NOT NULL
  )
  SELECT jsonb_build_object(
           'errores', coalesce((SELECT jsonb_agg(jsonb_build_object(
                                         'fila', er.fila, 'columna', er.columna, 'codigo', er.codigo,
                                         'detalle', er.detalle, 'mensaje', er.mensaje)
                                       ORDER BY er.fila, er.orden)
                                  FROM errores er), '[]'::jsonb),
           'factores', coalesce((SELECT jsonb_agg(jsonb_build_object(
                                          'fila', ef.fila,
                                          'f', (SELECT jsonb_agg(ef.factores ->> g.n::text ORDER BY g.n)
                                                  FROM generate_series(8, 37) AS g(n)))
                                        ORDER BY ef.fila)
                                   FROM ef
                                  WHERE NOT EXISTS (SELECT 1 FROM errores er WHERE er.fila = ef.fila)), '[]'::jsonb))
    INTO v_resultado;
  RETURN v_resultado;
END $$;

-- ---------------------------------------------------------------------
-- Comprobaciones de archivo antes de grabar, sacadas de grabar_carga_factores
-- con el mismo orden, códigos y textos: solo el analista, el nombre y la ruta
-- en la carpeta de su corredora (RLS de storage.objects). Devuelve el nombre
-- limpio.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.verificar_archivo_carga(p_nombre_archivo text, p_ruta text)
RETURNS text
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
  v_corredor integer := mi_corredor();
  v_nombre   text := nullif(btrim(p_nombre_archivo), '');
BEGIN
  IF v_corredor IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede cargar calificaciones' USING ERRCODE = '42501';
  END IF;
  IF v_nombre IS NULL OR length(v_nombre) > 200 OR lower(v_nombre) !~ '\.csv$' THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:nombre_archivo: el nombre del archivo debe terminar en .csv (hasta 200 caracteres)' USING ERRCODE = '22023';
  END IF;
  IF p_ruta IS NULL OR p_ruta NOT LIKE v_corredor || '/%' OR lower(p_ruta) !~ '\.csv$' OR p_ruta LIKE '%..%'
     OR NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'cargas-csv' AND o.name = p_ruta) THEN
    RAISE EXCEPTION 'ARCHIVO_NO_ENCONTRADO: el archivo de la carga no está en la carpeta de tu corredora' USING ERRCODE = 'P0002';
  END IF;
  RETURN v_nombre;
END $$;

-- ---------------------------------------------------------------------
-- C-6 · Grabación de una carga ya validada, por conjuntos y en la
-- transacción de quien llama (cuerpo de grabar_carga_factores de la HU-11).
-- p_tipo  'FACTOR' | 'MONTO' (cargas_masivas.tipo)
-- p_filas las filas con su cabecera, `factores` {"8": "0.5", …} y, si el
--         tipo es MONTO, `montos` {"8": "192770580", …} (ausente = 0).
-- Con FACTOR el monto queda NULL, como hoy; con MONTO se guarda igual que
-- calcular_factores. El UPDATE de factores toca solo lo que cambia.
-- No vuelve a validar: la llaman grabar_carga_factores y grabar_carga_montos
-- después de validar todo. La corredora sale de la sesión.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.grabar_filas_carga(p_tipo text, p_nombre_archivo text, p_ruta text, p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_corredor integer := mi_corredor();
  v_carga    bigint;
  v_nuevas   integer;
  v_ajustes  integer;
  v_actualizadas integer;
BEGIN
  IF v_corredor IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede cargar calificaciones' USING ERRCODE = '42501';
  END IF;
  IF p_tipo IS NULL OR p_tipo NOT IN ('FACTOR', 'MONTO') THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:tipo: el tipo de carga es FACTOR o MONTO' USING ERRCODE = '22023';
  END IF;

  INSERT INTO cargas_masivas (tipo, nombre_archivo, ruta_storage, filas_total, filas_error, estado, usuario_id, corredor_id)
  VALUES (p_tipo, p_nombre_archivo, p_ruta, jsonb_array_length(p_filas), 0, 'GRABADA', auth.uid(), v_corredor)
  RETURNING id INTO v_carga;

  -- Las filas ya validadas, con su llave (temporal de esta transacción)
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

  -- Llave de negocio: primero una calificación de la corredora (propia o su ajuste), luego la oficial
  UPDATE carga_filas t SET id_propia = c.id
    FROM calificaciones c
   WHERE c.corredor_id = v_corredor AND c.ejercicio = t.ejercicio AND c.mercado = t.mercado
     AND c.instrumento = t.instrumento AND c.fecha_pago = t.fecha_pago AND c.secuencia_evento = t.secuencia;
  UPDATE carga_filas t SET id_oficial = c.id
    FROM calificaciones c
   WHERE t.id_propia IS NULL AND c.corredor_id IS NULL AND c.ejercicio = t.ejercicio AND c.mercado = t.mercado
     AND c.instrumento = t.instrumento AND c.fecha_pago = t.fecha_pago AND c.secuencia_evento = t.secuencia;

  -- RF-08 · la llave de una oficial sin ajuste: se crea el ajuste (Z-3 de D27) y se actualiza como propio
  UPDATE carga_filas t SET id_propia = a.ajuste_id, nueva = true
    FROM privado.crear_ajustes((SELECT array_agg(id_oficial) FROM carga_filas WHERE id_oficial IS NOT NULL)) a
   WHERE t.id_oficial = a.oficial_id;
  GET DIAGNOSTICS v_ajustes = ROW_COUNT;

  -- Filas nuevas: INSERT por conjunto, origen ARCHIVO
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

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT t.id_propia, s.numero,
         CASE WHEN p_tipo = 'MONTO' THEN coalesce(nullif(btrim(t.montos ->> s.numero::text), '')::numeric, 0)::numeric(18,8) END,
         coalesce(nullif(btrim(t.factores ->> s.numero::text), '')::numeric, 0)::numeric(18,8)
    FROM carga_filas t
   CROSS JOIN columnas_sii s
   WHERE t.nueva AND t.id_oficial IS NULL;

  -- Filas que ya existían (y los ajustes recién creados): cabecera, montos y factores que cambian
  UPDATE calificaciones c
     SET descripcion = t.descripcion, origen = 'ARCHIVO', carga_id = v_carga
    FROM carga_filas t
   WHERE c.id = t.id_propia AND (t.id_oficial IS NOT NULL OR NOT t.nueva);
  UPDATE factores f
     SET monto = n.monto, factor = n.factor
    FROM (SELECT t.id_propia AS id, s.numero AS columna,
                 CASE WHEN p_tipo = 'MONTO' THEN coalesce(nullif(btrim(t.montos ->> s.numero::text), '')::numeric, 0)::numeric(18,8) END AS monto,
                 coalesce(nullif(btrim(t.factores ->> s.numero::text), '')::numeric, 0)::numeric(18,8) AS factor
            FROM carga_filas t CROSS JOIN columnas_sii s
           WHERE t.id_oficial IS NOT NULL OR NOT t.nueva) n
   WHERE f.calificacion_id = n.id AND f.columna = n.columna
     AND (f.monto IS DISTINCT FROM n.monto OR f.factor IS DISTINCT FROM n.factor);

  SELECT count(*) FILTER (WHERE NOT nueva) INTO v_actualizadas FROM carga_filas;
  RETURN jsonb_build_object('carga_id', v_carga, 'insertadas', v_nuevas + v_ajustes, 'actualizadas', v_actualizadas);
END $$;

-- ---------------------------------------------------------------------
-- grabar_carga_factores (HU-11): misma firma, mismos códigos y el mismo
-- comportamiento; el cuerpo vive en las funciones internas.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.grabar_carga_factores(p_nombre_archivo text, p_ruta text, p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_nombre  text;
  v_errores jsonb;
BEGIN
  v_nombre := privado.verificar_archivo_carga(p_nombre_archivo, p_ruta);
  -- Se vuelve a validar todo: con un error, nada se graba
  v_errores := validar_carga_factores(p_filas);
  IF jsonb_array_length(v_errores) > 0 THEN
    RAISE EXCEPTION 'CARGA_CON_ERRORES:%: la carga tiene errores; corrígelos y vuelve a intentarlo', jsonb_array_length(v_errores)
      USING ERRCODE = '22023';
  END IF;
  -- Con FACTOR, grabar_filas_carga ignora cualquier «montos» y deja el monto en NULL, como hoy
  RETURN privado.grabar_filas_carga('FACTOR', v_nombre, p_ruta, p_filas);
END $$;

-- ---------------------------------------------------------------------
-- C-6 (T2, NUAM-64) · Grabado de la carga de montos. Vuelve a validar todo y
-- a calcular los factores en la misma transacción; nunca usa factores del
-- cliente. Con un error responde CARGA_CON_ERRORES y no graba nada.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.grabar_carga_montos(p_nombre_archivo text, p_ruta text, p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_nombre text;
  v_vista  jsonb;
  v_filas  jsonb;
BEGIN
  v_nombre := privado.verificar_archivo_carga(p_nombre_archivo, p_ruta);
  v_vista := previsualizar_carga_montos(p_filas);
  IF jsonb_array_length(v_vista -> 'errores') > 0 THEN
    RAISE EXCEPTION 'CARGA_CON_ERRORES:%: la carga tiene errores; corrígelos y vuelve a intentarlo', jsonb_array_length(v_vista -> 'errores')
      USING ERRCODE = '22023';
  END IF;

  -- Cada fila con los factores que acaba de calcular la base (reemplaza cualquier «factores» del cliente)
  SELECT jsonb_agg(e.fila_json || jsonb_build_object('factores', fx.factores) ORDER BY fx.fila)
    INTO v_filas
    FROM jsonb_array_elements(p_filas) AS e(fila_json)
    JOIN (SELECT (v ->> 'fila')::int AS fila,
                 (SELECT jsonb_object_agg((7 + a.i)::text, a.t)
                    FROM jsonb_array_elements_text(v -> 'f') WITH ORDINALITY AS a(t, i)) AS factores
            FROM jsonb_array_elements(v_vista -> 'factores') AS v) fx
      ON fx.fila = (e.fila_json ->> 'fila')::int;

  RETURN privado.grabar_filas_carga('MONTO', v_nombre, p_ruta, v_filas);
END $$;

-- ---------------------------------------------------------------------
-- C-7 · Permisos: nada para PUBLIC ni anon; EXECUTE para authenticated en
-- las funciones nuevas o redefinidas (mismo patrón que la HU-11).
-- ---------------------------------------------------------------------
REVOKE ALL ON FUNCTION
  privado.sqlstate_montos(text),
  privado.error_montos(jsonb),
  privado.error_calculo_montos(jsonb),
  privado.factores_de_montos(jsonb),
  privado.verificar_filas_carga(jsonb),
  privado.errores_cabecera_carga(jsonb, boolean),
  privado.verificar_archivo_carga(text, text),
  privado.grabar_filas_carga(text, text, text, jsonb),
  public.validar_montos(jsonb),
  public.calcular_factores(jsonb),
  public.validar_carga_factores(jsonb),
  public.previsualizar_carga_montos(jsonb),
  public.grabar_carga_factores(text, text, jsonb),
  public.grabar_carga_montos(text, text, jsonb)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION
  privado.sqlstate_montos(text),
  privado.error_montos(jsonb),
  privado.error_calculo_montos(jsonb),
  privado.factores_de_montos(jsonb),
  privado.verificar_filas_carga(jsonb),
  privado.errores_cabecera_carga(jsonb, boolean),
  privado.verificar_archivo_carga(text, text),
  privado.grabar_filas_carga(text, text, text, jsonb),
  public.validar_montos(jsonb),
  public.calcular_factores(jsonb),
  public.validar_carga_factores(jsonb),
  public.previsualizar_carga_montos(jsonb),
  public.grabar_carga_factores(text, text, jsonb),
  public.grabar_carga_montos(text, text, jsonb)
TO authenticated;
