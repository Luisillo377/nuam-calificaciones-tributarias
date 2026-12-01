-- =====================================================================
-- HU-11 · Carga masiva de factores por CSV (D27 y su adenda Z-1 a Z-4)
--
--  · Validadores por campo en privado (Z-4): devuelven «CODIGO:campo: mensaje»
--    o NULL. preparar_calificacion, validar_campos_editables y validar_factores
--    los usan y lanzan el primero con el mismo SQLSTATE 22023 y el mismo texto.
--  · validar_carga_factores: errores {fila, columna, codigo} por conjuntos,
--    sin bloques EXCEPTION y sin escribir.
--  · privado.crear_ajustes: única definición de la copia desde la oficial (Z-3);
--    obtener_ajuste la usa con un solo id.
--  · grabar_carga_factores: SET statement_timeout = '60s' (PostgREST lo aplica
--    antes de llamarla, Z-1), ruta de Storage verificada, upsert por llave por
--    conjuntos y todo en una transacción.
--  · Aviso de Realtime por sentencia (A-6 y Z-2): triggers FOR EACH STATEMENT
--    con tablas de transición, uno por evento, en calificaciones y factores.
--
-- Reglas que no cambian: la matriz RLS, ningún SECURITY DEFINER nuevo (el aviso
-- sigue en tg_calificaciones_aviso), ningún service_role.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Z-4 · Validadores por campo. plpgsql con IF anidados: ninguna conversión se
-- evalúa sobre un texto que no pasó su formato (sin plegado de constantes).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.error_mercado(p_mercado text)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = public AS $$
DECLARE v text := nullif(btrim(p_mercado), '');
BEGIN
  IF v IS NULL OR v !~ '^[A-Z]{2}$' THEN
    RETURN 'CABECERA_INCOMPLETA:mercado: indica el mercado';
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION privado.error_ejercicio(p_ejercicio text)
RETURNS text LANGUAGE plpgsql STABLE SET search_path = public AS $$
DECLARE v text := nullif(btrim(p_ejercicio), '');
BEGIN
  IF v IS NULL OR v !~ '^[0-9]{4}$' THEN
    RETURN 'CABECERA_INCOMPLETA:ejercicio: el ejercicio debe ser un año entre 2000 y el actual';
  END IF;
  IF v::int NOT BETWEEN 2000 AND extract(year FROM current_date)::int THEN
    RETURN 'CABECERA_INCOMPLETA:ejercicio: el ejercicio debe ser un año entre 2000 y el actual';
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION privado.error_instrumento(p_instrumento text)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = public AS $$
DECLARE v text := upper(nullif(btrim(p_instrumento), ''));
BEGIN
  IF v IS NULL OR v !~ '^[A-Z0-9]{1,20}$' THEN
    RETURN 'CABECERA_INCOMPLETA:instrumento: solo letras y números, hasta 20';
  END IF;
  RETURN NULL;
END $$;

-- DD-MM-YYYY que existe en el calendario, sin llamar a make_date con una fecha inválida
CREATE OR REPLACE FUNCTION privado.error_fecha_pago(p_fecha text)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = public AS $$
DECLARE
  v text := nullif(btrim(p_fecha), '');
  d int; m int; a int; dias int;
BEGIN
  IF v IS NULL OR v !~ '^[0-9]{2}-[0-9]{2}-[0-9]{4}$' THEN
    RETURN 'CABECERA_INCOMPLETA:fecha_pago: la fecha de pago va como DD-MM-YYYY';
  END IF;
  d := substr(v, 1, 2)::int; m := substr(v, 4, 2)::int; a := substr(v, 7, 4)::int;
  IF a < 1 OR m < 1 OR m > 12 OR d < 1 THEN
    RETURN 'CABECERA_INCOMPLETA:fecha_pago: la fecha de pago no existe';
  END IF;
  dias := CASE WHEN m = 2 THEN CASE WHEN (a % 4 = 0 AND a % 100 <> 0) OR a % 400 = 0 THEN 29 ELSE 28 END
               WHEN m IN (4, 6, 9, 11) THEN 30 ELSE 31 END;
  IF d > dias THEN
    RETURN 'CABECERA_INCOMPLETA:fecha_pago: la fecha de pago no existe';
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION privado.error_secuencia(p_secuencia text)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = public AS $$
DECLARE v text := nullif(btrim(p_secuencia), '');
BEGIN
  IF v IS NULL OR v !~ '^[0-9]{1,9}$' THEN
    RETURN 'CABECERA_INCOMPLETA:secuencia_evento: la secuencia es un entero mayor que 0';
  END IF;
  IF v::int <= 0 THEN
    RETURN 'CABECERA_INCOMPLETA:secuencia_evento: la secuencia es un entero mayor que 0';
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION privado.error_descripcion(p_descripcion text)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = public AS $$
DECLARE v text := nullif(btrim(p_descripcion), '');
BEGIN
  IF v IS NULL OR length(v) > 200 THEN
    RETURN 'CABECERA_INCOMPLETA:descripcion: indica la descripción (hasta 200 caracteres)';
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION privado.error_factor_actualizacion(p_factor text)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = public AS $$
DECLARE v text := nullif(btrim(p_factor), '');
BEGIN
  IF v IS NOT NULL AND v !~ '^[0-9]{1,10}(\.[0-9]{1,8})?$' THEN
    RETURN 'CABECERA_INCOMPLETA:factor_actualizacion: número >= 0 con hasta 8 decimales';
  END IF;
  RETURN NULL;
