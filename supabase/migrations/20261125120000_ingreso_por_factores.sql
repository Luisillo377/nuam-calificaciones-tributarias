-- =====================================================================
-- HU-07 · RF-06 «Ingresar o corregir factores directamente» (D24, D1)
--
--  · esquema privado                    nuevo, NO expuesto por la API (F-2)
--  · privado.preparar_calificacion(...) la cabecera de D23 (M-1, M-3, M-4),
--                                       compartida por los dos ingresos (F-2)
--  · ingresar_por_montos(...)           misma firma y mismos códigos; ahora
--                                       usa preparar_calificacion (F-2)
--  · validar_factores(jsonb)            nueva (F-4)
--  · ingresar_por_factores(...)         nueva RPC (F-3)
--
-- Todo es SECURITY INVOKER con search_path = public: la RLS (calif_insert,
-- fact_write, instr_insert) sigue decidiendo quién escribe qué. La matriz RLS
-- no cambia. Cada rechazo empieza con un código estable (CODIGO[:campo]) que
-- la app traduce; ningún error de entrada llega como 22P02, 23502, 23505 ni
-- 23514. El trigger diferido ct_validar_suma_factores queda como última
-- barrera de la suma (D1).
-- =====================================================================

-- ---------- Esquema privado (D24 F-2) ---------------------------------
-- La API expone solo public y graphql_public (config.toml [api] schemas y la
-- configuración del proyecto). privado no se agrega a esa lista: sus funciones
-- no son RPC. authenticated necesita USAGE y EXECUTE porque las RPC son
-- SECURITY INVOKER y las llaman con sus propios privilegios.
CREATE SCHEMA IF NOT EXISTS privado;
REVOKE ALL ON SCHEMA privado FROM PUBLIC, anon;
GRANT USAGE ON SCHEMA privado TO authenticated;

-- ---------- privado.preparar_calificacion (D24 F-2; D23 M-1, M-3, M-4) ---
-- Valida la cabecera, registra el instrumento no inscrito, asigna la
-- secuencia y comprueba la llave duplicada. Devuelve los valores listos para
-- el INSERT en calificaciones como parámetros OUT: un record con tipos
-- exactos, sin volver a leer jsonb y sin crear un tipo compuesto aparte.
-- p_exige_calculo: el ingreso por montos exige un mercado con
-- calculo_automatico; el ingreso por factores solo exige que exista (F-3).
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
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = public AS $$
DECLARE
  v_merc      text;
  v_ejer      text;
  v_nemo      text;
  v_fecha_txt text;
  v_desc      text;
  v_fact_txt  text;
  v_sec_txt   text;
  v_inscrito  boolean;
  v_merc_inst char(2);
