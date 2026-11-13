-- =====================================================================
-- D12 · Una sola sesión a la vez y cierre tras 30 minutos sin actividad
--       (amplía RF-02; HU-01)
--
-- Reglas:
--  1. Un usuario tiene como máximo UNA sesión vigente. Si ya tiene una con
--     actividad reciente, el segundo navegador inicia sesión en Auth pero la
--     base no le da acceso a nada y la app le muestra el aviso.
--  2. Una sesión sin actividad del usuario durante 30 minutos deja de ser
--     vigente y se elimina la próxima vez que se consulta. Así una sesión
--     «pegada» (navegador caído) no bloquea al usuario más de 30 minutos.
--  3. La actividad la informa la app solo ante acciones reales del usuario
--     (no ante la renovación automática del token, que ocurre cada hora).
--
-- Todo se aplica dentro de sesion_vigente(), que ya usan mi_rol(),
-- mi_corredor() y la política usuarios_select (D10): ninguna política cambia.
-- El cierre desde el panel del administrador queda para HU-04.
-- =====================================================================

-- Límite único de inactividad (un solo lugar para cambiarlo)
CREATE OR REPLACE FUNCTION limite_inactividad() RETURNS interval
LANGUAGE sql IMMUTABLE SET search_path = '' AS $$ SELECT interval '30 minutes' $$;

-- Actividad de cada sesión de Supabase Auth
CREATE TABLE sesiones_actividad (
  session_id        uuid         PRIMARY KEY REFERENCES auth.sessions (id) ON DELETE CASCADE,
  usuario_id        uuid         NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  creada_en         timestamptz  NOT NULL DEFAULT now(),
  ultima_actividad  timestamptz  NOT NULL DEFAULT now(),
  navegador         varchar(80)
);
CREATE INDEX ix_sesiones_actividad_usuario ON sesiones_actividad (usuario_id);

-- Nadie la lee ni la escribe por la API: solo las funciones de abajo.
ALTER TABLE sesiones_actividad ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON sesiones_actividad FROM PUBLIC, anon, authenticated;

-- ---------- Sesión vigente = existe, es del usuario y tuvo actividad reciente
CREATE OR REPLACE FUNCTION sesion_vigente() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (
    SELECT 1
      FROM auth.sessions s
      JOIN public.sesiones_actividad a ON a.session_id = s.id
     WHERE s.id = nullif(auth.jwt() ->> 'session_id', '')::uuid
       AND s.user_id = auth.uid()
       AND (s.not_after IS NULL OR s.not_after > now())
       AND a.ultima_actividad > now() - public.limite_inactividad()
  )
$$;

-- ---------- Registro de la sesión y de la actividad --------------------
-- La app la llama al iniciar o recargar (p_actividad = false) y ante acciones
-- del usuario (p_actividad = true, como máximo cada pocos minutos).
-- Devuelve {"estado": "vigente" | "otra_sesion" | "inactiva" | "sin_sesion", ...}
CREATE OR REPLACE FUNCTION registrar_actividad(p_navegador text DEFAULT NULL, p_actividad boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid   uuid := auth.uid();
  v_sid   uuid := nullif(auth.jwt() ->> 'session_id', '')::uuid;
  v_mia   public.sesiones_actividad%ROWTYPE;
  v_otra  public.sesiones_actividad%ROWTYPE;
BEGIN
  IF v_uid IS NULL OR v_sid IS NULL
     OR NOT EXISTS (SELECT 1 FROM auth.sessions WHERE id = v_sid AND user_id = v_uid) THEN
    RETURN jsonb_build_object('estado', 'sin_sesion');
  END IF;

  -- Serializa por usuario: dos navegadores que entran al mismo tiempo no pueden ganar ambos.
  PERFORM pg_advisory_xact_lock(hashtextextended(v_uid::text, 0));

  SELECT * INTO v_mia FROM public.sesiones_actividad WHERE session_id = v_sid;
  IF FOUND THEN
    IF v_mia.ultima_actividad <= now() - public.limite_inactividad() THEN
      DELETE FROM auth.sessions WHERE id = v_sid;          -- cierre por inactividad (borra sus refresh tokens)
      RETURN jsonb_build_object('estado', 'inactiva');
    END IF;
    IF p_actividad THEN
      UPDATE public.sesiones_actividad SET ultima_actividad = now() WHERE session_id = v_sid;
    END IF;
    RETURN jsonb_build_object('estado', 'vigente');
  END IF;

  -- Sesión nueva: ¿el usuario ya tiene otra con actividad reciente?
  SELECT a.* INTO v_otra
    FROM public.sesiones_actividad a
    JOIN auth.sessions s ON s.id = a.session_id
   WHERE a.usuario_id = v_uid
     AND a.session_id <> v_sid
     AND a.ultima_actividad > now() - public.limite_inactividad()
   ORDER BY a.creada_en
   LIMIT 1;
  IF FOUND THEN
    RETURN jsonb_build_object('estado', 'otra_sesion', 'desde', v_otra.creada_en, 'navegador', v_otra.navegador);
  END IF;

  -- No hay otra activa: se eliminan las abandonadas del usuario y esta pasa a ser la única.
  DELETE FROM auth.sessions WHERE user_id = v_uid AND id <> v_sid;
  INSERT INTO public.sesiones_actividad (session_id, usuario_id, navegador)
  VALUES (v_sid, v_uid, left(nullif(trim(p_navegador), ''), 80));
  RETURN jsonb_build_object('estado', 'vigente');
END $$;

-- limite_inactividad() solo la usan las funciones SECURITY DEFINER (como dueño): nadie más la necesita.
REVOKE EXECUTE ON FUNCTION limite_inactividad(), registrar_actividad(text, boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION registrar_actividad(text, boolean) TO authenticated;
