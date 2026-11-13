-- Origen: docs/02_diseno/sql/02_logica.sql (EV2). Copia fiel.
-- =====================================================================
-- 02 · Lógica en la base: cálculo, validación, ingreso, bitácora y vista
-- =====================================================================

-- ---------- Cálculo de factores (RF-05, RNF-02) ------------------------
-- Factor i = Monto i / (Monto 8 + ... + Monto 19), redondeado a 8 decimales.
CREATE OR REPLACE FUNCTION calcular_factores(p_montos jsonb)
RETURNS TABLE (columna smallint, monto numeric(18,8), factor numeric(18,8))
LANGUAGE plpgsql STABLE AS $$
DECLARE
  v_total numeric;
BEGIN
  IF EXISTS (SELECT 1 FROM jsonb_each_text(p_montos) WHERE value::numeric < 0) THEN
    RAISE EXCEPTION 'MONTO_NEGATIVO: los montos no pueden ser negativos' USING ERRCODE = '22003';
  END IF;
  SELECT coalesce(sum(value::numeric), 0) INTO v_total
    FROM jsonb_each_text(p_montos) WHERE key::int BETWEEN 8 AND 19;
  IF v_total = 0 THEN
    RAISE EXCEPTION 'MONTOS_EN_CERO: los montos de las columnas 8 a 19 suman cero; no se pueden calcular los factores'
      USING ERRCODE = '22012';
  END IF;
  RETURN QUERY
    SELECT c.numero,
           coalesce((p_montos ->> c.numero::text)::numeric, 0)::numeric(18,8),
           round(coalesce((p_montos ->> c.numero::text)::numeric, 0) / v_total, 8)::numeric(18,8)
      FROM columnas_sii c
     ORDER BY c.numero;
END $$;

-- ---------- Validación: suma de factores 8 a 16 <= 1 (RF-06) -----------
-- Trigger de restricción DIFERIDO: se evalúa al confirmar la transacción,
-- cuando ya están grabados los 30 factores de la calificación.
-- SECURITY DEFINER: la suma debe ver todos los factores de la calificación, sin el filtro de RLS
-- (además evita evaluar las políticas por cada fila; ver prueba de rendimiento R2).
CREATE OR REPLACE FUNCTION tg_validar_suma_factores() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_suma numeric;
BEGIN
  SELECT coalesce(sum(f.factor), 0) INTO v_suma
    FROM factores f JOIN columnas_sii c ON c.numero = f.columna AND c.en_suma_validacion
   WHERE f.calificacion_id = NEW.calificacion_id;
  IF v_suma > 1 THEN
    RAISE EXCEPTION 'SUMA_FACTORES: la suma de los factores 8 al 16 es % y no puede superar 1',
      replace(v_suma::numeric(18,8)::text, '.', ',') USING ERRCODE = '23514';
  END IF;
  RETURN NULL;
END $$;

CREATE CONSTRAINT TRIGGER ct_validar_suma_factores
  AFTER INSERT OR UPDATE ON factores
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW WHEN (NEW.columna BETWEEN 8 AND 16)   -- solo las columnas que entran en la suma (columnas_sii.en_suma_validacion)
  EXECUTE FUNCTION tg_validar_suma_factores();

-- ---------- Ingreso por montos (HU-06, RF-04, RF-05) --------------------
CREATE SEQUENCE seq_evento_no_inscrito START 100000809;   -- secuencia > 10.000 para instrumentos no inscritos

CREATE OR REPLACE FUNCTION ingresar_por_montos(p_cabecera jsonb, p_montos jsonb)
RETURNS bigint
LANGUAGE plpgsql SECURITY INVOKER AS $$
DECLARE
  v_uid      uuid := auth.uid();
  v_corredor integer;
  v_nemo     varchar(20) := upper(p_cabecera ->> 'instrumento');
  v_merc     char(2)     := p_cabecera ->> 'mercado';
  v_sec      integer     := (p_cabecera ->> 'secuencia_evento')::integer;
  v_id       bigint;
