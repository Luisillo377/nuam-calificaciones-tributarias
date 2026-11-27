-- =====================================================================
-- HU-08 · Modificar y eliminar una calificación (D25 E-2 a E-5)
-- T1 (NUAM-55): privado.obtener_ajuste, ajustar_calificacion_oficial redefinida,
--               modificar_por_montos y modificar_por_factores.
-- T2 (NUAM-56): eliminar_calificacion.
--
-- Reglas que no cambian: la matriz RLS, ningún SECURITY DEFINER nuevo, ningún
-- service_role. Todas las funciones son SECURITY INVOKER con search_path=public,
-- así la RLS de calificaciones y factores decide qué ve y qué escribe cada uno.
-- Las modificaciones usan solo UPDATE de las filas que cambian: los triggers
-- existentes registran en la bitácora cada valor anterior y nuevo y actualizan
-- modificado_en (RF-07, RF-10). La eliminación es un DELETE físico (P6).
-- =====================================================================

-- ---------------------------------------------------------------------
-- Campos editables de la cabecera (D23 M-3): una sola regla para el ingreso
-- (preparar_calificacion) y la modificación. Devuelve NULL en un campo que no
-- viene en p_datos. p_exige_descripcion: el ingreso la exige; la modificación,
-- solo si viene.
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
  v_fact_txt text;
BEGIN
  IF p_exige_descripcion OR p_datos ? 'descripcion' THEN
    o_descripcion := nullif(btrim(p_datos ->> 'descripcion'), '');
    IF o_descripcion IS NULL OR length(o_descripcion) > 200 THEN
      RAISE EXCEPTION 'CABECERA_INCOMPLETA:descripcion: indica la descripción (hasta 200 caracteres)' USING ERRCODE = '22023';
    END IF;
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
    v_fact_txt := nullif(btrim(p_datos ->> 'factor_actualizacion'), '');
    IF v_fact_txt IS NOT NULL AND v_fact_txt !~ '^[0-9]{1,10}(\.[0-9]{1,8})?$' THEN
      RAISE EXCEPTION 'CABECERA_INCOMPLETA:factor_actualizacion: número >= 0 con hasta 8 decimales' USING ERRCODE = '22023';
    END IF;
    o_factor_actualizacion := coalesce(v_fact_txt::numeric, 0);
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- preparar_calificacion (HU-06/HU-07): misma firma, mismos códigos y el mismo
-- orden de validación. Solo cambia que descripción, ISFUT y factor de
-- actualización se validan en privado.validar_campos_editables.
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
  v_ejer      text;
  v_nemo      text;
  v_fecha_txt text;
  v_sec_txt   text;
  v_inscrito  boolean;
  v_merc_inst char(2);
  v_campos    record;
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

  -- descripción (obligatoria), ISFUT y factor de actualización, en ese orden
  SELECT * INTO v_campos FROM privado.validar_campos_editables(p_cabecera, true);
  o_descripcion := v_campos.o_descripcion;
  o_isfut := coalesce(v_campos.o_isfut, false);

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
    INSERT INTO instrumentos (nemo, mercado, nombre, inscrito) VALUES (v_nemo, v_merc, left(o_descripcion, 120), false);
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
  o_factor_actualizacion := coalesce(v_campos.o_factor_actualizacion, 0);

  IF EXISTS (SELECT 1 FROM calificaciones
              WHERE ejercicio = o_ejercicio AND mercado = o_mercado AND instrumento = o_instrumento
                AND fecha_pago = o_fecha_pago AND secuencia_evento = o_secuencia AND corredor_id = o_corredor) THEN
    RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- E-4 · Una sola lógica de ajuste. Devuelve el ajuste de la corredora del
-- usuario sobre la oficial p_oficial_id; si no existe, lo crea con la cabecera,
-- los montos y los factores de la oficial (origen MANUAL). Los cambios se le
-- aplican después con UPDATE, en la misma transacción.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.obtener_ajuste(p_oficial_id bigint)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_corredor  integer := mi_corredor();
  v_oficial   calificaciones%ROWTYPE;
  v_ajuste_id bigint;
