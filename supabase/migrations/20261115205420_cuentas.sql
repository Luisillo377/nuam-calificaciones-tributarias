-- =====================================================================
-- HU-04 · Administrar las cuentas de usuario (RF-15, RF-16, D12) · D19
-- Encargo: docs/03_construccion/encargos/HU-04_cuentas.md (T0)
-- Jira: NUAM-24
--
-- Registrar es la Edge Function admin-crear-usuario (necesita service_role).
-- Desactivar y cerrar sesiones son funciones SQL: el estado de una cuenta
-- solo cambia por ellas (se revoca el UPDATE directo). La RLS no cambia.
-- =====================================================================

-- ---------- 1. RUT chileno: formato y dígito verificador (módulo 11) -----
-- Formato canónico con puntos y guion, dígito K en mayúscula:
--   «15.234.567-4», «9.000.001-2», «999.999-K». Acepta RUT menores de
--   1.000.000 (revisión del Tech Lead, adenda Z de D19). Quien escribe en la tabla normaliza antes
--   (la Edge Function y la app); la base solo acepta la forma canónica.
-- El CASE garantiza que el cálculo solo corre si el formato es correcto.
CREATE FUNCTION public.rut_valido(p_rut text) RETURNS boolean
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE SET search_path = '' AS $$
  SELECT CASE
    WHEN p_rut !~ '^[1-9][0-9]{0,2}(\.[0-9]{3}){1,2}-[0-9K]$' THEN false
    ELSE right(p_rut, 1) = (
      SELECT CASE 11 - s % 11 WHEN 11 THEN '0' WHEN 10 THEN 'K' ELSE (11 - s % 11)::text END
        FROM (SELECT sum(substr(c, length(c) - i + 1, 1)::int * (2 + (i - 1) % 6)) AS s
                FROM (SELECT replace(split_part(p_rut, '-', 1), '.', '') AS c) AS x,
                     generate_series(1, length(c)) AS i) AS y)
  END