END $$;

-- El mercado debe existir; por montos, además, admitir el cálculo (D23 M-3, D24 F-3)
CREATE OR REPLACE FUNCTION privado.error_mercado_existe(p_mercado text, p_exige_calculo boolean)
RETURNS text LANGUAGE plpgsql STABLE SET search_path = public AS $$
DECLARE v text := nullif(btrim(p_mercado), '');
BEGIN
  IF p_exige_calculo THEN
    IF NOT EXISTS (SELECT 1 FROM mercados WHERE codigo = v AND calculo_automatico) THEN
      RETURN format('MERCADO_SIN_CALCULO: el mercado %s no admite el ingreso por montos', v);
    END IF;
  ELSIF NOT EXISTS (SELECT 1 FROM mercados WHERE codigo = v) THEN
    RETURN format('CABECERA_INCOMPLETA:mercado: el mercado %s no existe', v);
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION privado.error_instrumento_otro_mercado(p_nemo text, p_mercado_instrumento text, p_mercado text)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = public AS $$
BEGIN
  IF p_mercado_instrumento IS NOT NULL AND p_mercado_instrumento <> p_mercado THEN
    RETURN format('INSTRUMENTO_OTRO_MERCADO: el instrumento %s pertenece al mercado %s', p_nemo, p_mercado_instrumento);
  END IF;
  RETURN NULL;
END $$;

-- Las reglas de validar_factores (D24 F-4), devolviendo el primer error o NULL.
-- Una sola consulta (adenda 2 de D27, Z-6), con el mismo orden de detección que
-- el ciclo anterior: el primer factor mal escrito en el orden de jsonb_each
-- (columna, tipo y formato, en ese orden), luego todo en cero y luego la suma
-- de las columnas con en_suma_validacion. Ningún texto se convierte a número
-- antes de pasar su formato.
-- p_columnas_suma: las columnas con en_suma_validacion, si quien llama ya las
-- leyó de columnas_sii (la carga lo hace una vez para todas las filas, en vez de
-- una consulta con RLS por fila); si no, se leen aquí.
CREATE OR REPLACE FUNCTION privado.error_factores(p_factores jsonb, p_columnas_suma smallint[] DEFAULT NULL)
RETURNS text LANGUAGE plpgsql STABLE SET search_path = public AS $$
DECLARE
  v_error text;
  v_suma  text[] := coalesce(p_columnas_suma,
                             (SELECT array_agg(numero ORDER BY numero) FROM columnas_sii WHERE en_suma_validacion))::text[];
