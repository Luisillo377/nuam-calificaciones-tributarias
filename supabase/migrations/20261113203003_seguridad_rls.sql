-- Origen: docs/02_diseno/sql/05_seguridad_rls.sql (EV2), adaptado a Supabase real:
--   * se quita ALTER TABLE storage.objects ENABLE RLS (Supabase ya la trae activa y la tabla no es del rol de migraciones)
--   * se crea el bucket privado cargas-csv
--   * se quita EXECUTE a anon en todas las funciones de public (Supabase lo concede por defecto)
-- =====================================================================
-- 05 · Autorización: funciones de rol y políticas RLS
--      Implementa la matriz de la Figura 4 del informe EV2 (RF-08, RF-15,
--      RNF-01, RNF-04, RNF-05). Se ejecuta después de 01 y 02.
-- =====================================================================

-- ---------- Funciones auxiliares (SECURITY DEFINER, search_path fijo) --
-- Leen la tabla maestra usuarios; un usuario inactivo no tiene rol ni corredora.
CREATE OR REPLACE FUNCTION mi_corredor() RETURNS integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT corredor_id FROM usuarios WHERE id = auth.uid() AND activo
$$;

CREATE OR REPLACE FUNCTION mi_rol() RETURNS rol_usuario
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT rol FROM usuarios WHERE id = auth.uid() AND activo
$$;

-- Elevación de privilegios: rol administrador en la tabla maestra Y token con segundo factor (aal2)
CREATE OR REPLACE FUNCTION es_admin() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT coalesce(mi_rol() = 'administrador' AND (auth.jwt() ->> 'aal') = 'aal2', false)
$$;

CREATE OR REPLACE FUNCTION es_auditor() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT coalesce(mi_rol() = 'auditor', false)
$$;

CREATE OR REPLACE FUNCTION es_analista() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT coalesce(mi_rol() = 'analista', false)
$$;

REVOKE ALL ON FUNCTION mi_corredor(), mi_rol(), es_admin(), es_auditor(), es_analista() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION mi_corredor(), mi_rol(), es_admin(), es_auditor(), es_analista() TO authenticated;

-- ---------- Privilegios base: anon no recibe nada; RLS filtra a authenticated
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon, authenticated;
GRANT SELECT ON corredores, mercados, instrumentos, columnas_sii, usuarios, calificaciones, factores,
                cargas_masivas, bitacora, v_grilla_calificaciones TO authenticated;
GRANT INSERT, UPDATE, DELETE ON calificaciones, factores TO authenticated;
GRANT INSERT ON cargas_masivas, instrumentos TO authenticated;
GRANT INSERT, UPDATE ON corredores, mercados, columnas_sii TO authenticated;
GRANT UPDATE ON instrumentos TO authenticated;
GRANT INSERT ON usuarios TO authenticated;
GRANT UPDATE (rol, corredor_id, activo) ON usuarios TO authenticated;      -- solo estas columnas
GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO authenticated;
GRANT EXECUTE ON FUNCTION calcular_factores(jsonb), ingresar_por_montos(jsonb, jsonb) TO authenticated;
-- bitacora: sin INSERT/UPDATE/DELETE para ningún rol; la escriben los triggers SECURITY DEFINER

-- ---------- RLS activa en TODAS las tablas ------------------------------
ALTER TABLE corredores     ENABLE ROW LEVEL SECURITY;
ALTER TABLE mercados       ENABLE ROW LEVEL SECURITY;
ALTER TABLE instrumentos   ENABLE ROW LEVEL SECURITY;
ALTER TABLE columnas_sii   ENABLE ROW LEVEL SECURITY;
ALTER TABLE usuarios       ENABLE ROW LEVEL SECURITY;
ALTER TABLE cargas_masivas ENABLE ROW LEVEL SECURITY;
ALTER TABLE calificaciones ENABLE ROW LEVEL SECURITY;
ALTER TABLE factores       ENABLE ROW LEVEL SECURITY;
ALTER TABLE bitacora       ENABLE ROW LEVEL SECURITY;

