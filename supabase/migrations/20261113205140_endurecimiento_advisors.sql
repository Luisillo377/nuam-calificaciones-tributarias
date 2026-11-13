-- =====================================================================
-- Endurecimiento según los advisors de Supabase (13-nov-2026), sobre el
-- esquema EV2 ya aplicado. No cambia reglas de negocio ni la matriz RLS:
-- quién ve y modifica qué sigue igual (Figura 4 del informe EV2).
-- =====================================================================

-- ---------- 1. EXECUTE: nadie llama por la API a funciones internas -----
-- anon y authenticated heredan EXECUTE de PUBLIC; el REVOKE ... FROM anon de la
-- migración anterior no alcanzaba. Los triggers siguen disparándose: Postgres
-- no revisa EXECUTE al disparar un trigger, solo al llamar la función.
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA public FROM PUBLIC, anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;

-- Lo que sí necesita el rol authenticated:
--  * funciones de rol: las evalúan las políticas RLS con el rol del usuario
--  * cálculo (vista previa de HU-06/HU-13) e ingreso por montos (HU-06)
GRANT EXECUTE ON FUNCTION mi_corredor(), mi_rol(), es_admin(), es_auditor(), es_analista() TO authenticated;
GRANT EXECUTE ON FUNCTION calcular_factores(jsonb), ingresar_por_montos(jsonb, jsonb) TO authenticated;

-- ---------- 2. search_path fijo (lint 0011) -----------------------------
ALTER FUNCTION calcular_factores(jsonb)               SET search_path = public;
ALTER FUNCTION ingresar_por_montos(jsonb, jsonb)      SET search_path = public;
ALTER FUNCTION fn_foto_calificacion(bigint)           SET search_path = public;
ALTER FUNCTION tg_bitacora_inalterable()              SET search_path = public;

-- ---------- 3. factores: una política por acción (lint 0006) -------------
-- fact_write era FOR ALL y también se evaluaba en cada SELECT junto a fact_select.
-- Se separa en INSERT / UPDATE / DELETE con el mismo predicado: el resultado
-- visible es idéntico (fact_select ya cubría todo lo que fact_write dejaba ver).
DROP POLICY fact_write ON factores;

CREATE POLICY fact_insert ON factores FOR INSERT TO authenticated
  WITH CHECK (EXISTS (SELECT 1 FROM calificaciones c WHERE c.id = factores.calificacion_id
    AND (((SELECT es_analista()) AND c.corredor_id = (SELECT mi_corredor())) OR ((SELECT es_admin()) AND c.corredor_id IS NULL))));

CREATE POLICY fact_update ON factores FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM calificaciones c WHERE c.id = factores.calificacion_id
    AND (((SELECT es_analista()) AND c.corredor_id = (SELECT mi_corredor())) OR ((SELECT es_admin()) AND c.corredor_id IS NULL))))
  WITH CHECK (EXISTS (SELECT 1 FROM calificaciones c WHERE c.id = factores.calificacion_id
    AND (((SELECT es_analista()) AND c.corredor_id = (SELECT mi_corredor())) OR ((SELECT es_admin()) AND c.corredor_id IS NULL))));

CREATE POLICY fact_delete ON factores FOR DELETE TO authenticated
  USING (EXISTS (SELECT 1 FROM calificaciones c WHERE c.id = factores.calificacion_id
    AND (((SELECT es_analista()) AND c.corredor_id = (SELECT mi_corredor())) OR ((SELECT es_admin()) AND c.corredor_id IS NULL))));

-- ---------- 4. Índices en claves foráneas que usan las pantallas (lint 0001)
-- Solo las que sirven a consultas reales o a los JOIN de las políticas.
-- Las FK hacia catálogos (mercados, columnas_sii) no se indexan: son tablas
-- de decenas de filas que nunca se borran.
CREATE INDEX IF NOT EXISTS ix_calif_instrumento   ON calificaciones (instrumento);           -- búsqueda por nemo (HU-05)
CREATE INDEX IF NOT EXISTS ix_calif_creado_por    ON calificaciones (creado_por);
CREATE INDEX IF NOT EXISTS ix_calif_carga         ON calificaciones (carga_id) WHERE carga_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS ix_bitacora_usuario    ON bitacora (usuario_id);                   -- filtro por usuario (HU-03)
CREATE INDEX IF NOT EXISTS ix_bitacora_corredor   ON bitacora (corredor_id);
CREATE INDEX IF NOT EXISTS ix_cargas_corredor     ON cargas_masivas (corredor_id);            -- política carga_select
CREATE INDEX IF NOT EXISTS ix_cargas_usuario      ON cargas_masivas (usuario_id);
CREATE INDEX IF NOT EXISTS ix_usuarios_corredor   ON usuarios (corredor_id);                  -- administración de cuentas (HU-04)