BEGIN
  -- M-1 · solo el analista, para su corredora (nunca la de la cabecera)
  IF NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ingresar calificaciones' USING ERRCODE = '42501';
  END IF;
  o_corredor := mi_corredor();

  IF p_cabecera IS NULL OR jsonb_typeof(p_cabecera) <> 'object' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:cabecera: se espera un objeto con los datos de la calificación' USING ERRCODE = '22023';
  END IF;

  -- M-3 · cabecera, campo por campo
  v_merc := nullif(btrim(p_cabecera ->> 'mercado'), '');
  IF v_merc IS NULL OR v_merc !~ '^[A-Z]{2}$' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:mercado: indica el mercado' USING ERRCODE = '22023';
  END IF;

  v_ejer := nullif(btrim(p_cabecera ->> 'ejercicio'), '');
  IF v_ejer IS NULL OR v_ejer !~ '^[0-9]{4}$'
     OR v_ejer::int NOT BETWEEN 2000 AND extract(year FROM current_date)::int THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:ejercicio: el ejercicio debe ser un año entre 2000 y el actual' USING ERRCODE = '22023';
  END IF;

  v_nemo := upper(nullif(btrim(p_cabecera ->> 'instrumento'), ''));
  IF v_nemo IS NULL OR v_nemo !~ '^[A-Z0-9]{1,20}$' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:instrumento: solo letras y números, hasta 20' USING ERRCODE = '22023';
  END IF;

  v_fecha_txt := nullif(btrim(p_cabecera ->> 'fecha_pago'), '');
  IF v_fecha_txt IS NULL OR v_fecha_txt !~ '^[0-9]{2}-[0-9]{2}-[0-9]{4}$' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:fecha_pago: la fecha de pago va como DD-MM-YYYY' USING ERRCODE = '22023';
  END IF;
  BEGIN
    o_fecha_pago := make_date(substr(v_fecha_txt, 7, 4)::int, substr(v_fecha_txt, 4, 2)::int, substr(v_fecha_txt, 1, 2)::int);
  EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:fecha_pago: la fecha de pago no existe' USING ERRCODE = '22023';
  END;

  v_desc := nullif(btrim(p_cabecera ->> 'descripcion'), '');
  IF v_desc IS NULL OR length(v_desc) > 200 THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:descripcion: indica la descripción (hasta 200 caracteres)' USING ERRCODE = '22023';
  END IF;

  o_isfut := false;
  IF p_cabecera ? 'isfut' AND jsonb_typeof(p_cabecera -> 'isfut') <> 'null' THEN
    IF jsonb_typeof(p_cabecera -> 'isfut') <> 'boolean' THEN
      RAISE EXCEPTION 'CABECERA_INCOMPLETA:isfut: ISFUT es sí o no' USING ERRCODE = '22023';
    END IF;
    o_isfut := (p_cabecera ->> 'isfut')::boolean;
  END IF;

  v_fact_txt := nullif(btrim(p_cabecera ->> 'factor_actualizacion'), '');
  IF v_fact_txt IS NOT NULL AND v_fact_txt !~ '^[0-9]{1,10}(\.[0-9]{1,8})?$' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:factor_actualizacion: número >= 0 con hasta 8 decimales' USING ERRCODE = '22023';
  END IF;

  -- M-3 · el mercado debe existir; por montos, además, calcular (F-3)
  IF p_exige_calculo THEN
    IF NOT EXISTS (SELECT 1 FROM mercados WHERE codigo = v_merc AND calculo_automatico) THEN
      RAISE EXCEPTION 'MERCADO_SIN_CALCULO: el mercado % no admite el ingreso por montos', v_merc USING ERRCODE = '22023';
    END IF;
  ELSIF NOT EXISTS (SELECT 1 FROM mercados WHERE codigo = v_merc) THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:mercado: el mercado % no existe', v_merc USING ERRCODE = '22023';
  END IF;

  -- M-4 · instrumento y secuencia (RF-04)
  SELECT inscrito, mercado INTO v_inscrito, v_merc_inst FROM instrumentos WHERE nemo = v_nemo;
  IF FOUND AND v_merc_inst <> v_merc THEN
    RAISE EXCEPTION 'INSTRUMENTO_OTRO_MERCADO: el instrumento % pertenece al mercado %', v_nemo, v_merc_inst USING ERRCODE = '22023';
  END IF;
  IF NOT FOUND THEN
    INSERT INTO instrumentos (nemo, mercado, nombre, inscrito) VALUES (v_nemo, v_merc, left(v_desc, 120), false);
    v_inscrito := false;
  END IF;
  IF v_inscrito THEN
    v_sec_txt := nullif(btrim(p_cabecera ->> 'secuencia_evento'), '');
    IF v_sec_txt IS NULL OR v_sec_txt !~ '^[0-9]{1,9}$' OR v_sec_txt::int <= 0 THEN
      RAISE EXCEPTION 'CABECERA_INCOMPLETA:secuencia_evento: la secuencia es un entero mayor que 0' USING ERRCODE = '22023';
    END IF;
    o_secuencia := v_sec_txt::int;
  ELSE
    o_secuencia := nextval('seq_evento_no_inscrito');   -- no inscrito: se ignora la del cliente
  END IF;

  o_ejercicio   := v_ejer::smallint;
  o_mercado     := v_merc;
  o_instrumento := v_nemo;
  o_descripcion := v_desc;
  o_factor_actualizacion := coalesce(v_fact_txt::numeric, 0);

  IF EXISTS (SELECT 1 FROM calificaciones
              WHERE ejercicio = o_ejercicio AND mercado = o_mercado AND instrumento = o_instrumento
                AND fecha_pago = o_fecha_pago AND secuencia_evento = o_secuencia AND corredor_id = o_corredor) THEN
    RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
  END IF;
END $$;

-- ---------- ingresar_por_montos (D23; D24 F-2: misma firma) -------------
CREATE OR REPLACE FUNCTION public.ingresar_por_montos(p_cabecera jsonb, p_montos jsonb)
RETURNS bigint
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = public AS $$
DECLARE
  v record;
  v_id bigint;
BEGIN
  SELECT * INTO v FROM privado.preparar_calificacion(p_cabecera, true);
  PERFORM validar_montos(p_montos);   -- mismos mensajes que calcular_factores

  BEGIN
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, creado_por)
    VALUES (v.o_ejercicio, v.o_mercado, v.o_instrumento, v.o_fecha_pago, v.o_secuencia, v.o_corredor,
            v.o_descripcion, v.o_isfut, v.o_factor_actualizacion, 'MANUAL', auth.uid())
    RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN   -- carrera con otro ingreso idéntico
    RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
  END;

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT v_id, cf.columna, cf.monto, cf.factor FROM calcular_factores(p_montos) cf;
  RETURN v_id;
