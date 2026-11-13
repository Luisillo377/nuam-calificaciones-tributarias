-- =====================================================================
-- 06 · Pruebas de autorización (RLS) por rol
--      Ejecutar sobre 00, 01, 02, 03 y 05. Cada bloque "inicia sesión"
--      como un usuario (claims del JWT) y usa el rol authenticated.
-- =====================================================================
\pset footer off
\pset null '∅'

-- ---------- Ayudantes de prueba (se eliminan al final) -----------------
CREATE OR REPLACE FUNCTION public.t_como(p_uid text, p_aal text DEFAULT 'aal1') RETURNS text
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_uid, ''), false)
      || set_config('request.jwt.claims', CASE WHEN p_uid IS NULL THEN '{}' ELSE
                    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', p_aal)::text END, false)
$$;
CREATE OR REPLACE FUNCTION public.t_debe_fallar(p_nombre text, p_sql text[]) RETURNS text
LANGUAGE plpgsql AS $$
DECLARE s text; n bigint; total bigint := 0;
BEGIN
  SET CONSTRAINTS ALL IMMEDIATE;
  FOREACH s IN ARRAY p_sql LOOP EXECUTE s; GET DIAGNOSTICS n = ROW_COUNT; total := total + n; END LOOP;
  IF total = 0 THEN RETURN p_nombre || ' → OK, sin efecto: 0 filas afectadas (RLS las oculta)'; END IF;
  RETURN p_nombre || ' → FALLA: afectó ' || total || ' fila(s)';
EXCEPTION WHEN OTHERS THEN
  RETURN p_nombre || ' → OK, rechazada: ' || SQLERRM;
END $$;
GRANT EXECUTE ON FUNCTION public.t_debe_fallar(text, text[]) TO authenticated, anon;

-- ---------- Datos adicionales: versión de la Corredora Y y usuaria inactiva
SELECT t_como('22222222-2222-2222-2222-222222222222') \gset
INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen,
                            calificacion_oficial_id, creado_por)
SELECT ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, 2, descripcion, 'MANUAL', id, '22222222-2222-2222-2222-222222222222'
  FROM calificaciones WHERE instrumento = 'AGG' AND corredor_id IS NULL;
INSERT INTO factores (calificacion_id, columna, factor)
SELECT c.id, s.numero, CASE s.numero WHEN 8 THEN 0.7 WHEN 11 THEN 0.3 ELSE 0 END
  FROM calificaciones c CROSS JOIN columnas_sii s WHERE c.instrumento = 'AGG' AND c.corredor_id = 2;
INSERT INTO auth.users (id, email) VALUES ('66666666-6666-6666-6666-666666666666', 'camila.reyes@corredorax.cl');
INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id, activo)
VALUES ('66666666-6666-6666-6666-666666666666', '17.678.901-2', 'Camila Reyes', 'camila.reyes@corredorax.cl', 'analista', 1, false);

\echo '== S0 · Tablas del esquema public sin RLS (debe ser ninguna) =='
SELECT count(*) AS tablas_sin_rls FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = 'public' AND c.relkind = 'r' AND NOT c.relrowsecurity;

\echo '== S1 · María Pérez (analista, Corredora X) ingresa JEEP por montos con RLS activo =='
SELECT t_como('11111111-1111-1111-1111-111111111111') \gset
SET ROLE authenticated;
SELECT ingresar_por_montos(
  '{"ejercicio":2025,"mercado":"AC","instrumento":"JEEP","fecha_pago":"02-01-2025","descripcion":"JEEP ACC 1X1"}',
  '{"8":192770580,"9":64161878,"10":0,"11":111812860,"25":71298705,"30":15837333}') AS id_jeep;
SELECT coalesce('Corredora ' || chr(87 + corredor_id), 'Bolsa (oficial)') AS version_visible, count(*) AS calificaciones
  FROM calificaciones GROUP BY corredor_id ORDER BY corredor_id NULLS FIRST;