BEGIN
  IF v_corredor IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ajustar una calificación oficial'
      USING ERRCODE = '42501';
  END IF;

  -- La oficial debe existir y ser visible para el usuario (RLS).
  SELECT * INTO v_oficial FROM calificaciones WHERE id = p_oficial_id AND corredor_id IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'OFICIAL_NO_ENCONTRADA: la calificación % no es una calificación oficial', p_oficial_id
      USING ERRCODE = 'P0002';
  END IF;

  SELECT id INTO v_ajuste_id FROM calificaciones
   WHERE calificacion_oficial_id = p_oficial_id AND corredor_id = v_corredor;
  IF v_ajuste_id IS NOT NULL THEN
    RETURN v_ajuste_id;
  END IF;

  BEGIN
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, calificacion_oficial_id, creado_por)
    VALUES (v_oficial.ejercicio, v_oficial.mercado, v_oficial.instrumento, v_oficial.fecha_pago,
            v_oficial.secuencia_evento, v_corredor, v_oficial.descripcion,
            v_oficial.isfut, v_oficial.factor_actualizacion, 'MANUAL', v_oficial.id, auth.uid())
    RETURNING id INTO v_ajuste_id;
  EXCEPTION WHEN unique_violation THEN
    -- Otra persona de la misma corredora lo creó al mismo tiempo: se usa ese.
    SELECT id INTO v_ajuste_id FROM calificaciones
     WHERE calificacion_oficial_id = p_oficial_id AND corredor_id = v_corredor;
    -- Adenda de D25, H-2: la llave la ocupa una calificación propia que no es ajuste
    IF v_ajuste_id IS NULL THEN
      RAISE EXCEPTION 'CALIFICACION_DUPLICADA: tu corredora ya tiene una calificación propia con la misma llave'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_ajuste_id;
  END;

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT v_ajuste_id, s.numero, f.monto, coalesce(f.factor, 0)
    FROM columnas_sii s
    LEFT JOIN factores f ON f.calificacion_id = v_oficial.id AND f.columna = s.numero;

  RETURN v_ajuste_id;
END $$;

-- ---------------------------------------------------------------------
-- ajustar_calificacion_oficial (HU-02, P4): misma firma, mismos códigos y el
-- mismo resultado. La búsqueda o creación del ajuste pasa a obtener_ajuste.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION ajustar_calificacion_oficial(
  p_oficial_id bigint,
  p_factores jsonb DEFAULT '{}'::jsonb,
  p_descripcion text DEFAULT NULL)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_corredor  integer := mi_corredor();
  v_ajuste_id bigint;
  v_clave     text;
BEGIN
  IF v_corredor IS NULL OR NOT es_analista() THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ajustar una calificación oficial'
      USING ERRCODE = '42501';
  END IF;

  IF p_factores IS NULL OR jsonb_typeof(p_factores) <> 'object' THEN
    RAISE EXCEPTION 'FACTORES_INVALIDOS: se espera un objeto {"columna": factor}' USING ERRCODE = '22023';
  END IF;
  FOR v_clave IN SELECT jsonb_object_keys(p_factores) LOOP
    -- «8», no «08»: así se busca la columna después en p_factores
    IF v_clave !~ '^[1-9][0-9]?$' OR NOT EXISTS (SELECT 1 FROM columnas_sii WHERE numero = v_clave::smallint) THEN
      RAISE EXCEPTION 'COLUMNA_INEXISTENTE: la columna % no existe (8 a 37)', v_clave USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(p_factores -> v_clave) <> 'number' THEN
      RAISE EXCEPTION 'FACTOR_INVALIDO: el factor de la columna % debe ser numérico', v_clave USING ERRCODE = '22023';
    END IF;
  END LOOP;

  v_ajuste_id := privado.obtener_ajuste(p_oficial_id);   -- OFICIAL_NO_ENCONTRADA si no es oficial

  UPDATE factores f
     SET factor = round((p_factores ->> f.columna::text)::numeric, 8)
   WHERE f.calificacion_id = v_ajuste_id
     AND p_factores ? f.columna::text
     AND f.factor IS DISTINCT FROM round((p_factores ->> f.columna::text)::numeric, 8);
  IF p_descripcion IS NOT NULL THEN
    UPDATE calificaciones SET descripcion = left(p_descripcion, 200) WHERE id = v_ajuste_id;
  END IF;

  RETURN v_ajuste_id;
END $$;

