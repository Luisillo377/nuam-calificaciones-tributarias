-- =====================================================================
-- RF-02 · Cerrar sesión invalida el token (HU-01)
--
-- Problema: el access token (JWT) es válido hasta que expira (1 h) aunque el
-- usuario haya cerrado sesión; PostgREST no revisa si la sesión sigue viva.
-- La métrica de RF-02 pide: «tras cerrar sesión, una consulta con el token
-- anterior es rechazada».
--
-- Solución: las funciones de rol exigen que la sesión del JWT (claim
-- session_id) siga existiendo en auth.sessions. signOut() la borra, así que
-- desde ese instante el token anterior deja de tener rol y la RLS no le
-- muestra ni le deja modificar nada. Lo mismo vale cuando el administrador
-- revoca sesiones o desactiva una cuenta.
--
-- Costo: una búsqueda por clave primaria en auth.sessions por consulta (las
-- políticas usan (SELECT f()), así que se evalúa una vez, no por fila).
-- =====================================================================

CREATE OR REPLACE FUNCTION sesion_vigente() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (
    SELECT 1
      FROM auth.sessions s
     WHERE s.id = nullif(auth.jwt() ->> 'session_id', '')::uuid
       AND s.user_id = auth.uid()
       AND (s.not_after IS NULL OR s.not_after > now())
  )
$$;

-- Las funciones de rol dependen de la sesión; es_admin/es_auditor/es_analista
-- usan mi_rol(), así que todas las políticas quedan cubiertas.
CREATE OR REPLACE FUNCTION mi_corredor() RETURNS integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT corredor_id FROM usuarios WHERE id = auth.uid() AND activo AND sesion_vigente()
$$;

CREATE OR REPLACE FUNCTION mi_rol() RETURNS rol_usuario
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT rol FROM usuarios WHERE id = auth.uid() AND activo AND sesion_vigente()
$$;

-- La única política que no pasaba por mi_rol(): el usuario leyendo su propia fila.
DROP POLICY usuarios_select ON usuarios;
CREATE POLICY usuarios_select ON usuarios FOR SELECT TO authenticated USING (
  (id = (SELECT auth.uid()) AND (SELECT sesion_vigente())) OR (SELECT es_admin()) OR (SELECT es_auditor()));

REVOKE EXECUTE ON FUNCTION sesion_vigente() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION sesion_vigente() TO authenticated;