-- Rendimiento: las funciones de rol y auth.uid() van dentro de (SELECT ...) para que PostgreSQL las
-- evalúe una vez por consulta (initPlan) y no una vez por fila (recomendación de Supabase para RLS).
-- ---------- calificaciones ---------------------------------------------
CREATE POLICY calif_select ON calificaciones FOR SELECT TO authenticated USING (
  ((SELECT es_analista()) AND (corredor_id = (SELECT mi_corredor()) OR corredor_id IS NULL))
  OR ((SELECT es_admin()) AND corredor_id IS NULL)
  OR (SELECT es_auditor()));
CREATE POLICY calif_insert ON calificaciones FOR INSERT TO authenticated WITH CHECK (
  ((SELECT es_analista()) AND corredor_id = (SELECT mi_corredor()) AND creado_por = (SELECT auth.uid()))
  OR ((SELECT es_admin()) AND corredor_id IS NULL AND creado_por = (SELECT auth.uid())));
CREATE POLICY calif_update ON calificaciones FOR UPDATE TO authenticated
  USING      (((SELECT es_analista()) AND corredor_id = (SELECT mi_corredor())) OR ((SELECT es_admin()) AND corredor_id IS NULL))
  WITH CHECK (((SELECT es_analista()) AND corredor_id = (SELECT mi_corredor())) OR ((SELECT es_admin()) AND corredor_id IS NULL));
CREATE POLICY calif_delete ON calificaciones FOR DELETE TO authenticated USING (
  ((SELECT es_analista()) AND corredor_id = (SELECT mi_corredor())) OR ((SELECT es_admin()) AND corredor_id IS NULL));

-- ---------- factores: mismos permisos que su calificación ---------------
CREATE POLICY fact_select ON factores FOR SELECT TO authenticated USING (
  EXISTS (SELECT 1 FROM calificaciones c WHERE c.id = factores.calificacion_id));   -- hereda calif_select
CREATE POLICY fact_write ON factores FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM calificaciones c WHERE c.id = factores.calificacion_id
                   AND (((SELECT es_analista()) AND c.corredor_id = (SELECT mi_corredor())) OR ((SELECT es_admin()) AND c.corredor_id IS NULL))))
  WITH CHECK (EXISTS (SELECT 1 FROM calificaciones c WHERE c.id = factores.calificacion_id
                   AND (((SELECT es_analista()) AND c.corredor_id = (SELECT mi_corredor())) OR ((SELECT es_admin()) AND c.corredor_id IS NULL))));

-- ---------- cargas_masivas ---------------------------------------------
CREATE POLICY carga_select ON cargas_masivas FOR SELECT TO authenticated USING (
  ((SELECT es_analista()) AND corredor_id = (SELECT mi_corredor())) OR ((SELECT es_admin()) AND usuario_id = (SELECT auth.uid())) OR (SELECT es_auditor()));
CREATE POLICY carga_insert ON cargas_masivas FOR INSERT TO authenticated WITH CHECK (
  usuario_id = (SELECT auth.uid())
  AND (((SELECT es_analista()) AND corredor_id = (SELECT mi_corredor())) OR ((SELECT es_admin()) AND corredor_id IS NULL)));

-- ---------- bitacora: solo lectura para admin y auditor -----------------
CREATE POLICY bitacora_select ON bitacora FOR SELECT TO authenticated USING ((SELECT es_admin()) OR (SELECT es_auditor()));

-- ---------- usuarios ----------------------------------------------------
CREATE POLICY usuarios_select ON usuarios FOR SELECT TO authenticated USING (
  id = (SELECT auth.uid()) OR (SELECT es_admin()) OR (SELECT es_auditor()));
CREATE POLICY usuarios_insert ON usuarios FOR INSERT TO authenticated WITH CHECK ((SELECT es_admin()));
CREATE POLICY usuarios_update ON usuarios FOR UPDATE TO authenticated USING ((SELECT es_admin())) WITH CHECK ((SELECT es_admin()));
-- sin política DELETE: las cuentas se desactivan, no se borran (Ley 19.628)