-- ---------------------------------------------------------------------
-- E-3 · Lo común de modificar_por_montos y modificar_por_factores: quién,
-- qué campos, la versión y la fila. No escribe nada.
-- o_id es p_id; o_es_oficial dice si hay que obtener el ajuste antes de escribir.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.preparar_modificacion(
  p_id bigint,
  p_cambios jsonb,
  OUT o_id bigint,
  OUT o_es_oficial boolean,
  OUT o_mercado char(2),
  OUT o_descripcion text,
  OUT o_isfut boolean,
  OUT o_factor_actualizacion numeric)
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_clave   text;
  v_version timestamptz;
  v_fila    calificaciones%ROWTYPE;
  v_campos  record;
BEGIN
  IF mi_corredor() IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede modificar calificaciones' USING ERRCODE = '42501';
  END IF;

  IF p_cambios IS NULL OR jsonb_typeof(p_cambios) <> 'object' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:cambios: se espera un objeto con los campos que cambian' USING ERRCODE = '22023';
  END IF;
  -- E-2 · la llave de negocio, la corredora, el origen y el autor no se editan
  FOR v_clave IN SELECT jsonb_object_keys(p_cambios) LOOP
    IF v_clave NOT IN ('descripcion', 'isfut', 'factor_actualizacion', 'version') THEN
      RAISE EXCEPTION 'CAMPO_NO_EDITABLE:%: ese campo no se puede modificar',
        coalesce(nullif(regexp_replace(lower(left(v_clave, 40)), '[^a-z0-9_]', '', 'g'), ''), 'campo')
        USING ERRCODE = '22023';
    END IF;
  END LOOP;

  v_version := privado.leer_version(p_cambios -> 'version');

  SELECT * INTO v_campos FROM privado.validar_campos_editables(p_cambios, false);
  o_descripcion := v_campos.o_descripcion;
  o_isfut := v_campos.o_isfut;
  o_factor_actualizacion := v_campos.o_factor_actualizacion;

  v_fila := privado.leer_fila(p_id, v_version);
  o_id := v_fila.id;
  o_es_oficial := v_fila.corredor_id IS NULL;
  o_mercado := v_fila.mercado;

  -- Adenda de D25, H-1: si la corredora ya tiene el ajuste de esta oficial, la
  -- pantalla quedó atrás (la grilla muestra el ajuste, no la oficial). No se
  -- escribe nada: hay que abrir el ajuste y comparar su propia versión.
  IF o_es_oficial AND EXISTS (SELECT 1 FROM calificaciones
                               WHERE calificacion_oficial_id = p_id AND corredor_id = mi_corredor()) THEN
    RAISE EXCEPTION 'CALIFICACION_DESACTUALIZADA: tu corredora ya tiene un ajuste de la calificación %; ábrelo para modificarlo', p_id
      USING ERRCODE = '22023';
  END IF;
END $$;