BEGIN
  IF p_factores IS NULL OR jsonb_typeof(p_factores) <> 'object' THEN
    RETURN 'FACTOR_INVALIDO:factores: se espera un objeto {"columna": "factor"}';
  END IF;

  WITH e AS (
    SELECT x.ord, x.key,
           CASE WHEN x.key !~ '^(8|9|[12][0-9]|3[0-7])$'
                  THEN format('FACTOR_INVALIDO:%s: la columna no existe (8 a 37)', left(x.key, 10))
                WHEN jsonb_typeof(x.value) NOT IN ('string', 'number')
                  THEN format('FACTOR_INVALIDO:%s: el factor debe ser un número', x.key)
                WHEN btrim(x.value #>> '{}') !~ '^(0(\.[0-9]{1,8})?|1(\.0{1,8})?)$'
                  THEN format('FACTOR_INVALIDO:%s: entre 0 y 1, con hasta 8 decimales', x.key)
           END AS error,
           x.value
      FROM jsonb_each(p_factores) WITH ORDINALITY AS x(key, value, ord)
  ),
  n AS (
    SELECT e.ord, e.key, e.error,
           CASE WHEN e.error IS NULL THEN btrim(e.value #>> '{}')::numeric END AS valor
      FROM e
  )
  SELECT coalesce(
           (SELECT n2.error FROM n n2 WHERE n2.error IS NOT NULL ORDER BY n2.ord LIMIT 1),
           CASE WHEN NOT coalesce(bool_or(n.valor <> 0), false) THEN 'FACTORES_EN_CERO: todos los factores están en cero' END,
           CASE WHEN coalesce(sum(n.valor) FILTER (WHERE n.key = ANY (v_suma)), 0) > 1
                THEN format('SUMA_FACTORES_EXCEDE:%s: la suma de los factores 8 a 16 supera 1',
                            (coalesce(sum(n.valor) FILTER (WHERE n.key = ANY (v_suma)), 0))::numeric(18,8)) END)
    INTO v_error
    FROM n;
  RETURN v_error;
END $$;

-- ---------------------------------------------------------------------
-- validar_factores (HU-07): misma firma, mismos códigos y textos (22023).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.validar_factores(p_factores jsonb)
RETURNS void LANGUAGE plpgsql STABLE SET search_path = public AS $$
DECLARE v text := privado.error_factores(p_factores);
BEGIN
  IF v IS NOT NULL THEN
    RAISE EXCEPTION '%', v USING ERRCODE = '22023';
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- validar_campos_editables (HU-08): mismas reglas, ahora desde los validadores.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.validar_campos_editables(
  p_datos jsonb,
  p_exige_descripcion boolean,
  OUT o_descripcion text,
  OUT o_isfut boolean,
  OUT o_factor_actualizacion numeric)
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public
AS $$
DECLARE
  v_error text;
  v_fact_txt text;
BEGIN
  IF p_exige_descripcion OR p_datos ? 'descripcion' THEN
    v_error := privado.error_descripcion(p_datos ->> 'descripcion');
    IF v_error IS NOT NULL THEN
      RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
    END IF;
    o_descripcion := btrim(p_datos ->> 'descripcion');
  END IF;

  IF p_datos ? 'isfut' THEN
    IF jsonb_typeof(p_datos -> 'isfut') = 'null' THEN
      o_isfut := false;
    ELSIF jsonb_typeof(p_datos -> 'isfut') <> 'boolean' THEN
      RAISE EXCEPTION 'CABECERA_INCOMPLETA:isfut: ISFUT es sí o no' USING ERRCODE = '22023';
    ELSE
      o_isfut := (p_datos ->> 'isfut')::boolean;
    END IF;
  END IF;

  IF p_datos ? 'factor_actualizacion' THEN
    v_error := privado.error_factor_actualizacion(p_datos ->> 'factor_actualizacion');
    IF v_error IS NOT NULL THEN
      RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
    END IF;
    v_fact_txt := nullif(btrim(p_datos ->> 'factor_actualizacion'), '');
    o_factor_actualizacion := coalesce(v_fact_txt::numeric, 0);
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- preparar_calificacion (HU-06/HU-07): misma firma, mismo orden, mismos
-- códigos y textos. Cada regla viene de su validador (Z-4).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.preparar_calificacion(
  p_cabecera jsonb,
  p_exige_calculo boolean,
  OUT o_ejercicio smallint,
  OUT o_mercado char(2),
  OUT o_instrumento text,
  OUT o_fecha_pago date,
  OUT o_secuencia integer,
  OUT o_corredor integer,
  OUT o_descripcion text,
  OUT o_isfut boolean,
  OUT o_factor_actualizacion numeric)
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_merc      text;
  v_nemo      text;
  v_fecha_txt text;
  v_inscrito  boolean;
  v_merc_inst char(2);
  v_campos    record;
  v_error     text;
BEGIN
  -- M-1 · solo el analista, para su corredora (nunca la de la cabecera)
  IF NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ingresar calificaciones' USING ERRCODE = '42501';
  END IF;
  o_corredor := mi_corredor();

  IF p_cabecera IS NULL OR jsonb_typeof(p_cabecera) <> 'object' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:cabecera: se espera un objeto con los datos de la calificación' USING ERRCODE = '22023';
  END IF;

  -- M-3 · cabecera, campo por campo y en este orden
  v_error := coalesce(privado.error_mercado(p_cabecera ->> 'mercado'),
                      privado.error_ejercicio(p_cabecera ->> 'ejercicio'),
                      privado.error_instrumento(p_cabecera ->> 'instrumento'),
                      privado.error_fecha_pago(p_cabecera ->> 'fecha_pago'));
  IF v_error IS NOT NULL THEN
    RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
  END IF;
  v_merc := btrim(p_cabecera ->> 'mercado');
  v_nemo := upper(btrim(p_cabecera ->> 'instrumento'));
  v_fecha_txt := btrim(p_cabecera ->> 'fecha_pago');
  o_fecha_pago := make_date(substr(v_fecha_txt, 7, 4)::int, substr(v_fecha_txt, 4, 2)::int, substr(v_fecha_txt, 1, 2)::int);

  -- descripción (obligatoria), ISFUT y factor de actualización, en ese orden
  SELECT * INTO v_campos FROM privado.validar_campos_editables(p_cabecera, true);
  o_descripcion := v_campos.o_descripcion;
  o_isfut := coalesce(v_campos.o_isfut, false);

  -- M-3 · el mercado debe existir; por montos, además, calcular (F-3)
  v_error := privado.error_mercado_existe(v_merc, p_exige_calculo);
  IF v_error IS NOT NULL THEN
    RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
  END IF;

  -- M-4 · instrumento y secuencia (RF-04)
  SELECT inscrito, mercado INTO v_inscrito, v_merc_inst FROM instrumentos WHERE nemo = v_nemo;
  v_error := privado.error_instrumento_otro_mercado(v_nemo, v_merc_inst, v_merc);
  IF v_error IS NOT NULL THEN
    RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
  END IF;
  IF v_merc_inst IS NULL THEN
    INSERT INTO instrumentos (nemo, mercado, nombre, inscrito) VALUES (v_nemo, v_merc, left(o_descripcion, 120), false);
    v_inscrito := false;
  END IF;
  IF v_inscrito THEN
    v_error := privado.error_secuencia(p_cabecera ->> 'secuencia_evento');
    IF v_error IS NOT NULL THEN
      RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
    END IF;
    o_secuencia := btrim(p_cabecera ->> 'secuencia_evento')::int;
  ELSE
    o_secuencia := nextval('seq_evento_no_inscrito');   -- no inscrito: se ignora la del cliente
  END IF;

  o_ejercicio   := btrim(p_cabecera ->> 'ejercicio')::smallint;
  o_mercado     := v_merc;
  o_instrumento := v_nemo;
  o_factor_actualizacion := coalesce(v_campos.o_factor_actualizacion, 0);

  IF EXISTS (SELECT 1 FROM calificaciones
              WHERE ejercicio = o_ejercicio AND mercado = o_mercado AND instrumento = o_instrumento
                AND fecha_pago = o_fecha_pago AND secuencia_evento = o_secuencia AND corredor_id = o_corredor) THEN
    RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- Z-3 · Única definición de la copia de una oficial: crea, por conjuntos, el
-- ajuste de mi_corredor() de cada oficial recibida, con su cabecera, sus montos
-- y sus factores (origen MANUAL, calificacion_oficial_id). Quien la llama
-- decide qué cambiar después con UPDATE. Una llave ya ocupada por la corredora
-- responde unique_violation (lo maneja quien llama).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.crear_ajustes(p_oficiales bigint[])
RETURNS TABLE (oficial_id bigint, ajuste_id bigint)
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_corredor integer := mi_corredor();
  v_ajustes  bigint[];
  v_oficiales bigint[];
BEGIN
  IF v_corredor IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ajustar una calificación oficial'
      USING ERRCODE = '42501';
  END IF;

  WITH nuevos AS (
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, calificacion_oficial_id, creado_por)
    SELECT o.ejercicio, o.mercado, o.instrumento, o.fecha_pago, o.secuencia_evento, v_corredor,
           o.descripcion, o.isfut, o.factor_actualizacion, 'MANUAL', o.id, auth.uid()
      FROM calificaciones o
     WHERE o.id = ANY (p_oficiales) AND o.corredor_id IS NULL
    RETURNING id, calificacion_oficial_id)
  SELECT array_agg(id), array_agg(calificacion_oficial_id) INTO v_ajustes, v_oficiales FROM nuevos;

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT a.ajuste, s.numero, f.monto, coalesce(f.factor, 0)
    FROM unnest(v_ajustes, v_oficiales) AS a(ajuste, oficial)
   CROSS JOIN columnas_sii s
    LEFT JOIN factores f ON f.calificacion_id = a.oficial AND f.columna = s.numero;

  RETURN QUERY SELECT a.oficial, a.ajuste FROM unnest(v_oficiales, v_ajustes) AS a(oficial, ajuste);
END $$;

-- ---------------------------------------------------------------------
-- obtener_ajuste (HU-08): misma firma y mismas respuestas; la copia la hace
-- crear_ajustes con un solo id (Z-3).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.obtener_ajuste(p_oficial_id bigint)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_corredor  integer := mi_corredor();
  v_ajuste_id bigint;
BEGIN
  IF v_corredor IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ajustar una calificación oficial'
      USING ERRCODE = '42501';
  END IF;

  -- La oficial debe existir y ser visible para el usuario (RLS).
  IF NOT EXISTS (SELECT 1 FROM calificaciones WHERE id = p_oficial_id AND corredor_id IS NULL) THEN
    RAISE EXCEPTION 'OFICIAL_NO_ENCONTRADA: la calificación % no es una calificación oficial', p_oficial_id
      USING ERRCODE = 'P0002';
  END IF;

  SELECT id INTO v_ajuste_id FROM calificaciones
   WHERE calificacion_oficial_id = p_oficial_id AND corredor_id = v_corredor;
  IF v_ajuste_id IS NOT NULL THEN
    RETURN v_ajuste_id;
  END IF;

  BEGIN
    SELECT a.ajuste_id INTO v_ajuste_id FROM privado.crear_ajustes(ARRAY[p_oficial_id]) a;
  EXCEPTION WHEN unique_violation THEN
    -- Otra persona de la misma corredora lo creó al mismo tiempo: se usa ese.
    SELECT id INTO v_ajuste_id FROM calificaciones
     WHERE calificacion_oficial_id = p_oficial_id AND corredor_id = v_corredor;
    -- Adenda de D25, H-2: la llave la ocupa una calificación propia que no es ajuste
    IF v_ajuste_id IS NULL THEN
      RAISE EXCEPTION 'CALIFICACION_DUPLICADA: tu corredora ya tiene una calificación propia con la misma llave'
        USING ERRCODE = '22023';
    END IF;
  END;
  RETURN v_ajuste_id;
END $$;

-- ---------------------------------------------------------------------
-- D27 A-4 · Validación de la carga, por conjuntos y sin escribir.
-- p_filas: [{fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion,
--            factores: {"8": "0.5", …}}], todo como texto.
-- Devuelve [{fila, columna, codigo, detalle, mensaje}] ordenado por fila.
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
  IF mi_corredor() IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede cargar calificaciones' USING ERRCODE = '42501';
  END IF;
  -- Las columnas de la suma F8–F16 se leen una vez para todas las filas (Z-6)
  SELECT array_agg(numero ORDER BY numero) INTO v_suma FROM columnas_sii WHERE en_suma_validacion;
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

  WITH f AS (
    SELECT x.fila::int AS fila, x.ejercicio, x.mercado, x.nemo, x.fec_pago, x.sec_eve, x.descripcion,
           coalesce(x.factores, '{}'::jsonb) AS factores
      FROM jsonb_to_recordset(p_filas) AS x(fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                            sec_eve text, descripcion text, factores jsonb)
  ),
  -- formato de cada celda (reglas de D23 M-3 y D24 F-4)
  celdas AS (
    SELECT f.*,
           privado.error_mercado(f.mercado) AS e_mercado,
           privado.error_ejercicio(f.ejercicio) AS e_ejercicio,
           privado.error_instrumento(f.nemo) AS e_nemo,
           privado.error_fecha_pago(f.fec_pago) AS e_fecha,
           privado.error_secuencia(f.sec_eve) AS e_sec,
           privado.error_descripcion(f.descripcion) AS e_desc,
           privado.error_factores(f.factores, v_suma) AS e_factores
      FROM f
  ),
  -- lo que solo sabe la base: el mercado y el instrumento existen (sin crear instrumentos)
  -- una vez por cada mercado distinto del archivo, no por fila (Z-6)
  mercados_archivo AS (
    SELECT m.mercado, privado.error_mercado_existe(m.mercado, false) AS e_mercado_existe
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
  ),
  errores AS (
    SELECT b.fila, e.orden, e.columna, e.mensaje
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
       (7, NULL, b.e_factores),
       (8, 'LLAVE', CASE WHEN l.n > 1
                         THEN format('LLAVE_REPETIDA:llave: la misma llave ya está en la fila %s', l.primera) END)
     ) AS e(orden, columna, mensaje)
     WHERE e.mensaje IS NOT NULL
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'fila', er.fila,
           'columna', CASE WHEN er.columna IS NOT NULL THEN er.columna
                           WHEN er.mensaje LIKE 'FACTOR_INVALIDO:%' AND split_part(split_part(er.mensaje, ': ', 1), ':', 2) ~ '^(8|9|[12][0-9]|3[0-7])$'
                             THEN 'F' || split_part(split_part(er.mensaje, ': ', 1), ':', 2)
                           WHEN er.mensaje LIKE 'SUMA_FACTORES_EXCEDE:%' THEN 'F8-F16'
                           WHEN er.mensaje LIKE 'FACTORES_EN_CERO%' THEN 'F8-F37'
                           ELSE 'FACTORES' END,
           'codigo', substring(er.mensaje FROM '^[A-Z_]+'),
           'detalle', nullif(split_part(split_part(er.mensaje, ': ', 1), ':', 2), ''),
           'mensaje', er.mensaje)
         ORDER BY er.fila, er.orden), '[]'::jsonb)
    INTO v_errores
    FROM errores er;
  RETURN v_errores;