BEGIN
  SELECT corredor_id INTO v_corredor FROM usuarios WHERE id = v_uid AND activo;
  IF NOT EXISTS (SELECT 1 FROM instrumentos WHERE nemo = v_nemo) THEN
    INSERT INTO instrumentos (nemo, mercado, nombre, inscrito) VALUES (v_nemo, v_merc, p_cabecera ->> 'descripcion', false);
    v_sec := nextval('seq_evento_no_inscrito');
  END IF;
  INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                              descripcion, isfut, factor_actualizacion, origen, creado_por)
  VALUES ((p_cabecera ->> 'ejercicio')::smallint, v_merc, v_nemo, to_date(p_cabecera ->> 'fecha_pago', 'DD-MM-YYYY'),
          v_sec, v_corredor, p_cabecera ->> 'descripcion', coalesce((p_cabecera ->> 'isfut')::boolean, false),
          coalesce((p_cabecera ->> 'factor_actualizacion')::numeric, 0), 'MANUAL', v_uid)
  RETURNING id INTO v_id;
  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT v_id, cf.columna, cf.monto, cf.factor FROM calcular_factores(p_montos) cf;
  RETURN v_id;
END $$;

-- ---------- Bitácora por triggers (RF-17, RNF-05) ----------------------
CREATE OR REPLACE FUNCTION fn_foto_calificacion(p_id bigint) RETURNS jsonb
LANGUAGE sql STABLE AS $$
  SELECT to_jsonb(c) - 'creado_en' - 'modificado_en'
         || jsonb_build_object('factores',
              (SELECT coalesce(jsonb_object_agg(f.columna, f.factor ORDER BY f.columna) FILTER (WHERE f.factor <> 0), '{}'::jsonb)
                 FROM factores f WHERE f.calificacion_id = c.id))
    FROM calificaciones c WHERE c.id = p_id
$$;

CREATE OR REPLACE FUNCTION tg_bitacora_insert() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  INSERT INTO bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
  VALUES (auth.uid(), NEW.corredor_id, 'INSERT', NEW.origen, NEW.id, NULL, fn_foto_calificacion(NEW.id));
  RETURN NULL;
END $$;
-- diferido: al confirmar, los factores ya existen y quedan en la foto
CREATE CONSTRAINT TRIGGER ct_bitacora_insert AFTER INSERT ON calificaciones
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION tg_bitacora_insert();

CREATE OR REPLACE FUNCTION tg_bitacora_delete() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  INSERT INTO bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
  VALUES (auth.uid(), OLD.corredor_id, 'DELETE', OLD.origen, OLD.id, fn_foto_calificacion(OLD.id), NULL);
  RETURN OLD;
END $$;
-- BEFORE: la foto se toma antes de que ON DELETE CASCADE borre los factores
CREATE TRIGGER tr_bitacora_delete BEFORE DELETE ON calificaciones
  FOR EACH ROW EXECUTE FUNCTION tg_bitacora_delete();

CREATE OR REPLACE FUNCTION tg_calificacion_update() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_ant jsonb; v_nue jsonb;
BEGIN
  NEW.modificado_en := now();
  SELECT jsonb_object_agg(o.key, o.value), jsonb_object_agg(o.key, n.value) INTO v_ant, v_nue
    FROM jsonb_each(to_jsonb(OLD) - 'modificado_en') o
    JOIN jsonb_each(to_jsonb(NEW) - 'modificado_en') n USING (key)
   WHERE o.value IS DISTINCT FROM n.value;
  IF v_ant IS NOT NULL THEN
    INSERT INTO bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
    VALUES (auth.uid(), NEW.corredor_id, 'UPDATE', NEW.origen, NEW.id, v_ant, v_nue);
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER tr_calificacion_update BEFORE UPDATE ON calificaciones
  FOR EACH ROW EXECUTE FUNCTION tg_calificacion_update();

