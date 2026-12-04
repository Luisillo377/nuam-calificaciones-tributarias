-- =====================================================================
-- HU-14 · NUAM-34 (T1a de NUAM-65, T2 de NUAM-66) · D29 y sus adendas 1 y 2
-- Publicar, corregir y retirar las calificaciones oficiales de la Bolsa.
--
-- Lo que hace (revisado contra la nube el 3-dic con SQL de solo lectura):
--   P-2/P-3 · privado.preparar_calificacion(jsonb, boolean, boolean): la
--            cabecera se sigue validando en UN solo lugar (D24 F-2). Con
--            p_oficial = true exige es_admin() (SOLO_ADMIN), acepta solo
--            instrumentos inscritos (INSTRUMENTO_NO_INSCRITO, sin crearlos),
--            busca el duplicado entre las oficiales y omite C-6 de D28.
--            Con false, el cuerpo es el de 20261203120000, sin cambios.
--          · Z-3 (b) de la adenda 2: la versión de 2 parámetros queda como
--            envoltura de una línea que llama con false. No hay DROP ni
--            DEFAULT, así que ingresar_por_montos e ingresar_por_factores
--            (las únicas que la llaman) y HU07-J5 no cambian.
--          · public.publicar_por_montos y public.publicar_por_factores:
--            INVOKER, graban corredor_id nulo, origen SISTEMA y creado_por =
--            auth.uid(), y devuelven {id, vinculadas}.
--   P-4    · privado.vincular_propias(bigint): la ÚNICA función SECURITY
--            DEFINER nueva (search_path = '', nombres calificados). Vuelve a
--            comprobar es_admin() y que el id sea una oficial, toma la llave de
--            esa fila y vincula, en un solo UPDATE, las filas de corredoras con
--            la llave exacta y sin vínculo. Resuelve Z-2 de D28. Es DEFINER
--            porque la RLS no deja al administrador ver ni escribir filas de
--            corredoras. EXECUTE para authenticated porque la llama una RPC
--            INVOKER (Q-5); el esquema privado no lo expone la API.
--   P-5    · Q-1: preparar_modificacion acepta es_admin(); modificar_por_*
--            escriben en la misma oficial cuando llama el administrador
--            (o_es_oficial AND NOT es_admin()). Las firmas no cambian y la rama
--            del analista (crear o usar su ajuste) queda igual.
--          · Q-2: leer_fila tiene una rama para el administrador que lee la
--            oficial con FOR UPDATE. La del analista no cambia: con FOR UPDATE,
--            la RLS de UPDATE le escondería la oficial.
--   P-6    · Q-3: eliminar_calificacion deja al administrador retirar una
--            oficial. Como no ve los ajustes (RLS), no se consulta: se apoya en
--            la FK calificacion_oficial_id ON DELETE RESTRICT y reconoce SOLO esa
--            restricción por su nombre (GET STACKED DIAGNOSTICS CONSTRAINT_NAME)
--            para responder OFICIAL_CON_AJUSTES. Cualquier otra falla se vuelve
--            a lanzar tal cual. La rama del analista (SOLO_ANALISTA y
--            OFICIAL_NO_SE_ELIMINA) no cambia.
--
-- Quién llama a lo que cambia (pg_proc, 3-dic):
--   · preparar_calificacion(jsonb, boolean): ingresar_por_montos e
--     ingresar_por_factores. Sigue existiendo con la misma firma.
--   · preparar_modificacion: modificar_por_montos y modificar_por_factores.
--   · leer_fila: preparar_modificacion y eliminar_calificacion.
-- Realtime (P-7) no cambia: los avisos por sentencia ya cubren el INSERT, el
-- UPDATE del vínculo y el DELETE.
-- =====================================================================