END $$;

-- ---------------------------------------------------------------------
-- D27 A-5 · Grabado de la carga, por conjuntos y en una transacción.
-- SET statement_timeout = '60s': PostgREST lo aplica antes de llamarla (Z-1).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.grabar_carga_factores(p_nombre_archivo text, p_ruta text, p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_corredor integer := mi_corredor();
  v_nombre   text := nullif(btrim(p_nombre_archivo), '');
  v_errores  jsonb;
  v_carga    bigint;
  v_nuevas   integer;
  v_ajustes  integer;
  v_actualizadas integer;
BEGIN
  IF v_corredor IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede cargar calificaciones' USING ERRCODE = '42501';
  END IF;
  IF v_nombre IS NULL OR length(v_nombre) > 200 OR lower(v_nombre) !~ '\.csv$' THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:nombre_archivo: el nombre del archivo debe terminar en .csv (hasta 200 caracteres)' USING ERRCODE = '22023';
  END IF;
  -- La ruta es de la carpeta de su corredora, es .csv y existe en el bucket (RLS de storage.objects)
  IF p_ruta IS NULL OR p_ruta NOT LIKE v_corredor || '/%' OR lower(p_ruta) !~ '\.csv$' OR p_ruta LIKE '%..%'
     OR NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'cargas-csv' AND o.name = p_ruta) THEN
    RAISE EXCEPTION 'ARCHIVO_NO_ENCONTRADO: el archivo de la carga no está en la carpeta de tu corredora' USING ERRCODE = 'P0002';
  END IF;

  -- Se vuelve a validar todo: con un error, nada se graba
  v_errores := validar_carga_factores(p_filas);
  IF jsonb_array_length(v_errores) > 0 THEN
    RAISE EXCEPTION 'CARGA_CON_ERRORES:%: la carga tiene errores; corrígelos y vuelve a intentarlo', jsonb_array_length(v_errores)
      USING ERRCODE = '22023';
  END IF;

  INSERT INTO cargas_masivas (tipo, nombre_archivo, ruta_storage, filas_total, filas_error, estado, usuario_id, corredor_id)
  VALUES ('FACTOR', v_nombre, p_ruta, jsonb_array_length(p_filas), 0, 'GRABADA', auth.uid(), v_corredor)
  RETURNING id INTO v_carga;

  -- Las filas ya validadas, con su llave (temporal de esta transacción)
  CREATE TEMP TABLE IF NOT EXISTS carga_filas (
    fila integer, ejercicio smallint, mercado char(2), instrumento text, fecha_pago date, secuencia integer,
    descripcion text, factores jsonb, id_propia bigint, id_oficial bigint, nueva boolean NOT NULL DEFAULT false
  ) ON COMMIT DROP;
  TRUNCATE carga_filas;
  INSERT INTO carga_filas (fila, ejercicio, mercado, instrumento, fecha_pago, secuencia, descripcion, factores)
  SELECT x.fila::int, btrim(x.ejercicio)::smallint, btrim(x.mercado), upper(btrim(x.nemo)),
         make_date(substr(btrim(x.fec_pago), 7, 4)::int, substr(btrim(x.fec_pago), 4, 2)::int, substr(btrim(x.fec_pago), 1, 2)::int),
         btrim(x.sec_eve)::int, btrim(x.descripcion), coalesce(x.factores, '{}'::jsonb)
    FROM jsonb_to_recordset(p_filas) AS x(fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                          sec_eve text, descripcion text, factores jsonb);

  -- Llave de negocio: primero una calificación de la corredora (propia o su ajuste), luego la oficial
  UPDATE carga_filas t SET id_propia = c.id
    FROM calificaciones c
   WHERE c.corredor_id = v_corredor AND c.ejercicio = t.ejercicio AND c.mercado = t.mercado
     AND c.instrumento = t.instrumento AND c.fecha_pago = t.fecha_pago AND c.secuencia_evento = t.secuencia;
  UPDATE carga_filas t SET id_oficial = c.id
    FROM calificaciones c
   WHERE t.id_propia IS NULL AND c.corredor_id IS NULL AND c.ejercicio = t.ejercicio AND c.mercado = t.mercado
     AND c.instrumento = t.instrumento AND c.fecha_pago = t.fecha_pago AND c.secuencia_evento = t.secuencia;

  -- RF-08 · la llave de una oficial sin ajuste: se crea el ajuste (Z-3) y se actualiza como propio
  UPDATE carga_filas t SET id_propia = a.ajuste_id, nueva = true
    FROM privado.crear_ajustes((SELECT array_agg(id_oficial) FROM carga_filas WHERE id_oficial IS NOT NULL)) a
   WHERE t.id_oficial = a.oficial_id;
  GET DIAGNOSTICS v_ajustes = ROW_COUNT;

  -- Filas nuevas: INSERT por conjunto, origen ARCHIVO, montos en null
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
  SELECT t.id_propia, s.numero, NULL, coalesce(nullif(btrim(t.factores ->> s.numero::text), '')::numeric, 0)::numeric(18,8)
    FROM carga_filas t
   CROSS JOIN columnas_sii s
   WHERE t.nueva AND t.id_oficial IS NULL;

  -- Filas que ya existían (y los ajustes recién creados): cabecera y factores que cambian
  UPDATE calificaciones c
     SET descripcion = t.descripcion, origen = 'ARCHIVO', carga_id = v_carga
    FROM carga_filas t
   WHERE c.id = t.id_propia AND (t.id_oficial IS NOT NULL OR NOT t.nueva);
  UPDATE factores f
     SET monto = NULL, factor = n.factor
    FROM (SELECT t.id_propia AS id, s.numero AS columna,
                 coalesce(nullif(btrim(t.factores ->> s.numero::text), '')::numeric, 0)::numeric(18,8) AS factor
            FROM carga_filas t CROSS JOIN columnas_sii s
           WHERE t.id_oficial IS NOT NULL OR NOT t.nueva) n
   WHERE f.calificacion_id = n.id AND f.columna = n.columna
     AND (f.monto IS NOT NULL OR f.factor IS DISTINCT FROM n.factor);

  SELECT count(*) FILTER (WHERE NOT nueva) INTO v_actualizadas FROM carga_filas;
  RETURN jsonb_build_object('carga_id', v_carga, 'insertadas', v_nuevas + v_ajustes, 'actualizadas', v_actualizadas);