SELECT t_debe_fallar('María lee la bitácora', ARRAY[$q$SELECT 1 FROM bitacora$q$])
UNION ALL SELECT t_debe_fallar('María se cambia el rol a administradora', ARRAY[
  $q$UPDATE usuarios SET rol = 'administrador' WHERE id = auth.uid()$q$])
UNION ALL SELECT t_debe_fallar('María modifica la versión oficial de ADP', ARRAY[
  $q$UPDATE calificaciones SET descripcion = 'X' WHERE instrumento = 'ADP' AND corredor_id IS NULL$q$])
UNION ALL SELECT t_debe_fallar('María elimina una calificación oficial', ARRAY[
  $q$DELETE FROM calificaciones WHERE corredor_id IS NULL$q$])
UNION ALL SELECT t_debe_fallar('María crea una calificación a nombre de la Corredora Y', ARRAY[
  $q$INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
     VALUES (2025,'AC','AIG','2025-08-01',140000,2,'SUPLANTACIÓN','MANUAL',auth.uid())$q$])
UNION ALL SELECT t_debe_fallar('María sube un archivo a la carpeta de la Corredora Y', ARRAY[
  $q$INSERT INTO storage.objects (bucket_id, name, owner) VALUES ('cargas-csv','2/2026-11-11_factores.csv',auth.uid())$q$])
UNION ALL SELECT t_debe_fallar('María sube un archivo que no es CSV', ARRAY[
  $q$INSERT INTO storage.objects (bucket_id, name, owner) VALUES ('cargas-csv','1/2026-11-11_script.exe',auth.uid())$q$])
UNION ALL SELECT t_debe_fallar('Instrumento con texto malicioso (inyección)', ARRAY[
  $q$SELECT ingresar_por_montos('{"ejercicio":2025,"mercado":"AC","instrumento":"X''; DROP TABLE bitacora;--","fecha_pago":"02-01-2025","descripcion":"x"}','{"8":1}')$q$]);
INSERT INTO storage.objects (bucket_id, name, owner) VALUES ('cargas-csv', '1/2026-11-11_factores_2025.csv', auth.uid());
SELECT 'María sube factores_2025.csv a su carpeta → OK, permitido' AS resultado;
RESET ROLE;

\echo '== S2 · Andrés Soto (analista, Corredora Y) intenta ver y cambiar datos de la Corredora X (HU-02) =='
SELECT t_como('22222222-2222-2222-2222-222222222222') \gset
SET ROLE authenticated;
SELECT coalesce('Corredora ' || chr(87 + corredor_id), 'Bolsa (oficial)') AS version_visible, count(*) AS calificaciones
  FROM calificaciones GROUP BY corredor_id ORDER BY corredor_id NULLS FIRST;
SELECT count(*) AS filas_jeep_visibles FROM v_grilla_calificaciones WHERE instrumento = 'JEEP';
SELECT t_debe_fallar('Andrés modifica el factor 8 de JEEP (Corredora X)', ARRAY[
  $q$UPDATE factores SET factor = 0 WHERE columna = 8 AND calificacion_id IN (SELECT id FROM calificaciones WHERE instrumento = 'JEEP')$q$])
UNION ALL SELECT t_debe_fallar('Andrés elimina JEEP (Corredora X)', ARRAY[
  $q$DELETE FROM calificaciones WHERE instrumento = 'JEEP'$q$])
UNION ALL SELECT t_debe_fallar('Andrés lista los CSV de la Corredora X', ARRAY[
  $q$SELECT 1 FROM storage.objects WHERE name LIKE '1/%'$q$]);
RESET ROLE;

\echo '== S3 · Jorge Silva (auditor): ve todo, no modifica nada =='
SELECT t_como('33333333-3333-3333-3333-333333333333') \gset
SET ROLE authenticated;
SELECT (SELECT count(*) FROM calificaciones) AS calificaciones_visibles,
       (SELECT count(*) FROM bitacora)       AS registros_bitacora_visibles,
       (SELECT count(*) FROM usuarios)       AS usuarios_visibles;
SELECT t_debe_fallar('Jorge ingresa una calificación', ARRAY[
  $q$INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
     VALUES (2025,'AC','AIG','2025-08-02',140001,NULL,'AUDITOR','MANUAL',auth.uid())$q$])
