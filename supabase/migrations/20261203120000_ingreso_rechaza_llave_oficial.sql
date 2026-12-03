-- =====================================================================
-- HU-10 · NUAM-68 · D28 C-6: el ingreso manual rechaza la llave de una oficial
--
-- Hallazgo (D28): preparar_calificacion solo buscaba la llave repetida en la
-- propia corredora. Una fila manual con la misma llave que una oficial se
-- grababa sin vínculo y la grilla mostraba las dos (rompe RF-09).
--
-- Cambio: después del IF EXISTS del duplicado propio, que no cambia, se busca
-- una oficial (corredor_id IS NULL) con la misma llave y se rechaza con
-- CALIFICACION_OFICIAL_EXISTE (SQLSTATE 22023). El resto del cuerpo es el de
-- 20261201120000_carga_factores_csv.sql, sin cambios (verificado contra la nube
-- el 3-dic: el cuerpo desplegado es idéntico al de esa migración).
--
-- Misma firma, SECURITY INVOKER y search_path = public. La RLS calif_select
-- deja al analista ver las oficiales, así que la búsqueda funciona en INVOKER.
--
-- Quién llama a privado.preparar_calificacion (pg_proc y migraciones, 3-dic):
--   · public.ingresar_por_montos(jsonb, jsonb)    (HU-06; INVOKER)
--   · public.ingresar_por_factores(jsonb, jsonb)  (HU-07; INVOKER)
-- Ninguna otra. La carga por CSV y las funciones de modificar no la usan, así
-- que no cambian. Los tipos generados no cambian (firma igual).
-- =====================================================================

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

  -- D28 C-6 · tampoco la llave de una oficial: se ajusta con Modificar (D25)
  IF EXISTS (SELECT 1 FROM calificaciones
              WHERE ejercicio = o_ejercicio AND mercado = o_mercado AND instrumento = o_instrumento
                AND fecha_pago = o_fecha_pago AND secuencia_evento = o_secuencia AND corredor_id IS NULL) THEN
    RAISE EXCEPTION 'CALIFICACION_OFICIAL_EXISTE: Ya existe una calificación oficial de la Bolsa con ese ejercicio, instrumento, fecha de pago y secuencia. Para ajustarla, selecciónala en la grilla y usa Modificar.' USING ERRCODE = '22023';
  END IF;
END $$;

-- Permisos sin cambios (D24 F-2). CREATE OR REPLACE los conserva; se repiten
-- para que la migración sea explícita.
REVOKE EXECUTE ON FUNCTION privado.preparar_calificacion(jsonb, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION privado.preparar_calificacion(jsonb, boolean) TO authenticated;