END $$;

-- ---------------------------------------------------------------------
-- D27 A-6 y Z-2 · Aviso de Realtime por sentencia. Misma función (ya
-- SECURITY DEFINER con search_path vacío, sin EXECUTE para el cliente), ahora
-- para triggers FOR EACH STATEMENT con tablas de transición en calificaciones
-- y factores. Envía {op, tabla, n} una vez por tema.
--  · Ignora lo que viene de otro trigger (pg_trigger_depth() > 1), como el
--    modificado_en que pone el trigger de factores.
--  · Sin marca de deduplicación (adenda 2 de D27, Z-5): realtime.send entrega
--    al hacer COMMIT y el cliente recarga una vez con espera, así que una carga
--    avisa un número constante de veces por tema, que no crece con las filas.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.tg_calificaciones_aviso()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
DECLARE
  v_temas  text[];
  v_n      bigint[];
  i        integer;
BEGIN
  IF pg_trigger_depth() > 1 THEN
    RETURN NULL;
  END IF;

  -- Cada evento tiene sus propias tablas de transición: una consulta por caso
  IF TG_TABLE_NAME = 'calificaciones' AND TG_OP = 'INSERT' THEN
    SELECT array_agg(t.tema), array_agg(t.n) INTO v_temas, v_n FROM (
      SELECT CASE WHEN x.corredor_id IS NULL THEN 'calificaciones:oficial' ELSE 'calificaciones:corredor:' || x.corredor_id END AS tema,
             count(*) AS n
        FROM nuevas x GROUP BY 1) t;
  ELSIF TG_TABLE_NAME = 'calificaciones' AND TG_OP = 'UPDATE' THEN
    -- la RLS impide cambiar de corredora, pero si ocurriera se avisa a las dos
    SELECT array_agg(t.tema), array_agg(t.n) INTO v_temas, v_n FROM (
      SELECT CASE WHEN y.corredor_id IS NULL THEN 'calificaciones:oficial' ELSE 'calificaciones:corredor:' || y.corredor_id END AS tema,
             count(DISTINCT y.id) AS n
        FROM (SELECT id, corredor_id FROM nuevas UNION ALL SELECT id, corredor_id FROM viejas) y GROUP BY 1) t;
  ELSIF TG_TABLE_NAME = 'calificaciones' AND TG_OP = 'DELETE' THEN
    SELECT array_agg(t.tema), array_agg(t.n) INTO v_temas, v_n FROM (
      SELECT CASE WHEN x.corredor_id IS NULL THEN 'calificaciones:oficial' ELSE 'calificaciones:corredor:' || x.corredor_id END AS tema,
             count(*) AS n
        FROM viejas x GROUP BY 1) t;
  ELSIF TG_TABLE_NAME = 'factores' AND TG_OP IN ('INSERT', 'UPDATE') THEN
    SELECT array_agg(t.tema), array_agg(t.n) INTO v_temas, v_n FROM (
      SELECT CASE WHEN c.corredor_id IS NULL THEN 'calificaciones:oficial' ELSE 'calificaciones:corredor:' || c.corredor_id END AS tema,
             count(*) AS n
        FROM nuevas x JOIN public.calificaciones c ON c.id = x.calificacion_id GROUP BY 1) t;
  ELSIF TG_TABLE_NAME = 'factores' AND TG_OP = 'DELETE' THEN
    SELECT array_agg(t.tema), array_agg(t.n) INTO v_temas, v_n FROM (
      SELECT CASE WHEN c.corredor_id IS NULL THEN 'calificaciones:oficial' ELSE 'calificaciones:corredor:' || c.corredor_id END AS tema,
             count(*) AS n
        FROM viejas x JOIN public.calificaciones c ON c.id = x.calificacion_id GROUP BY 1) t;
  END IF;

  FOR i IN 1 .. coalesce(array_length(v_temas, 1), 0) LOOP
    BEGIN
      PERFORM realtime.send(jsonb_build_object('op', TG_OP, 'tabla', TG_TABLE_NAME, 'n', v_n[i]), 'cambio', v_temas[i], true);
    EXCEPTION WHEN OTHERS THEN
      RAISE WARNING 'AVISO_REALTIME: no se pudo avisar el cambio en % (%)', v_temas[i], SQLERRM;
    END;
  END LOOP;
  RETURN NULL;
