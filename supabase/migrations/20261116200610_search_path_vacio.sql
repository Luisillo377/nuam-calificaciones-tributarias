-- =====================================================================
-- E1-R1 · Revisión de pares de la E1 (Matías Soto, 16-nov) · NUAM-21
--
-- Las 11 funciones SECURITY DEFINER de public que aún fijaban
-- search_path = public pasan a search_path = '' (la misma regla que ya
-- siguen sesion_vigente, registrar_actividad y las funciones de HU-04).
-- Con search_path vacío, un objeto sin esquema solo se busca en pg_catalog,
-- así que cada tabla, tipo y función propia va calificada con su esquema.
--
-- Sin cambio de comportamiento: misma firma, mismo tipo de retorno, misma
-- volatilidad y mismos cuerpos. CREATE OR REPLACE conserva el dueño, los
-- GRANT/REVOKE, los comentarios y los triggers y políticas que las usan.
-- No se editan las migraciones anteriores.
--
-- Prueba de regresión: Z1 en supabase/pruebas/pruebas_nube.sql.
-- =====================================================================

-- ---------- Funciones de rol (20261113203003_seguridad_rls.sql y
-- ---------- 20261113212917_sesion_vigente.sql) -----------------------
CREATE OR REPLACE FUNCTION public.mi_corredor() RETURNS integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT corredor_id FROM public.usuarios WHERE id = auth.uid() AND activo AND public.sesion_vigente()
$$;

CREATE OR REPLACE FUNCTION public.mi_rol() RETURNS public.rol_usuario
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT rol FROM public.usuarios WHERE id = auth.uid() AND activo AND public.sesion_vigente()
$$;

CREATE OR REPLACE FUNCTION public.es_admin() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT coalesce(public.mi_rol() = 'administrador' AND (auth.jwt() ->> 'aal') = 'aal2', false)
$$;

CREATE OR REPLACE FUNCTION public.es_auditor() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT coalesce(public.mi_rol() = 'auditor', false)
$$;

CREATE OR REPLACE FUNCTION public.es_analista() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT coalesce(public.mi_rol() = 'analista', false)
$$;

-- ---------- Consentimiento (20261113213734_consentimiento.sql) --------
CREATE OR REPLACE FUNCTION public.registrar_consentimiento() RETURNS timestamptz
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_fecha timestamptz;
BEGIN
  IF auth.uid() IS NULL OR NOT public.sesion_vigente() THEN
    RAISE EXCEPTION 'SIN_SESION: se requiere una sesión vigente' USING ERRCODE = '42501';
  END IF;

  UPDATE public.usuarios
     SET consentimiento_en = coalesce(consentimiento_en, now())   -- idempotente: no reescribe la fecha original
   WHERE id = auth.uid() AND activo
  RETURNING consentimiento_en INTO v_fecha;

  IF v_fecha IS NULL THEN
    RAISE EXCEPTION 'SIN_CUENTA: el usuario no tiene una cuenta activa' USING ERRCODE = '42501';
  END IF;
  RETURN v_fecha;
END $$;

-- ---------- Triggers de bitácora y validación (20261113202950_logica.sql) --
CREATE OR REPLACE FUNCTION public.tg_bitacora_insert() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
  VALUES (auth.uid(), NEW.corredor_id, 'INSERT', NEW.origen, NEW.id, NULL, public.fn_foto_calificacion(NEW.id));
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION public.tg_calificacion_update() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_ant jsonb; v_nue jsonb;
BEGIN
  NEW.modificado_en := now();
  SELECT jsonb_object_agg(o.key, o.value), jsonb_object_agg(o.key, n.value) INTO v_ant, v_nue
    FROM jsonb_each(to_jsonb(OLD) - 'modificado_en') o
    JOIN jsonb_each(to_jsonb(NEW) - 'modificado_en') n USING (key)
   WHERE o.value IS DISTINCT FROM n.value;
  IF v_ant IS NOT NULL THEN
    INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
    VALUES (auth.uid(), NEW.corredor_id, 'UPDATE', NEW.origen, NEW.id, v_ant, v_nue);
  END IF;
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public.tg_bitacora_delete() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
  VALUES (auth.uid(), OLD.corredor_id, 'DELETE', OLD.origen, OLD.id, public.fn_foto_calificacion(OLD.id), NULL);
  RETURN OLD;
END $$;

CREATE OR REPLACE FUNCTION public.tg_bitacora_factor_update() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_c public.calificaciones%ROWTYPE;
BEGIN
  IF OLD.factor IS DISTINCT FROM NEW.factor OR OLD.monto IS DISTINCT FROM NEW.monto THEN
    SELECT * INTO v_c FROM public.calificaciones WHERE id = NEW.calificacion_id;
    INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
    VALUES (auth.uid(), v_c.corredor_id, 'UPDATE', v_c.origen, NEW.calificacion_id,
            jsonb_build_object('columna', OLD.columna, 'monto', OLD.monto, 'factor', OLD.factor),
            jsonb_build_object('columna', NEW.columna, 'monto', NEW.monto, 'factor', NEW.factor));
    UPDATE public.calificaciones SET modificado_en = now() WHERE id = NEW.calificacion_id;  -- RF-07
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION public.tg_validar_suma_factores() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_suma numeric;
BEGIN
  SELECT coalesce(sum(f.factor), 0) INTO v_suma
    FROM public.factores f JOIN public.columnas_sii c ON c.numero = f.columna AND c.en_suma_validacion
   WHERE f.calificacion_id = NEW.calificacion_id;
  IF v_suma > 1 THEN
    RAISE EXCEPTION 'SUMA_FACTORES: la suma de los factores 8 al 16 es % y no puede superar 1',
      replace(v_suma::numeric(18,8)::text, '.', ',') USING ERRCODE = '23514';
  END IF;
  RETURN NULL;
END $$;