-- ---------- instrumentos ------------------------------------------------
CREATE POLICY instr_select ON instrumentos FOR SELECT TO authenticated USING ((SELECT mi_rol()) IS NOT NULL);
CREATE POLICY instr_insert ON instrumentos FOR INSERT TO authenticated WITH CHECK (
  ((SELECT es_analista()) AND inscrito = false) OR (SELECT es_admin()));
CREATE POLICY instr_update ON instrumentos FOR UPDATE TO authenticated USING ((SELECT es_admin())) WITH CHECK ((SELECT es_admin()));

-- ---------- catálogos ---------------------------------------------------
CREATE POLICY corr_select ON corredores   FOR SELECT TO authenticated USING ((SELECT mi_rol()) IS NOT NULL);
CREATE POLICY merc_select ON mercados     FOR SELECT TO authenticated USING ((SELECT mi_rol()) IS NOT NULL);
CREATE POLICY cols_select ON columnas_sii FOR SELECT TO authenticated USING ((SELECT mi_rol()) IS NOT NULL);
-- El administrador agrega y corrige catálogos, pero no los borra (matriz RLS, Figura 4): sin política DELETE.
CREATE POLICY corr_admin_ins ON corredores   FOR INSERT TO authenticated WITH CHECK ((SELECT es_admin()));
CREATE POLICY corr_admin_upd ON corredores   FOR UPDATE TO authenticated USING ((SELECT es_admin())) WITH CHECK ((SELECT es_admin()));
CREATE POLICY merc_admin_ins ON mercados     FOR INSERT TO authenticated WITH CHECK ((SELECT es_admin()));
CREATE POLICY merc_admin_upd ON mercados     FOR UPDATE TO authenticated USING ((SELECT es_admin())) WITH CHECK ((SELECT es_admin()));
CREATE POLICY cols_admin_ins ON columnas_sii FOR INSERT TO authenticated WITH CHECK ((SELECT es_admin()));
CREATE POLICY cols_admin_upd ON columnas_sii FOR UPDATE TO authenticated USING ((SELECT es_admin())) WITH CHECK ((SELECT es_admin()));

-- ---------- Storage: bucket privado cargas-csv --------------------------
-- Ruta {corredor_id}/{fecha}_{archivo}.csv; la Bolsa usa la carpeta "bolsa".
CREATE POLICY csv_select ON storage.objects FOR SELECT TO authenticated USING (
  bucket_id = 'cargas-csv' AND (
    ((SELECT es_analista()) AND (storage.foldername(name))[1] = (SELECT mi_corredor())::text)
    OR ((SELECT es_admin()) AND (storage.foldername(name))[1] = 'bolsa')
    OR (SELECT es_auditor())));
CREATE POLICY csv_insert ON storage.objects FOR INSERT TO authenticated WITH CHECK (
  bucket_id = 'cargas-csv' AND lower(name) LIKE '%.csv' AND (
    ((SELECT es_analista()) AND (storage.foldername(name))[1] = (SELECT mi_corredor())::text)
    OR ((SELECT es_admin()) AND (storage.foldername(name))[1] = 'bolsa')));
-- sin UPDATE ni DELETE: el archivo original se conserva como respaldo de la carga

-- ---------- Bucket privado para los CSV originales (HU-11, HU-13) ---------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('cargas-csv', 'cargas-csv', false, 10485760, ARRAY['text/csv', 'application/vnd.ms-excel'])
ON CONFLICT (id) DO NOTHING;

-- ---------- Endurecimiento: anon no ejecuta ninguna función de negocio -----
-- Supabase concede EXECUTE a anon de forma explícita (no solo vía PUBLIC), así que
-- el REVOKE ... FROM PUBLIC de arriba no basta.
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA public FROM anon;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE EXECUTE ON FUNCTIONS FROM anon;