END $$;

DROP TRIGGER IF EXISTS tr_calificaciones_aviso ON public.calificaciones;

CREATE TRIGGER tr_calificaciones_aviso_insert AFTER INSERT ON public.calificaciones
  REFERENCING NEW TABLE AS nuevas FOR EACH STATEMENT EXECUTE FUNCTION public.tg_calificaciones_aviso();
CREATE TRIGGER tr_calificaciones_aviso_update AFTER UPDATE ON public.calificaciones
  REFERENCING OLD TABLE AS viejas NEW TABLE AS nuevas FOR EACH STATEMENT EXECUTE FUNCTION public.tg_calificaciones_aviso();
CREATE TRIGGER tr_calificaciones_aviso_delete AFTER DELETE ON public.calificaciones
  REFERENCING OLD TABLE AS viejas FOR EACH STATEMENT EXECUTE FUNCTION public.tg_calificaciones_aviso();

CREATE TRIGGER tr_factores_aviso_insert AFTER INSERT ON public.factores
  REFERENCING NEW TABLE AS nuevas FOR EACH STATEMENT EXECUTE FUNCTION public.tg_calificaciones_aviso();
CREATE TRIGGER tr_factores_aviso_update AFTER UPDATE ON public.factores
  REFERENCING OLD TABLE AS viejas NEW TABLE AS nuevas FOR EACH STATEMENT EXECUTE FUNCTION public.tg_calificaciones_aviso();
