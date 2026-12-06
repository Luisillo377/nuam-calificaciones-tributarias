-- HU-13 (NUAM-33) · Evidencia del análisis de riesgo de las colas de la Z-8
-- Consultas de solo lectura, ejecutadas el 2026-12-06 contra la nube
-- (npx supabase db query --remote). La migración Z-8 NO está aplicada.
-- Los resultados se copian como comentarios debajo de cada consulta.

-- ---------------------------------------------------------------------------
-- 1. Roles con LOGIN y lo que pueden hacer sobre factores y bitacora.
--    Letras: S=SELECT, I=INSERT, U=UPDATE, D=DELETE, T=TRIGGER.
--    has_table_privilege cuenta lo heredado; un rol NOINHERIT (authenticator)
--    sale vacío aunque pueda cambiar a authenticated con SET ROLE, por eso
--    se muestra aparte si es miembro de authenticated o de service_role.
-- ---------------------------------------------------------------------------
SELECT r.rolname AS rol,
       r.rolsuper AS superusuario,
       r.rolbypassrls AS salta_rls,
       pg_has_role(r.oid, 'authenticated', 'MEMBER') AS puede_ser_authenticated,
       pg_has_role(r.oid, 'service_role', 'MEMBER') AS puede_ser_service_role,
       has_database_privilege(r.oid, current_database(), 'TEMP') AS temp,
       concat_ws(',', CASE WHEN has_table_privilege(r.oid,'public.factores','SELECT') THEN 'S' END,
                      CASE WHEN has_table_privilege(r.oid,'public.factores','INSERT') THEN 'I' END,
                      CASE WHEN has_table_privilege(r.oid,'public.factores','UPDATE') THEN 'U' END,
                      CASE WHEN has_table_privilege(r.oid,'public.factores','DELETE') THEN 'D' END,
                      CASE WHEN has_table_privilege(r.oid,'public.factores','TRIGGER') THEN 'T' END) AS factores,
       concat_ws(',', CASE WHEN has_table_privilege(r.oid,'public.bitacora','SELECT') THEN 'S' END,
                      CASE WHEN has_table_privilege(r.oid,'public.bitacora','INSERT') THEN 'I' END,
                      CASE WHEN has_table_privilege(r.oid,'public.bitacora','UPDATE') THEN 'U' END,
                      CASE WHEN has_table_privilege(r.oid,'public.bitacora','DELETE') THEN 'D' END,
                      CASE WHEN has_table_privilege(r.oid,'public.bitacora','TRIGGER') THEN 'T' END) AS bitacora,
       (SELECT pg_get_userbyid(relowner) FROM pg_class WHERE oid='public.factores'::regclass) = r.rolname AS dueno_tablas
  FROM pg_roles r
 WHERE r.rolcanlogin
 ORDER BY r.rolname;

-- Resultado (2026-12-06):
-- rol                        | super | salta_rls | a_authenticated | a_service_role | temp | factores  | bitacora  | dueño
-- ---------------------------+-------+-----------+-----------------+----------------+------+-----------+-----------+------
-- authenticator              | f     | f         | t               | t              | t    |           |           | f
-- cli_login_postgres         | f     | f         | t               | t              | t    |           |           | f
-- pgbouncer                  | f     | f         | f               | f              | t    |           |           | f
-- postgres                   | f     | t         | t               | t              | t    | S,I,U,D,T | S,I,U,D,T | t
-- supabase_admin             | t     | t         | t               | t              | t    | S,I,U,D,T | S,I,U,D,T | f
-- supabase_auth_admin        | f     | f         | f               | f              | t    |           |           | f
-- supabase_etl_admin         | f     | t         | f               | f              | t    | S         | S         | f
-- supabase_read_only_user    | f     | t         | f               | f              | t    | S         | S         | f
-- supabase_replication_admin | f     | f         | f               | f              | t    |           |           | f
-- supabase_storage_admin     | f     | f         | t               | t              | t    |           |           | f

-- ---------------------------------------------------------------------------
-- 2. Permisos otorgados sobre las dos tablas y triggers de usuario vigentes.
-- ---------------------------------------------------------------------------
SELECT 'grant' AS tipo, grantee, table_name, string_agg(privilege_type, ',' ORDER BY privilege_type) AS privilegios
  FROM information_schema.role_table_grants
 WHERE table_schema='public' AND table_name IN ('factores','bitacora')
 GROUP BY grantee, table_name
UNION ALL
SELECT 'trigger', tgname, tgrelid::regclass::text, CASE tgenabled WHEN 'O' THEN 'habilitado' ELSE tgenabled::text END
  FROM pg_trigger WHERE tgrelid IN ('public.factores'::regclass,'public.calificaciones'::regclass,'public.bitacora'::regclass) AND NOT tgisinternal
ORDER BY 1,3,2;

-- Resultado (2026-12-06):
-- grant   | authenticated | bitacora       | SELECT
-- grant   | postgres      | bitacora       | DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE
-- grant   | service_role  | bitacora       | DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE
-- grant   | authenticated | factores       | DELETE,INSERT,SELECT,UPDATE
-- grant   | postgres      | factores       | DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE
-- grant   | service_role  | factores       | DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE
-- trigger | tr_bitacora_inalterable        | bitacora       | habilitado
-- trigger | tr_bitacora_sin_truncate       | bitacora       | habilitado
-- trigger | ct_bitacora_insert             | calificaciones | habilitado
-- trigger | tr_bitacora_delete             | calificaciones | habilitado
-- trigger | tr_calificacion_update         | calificaciones | habilitado
-- trigger | tr_calificaciones_aviso_delete | calificaciones | habilitado
-- trigger | tr_calificaciones_aviso_insert | calificaciones | habilitado
-- trigger | tr_calificaciones_aviso_update | calificaciones | habilitado
-- trigger | ct_validar_suma_factores       | factores       | habilitado
-- trigger | tr_bitacora_factor_update      | factores       | habilitado
-- trigger | tr_factores_aviso_delete       | factores       | habilitado
-- trigger | tr_factores_aviso_insert       | factores       | habilitado
-- trigger | tr_factores_aviso_update       | factores       | habilitado