UNION ALL SELECT t_debe_fallar('Jorge elimina calificaciones', ARRAY[$q$DELETE FROM calificaciones$q$])
UNION ALL SELECT t_debe_fallar('Jorge borra la bitácora', ARRAY[$q$DELETE FROM bitacora$q$]);
RESET ROLE;

\echo '== S4 · Paula Díaz (administradora) SIN segundo factor (aal1) =='
SELECT t_como('44444444-4444-4444-4444-444444444444', 'aal1') \gset
SET ROLE authenticated;
SELECT (SELECT count(*) FROM calificaciones) AS calificaciones_visibles, (SELECT count(*) FROM bitacora) AS bitacora_visible;
SELECT t_debe_fallar('Paula publica una calificación oficial sin MFA', ARRAY[
  $q$INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
     VALUES (2025,'AC','AIG','2025-09-01',140002,NULL,'OFICIAL','SISTEMA',auth.uid())$q$]);
RESET ROLE;

\echo '== S5 · Paula Díaz (administradora) CON segundo factor (aal2) =='
SELECT t_como('44444444-4444-4444-4444-444444444444', 'aal2') \gset
SET ROLE authenticated;
SELECT coalesce('Corredora ' || chr(87 + corredor_id), 'Bolsa (oficial)') AS version_visible, count(*) AS calificaciones
  FROM calificaciones GROUP BY corredor_id ORDER BY corredor_id NULLS FIRST;
INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
VALUES (2025,'AC','AIG','2025-09-01',140002,NULL,'DIVIDENDO OFICIAL','SISTEMA',auth.uid());
SELECT 'Paula publica la calificación oficial AIG 01-09-2025 → OK, permitido' AS resultado;
SELECT t_debe_fallar('Paula modifica el ajuste de la Corredora Y', ARRAY[
  $q$UPDATE calificaciones SET descripcion = 'X' WHERE corredor_id = 2$q$])
UNION ALL SELECT t_debe_fallar('Paula elimina un usuario', ARRAY[
  $q$DELETE FROM usuarios WHERE id = '66666666-6666-6666-6666-666666666666'$q$])
UNION ALL SELECT t_debe_fallar('Paula elimina un catálogo (columna SII 37)', ARRAY[
  $q$DELETE FROM columnas_sii WHERE numero = 37$q$]);
UPDATE usuarios SET activo = false WHERE id = '22222222-2222-2222-2222-222222222222';
SELECT 'Paula desactiva a Andrés Soto → OK, permitido' AS resultado;
RESET ROLE;

\echo '== S6 · Andrés Soto después de ser desactivado, Camila Reyes (inactiva) y usuario anónimo =='
SELECT t_como('22222222-2222-2222-2222-222222222222') \gset
SET ROLE authenticated;
SELECT 'Andrés (desactivado)' AS usuario, count(*) AS calificaciones_visibles FROM calificaciones;
RESET ROLE;
SELECT t_como('66666666-6666-6666-6666-666666666666') \gset
SET ROLE authenticated;
SELECT 'Camila (inactiva)' AS usuario, count(*) AS calificaciones_visibles FROM calificaciones;
RESET ROLE;
SELECT t_como(NULL) \gset
SET ROLE anon;
SELECT t_debe_fallar('Usuario anónimo lee calificaciones', ARRAY[$q$SELECT 1 FROM calificaciones$q$]);
RESET ROLE;

\echo '== S7 · La bitácora registró las acciones hechas con RLS activo =='
SELECT b.id, u.nombre AS usuario, b.accion, b.origen, left(coalesce(b.valor_nuevo, b.valor_anterior)::text, 60) AS detalle
  FROM bitacora b LEFT JOIN usuarios u ON u.id = b.usuario_id
 WHERE b.usuario_id IN ('11111111-1111-1111-1111-111111111111', '44444444-4444-4444-4444-444444444444')
   AND b.id > 4 ORDER BY b.id;

DROP FUNCTION public.t_como(text, text);
DROP FUNCTION public.t_debe_fallar(text, text[]);
