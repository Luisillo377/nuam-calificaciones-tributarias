-- =====================================================================
-- HU-06 · RF-04 y RF-05 «Ingresar por montos y calcular factores» (D23)
--
-- Endurece el ingreso por montos con la MISMA firma y SECURITY INVOKER:
-- la RLS (calif_insert, fact_write, instr_insert) sigue decidiendo quién
-- escribe qué. La matriz RLS no cambia.
--
--  · validar_montos(jsonb)      nueva, auxiliar (D23 M-3)
--  · calcular_factores(jsonb)   valida antes de calcular (mismos mensajes
--                               MONTO_NEGATIVO y MONTOS_EN_CERO)
--  · ingresar_por_montos(...)   solo el analista (M-1), cabecera validada
--                               campo por campo (M-3), secuencia de RF-04 (M-4)
--
-- Cada rechazo empieza con un código estable que la app traduce a un
-- mensaje humano: CODIGO[:campo]: texto. Ningún error de entrada llega al
-- cliente como 22P02, 23502 o 23505.
-- =====================================================================

-- ---------- validar_montos (D23 M-3) ---------------------------------
-- Claves 8 a 37 (sin ceros a la izquierda). Valores: texto decimal (o
-- número JSON, que jsonb guarda exacto) >= 0, hasta 8 decimales y dentro de
-- NUMERIC(18,8): 10 dígitos enteros como máximo. Una clave ausente vale 0.
CREATE OR REPLACE FUNCTION public.validar_montos(p_montos jsonb) RETURNS void
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path = public AS $$
DECLARE
  v_clave text;
  v_valor jsonb;
  v_texto text;
