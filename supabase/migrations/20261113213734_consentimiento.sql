-- =====================================================================
-- Consentimiento del primer ingreso (prototipo EV2, pantalla 04; Ley 19.628)
--
-- El usuario debe aceptar que sus acciones quedan en la bitácora antes de
-- operar. La columna usuarios.consentimiento_en ya existe (01_modelo), pero
-- el rol authenticated solo puede modificar rol, corredor_id y activo, y solo
-- si es administrador. Esta función deja que cada usuario registre SU propio
-- consentimiento, una sola vez, sin poder tocar ninguna otra columna ni fila.
-- =====================================================================

CREATE OR REPLACE FUNCTION registrar_consentimiento() RETURNS timestamptz
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_fecha timestamptz;
BEGIN
  IF auth.uid() IS NULL OR NOT sesion_vigente() THEN
    RAISE EXCEPTION 'SIN_SESION: se requiere una sesión vigente' USING ERRCODE = '42501';
  END IF;

  UPDATE usuarios
     SET consentimiento_en = coalesce(consentimiento_en, now())   -- idempotente: no reescribe la fecha original
   WHERE id = auth.uid() AND activo
  RETURNING consentimiento_en INTO v_fecha;

  IF v_fecha IS NULL THEN
    RAISE EXCEPTION 'SIN_CUENTA: el usuario no tiene una cuenta activa' USING ERRCODE = '42501';
  END IF;
  RETURN v_fecha;
END $$;

REVOKE EXECUTE ON FUNCTION registrar_consentimiento() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION registrar_consentimiento() TO authenticated;