-- ---------------------------------------------------------------------
-- P-2 y P-3 · La cabecera, en un solo lugar
-- ---------------------------------------------------------------------
CREATE FUNCTION privado.preparar_calificacion(
  p_cabecera jsonb,
  p_exige_calculo boolean,
  p_oficial boolean,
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
  IF p_oficial THEN
    -- D29 P-1 · solo el administrador, con segundo factor (es_admin exige aal2)
    IF NOT coalesce(es_admin(), false) THEN
      RAISE EXCEPTION 'SOLO_ADMIN: solo el administrador de la Bolsa, con segundo factor, puede publicar calificaciones oficiales' USING ERRCODE = '42501';
    END IF;
    o_corredor := NULL;
  ELSE
    -- M-1 · solo el analista, para su corredora (nunca la de la cabecera)
    IF NOT coalesce(es_analista(), false) THEN
      RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ingresar calificaciones' USING ERRCODE = '42501';
    END IF;
    o_corredor := mi_corredor();
  END IF;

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
  IF p_oficial THEN
    -- D29 P-3 · la Bolsa publica solo instrumentos inscritos; inscribir queda fuera de alcance (D23 M-7)
    IF v_merc_inst IS NULL OR NOT coalesce(v_inscrito, false) THEN
      RAISE EXCEPTION 'INSTRUMENTO_NO_INSCRITO: el instrumento % no está inscrito; solo se publican calificaciones de instrumentos inscritos', v_nemo
        USING ERRCODE = '22023';
    END IF;
  ELSIF v_merc_inst IS NULL THEN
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

  IF p_oficial THEN
    -- D29 P-3 · la llave repetida se busca entre las oficiales; C-6 de D28 no aplica
    IF EXISTS (SELECT 1 FROM calificaciones
                WHERE ejercicio = o_ejercicio AND mercado = o_mercado AND instrumento = o_instrumento
                  AND fecha_pago = o_fecha_pago AND secuencia_evento = o_secuencia AND corredor_id IS NULL) THEN
      RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
    END IF;
  ELSE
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
  END IF;
END $$;

REVOKE EXECUTE ON FUNCTION privado.preparar_calificacion(jsonb, boolean, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION privado.preparar_calificacion(jsonb, boolean, boolean) TO authenticated;

-- Z-3 (b) de la adenda 2 · la versión de 2 parámetros es una envoltura: la
-- validación vive solo en la de 3. Misma firma, INVOKER y search_path = public.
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
LANGUAGE sql
SET search_path = public
AS $$
  SELECT * FROM privado.preparar_calificacion(p_cabecera, p_exige_calculo, false)
$$;

REVOKE EXECUTE ON FUNCTION privado.preparar_calificacion(jsonb, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION privado.preparar_calificacion(jsonb, boolean) TO authenticated;

-- ---------------------------------------------------------------------
-- P-4 · Las filas propias con la misma llave quedan como ajuste (Z-2 de D28)
-- ---------------------------------------------------------------------
CREATE FUNCTION privado.vincular_propias(p_oficial bigint)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_oficial public.calificaciones%ROWTYPE;
  v_n       integer;
BEGIN
  IF NOT coalesce(public.es_admin(), false) THEN
    RAISE EXCEPTION 'SOLO_ADMIN: solo el administrador de la Bolsa, con segundo factor, puede publicar calificaciones oficiales' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_oficial FROM public.calificaciones WHERE id = p_oficial AND corredor_id IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'OFICIAL_NO_ENCONTRADA: la calificación % no es una calificación oficial', p_oficial USING ERRCODE = 'P0002';
  END IF;

  -- Solo el vínculo: los datos, el origen y la corredora de cada fila no cambian.
  -- tg_calificacion_update deja el UPDATE en la bitácora y los avisos por
  -- sentencia notifican el tema de cada corredora (P-7).
  UPDATE public.calificaciones c
     SET calificacion_oficial_id = v_oficial.id
   WHERE c.ejercicio = v_oficial.ejercicio
     AND c.mercado = v_oficial.mercado
     AND c.instrumento = v_oficial.instrumento
     AND c.fecha_pago = v_oficial.fecha_pago
     AND c.secuencia_evento = v_oficial.secuencia_evento
     AND c.corredor_id IS NOT NULL
     AND c.calificacion_oficial_id IS NULL;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END $$;

REVOKE EXECUTE ON FUNCTION privado.vincular_propias(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION privado.vincular_propias(bigint) TO authenticated;

-- ---------------------------------------------------------------------
-- P-2 · Publicar por montos y por factores
-- ---------------------------------------------------------------------
CREATE FUNCTION public.publicar_por_montos(p_cabecera jsonb, p_montos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v    record;
  v_id bigint;
BEGIN
  SELECT * INTO v FROM privado.preparar_calificacion(p_cabecera, true, true);
  PERFORM validar_montos(p_montos);   -- mismos mensajes que calcular_factores

  BEGIN
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, creado_por)
    VALUES (v.o_ejercicio, v.o_mercado, v.o_instrumento, v.o_fecha_pago, v.o_secuencia, NULL,
            v.o_descripcion, v.o_isfut, v.o_factor_actualizacion, 'SISTEMA', auth.uid())
    RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN   -- carrera con otra publicación idéntica
    RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
  END;

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT v_id, cf.columna, cf.monto, cf.factor FROM calcular_factores(p_montos) cf;
  RETURN jsonb_build_object('id', v_id, 'vinculadas', privado.vincular_propias(v_id));
END $$;

CREATE FUNCTION public.publicar_por_factores(p_cabecera jsonb, p_factores jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v    record;
  v_id bigint;
BEGIN
  SELECT * INTO v FROM privado.preparar_calificacion(p_cabecera, false, true);
  PERFORM validar_factores(p_factores);

  BEGIN
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, creado_por)
    VALUES (v.o_ejercicio, v.o_mercado, v.o_instrumento, v.o_fecha_pago, v.o_secuencia, NULL,
            v.o_descripcion, v.o_isfut, v.o_factor_actualizacion, 'SISTEMA', auth.uid())
    RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN   -- carrera con otra publicación idéntica
    RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
  END;

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT v_id, c.numero, NULL, coalesce(btrim(p_factores #>> ARRAY[c.numero::text])::numeric, 0)::numeric(18,8)
    FROM columnas_sii c
   ORDER BY c.numero;
  RETURN jsonb_build_object('id', v_id, 'vinculadas', privado.vincular_propias(v_id));
END $$;

REVOKE EXECUTE ON FUNCTION public.publicar_por_montos(jsonb, jsonb) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.publicar_por_factores(jsonb, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.publicar_por_montos(jsonb, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.publicar_por_factores(jsonb, jsonb) TO authenticated;

-- ---------------------------------------------------------------------
-- Q-2 · leer_fila: el administrador lee la oficial con bloqueo
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.leer_fila(p_id bigint, p_version timestamptz)
RETURNS calificaciones
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_fila calificaciones%ROWTYPE;
BEGIN
  IF coalesce(es_admin(), false) THEN
    -- D29 P-5 y P-6 · el administrador corrige o retira la oficial: se bloquea
    -- para que dos correcciones no se pisen. La RLS solo le muestra oficiales.
    SELECT * INTO v_fila FROM calificaciones WHERE id = p_id AND corredor_id IS NULL FOR UPDATE;
  ELSE
    SELECT * INTO v_fila FROM calificaciones WHERE id = p_id AND corredor_id = mi_corredor() FOR UPDATE;
    IF NOT FOUND THEN
      SELECT * INTO v_fila FROM calificaciones WHERE id = p_id AND corredor_id IS NULL;
    END IF;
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

-- ---------------------------------------------------------------------
-- Q-1 · preparar_modificacion acepta al administrador (solo cambia el rol)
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
  -- D29 P-5 · el administrador corrige oficiales; el analista, lo de su corredora
  IF NOT (coalesce(es_admin(), false) OR (mi_corredor() IS NOT NULL AND coalesce(es_analista(), false))) THEN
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
  -- (Para el administrador mi_corredor() es nulo y esto no aplica.)
  IF o_es_oficial AND EXISTS (SELECT 1 FROM calificaciones
                               WHERE calificacion_oficial_id = p_id AND corredor_id = mi_corredor()) THEN
    RAISE EXCEPTION 'CALIFICACION_DESACTUALIZADA: tu corredora ya tiene un ajuste de la calificación %; ábrelo para modificarlo', p_id
      USING ERRCODE = '22023';
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- Q-1 · modificar_por_*: el administrador escribe en la misma oficial
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.modificar_por_montos(p_id bigint, p_cambios jsonb, p_montos jsonb)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v       record;
  v_id    bigint;
  v_ajuste boolean;
BEGIN
  SELECT * INTO v FROM privado.preparar_modificacion(p_id, p_cambios);
  IF NOT EXISTS (SELECT 1 FROM mercados WHERE codigo = v.o_mercado AND calculo_automatico) THEN
    RAISE EXCEPTION 'MERCADO_SIN_CALCULO: el mercado % no admite el ingreso por montos', v.o_mercado USING ERRCODE = '22023';
  END IF;
  -- validar_montos + MONTOS_EN_CERO + FACTOR_FUERA_DE_RANGO, antes de escribir nada
  PERFORM count(*) FROM calcular_factores(p_montos);

  -- D25: el analista que modifica una oficial escribe en su ajuste.
  -- D29 P-5: el administrador corrige la oficial misma; los ajustes no se tocan.
  v_ajuste := v.o_es_oficial AND NOT coalesce(es_admin(), false);
  v_id := CASE WHEN v_ajuste THEN privado.obtener_ajuste(v.o_id) ELSE v.o_id END;
  IF v_ajuste THEN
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

CREATE OR REPLACE FUNCTION public.modificar_por_factores(p_id bigint, p_cambios jsonb, p_factores jsonb)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v       record;
  v_id    bigint;
  v_ajuste boolean;
BEGIN
  SELECT * INTO v FROM privado.preparar_modificacion(p_id, p_cambios);
  PERFORM validar_factores(p_factores);   -- antes de escribir nada

  -- D25: el analista que modifica una oficial escribe en su ajuste.
  -- D29 P-5: el administrador corrige la oficial misma; los ajustes no se tocan.
  v_ajuste := v.o_es_oficial AND NOT coalesce(es_admin(), false);
  v_id := CASE WHEN v_ajuste THEN privado.obtener_ajuste(v.o_id) ELSE v.o_id END;
  IF v_ajuste THEN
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
-- Q-3 · eliminar_calificacion: el administrador retira una oficial
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.eliminar_calificacion(p_id bigint, p_version text)
RETURNS void
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_version     timestamptz;
  v_admin       boolean := coalesce(es_admin(), false);
  v_restriccion text;
BEGIN
  IF NOT v_admin AND (mi_corredor() IS NULL OR NOT coalesce(es_analista(), false)) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede eliminar calificaciones' USING ERRCODE = '42501';
  END IF;
  -- Para el administrador la RLS solo muestra oficiales: una fila de corredora
  -- responde lo mismo que una que no existe (adenda 1 de D29, prueba h).
  IF NOT EXISTS (SELECT 1 FROM calificaciones WHERE id = p_id) THEN
    RAISE EXCEPTION 'CALIFICACION_NO_ENCONTRADA: la calificación % no existe o no la puedes ver', p_id USING ERRCODE = 'P0002';
  END IF;
  IF NOT v_admin AND EXISTS (SELECT 1 FROM calificaciones WHERE id = p_id AND corredor_id IS NULL) THEN
    RAISE EXCEPTION 'OFICIAL_NO_SE_ELIMINA: las calificaciones oficiales no se eliminan desde la corredora' USING ERRCODE = '42501';
  END IF;
  v_version := privado.leer_version(to_jsonb(p_version));
  PERFORM privado.leer_fila(p_id, v_version);   -- bloquea y compara la versión

  IF NOT v_admin THEN
    DELETE FROM calificaciones WHERE id = p_id;
    RETURN;
  END IF;

  -- D29 P-6 · retirar solo si ninguna corredora la ajustó. El administrador no
  -- ve los ajustes (RLS), así que decide la FK ON DELETE RESTRICT, que es
  -- atómica frente a un ajuste creado al mismo tiempo. Se reconoce por el NOMBRE
  -- de la restricción, nunca por el texto; cualquier otra falla sigue tal cual.
  -- El registro de la bitácora (BEFORE DELETE) se revierte con el subbloque.
  BEGIN
    DELETE FROM calificaciones WHERE id = p_id;
  EXCEPTION WHEN foreign_key_violation THEN
    GET STACKED DIAGNOSTICS v_restriccion = CONSTRAINT_NAME;
    IF v_restriccion = 'calificaciones_calificacion_oficial_id_fkey' THEN
      RAISE EXCEPTION 'OFICIAL_CON_AJUSTES: No se puede retirar: hay corredoras que la ajustaron.' USING ERRCODE = '23503';
    END IF;
    RAISE;
  END;
END $$;

-- Permisos de las funciones redefinidas: CREATE OR REPLACE los conserva; se
-- repiten para que la migración sea explícita.
REVOKE EXECUTE ON FUNCTION privado.leer_fila(bigint, timestamptz) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION privado.preparar_modificacion(bigint, jsonb) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.modificar_por_montos(bigint, jsonb, jsonb) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.modificar_por_factores(bigint, jsonb, jsonb) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.eliminar_calificacion(bigint, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION privado.leer_fila(bigint, timestamptz) TO authenticated;
GRANT EXECUTE ON FUNCTION privado.preparar_modificacion(bigint, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.modificar_por_montos(bigint, jsonb, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.modificar_por_factores(bigint, jsonb, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.eliminar_calificacion(bigint, text) TO authenticated;
