-- =====================================================================
-- HU-13 · Verificación de SOLO LECTURA después del db push de las
-- migraciones Z-7, Z-8, Z-9 y Z-11 (adenda 9 de D31, punto 4).
--   20261206120000_calculo_montos_lote.sql
--   20261206130000_suma_bitacora_por_conjunto.sql
--   20261206140000_vista_previa_montos.sql
--   20261206150000_carga_filas_una_lectura.sql
-- de la Z-12 (adenda 11 de D31):
--   20261207120000_safeupdate_colas.sql
-- y de la Z-13, opciones 1+2 con los cambios (a) a (e) (adenda 15 de D31):
--   20261208120000_carga_montos_por_lotes.sql
--
-- No escribe nada. Una línea por comprobación, OK o FALLA:
--   · las seis versiones están en supabase_migrations.schema_migrations;
--   · cada función nueva o redefinida existe, con su volatilidad, su
--     search_path fijo y SECURITY INVOKER (salvo las dos funciones de trigger
--     que ya eran DEFINER: tg_validar_suma_factores y tg_bitacora_insert);
--   · permisos: nada para PUBLIC ni anon; EXECUTE para authenticated en las
--     que se llaman; las funciones de los triggers nuevos, sin EXECUTE para
--     authenticated;
--   · ningún SECURITY DEFINER nuevo: siguen siendo las mismas 17 de
--     public y privado leídas antes del push (7-dic-2026, 02:10 UTC);
--   · los 4 triggers por sentencia de la Z-8, habilitados y en su tabla, y
--     los 11 triggers de antes sin cambios en cantidad (15 en total);
--   · Z-13 (d): previsualizar_carga_montos, grabar_carga_montos y
--     privado.revisar_carga_montos ya no existen (la línea de la Z-11 sobre
--     grabar_carga_montos se reemplazó por esta);
--   · Z-13 (a): carga_preparacion con RLS, 4 políticas solo para
--     authenticated con es_analista, auth.uid() y mi_corredor, y nada en la
--     tabla para anon ni PUBLIC;
--   · Z-13 (e): todo DELETE sobre carga_preparacion lleva WHERE (safeupdate)
--     y pg_cron no está instalado;
--   · Z-12: tg_validar_suma_factores y tg_bitacora_insert vacían sus colas con
--     DELETE … WHERE true, siguen DEFINER con search_path '' y dueño postgres,
--     y EXECUTE solo para postgres y service_role.
-- Ejecutar:  npx supabase db query --remote --yes -f supabase/pruebas/verificacion_post_push_hu13.sql
-- =====================================================================
WITH esperadas(firma, volatil, definer, authenticated) AS (VALUES
  ('privado.calculo_montos_lote(jsonb[])', 'i', false, true),
  ('privado.error_montos(jsonb)', NULL, false, true),
  ('privado.error_calculo_montos(jsonb)', NULL, false, true),
  ('privado.factores_de_montos(jsonb)', NULL, false, true),
  ('privado.revisar_carga_preparada(uuid)', 's', false, true),
  ('privado.verificar_carga_preparada(uuid)', 's', false, true),
  ('privado.cargar_filas_carga(text,jsonb)', NULL, false, true),
  ('privado.grabar_filas_carga(text,text,text)', NULL, false, true),
  ('privado.verificar_filas_carga(jsonb)', 's', false, true),
  ('privado.errores_cabecera_lote(integer[],text[],text[],text[],text[],text[],text[],boolean)', 's', false, true),
  ('privado.errores_cabecera_carga(jsonb,boolean)', 's', false, true),
  ('public.grabar_carga_factores(text,text,jsonb)', NULL, false, true),
  ('public.preparar_lote_montos(uuid,integer,jsonb)', 'v', false, true),
  ('public.revisar_carga_preparada(uuid)', 'v', false, true),
  ('public.pagina_carga_montos(uuid,integer,integer)', 's', false, true),
  ('public.grabar_carga_preparada(text,text,uuid,integer)', 'v', false, true),
  ('public.descartar_carga_preparada(uuid)', 'v', false, true),
  ('public.tg_suma_factores_inicio()', NULL, false, false),
  ('public.tg_suma_factores_encolar()', NULL, false, false),
  ('public.tg_bitacora_encolar()', NULL, false, false),
  ('public.tg_validar_suma_factores()', NULL, true, NULL),
  ('public.tg_bitacora_insert()', NULL, true, NULL)
),
funciones AS (
  SELECT e.*, to_regprocedure(e.firma) AS oid FROM esperadas e
),
lineas AS (
  SELECT 1 AS orden,
         CASE WHEN count(*) = 6 THEN 'OK    ' ELSE 'FALLA ' END || 'migraciones aplicadas: ' || coalesce(string_agg(version, ', ' ORDER BY version), 'ninguna') AS linea
    FROM supabase_migrations.schema_migrations
   WHERE version IN ('20261206120000', '20261206130000', '20261206140000', '20261206150000', '20261207120000', '20261208120000')
  UNION ALL
  SELECT 2, CASE WHEN f.oid IS NOT NULL
                  AND (f.volatil IS NULL OR p.provolatile::text = f.volatil)
                  AND p.prosecdef = f.definer
                  AND EXISTS (SELECT 1 FROM unnest(p.proconfig) c WHERE c LIKE 'search_path=%')
                  AND NOT has_function_privilege('anon', f.oid, 'EXECUTE')
                  AND NOT coalesce(has_function_privilege('public', f.oid, 'EXECUTE'), false)
                  AND (f.authenticated IS NULL OR has_function_privilege('authenticated', f.oid, 'EXECUTE') = f.authenticated)
                 THEN 'OK    ' ELSE 'FALLA ' END
            || f.firma || ' · ' || coalesce('volátil ' || p.provolatile::text || ' · definer ' || p.prosecdef
                                            || ' · ' || array_to_string(p.proconfig, ' ')
                                            || ' · anon ' || has_function_privilege('anon', f.oid, 'EXECUTE')
                                            || ' · authenticated ' || has_function_privilege('authenticated', f.oid, 'EXECUTE'), 'NO EXISTE')
    FROM funciones f LEFT JOIN pg_proc p ON p.oid = f.oid
  UNION ALL
  SELECT 3, CASE WHEN count(*) = 17 AND string_agg(n.nspname || '.' || p.proname, ',' ORDER BY n.nspname, p.proname) =
                      'privado.vincular_propias,public.admin_cerrar_sesiones,public.admin_desactivar_usuario,public.es_admin,public.es_analista,'
                      || 'public.es_auditor,public.mi_corredor,public.mi_rol,public.registrar_actividad,public.registrar_consentimiento,'
                      || 'public.sesion_vigente,public.tg_bitacora_delete,public.tg_bitacora_factor_update,public.tg_bitacora_insert,'
                      || 'public.tg_calificacion_update,public.tg_calificaciones_aviso,public.tg_validar_suma_factores'
                 THEN 'OK    ' ELSE 'FALLA ' END
            || 'SECURITY DEFINER en public y privado: ' || count(*) || ' (antes del push: 17, las mismas)'
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname IN ('public', 'privado') AND p.prosecdef
  UNION ALL
  SELECT 4, CASE WHEN t.oid IS NOT NULL AND t.tgenabled::text = 'O' AND t.tgrelid = x.tabla::regclass AND (t.tgtype & 1) = 0
                 THEN 'OK    ' ELSE 'FALLA ' END
            || 'trigger por sentencia ' || x.nombre || ' en ' || x.tabla || coalesce(' · habilitado ' || t.tgenabled::text, ' · NO EXISTE')
    FROM (VALUES ('tr_factores_suma_inicio', 'public.factores'), ('tr_factores_suma_cola_insert', 'public.factores'),
                 ('tr_factores_suma_cola_update', 'public.factores'), ('tr_calificaciones_bitacora_cola', 'public.calificaciones')) x(nombre, tabla)
    LEFT JOIN pg_trigger t ON t.tgname = x.nombre AND NOT t.tgisinternal
  UNION ALL
  SELECT 5, CASE WHEN count(*) = 15 AND bool_and(t.tgenabled::text = 'O') THEN 'OK    ' ELSE 'FALLA ' END
            || 'triggers de usuario en factores y calificaciones: ' || count(*) || ' (11 antes del push + 4 de la Z-8), todos habilitados: ' || bool_and(t.tgenabled::text = 'O')
    FROM pg_trigger t
   WHERE NOT t.tgisinternal AND t.tgrelid IN ('public.factores'::regclass, 'public.calificaciones'::regclass)
  UNION ALL
  SELECT 6, CASE WHEN to_regprocedure(x.firma) IS NULL THEN 'OK    ' ELSE 'FALLA ' END
            || 'Z-13 (d) ' || x.firma || CASE WHEN to_regprocedure(x.firma) IS NULL THEN ' ya no existe' ELSE ' TODAVÍA EXISTE' END
    FROM (VALUES ('public.previsualizar_carga_montos(jsonb)'), ('public.grabar_carga_montos(text,text,jsonb)'),
                 ('privado.revisar_carga_montos(jsonb)')) x(firma)
  UNION ALL
  SELECT 7, CASE WHEN p.prosrc LIKE '%' || x.cola || ' WHERE true;%'
                  AND p.prosrc NOT LIKE '%' || x.cola || ';%'
                  AND p.prosecdef AND p.proconfig = ARRAY['search_path=""']
                  AND pg_get_userbyid(p.proowner) = 'postgres'
                  AND p.proacl::text = '{postgres=X/postgres,service_role=X/postgres}'
                 THEN 'OK    ' ELSE 'FALLA ' END
            || 'Z-12 ' || x.firma || ' vacía ' || x.cola || ' con WHERE true · definer ' || p.prosecdef
            || ' · ' || array_to_string(p.proconfig, ' ') || ' · dueño ' || pg_get_userbyid(p.proowner) || ' · ' || p.proacl::text
    FROM (VALUES ('public.tg_validar_suma_factores()', 'DELETE FROM pg_temp.suma_factores_cola'),
                 ('public.tg_bitacora_insert()', 'DELETE FROM pg_temp.bitacora_insert_cola')) x(firma, cola)
    JOIN pg_proc p ON p.oid = to_regprocedure(x.firma)
  UNION ALL
  SELECT 8, CASE WHEN c.relrowsecurity
                  AND NOT has_table_privilege('anon', c.oid, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
                  AND NOT coalesce((SELECT bool_or(a.grantee = 0) FROM aclexplode(c.relacl) a), false)
                  AND has_table_privilege('authenticated', c.oid, 'SELECT,INSERT,UPDATE,DELETE')
                 THEN 'OK    ' ELSE 'FALLA ' END
            || 'Z-13 (a) carga_preparacion · RLS ' || c.relrowsecurity || ' · ' || coalesce(c.relacl::text, 'sin ACL')
    FROM pg_class c WHERE c.oid = to_regclass('public.carga_preparacion')
  UNION ALL
  SELECT 8, CASE WHEN po.policyname IS NOT NULL AND po.roles = '{authenticated}'
                  AND x.expr LIKE '%es_analista()%' AND x.expr LIKE '%auth.uid()%' AND x.expr LIKE '%mi_corredor()%'
                 THEN 'OK    ' ELSE 'FALLA ' END
            || 'Z-13 (a) política ' || x.nombre || coalesce(' ' || po.cmd || ' para ' || po.roles::text, ' NO EXISTE')
    FROM (VALUES ('prep_select'), ('prep_insert'), ('prep_update'), ('prep_delete')) n(nombre)
    LEFT JOIN pg_policies po ON po.schemaname = 'public' AND po.tablename = 'carga_preparacion' AND po.policyname = n.nombre
    CROSS JOIN LATERAL (SELECT n.nombre, coalesce(po.qual, '') || ' ' || coalesce(po.with_check, '') AS expr) x
  UNION ALL
  SELECT 9, CASE WHEN p.oid IS NOT NULL
                  AND (SELECT count(*) FROM regexp_matches(p.prosrc, 'DELETE FROM carga_preparacion', 'g')) > 0
                  AND (SELECT count(*) FROM regexp_matches(p.prosrc, 'DELETE FROM carga_preparacion', 'g'))
                    = (SELECT count(*) FROM regexp_matches(p.prosrc, 'DELETE FROM carga_preparacion p\s+WHERE', 'g'))
                 THEN 'OK    ' ELSE 'FALLA ' END
            || 'Z-13 (e) ' || x.firma || ' borra de carga_preparacion siempre con WHERE'
    FROM (VALUES ('public.preparar_lote_montos(uuid,integer,jsonb)'), ('public.grabar_carga_preparada(text,text,uuid,integer)'),
                 ('public.descartar_carga_preparada(uuid)')) x(firma)
    LEFT JOIN pg_proc p ON p.oid = to_regprocedure(x.firma)
  UNION ALL
  SELECT 10, CASE WHEN NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN 'OK    ' ELSE 'FALLA ' END
            || 'Z-13 (e) pg_cron no está instalado (la limpieza la hace preparar_lote_montos)'
)
SELECT linea FROM lineas ORDER BY orden, linea;