CREATE TRIGGER tr_factores_aviso_delete AFTER DELETE ON public.factores
  REFERENCING OLD TABLE AS viejas FOR EACH STATEMENT EXECUTE FUNCTION public.tg_calificaciones_aviso();

-- ---------------------------------------------------------------------
-- Permisos: nada para PUBLIC ni anon; EXECUTE para authenticated en las
-- funciones nuevas o redefinidas. El trigger de aviso sigue sin EXECUTE.
-- ---------------------------------------------------------------------
REVOKE ALL ON FUNCTION
  privado.error_mercado(text),
  privado.error_ejercicio(text),
  privado.error_instrumento(text),
  privado.error_fecha_pago(text),
  privado.error_secuencia(text),
  privado.error_descripcion(text),
  privado.error_factor_actualizacion(text),
  privado.error_mercado_existe(text, boolean),
  privado.error_instrumento_otro_mercado(text, text, text),
  privado.error_factores(jsonb, smallint[]),
  privado.validar_campos_editables(jsonb, boolean),
  privado.preparar_calificacion(jsonb, boolean),
  privado.crear_ajustes(bigint[]),
  privado.obtener_ajuste(bigint),
  public.validar_factores(jsonb),
  public.validar_carga_factores(jsonb),
  public.grabar_carga_factores(text, text, jsonb)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION
  privado.error_mercado(text),
  privado.error_ejercicio(text),
  privado.error_instrumento(text),
  privado.error_fecha_pago(text),
  privado.error_secuencia(text),
  privado.error_descripcion(text),
  privado.error_factor_actualizacion(text),
  privado.error_mercado_existe(text, boolean),
  privado.error_instrumento_otro_mercado(text, text, text),
  privado.error_factores(jsonb, smallint[]),
  privado.validar_campos_editables(jsonb, boolean),
  privado.preparar_calificacion(jsonb, boolean),
  privado.crear_ajustes(bigint[]),
  privado.obtener_ajuste(bigint),
  public.validar_factores(jsonb),
  public.validar_carga_factores(jsonb),
  public.grabar_carga_factores(text, text, jsonb)
TO authenticated;

REVOKE ALL ON FUNCTION public.tg_calificaciones_aviso() FROM PUBLIC, anon, authenticated;