-- Adenda de D25, H-1 (carrera): el ajuste que obtiene una modificación de la
-- oficial debe haberse creado en esta misma transacción. Si otra persona de la
-- corredora lo creó entre la lectura y el INSERT, obtener_ajuste devuelve el de
-- ella y no se escribe sobre sus cambios.
CREATE OR REPLACE FUNCTION privado.exigir_ajuste_nuevo(p_ajuste_id bigint, p_oficial_id bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  PERFORM 1 FROM calificaciones WHERE id = p_ajuste_id FOR UPDATE;
  IF (SELECT creado_en FROM calificaciones WHERE id = p_ajuste_id) IS DISTINCT FROM now() THEN
    RAISE EXCEPTION 'CALIFICACION_DESACTUALIZADA: tu corredora ya tiene un ajuste de la calificación %; ábrelo para modificarlo', p_oficial_id
      USING ERRCODE = '22023';
  END IF;
END $$;

-- La versión es el texto exacto de coalesce(modificado_en, creado_en) que leyó la
-- pantalla; se compara como instante (microsegundos), sin depender del formato.
CREATE OR REPLACE FUNCTION privado.leer_version(p_version jsonb)
RETURNS timestamptz
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
  v_txt text;
BEGIN
  IF p_version IS NULL OR jsonb_typeof(p_version) <> 'string' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:version: falta la versión que leyó la pantalla' USING ERRCODE = '22023';
  END IF;
  v_txt := nullif(btrim(p_version #>> '{}'), '');
  IF v_txt IS NULL OR v_txt !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}[T ][0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]{1,6})?([+-][0-9]{2}(:?[0-9]{2})?|Z)$' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:version: la versión no es una fecha válida' USING ERRCODE = '22023';
  END IF;
  BEGIN
    RETURN v_txt::timestamptz;
  EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:version: la versión no es una fecha válida' USING ERRCODE = '22023';
  END;
END $$;

-- La fila que el usuario ve (RLS), bloqueada si es suya, y comparada con la
-- versión. Una oficial no se bloquea (la RLS de UPDATE no la deja al analista):
-- se lee y se compara; el que se bloquea es su ajuste.
CREATE OR REPLACE FUNCTION privado.leer_fila(p_id bigint, p_version timestamptz)
RETURNS calificaciones
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_fila calificaciones%ROWTYPE;
BEGIN
  SELECT * INTO v_fila FROM calificaciones WHERE id = p_id AND corredor_id = mi_corredor() FOR UPDATE;
  IF NOT FOUND THEN
    SELECT * INTO v_fila FROM calificaciones WHERE id = p_id AND corredor_id IS NULL;
  END IF;
  IF NOT FOUND THEN
    -- no existe, o es de otra corredora y la RLS la oculta: la misma respuesta
    RAISE EXCEPTION 'CALIFICACION_NO_ENCONTRADA: la calificación % no existe o no la puedes ver', p_id USING ERRCODE = 'P0002';
  END IF;
  IF coalesce(v_fila.modificado_en, v_fila.creado_en) IS DISTINCT FROM p_version THEN
    RAISE EXCEPTION 'CALIFICACION_DESACTUALIZADA: otra persona cambió la calificación % después de que la abriste', p_id
      USING ERRCODE = '22023';
  END IF;
  RETURN v_fila;
END $$;

-- Aplica descripción, ISFUT y factor de actualización solo si alguno cambia
-- (un UPDATE sin cambios movería modificado_en).
CREATE OR REPLACE FUNCTION privado.actualizar_cabecera(p_id bigint, p_descripcion text, p_isfut boolean, p_factor_actualizacion numeric)
RETURNS void
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  UPDATE calificaciones c
     SET descripcion = coalesce(p_descripcion, c.descripcion),
         isfut = coalesce(p_isfut, c.isfut),
         factor_actualizacion = coalesce(p_factor_actualizacion, c.factor_actualizacion)
   WHERE c.id = p_id
     AND (c.descripcion, c.isfut, c.factor_actualizacion)
         IS DISTINCT FROM (coalesce(p_descripcion, c.descripcion), coalesce(p_isfut, c.isfut),
                           coalesce(p_factor_actualizacion, c.factor_actualizacion));
END $$;

-- ---------------------------------------------------------------------
-- E-3 · Modificar por montos: recalcula en la base y guarda montos y factores.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION modificar_por_montos(p_id bigint, p_cambios jsonb, p_montos jsonb)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v    record;
  v_id bigint;
BEGIN
  SELECT * INTO v FROM privado.preparar_modificacion(p_id, p_cambios);
  IF NOT EXISTS (SELECT 1 FROM mercados WHERE codigo = v.o_mercado AND calculo_automatico) THEN
    RAISE EXCEPTION 'MERCADO_SIN_CALCULO: el mercado % no admite el ingreso por montos', v.o_mercado USING ERRCODE = '22023';
  END IF;
  -- validar_montos + MONTOS_EN_CERO + FACTOR_FUERA_DE_RANGO, antes de escribir nada
  PERFORM count(*) FROM calcular_factores(p_montos);

  v_id := CASE WHEN v.o_es_oficial THEN privado.obtener_ajuste(v.o_id) ELSE v.o_id END;
  IF v.o_es_oficial THEN
    PERFORM privado.exigir_ajuste_nuevo(v_id, v.o_id);
  END IF;

  PERFORM privado.actualizar_cabecera(v_id, v.o_descripcion, v.o_isfut, v.o_factor_actualizacion);
  UPDATE factores f
     SET monto = t.monto, factor = t.factor
    FROM calcular_factores(p_montos) t
   WHERE f.calificacion_id = v_id AND f.columna = t.columna
     AND (f.monto IS DISTINCT FROM t.monto OR f.factor IS DISTINCT FROM t.factor);
  RETURN v_id;
END $$;

-- ---------------------------------------------------------------------
-- E-3 · Modificar por factores: los montos quedan en null (D24 F-3); los
-- factores que no vienen valen 0, como en el ingreso.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION modificar_por_factores(p_id bigint, p_cambios jsonb, p_factores jsonb)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v    record;
  v_id bigint;
BEGIN
  SELECT * INTO v FROM privado.preparar_modificacion(p_id, p_cambios);
  PERFORM validar_factores(p_factores);   -- antes de escribir nada

  v_id := CASE WHEN v.o_es_oficial THEN privado.obtener_ajuste(v.o_id) ELSE v.o_id END;
  IF v.o_es_oficial THEN
    PERFORM privado.exigir_ajuste_nuevo(v_id, v.o_id);
  END IF;

  PERFORM privado.actualizar_cabecera(v_id, v.o_descripcion, v.o_isfut, v.o_factor_actualizacion);
  UPDATE factores f
     SET monto = NULL,
         factor = n.factor
    FROM (SELECT c.numero AS columna,
                 coalesce(btrim(p_factores #>> ARRAY[c.numero::text])::numeric, 0)::numeric(18,8) AS factor
            FROM columnas_sii c) n
   WHERE f.calificacion_id = v_id AND f.columna = n.columna
     AND (f.monto IS NOT NULL OR f.factor IS DISTINCT FROM n.factor);
  RETURN v_id;
END $$;

-- ---------------------------------------------------------------------
-- E-5 · Eliminar: DELETE físico; los factores se borran en cascada y la
-- bitácora guarda la foto (tr_bitacora_delete, P6).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION eliminar_calificacion(p_id bigint, p_version text)
RETURNS void
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_version timestamptz;
BEGIN
  IF mi_corredor() IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede eliminar calificaciones' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM calificaciones WHERE id = p_id) THEN
    RAISE EXCEPTION 'CALIFICACION_NO_ENCONTRADA: la calificación % no existe o no la puedes ver', p_id USING ERRCODE = 'P0002';
  END IF;
  IF EXISTS (SELECT 1 FROM calificaciones WHERE id = p_id AND corredor_id IS NULL) THEN
    RAISE EXCEPTION 'OFICIAL_NO_SE_ELIMINA: las calificaciones oficiales no se eliminan desde la corredora' USING ERRCODE = '42501';
  END IF;
  v_version := privado.leer_version(to_jsonb(p_version));
  PERFORM privado.leer_fila(p_id, v_version);   -- bloquea y compara la versión

  DELETE FROM calificaciones WHERE id = p_id;
END $$;

-- ---------------------------------------------------------------------
-- Permisos: nada para PUBLIC ni anon; EXECUTE para authenticated.
-- ---------------------------------------------------------------------
REVOKE ALL ON FUNCTION
  privado.validar_campos_editables(jsonb, boolean),
  privado.preparar_calificacion(jsonb, boolean),
  privado.obtener_ajuste(bigint),
  privado.preparar_modificacion(bigint, jsonb),
  privado.leer_version(jsonb),
  privado.leer_fila(bigint, timestamptz),
  privado.actualizar_cabecera(bigint, text, boolean, numeric),
  privado.exigir_ajuste_nuevo(bigint, bigint),
  public.ajustar_calificacion_oficial(bigint, jsonb, text),
  public.modificar_por_montos(bigint, jsonb, jsonb),
  public.modificar_por_factores(bigint, jsonb, jsonb),
  public.eliminar_calificacion(bigint, text)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION
  privado.validar_campos_editables(jsonb, boolean),
  privado.preparar_calificacion(jsonb, boolean),
  privado.obtener_ajuste(bigint),
  privado.preparar_modificacion(bigint, jsonb),
  privado.leer_version(jsonb),
  privado.leer_fila(bigint, timestamptz),
  privado.actualizar_cabecera(bigint, text, boolean, numeric),
  privado.exigir_ajuste_nuevo(bigint, bigint),
  public.ajustar_calificacion_oficial(bigint, jsonb, text),
  public.modificar_por_montos(bigint, jsonb, jsonb),
  public.modificar_por_factores(bigint, jsonb, jsonb),
  public.eliminar_calificacion(bigint, text)
TO authenticated;
