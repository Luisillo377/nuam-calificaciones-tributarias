-- =====================================================================
-- Paso posterior a la restauración (T20, NUAM-16).
-- Ver docs/03_construccion/respaldo_restauracion.md, §3.
--
-- Un proyecto Supabase nuevo trae privilegios por defecto (ALTER DEFAULT
-- PRIVILEGES) que dan a anon y authenticated TRUNCATE, REFERENCES, TRIGGER y
-- MAINTAIN sobre cada tabla y vista que se crea en public. pg_dump compara
-- los permisos con los de fábrica de Postgres, no con los por defecto del
-- proyecto, así que el respaldo no trae los REVOKE: la copia restaurada
-- queda más permisiva que producción (por ejemplo, anon con TRUNCATE sobre
-- bitacora).
--
-- Producción los quita con «REVOKE ALL ON ALL TABLES IN SCHEMA public FROM
-- anon, authenticated» (migración 20261113203003) y después da solo lo que
-- cada tabla necesita. Este archivo quita únicamente los privilegios que
-- producción no tiene y no toca los que sí tiene (SELECT, INSERT, UPDATE y
-- DELETE de authenticated, según la tabla).
--
-- Se corre contra el proyecto de PRUEBA, nunca contra la nube del equipo.
-- =====================================================================
DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT c.oid::regclass AS objeto
      FROM pg_class c
     WHERE c.relnamespace = 'public'::regnamespace
       AND c.relkind IN ('r', 'v', 'm', 'p')
  LOOP
    EXECUTE format('REVOKE TRUNCATE, REFERENCES, TRIGGER, MAINTAIN ON %s FROM anon, authenticated', r.objeto);
  END LOOP;
END
$$;
