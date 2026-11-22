-- =====================================================================
-- HU-05 · Z-8 (D22, adenda del 23-nov): mínimo privilegio en las vistas (A01)
--
-- Los privilegios por defecto del esquema public en Supabase dan a
-- authenticated SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES y
-- TRIGGER sobre cada vista nueva. Las migraciones de HU-02
-- (v_calificaciones_vigentes) y HU-03 (v_bitacora) quitaron todo a PUBLIC y
-- anon y dieron SELECT a authenticated, pero no le quitaron lo demás.
--
-- Hoy no hay explotación: son security_invoker, no son actualizables y las
-- tablas de debajo tienen RLS, REVOKE y triggers. Igual se corrige: cada
-- vista queda con solo SELECT para authenticated y nada para anon ni PUBLIC.
-- Los privilegios por defecto del esquema no se tocan (los administra
-- Supabase); la prueba V1 de pruebas_nube.sql es la barrera para las vistas
-- futuras.
-- =====================================================================

REVOKE ALL ON public.v_calificaciones_vigentes FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.v_calificaciones_vigentes TO authenticated;

REVOKE ALL ON public.v_bitacora FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.v_bitacora TO authenticated;
