-- =====================================================================
-- HU-03 · Bitácora: se quita bitacora_llave_vigente (código muerto)
--
-- Desde 20261211140000, v_bitacora calcula la llave vigente (D17) con
-- subconsultas propias y ya no llama a esta función. Nada más la usa: ni otra
-- vista, ni otra función, ni la app (database.types.ts solo la listaba).
-- Quitarla evita que existan dos copias de la regla D17 que puedan divergir.
--
-- DROP sin CASCADE: si algún objeto todavía dependiera de ella, la migración
-- falla en vez de borrar ese objeto en silencio.
-- La regla D17 sigue probada por B3c, B3d, B3e y B11 en pruebas_nube.sql.
-- =====================================================================

DROP FUNCTION public.bitacora_llave_vigente(public.bitacora, text);