CREATE OR REPLACE FUNCTION tg_bitacora_factor_update() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_c calificaciones%ROWTYPE;
BEGIN
  IF OLD.factor IS DISTINCT FROM NEW.factor OR OLD.monto IS DISTINCT FROM NEW.monto THEN
    SELECT * INTO v_c FROM calificaciones WHERE id = NEW.calificacion_id;
    INSERT INTO bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
    VALUES (auth.uid(), v_c.corredor_id, 'UPDATE', v_c.origen, NEW.calificacion_id,
            jsonb_build_object('columna', OLD.columna, 'monto', OLD.monto, 'factor', OLD.factor),
            jsonb_build_object('columna', NEW.columna, 'monto', NEW.monto, 'factor', NEW.factor));
    UPDATE calificaciones SET modificado_en = now() WHERE id = NEW.calificacion_id;  -- RF-07
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER tr_bitacora_factor_update AFTER UPDATE ON factores
  FOR EACH ROW EXECUTE FUNCTION tg_bitacora_factor_update();

-- Inalterabilidad: nadie, ni siquiera el dueño de la tabla, modifica o borra la bitácora
CREATE OR REPLACE FUNCTION tg_bitacora_inalterable() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'BITACORA_INALTERABLE: la bitácora es de solo inserción (RNF-05)' USING ERRCODE = '42501';
END $$;
CREATE TRIGGER tr_bitacora_inalterable BEFORE UPDATE OR DELETE ON bitacora
  FOR EACH ROW EXECUTE FUNCTION tg_bitacora_inalterable();
REVOKE UPDATE, DELETE, TRUNCATE ON bitacora FROM PUBLIC, anon, authenticated;

-- ---------- Vista de la grilla (HU-05): una fila por calificación -------
CREATE OR REPLACE VIEW v_grilla_calificaciones WITH (security_invoker = true) AS
SELECT c.id, c.ejercicio, c.mercado, c.instrumento, to_char(c.fecha_pago, 'DD-MM-YYYY') AS fecha_pago,
       c.descripcion, c.secuencia_evento, c.origen, c.isfut, c.factor_actualizacion, c.corredor_id,
       max(f.factor) FILTER (WHERE f.columna = 8) AS f08,
       max(f.factor) FILTER (WHERE f.columna = 9) AS f09,
       max(f.factor) FILTER (WHERE f.columna = 10) AS f10,
       max(f.factor) FILTER (WHERE f.columna = 11) AS f11,
       max(f.factor) FILTER (WHERE f.columna = 12) AS f12,
       max(f.factor) FILTER (WHERE f.columna = 13) AS f13,
       max(f.factor) FILTER (WHERE f.columna = 14) AS f14,
       max(f.factor) FILTER (WHERE f.columna = 15) AS f15,
       max(f.factor) FILTER (WHERE f.columna = 16) AS f16,
       max(f.factor) FILTER (WHERE f.columna = 17) AS f17,
       max(f.factor) FILTER (WHERE f.columna = 18) AS f18,
       max(f.factor) FILTER (WHERE f.columna = 19) AS f19,
       max(f.factor) FILTER (WHERE f.columna = 20) AS f20,
       max(f.factor) FILTER (WHERE f.columna = 21) AS f21,
       max(f.factor) FILTER (WHERE f.columna = 22) AS f22,
       max(f.factor) FILTER (WHERE f.columna = 23) AS f23,
       max(f.factor) FILTER (WHERE f.columna = 24) AS f24,
       max(f.factor) FILTER (WHERE f.columna = 25) AS f25,
       max(f.factor) FILTER (WHERE f.columna = 26) AS f26,
       max(f.factor) FILTER (WHERE f.columna = 27) AS f27,
       max(f.factor) FILTER (WHERE f.columna = 28) AS f28,
       max(f.factor) FILTER (WHERE f.columna = 29) AS f29,
       max(f.factor) FILTER (WHERE f.columna = 30) AS f30,
       max(f.factor) FILTER (WHERE f.columna = 31) AS f31,
       max(f.factor) FILTER (WHERE f.columna = 32) AS f32,
       max(f.factor) FILTER (WHERE f.columna = 33) AS f33,
       max(f.factor) FILTER (WHERE f.columna = 34) AS f34,
       max(f.factor) FILTER (WHERE f.columna = 35) AS f35,
       max(f.factor) FILTER (WHERE f.columna = 36) AS f36,
       max(f.factor) FILTER (WHERE f.columna = 37) AS f37
  FROM calificaciones c
  LEFT JOIN factores f ON f.calificacion_id = c.id
 GROUP BY c.id;