END $$;

-- ---------- validar_factores (D24 F-4) ---------------------------------
-- Claves 8 a 37 (sin ceros a la izquierda); una clave ausente vale 0. Cada
-- valor es texto o número JSON (como D23 Z-4) entre 0 y 1 con hasta 8
-- decimales. La base NO redondea: 9 decimales son un error del cliente (F-6).
-- La suma usa columnas_sii.en_suma_validacion (8 a 16), no columnas fijas.
-- STABLE y no IMMUTABLE porque lee el catálogo columnas_sii.
CREATE OR REPLACE FUNCTION public.validar_factores(p_factores jsonb) RETURNS void
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = public AS $$
DECLARE
  v_clave text;
  v_valor jsonb;
  v_texto text;
  v_suma  numeric;
BEGIN
  IF p_factores IS NULL OR jsonb_typeof(p_factores) <> 'object' THEN
    RAISE EXCEPTION 'FACTOR_INVALIDO:factores: se espera un objeto {"columna": "factor"}' USING ERRCODE = '22023';
  END IF;
  FOR v_clave, v_valor IN SELECT key, value FROM jsonb_each(p_factores) LOOP
    IF v_clave !~ '^(8|9|[12][0-9]|3[0-7])$' THEN
      RAISE EXCEPTION 'FACTOR_INVALIDO:%: la columna no existe (8 a 37)', left(v_clave, 10) USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(v_valor) NOT IN ('string', 'number') THEN
      RAISE EXCEPTION 'FACTOR_INVALIDO:%: el factor debe ser un número', v_clave USING ERRCODE = '22023';
    END IF;
    v_texto := btrim(v_valor #>> '{}');
    IF v_texto !~ '^(0(\.[0-9]{1,8})?|1(\.0{1,8})?)$' THEN
      RAISE EXCEPTION 'FACTOR_INVALIDO:%: entre 0 y 1, con hasta 8 decimales', v_clave USING ERRCODE = '22023';
    END IF;
  END LOOP;

  IF NOT EXISTS (SELECT 1 FROM jsonb_each_text(p_factores) WHERE btrim(value)::numeric <> 0) THEN
    RAISE EXCEPTION 'FACTORES_EN_CERO: todos los factores están en cero' USING ERRCODE = '22023';
  END IF;

  SELECT coalesce(sum(btrim(f.value)::numeric), 0) INTO v_suma
    FROM jsonb_each_text(p_factores) f
    JOIN columnas_sii c ON c.numero = f.key::smallint
   WHERE c.en_suma_validacion;
  IF v_suma > 1 THEN
    RAISE EXCEPTION 'SUMA_FACTORES_EXCEDE:%: la suma de los factores 8 a 16 supera 1', v_suma::numeric(18,8)
      USING ERRCODE = '22023';
  END IF;
END $$;

-- ---------- ingresar_por_factores (D24 F-3) ------------------------------
-- Origen MANUAL, las 30 filas de factores con monto en null (no hay montos que
-- los respalden). El mercado no necesita calculo_automatico.
CREATE OR REPLACE FUNCTION public.ingresar_por_factores(p_cabecera jsonb, p_factores jsonb)
RETURNS bigint
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = public AS $$
DECLARE
  v record;
  v_id bigint;
BEGIN
  SELECT * INTO v FROM privado.preparar_calificacion(p_cabecera, false);
  PERFORM validar_factores(p_factores);

  BEGIN
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, creado_por)
    VALUES (v.o_ejercicio, v.o_mercado, v.o_instrumento, v.o_fecha_pago, v.o_secuencia, v.o_corredor,
            v.o_descripcion, v.o_isfut, v.o_factor_actualizacion, 'MANUAL', auth.uid())
    RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN   -- carrera con otro ingreso idéntico
    RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
  END;

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT v_id, c.numero, NULL, coalesce(btrim(p_factores #>> ARRAY[c.numero::text])::numeric, 0)::numeric(18,8)
    FROM columnas_sii c
   ORDER BY c.numero;
  RETURN v_id;
END $$;

-- ---------- Permisos (D24 F-2 y F-3) -------------------------------------
REVOKE EXECUTE ON FUNCTION privado.preparar_calificacion(jsonb, boolean),
                           public.ingresar_por_montos(jsonb, jsonb),
                           public.validar_factores(jsonb),
                           public.ingresar_por_factores(jsonb, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION privado.preparar_calificacion(jsonb, boolean),
                          public.ingresar_por_montos(jsonb, jsonb),
                          public.validar_factores(jsonb),
                          public.ingresar_por_factores(jsonb, jsonb) TO authenticated;