BEGIN
  IF p_montos IS NULL OR jsonb_typeof(p_montos) <> 'object' THEN
    RAISE EXCEPTION 'MONTO_INVALIDO:montos: se espera un objeto {"columna": "monto"}' USING ERRCODE = '22023';
  END IF;
  FOR v_clave, v_valor IN SELECT key, value FROM jsonb_each(p_montos) LOOP
    IF v_clave !~ '^(8|9|[12][0-9]|3[0-7])$' THEN
      RAISE EXCEPTION 'MONTO_INVALIDO:%: la columna no existe (8 a 37)', left(v_clave, 10) USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(v_valor) NOT IN ('string', 'number') THEN
      RAISE EXCEPTION 'MONTO_INVALIDO:%: el monto debe ser un número', v_clave USING ERRCODE = '22023';
    END IF;
    v_texto := btrim(v_valor #>> '{}');
    IF v_texto ~ '^-[0-9]+(\.[0-9]+)?$' AND v_texto !~ '^-0+(\.0+)?$' THEN
      RAISE EXCEPTION 'MONTO_NEGATIVO: los montos no pueden ser negativos (columna %)', v_clave USING ERRCODE = '22003';
    END IF;
    IF v_texto !~ '^-?[0-9]{1,10}(\.[0-9]{1,8})?$' THEN
      RAISE EXCEPTION 'MONTO_INVALIDO:%: hasta 10 dígitos enteros y 8 decimales, sin signo', v_clave USING ERRCODE = '22023';
    END IF;
  END LOOP;
END $$;

-- ---------- calcular_factores (RF-05, RNF-02) --------------------------
-- Factor i = Monto i / (Monto 8 + ... + Monto 19), redondeado a 8 decimales.
CREATE OR REPLACE FUNCTION public.calcular_factores(p_montos jsonb)
RETURNS TABLE (columna smallint, monto numeric(18,8), factor numeric(18,8))
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = public AS $$
DECLARE
  v_total numeric;
  v_col   int;
BEGIN
  PERFORM validar_montos(p_montos);
  SELECT coalesce(sum((value #>> '{}')::numeric), 0) INTO v_total
    FROM jsonb_each(p_montos) WHERE key::int BETWEEN 8 AND 19;
  IF v_total = 0 THEN
    RAISE EXCEPTION 'MONTOS_EN_CERO: los montos de las columnas 8 a 19 suman cero; no se pueden calcular los factores'
      USING ERRCODE = '22012';
  END IF;
  -- Un crédito (columnas 20 a 37) mayor que la suma de 8 a 19 daría un factor > 1, que la
  -- tabla rechaza (CHECK factor BETWEEN 0 AND 1). Se avisa con su columna, no con un 23514.
  SELECT min(key::int) INTO v_col
    FROM jsonb_each(p_montos)
   WHERE round((value #>> '{}')::numeric / v_total, 8) > 1;
  IF v_col IS NOT NULL THEN
    RAISE EXCEPTION 'FACTOR_FUERA_DE_RANGO:%: el monto supera la suma de las columnas 8 a 19 (factor mayor que 1)', v_col
      USING ERRCODE = '22023';
  END IF;
  RETURN QUERY
    SELECT c.numero,
           coalesce((p_montos #>> ARRAY[c.numero::text])::numeric, 0)::numeric(18,8),
           round(coalesce((p_montos #>> ARRAY[c.numero::text])::numeric, 0) / v_total, 8)::numeric(18,8)
      FROM columnas_sii c
     ORDER BY c.numero;
END $$;

-- ---------- ingresar_por_montos (RF-04, RF-05; D23 M-1, M-3, M-4) ------
CREATE OR REPLACE FUNCTION public.ingresar_por_montos(p_cabecera jsonb, p_montos jsonb)
RETURNS bigint
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = public AS $$
DECLARE
  v_uid       uuid := auth.uid();
  v_corredor  integer;
  v_merc      text;
  v_ejer      text;
  v_nemo      text;
  v_fecha_txt text;
  v_fecha     date;
  v_desc      text;
  v_isfut     boolean := false;
  v_fact_txt  text;
  v_sec_txt   text;
  v_sec       integer;
  v_inscrito  boolean;
  v_merc_inst char(2);
  v_id        bigint;
BEGIN
  -- M-1 · solo el analista, para su corredora (nunca la de la cabecera)
  IF NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ingresar calificaciones' USING ERRCODE = '42501';
  END IF;
  v_corredor := mi_corredor();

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
    v_fecha := make_date(substr(v_fecha_txt, 7, 4)::int, substr(v_fecha_txt, 4, 2)::int, substr(v_fecha_txt, 1, 2)::int);
  EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:fecha_pago: la fecha de pago no existe' USING ERRCODE = '22023';
  END;

  v_desc := nullif(btrim(p_cabecera ->> 'descripcion'), '');
  IF v_desc IS NULL OR length(v_desc) > 200 THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:descripcion: indica la descripción (hasta 200 caracteres)' USING ERRCODE = '22023';
  END IF;

  IF p_cabecera ? 'isfut' AND jsonb_typeof(p_cabecera -> 'isfut') <> 'null' THEN
    IF jsonb_typeof(p_cabecera -> 'isfut') <> 'boolean' THEN
      RAISE EXCEPTION 'CABECERA_INCOMPLETA:isfut: ISFUT es sí o no' USING ERRCODE = '22023';
    END IF;
    v_isfut := (p_cabecera ->> 'isfut')::boolean;
  END IF;

  v_fact_txt := nullif(btrim(p_cabecera ->> 'factor_actualizacion'), '');
  IF v_fact_txt IS NOT NULL AND v_fact_txt !~ '^[0-9]{1,10}(\.[0-9]{1,8})?$' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:factor_actualizacion: número >= 0 con hasta 8 decimales' USING ERRCODE = '22023';
  END IF;

  -- M-3 · el mercado debe existir y calcular por montos
  IF NOT EXISTS (SELECT 1 FROM mercados WHERE codigo = v_merc AND calculo_automatico) THEN
    RAISE EXCEPTION 'MERCADO_SIN_CALCULO: el mercado % no admite el ingreso por montos', v_merc USING ERRCODE = '22023';
  END IF;

  -- Montos antes de escribir nada (mismos mensajes que calcular_factores)
  PERFORM validar_montos(p_montos);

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
    v_sec := v_sec_txt::int;
  ELSE
    v_sec := nextval('seq_evento_no_inscrito');   -- no inscrito: se ignora la del cliente
  END IF;

  IF EXISTS (SELECT 1 FROM calificaciones
              WHERE ejercicio = v_ejer::smallint AND mercado = v_merc AND instrumento = v_nemo
                AND fecha_pago = v_fecha AND secuencia_evento = v_sec AND corredor_id = v_corredor) THEN
    RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
  END IF;

  BEGIN
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, creado_por)
    VALUES (v_ejer::smallint, v_merc, v_nemo, v_fecha, v_sec, v_corredor,
            v_desc, v_isfut, coalesce(v_fact_txt::numeric, 0), 'MANUAL', v_uid)
    RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN   -- carrera con otro ingreso idéntico
    RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
  END;

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT v_id, cf.columna, cf.monto, cf.factor FROM calcular_factores(p_montos) cf;
  RETURN v_id;
END $$;

REVOKE EXECUTE ON FUNCTION public.validar_montos(jsonb), public.calcular_factores(jsonb),
                           public.ingresar_por_montos(jsonb, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.validar_montos(jsonb), public.calcular_factores(jsonb),
                          public.ingresar_por_montos(jsonb, jsonb) TO authenticated;