$$;
REVOKE EXECUTE ON FUNCTION public.rut_valido(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rut_valido(text) TO authenticated;

-- ---------- 2. Corrección de los RUT de prueba (D19, adenda del 15-nov) --
-- Solo cambia el dígito verificador. Se actualiza por el RUT viejo (la llave
-- que es igual en todos los ambientes); en un ambiente nuevo, creado con el
-- seed ya corregido, estos UPDATE no encuentran filas y no hacen nada.
-- La bitácora no contiene estos RUT (verificado el 15-nov) y no se toca.
UPDATE public.usuarios   SET rut = '15.234.567-4' WHERE rut = '15.234.567-8';   -- María Pérez
UPDATE public.usuarios   SET rut = '16.345.678-8' WHERE rut = '16.345.678-9';   -- Andrés Soto
UPDATE public.usuarios   SET rut = '13.567.890-2' WHERE rut = '13.567.890-1';   -- Paula Díaz
UPDATE public.corredores SET rut = '76.000.001-9' WHERE rut = '76.000.001-1';   -- Corredora X
UPDATE public.corredores SET rut = '76.000.002-7' WHERE rut = '76.000.002-2';   -- Corredora Y

-- Sin NOT VALID: si quedara una fila inválida, la migración falla entera.
ALTER TABLE public.usuarios   ADD CONSTRAINT ck_usuarios_rut   CHECK (public.rut_valido(rut));
ALTER TABLE public.corredores ADD CONSTRAINT ck_corredores_rut CHECK (public.rut_valido(rut));

-- ---------- 3. Trazabilidad de cuentas (D19 punto 6) ---------------------
-- creado_por toma auth.uid() por omisión y el cliente no puede escribirlo:
-- el INSERT de authenticated se limita a las columnas de datos (punto 6).
-- Las cuentas creadas antes de esta HU (seed) quedan con creado_por nulo.
ALTER TABLE public.usuarios
  ADD COLUMN creado_por     uuid        DEFAULT auth.uid() REFERENCES public.usuarios (id) ON DELETE RESTRICT,
  ADD COLUMN desactivado_en timestamptz,
  ADD COLUMN desactivado_por uuid       REFERENCES public.usuarios (id) ON DELETE RESTRICT,
  -- activa: sin datos de desactivación; desactivada: con fecha y autor
  ADD CONSTRAINT ck_usuarios_desactivacion CHECK (
    (activo AND desactivado_en IS NULL AND desactivado_por IS NULL)
    OR (NOT activo AND desactivado_en IS NOT NULL AND desactivado_por IS NOT NULL));

-- ---------- 4. Desactivar una cuenta (RF-16, D19 punto 3) ----------------
-- Errores: 42501 si no es administrador con aal2; P0001 con HINT estable
-- (propia_cuenta, ultimo_administrador, no_existe, ya_inactiva) para que la
-- app muestre un mensaje humano sin depender del texto.
CREATE FUNCTION public.admin_desactivar_usuario(p_usuario uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_obj public.usuarios%ROWTYPE;
BEGIN
  IF NOT public.es_admin() THEN
    RAISE EXCEPTION USING ERRCODE = '42501',
      MESSAGE = 'Solo un administrador con segundo factor puede desactivar cuentas.';
  END IF;
  -- Serializa la administración de cuentas: dos administradores que se
  -- desactivan al mismo tiempo no pueden dejar el sistema sin ninguno.
  PERFORM pg_advisory_xact_lock(hashtextextended('nuam.admin_cuentas', 0));

  IF p_usuario = auth.uid() THEN
    RAISE EXCEPTION USING HINT = 'propia_cuenta', MESSAGE = 'No puedes desactivar tu propia cuenta.';
  END IF;
  SELECT * INTO v_obj FROM public.usuarios WHERE id = p_usuario;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING HINT = 'no_existe', MESSAGE = 'La cuenta no existe.';
  END IF;
  IF NOT v_obj.activo THEN
    RAISE EXCEPTION USING HINT = 'ya_inactiva', MESSAGE = 'La cuenta ya está desactivada.';
  END IF;
  IF v_obj.rol = 'administrador' AND NOT EXISTS (
       SELECT 1 FROM public.usuarios WHERE rol = 'administrador' AND activo AND id <> p_usuario) THEN
    RAISE EXCEPTION USING HINT = 'ultimo_administrador', MESSAGE = 'No se puede desactivar al último administrador activo.';
  END IF;

  UPDATE public.usuarios
     SET activo = false, desactivado_en = now(), desactivado_por = auth.uid()
   WHERE id = p_usuario;
  -- El token que ya tenía deja de servir (D10); en cascada se van sus
  -- refresh tokens y su fila de sesiones_actividad. La bitácora no se toca.
  DELETE FROM auth.sessions WHERE user_id = p_usuario;
END $$;

-- ---------- 5. Cerrar las sesiones de una cuenta (D12, D19 punto 4) ------
CREATE FUNCTION public.admin_cerrar_sesiones(p_usuario uuid) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_n integer;
BEGIN
  IF NOT public.es_admin() THEN
    RAISE EXCEPTION USING ERRCODE = '42501',
      MESSAGE = 'Solo un administrador con segundo factor puede cerrar sesiones.';
  END IF;
  IF p_usuario = auth.uid() THEN
    RAISE EXCEPTION USING HINT = 'propia_cuenta', MESSAGE = 'Para cerrar tu propia sesión usa «Cerrar sesión».';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.usuarios WHERE id = p_usuario) THEN
    RAISE EXCEPTION USING HINT = 'no_existe', MESSAGE = 'La cuenta no existe.';
  END IF;
  DELETE FROM auth.sessions WHERE user_id = p_usuario;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END $$;

REVOKE EXECUTE ON FUNCTION public.admin_desactivar_usuario(uuid), public.admin_cerrar_sesiones(uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.admin_desactivar_usuario(uuid), public.admin_cerrar_sesiones(uuid) TO authenticated;

-- ---------- 6. Superficie mínima (D19 punto 5) ---------------------------
-- Sin UPDATE directo: el estado de una cuenta solo cambia por las funciones
-- de arriba. Se revocan el privilegio de tabla y el de columnas.
-- La política usuarios_update queda sin efecto pero no se borra: la matriz
-- RLS del informe no cambia (DoD).
REVOKE UPDATE ON public.usuarios FROM authenticated;
REVOKE UPDATE (rol, corredor_id, activo) ON public.usuarios FROM authenticated;

-- El INSERT (con su política usuarios_insert) se mantiene, pero solo sobre
-- las columnas que el administrador informa. activo, creado_en, creado_por,
-- consentimiento_en y los datos de desactivación toman su valor por omisión
-- y no se pueden falsear desde el cliente.
REVOKE INSERT ON public.usuarios FROM authenticated;
GRANT  INSERT (id, rut, nombre, correo, rol, corredor_id) ON public.usuarios TO authenticated;
