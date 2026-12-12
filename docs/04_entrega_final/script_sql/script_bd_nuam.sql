-- =====================================================================
-- Script SQL único (DDL + DML) · Mantenedor de Calificaciones Tributarias nuam
-- Asignatura: INACAP TIHV43 · Entrega Final (EVA 4, ítem 5 y sección 4.2)
-- Fecha (última migración): 2026-12-12 (20261212120000_quitar_llave_vigente.sql)
-- Contenido: 34 migraciones de supabase/migrations/ en orden + supabase/seed.sql
-- Regenerar con: npm run db:script
--
-- REQUISITOS ANTES DE EJECUTAR (en un proyecto Supabase nuevo):
--   1. Crear los 4 usuarios ficticios en Authentication -> Users -> Add user
--      (con "Auto Confirm User" marcado y contraseñas propias; nunca en git):
--        · maria.perez@corredorax.cl   (analista · Corredora X)
--        · andres.soto@corredoray.cl   (analista · Corredora Y)
--        · jorge.silva@nuam.example    (auditor)
--        · paula.diaz@nuam.example     (administrador)
--   2. Ejecutar este archivo completo en SQL Editor -> New query -> Run.
-- =====================================================================

-- ===== 20261113202944_modelo.sql =====
-- Origen: docs/02_diseno/sql/01_modelo.sql (EV2). Copia fiel; cambios futuros van en migraciones nuevas.
-- =====================================================================
-- 01 · Modelo de datos · Mantenedor de Calificaciones Tributarias nuam
--      PostgreSQL 15 (Supabase). Corresponde a la Figura 3 del informe EV2.
-- =====================================================================

CREATE TYPE rol_usuario  AS ENUM ('analista', 'administrador', 'auditor');
CREATE TYPE origen_calif AS ENUM ('SISTEMA', 'MANUAL', 'ARCHIVO');

-- ---------- Catálogos -------------------------------------------------
CREATE TABLE corredores (
  id            serial       PRIMARY KEY,
  rut           varchar(12)  NOT NULL UNIQUE,
  razon_social  varchar(120) NOT NULL,
  activo        boolean      NOT NULL DEFAULT true
);

CREATE TABLE mercados (
  codigo              char(2)     PRIMARY KEY,           -- código de 2 caracteres del mockup (hallazgo 4)
  nombre              varchar(30) NOT NULL,
  declaracion         varchar(6)  NOT NULL CHECK (declaracion IN ('DJ1949', 'DJ1922')),
  calculo_automatico  boolean     NOT NULL DEFAULT false -- en esta versión solo acciones (AC)
);

CREATE TABLE instrumentos (
  nemo      varchar(20)  PRIMARY KEY,
  mercado   char(2)      NOT NULL REFERENCES mercados (codigo) ON UPDATE CASCADE ON DELETE RESTRICT,
  nombre    varchar(120),
  inscrito  boolean      NOT NULL DEFAULT true
);

CREATE TABLE columnas_sii (
  numero              smallint     PRIMARY KEY CHECK (numero BETWEEN 8 AND 37),
  nombre_oficial      varchar(160) NOT NULL,
  tipo                varchar(8)   NOT NULL CHECK (tipo IN ('FACTOR', 'CREDITO')),
  en_suma_validacion  boolean      NOT NULL DEFAULT false   -- true para 8 a 16 (RF-06)
);

-- ---------- Usuarios ---------------------------------------------------
CREATE TABLE usuarios (
  id                 uuid         PRIMARY KEY REFERENCES auth.users (id) ON DELETE RESTRICT,
  rut                varchar(12)  NOT NULL UNIQUE,
  nombre             varchar(100) NOT NULL,
  correo             varchar(120) NOT NULL,
  rol                rol_usuario  NOT NULL,
  corredor_id        integer      REFERENCES corredores (id) ON DELETE RESTRICT,
  activo             boolean      NOT NULL DEFAULT true,
  consentimiento_en  timestamptz,
  creado_en          timestamptz  NOT NULL DEFAULT now(),
  -- un analista siempre pertenece a una corredora; admin y auditor no
  CONSTRAINT ck_usuarios_corredor CHECK ((rol = 'analista') = (corredor_id IS NOT NULL))
);

-- ---------- Cargas masivas (archivo original en Supabase Storage) ------
CREATE TABLE cargas_masivas (
  id              bigint       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tipo            varchar(6)   NOT NULL CHECK (tipo IN ('FACTOR', 'MONTO')),
  nombre_archivo  varchar(200) NOT NULL,
  ruta_storage    text         NOT NULL,          -- bucket cargas-csv: {corredor_id}/{archivo}
  filas_total     integer      NOT NULL CHECK (filas_total >= 0),
  filas_error     integer      NOT NULL DEFAULT 0 CHECK (filas_error >= 0),
  estado          varchar(10)  NOT NULL CHECK (estado IN ('VALIDADA', 'GRABADA', 'RECHAZADA')),
  usuario_id      uuid         NOT NULL REFERENCES usuarios (id) ON DELETE RESTRICT,
  corredor_id     integer      REFERENCES corredores (id) ON DELETE RESTRICT,   -- NULL = carga oficial de la Bolsa
  creado_en       timestamptz  NOT NULL DEFAULT now()
);

-- ---------- Calificaciones y factores ----------------------------------
CREATE TABLE calificaciones (
  id                       bigint        GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  ejercicio                smallint      NOT NULL CHECK (ejercicio BETWEEN 2000 AND 2100),
  mercado                  char(2)       NOT NULL REFERENCES mercados (codigo) ON UPDATE CASCADE ON DELETE RESTRICT,
  instrumento              varchar(20)   NOT NULL REFERENCES instrumentos (nemo) ON UPDATE CASCADE ON DELETE RESTRICT,
  fecha_pago               date          NOT NULL,
  secuencia_evento         integer       NOT NULL CHECK (secuencia_evento > 0),
  corredor_id              integer       REFERENCES corredores (id) ON DELETE RESTRICT,   -- NULL = versión oficial de la Bolsa
  descripcion              varchar(200)  NOT NULL,
  isfut                    boolean       NOT NULL DEFAULT false,
  factor_actualizacion     numeric(18,8) NOT NULL DEFAULT 0,
  origen                   origen_calif  NOT NULL,
  calificacion_oficial_id  bigint        REFERENCES calificaciones (id) ON DELETE RESTRICT, -- ajuste local de una oficial (RF-08)
  carga_id                 bigint        REFERENCES cargas_masivas (id) ON DELETE RESTRICT,
  creado_por               uuid          NOT NULL REFERENCES usuarios (id) ON DELETE RESTRICT,
  creado_en                timestamptz   NOT NULL DEFAULT now(),
  modificado_en            timestamptz,
  -- llave de negocio (RF-11): la carga masiva actualiza en vez de duplicar
  CONSTRAINT uq_calificacion_llave UNIQUE NULLS NOT DISTINCT
    (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id),
  -- solo un ajuste de corredora puede apuntar a una versión oficial
  CONSTRAINT ck_ajuste_local CHECK (calificacion_oficial_id IS NULL OR corredor_id IS NOT NULL),
  -- el origen ARCHIVO siempre tiene su carga asociada
  CONSTRAINT ck_origen_archivo CHECK ((origen = 'ARCHIVO') = (carga_id IS NOT NULL))
);

CREATE TABLE factores (
  calificacion_id  bigint        NOT NULL REFERENCES calificaciones (id) ON DELETE CASCADE,  -- composición 1:N
  columna          smallint      NOT NULL REFERENCES columnas_sii (numero) ON DELETE RESTRICT,
  monto            numeric(18,8),                                                            -- solo en ingreso por montos
  factor           numeric(18,8) NOT NULL CHECK (factor BETWEEN 0 AND 1),
  PRIMARY KEY (calificacion_id, columna)
);

-- ---------- Bitácora de solo inserción (RF-17, RNF-05) ------------------
CREATE TABLE bitacora (
  id               bigint        GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  fecha_hora       timestamptz   NOT NULL DEFAULT now(),
  usuario_id       uuid          REFERENCES usuarios (id) ON DELETE RESTRICT,
  corredor_id      integer       REFERENCES corredores (id) ON DELETE RESTRICT,
  accion           varchar(6)    NOT NULL CHECK (accion IN ('INSERT', 'UPDATE', 'DELETE')),
  origen           origen_calif,
  calificacion_id  bigint,        -- sin FK a propósito: el registro sobrevive a la eliminación
  valor_anterior   jsonb,
  valor_nuevo      jsonb
);

-- ---------- Índices para las consultas de la grilla y la bitácora -------
CREATE INDEX ix_calif_filtros    ON calificaciones (corredor_id, mercado, ejercicio);
CREATE INDEX ix_calif_oficial    ON calificaciones (calificacion_oficial_id) WHERE calificacion_oficial_id IS NOT NULL;
CREATE INDEX ix_bitacora_calif   ON bitacora (calificacion_id);
CREATE INDEX ix_bitacora_fecha   ON bitacora (fecha_hora DESC);
CREATE INDEX ix_bitacora_jsonb   ON bitacora USING gin (valor_nuevo jsonb_path_ops);

-- ===== 20261113202950_logica.sql =====
-- Origen: docs/02_diseno/sql/02_logica.sql (EV2). Copia fiel.
-- =====================================================================
-- 02 · Lógica en la base: cálculo, validación, ingreso, bitácora y vista
-- =====================================================================

-- ---------- Cálculo de factores (RF-05, RNF-02) ------------------------
-- Factor i = Monto i / (Monto 8 + ... + Monto 19), redondeado a 8 decimales.
CREATE OR REPLACE FUNCTION calcular_factores(p_montos jsonb)
RETURNS TABLE (columna smallint, monto numeric(18,8), factor numeric(18,8))
LANGUAGE plpgsql STABLE AS $$
DECLARE
  v_total numeric;
BEGIN
  IF EXISTS (SELECT 1 FROM jsonb_each_text(p_montos) WHERE value::numeric < 0) THEN
    RAISE EXCEPTION 'MONTO_NEGATIVO: los montos no pueden ser negativos' USING ERRCODE = '22003';
  END IF;
  SELECT coalesce(sum(value::numeric), 0) INTO v_total
    FROM jsonb_each_text(p_montos) WHERE key::int BETWEEN 8 AND 19;
  IF v_total = 0 THEN
    RAISE EXCEPTION 'MONTOS_EN_CERO: los montos de las columnas 8 a 19 suman cero; no se pueden calcular los factores'
      USING ERRCODE = '22012';
  END IF;
  RETURN QUERY
    SELECT c.numero,
           coalesce((p_montos ->> c.numero::text)::numeric, 0)::numeric(18,8),
           round(coalesce((p_montos ->> c.numero::text)::numeric, 0) / v_total, 8)::numeric(18,8)
      FROM columnas_sii c
     ORDER BY c.numero;
END $$;

-- ---------- Validación: suma de factores 8 a 16 <= 1 (RF-06) -----------
-- Trigger de restricción DIFERIDO: se evalúa al confirmar la transacción,
-- cuando ya están grabados los 30 factores de la calificación.
-- SECURITY DEFINER: la suma debe ver todos los factores de la calificación, sin el filtro de RLS
-- (además evita evaluar las políticas por cada fila; ver prueba de rendimiento R2).
CREATE OR REPLACE FUNCTION tg_validar_suma_factores() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_suma numeric;
BEGIN
  SELECT coalesce(sum(f.factor), 0) INTO v_suma
    FROM factores f JOIN columnas_sii c ON c.numero = f.columna AND c.en_suma_validacion
   WHERE f.calificacion_id = NEW.calificacion_id;
  IF v_suma > 1 THEN
    RAISE EXCEPTION 'SUMA_FACTORES: la suma de los factores 8 al 16 es % y no puede superar 1',
      replace(v_suma::numeric(18,8)::text, '.', ',') USING ERRCODE = '23514';
  END IF;
  RETURN NULL;
END $$;

CREATE CONSTRAINT TRIGGER ct_validar_suma_factores
  AFTER INSERT OR UPDATE ON factores
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW WHEN (NEW.columna BETWEEN 8 AND 16)   -- solo las columnas que entran en la suma (columnas_sii.en_suma_validacion)
  EXECUTE FUNCTION tg_validar_suma_factores();

-- ---------- Ingreso por montos (HU-06, RF-04, RF-05) --------------------
CREATE SEQUENCE seq_evento_no_inscrito START 100000809;   -- secuencia > 10.000 para instrumentos no inscritos

CREATE OR REPLACE FUNCTION ingresar_por_montos(p_cabecera jsonb, p_montos jsonb)
RETURNS bigint
LANGUAGE plpgsql SECURITY INVOKER AS $$
DECLARE
  v_uid      uuid := auth.uid();
  v_corredor integer;
  v_nemo     varchar(20) := upper(p_cabecera ->> 'instrumento');
  v_merc     char(2)     := p_cabecera ->> 'mercado';
  v_sec      integer     := (p_cabecera ->> 'secuencia_evento')::integer;
  v_id       bigint;
BEGIN
  SELECT corredor_id INTO v_corredor FROM usuarios WHERE id = v_uid AND activo;
  IF NOT EXISTS (SELECT 1 FROM instrumentos WHERE nemo = v_nemo) THEN
    INSERT INTO instrumentos (nemo, mercado, nombre, inscrito) VALUES (v_nemo, v_merc, p_cabecera ->> 'descripcion', false);
    v_sec := nextval('seq_evento_no_inscrito');
  END IF;
  INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                              descripcion, isfut, factor_actualizacion, origen, creado_por)
  VALUES ((p_cabecera ->> 'ejercicio')::smallint, v_merc, v_nemo, to_date(p_cabecera ->> 'fecha_pago', 'DD-MM-YYYY'),
          v_sec, v_corredor, p_cabecera ->> 'descripcion', coalesce((p_cabecera ->> 'isfut')::boolean, false),
          coalesce((p_cabecera ->> 'factor_actualizacion')::numeric, 0), 'MANUAL', v_uid)
  RETURNING id INTO v_id;
  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT v_id, cf.columna, cf.monto, cf.factor FROM calcular_factores(p_montos) cf;
  RETURN v_id;
END $$;

-- ---------- Bitácora por triggers (RF-17, RNF-05) ----------------------
CREATE OR REPLACE FUNCTION fn_foto_calificacion(p_id bigint) RETURNS jsonb
LANGUAGE sql STABLE AS $$
  SELECT to_jsonb(c) - 'creado_en' - 'modificado_en'
         || jsonb_build_object('factores',
              (SELECT coalesce(jsonb_object_agg(f.columna, f.factor ORDER BY f.columna) FILTER (WHERE f.factor <> 0), '{}'::jsonb)
                 FROM factores f WHERE f.calificacion_id = c.id))
    FROM calificaciones c WHERE c.id = p_id
$$;

CREATE OR REPLACE FUNCTION tg_bitacora_insert() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  INSERT INTO bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
  VALUES (auth.uid(), NEW.corredor_id, 'INSERT', NEW.origen, NEW.id, NULL, fn_foto_calificacion(NEW.id));
  RETURN NULL;
END $$;
-- diferido: al confirmar, los factores ya existen y quedan en la foto
CREATE CONSTRAINT TRIGGER ct_bitacora_insert AFTER INSERT ON calificaciones
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION tg_bitacora_insert();

CREATE OR REPLACE FUNCTION tg_bitacora_delete() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  INSERT INTO bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
  VALUES (auth.uid(), OLD.corredor_id, 'DELETE', OLD.origen, OLD.id, fn_foto_calificacion(OLD.id), NULL);
  RETURN OLD;
END $$;
-- BEFORE: la foto se toma antes de que ON DELETE CASCADE borre los factores
CREATE TRIGGER tr_bitacora_delete BEFORE DELETE ON calificaciones
  FOR EACH ROW EXECUTE FUNCTION tg_bitacora_delete();

CREATE OR REPLACE FUNCTION tg_calificacion_update() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_ant jsonb; v_nue jsonb;
BEGIN
  NEW.modificado_en := now();
  SELECT jsonb_object_agg(o.key, o.value), jsonb_object_agg(o.key, n.value) INTO v_ant, v_nue
    FROM jsonb_each(to_jsonb(OLD) - 'modificado_en') o
    JOIN jsonb_each(to_jsonb(NEW) - 'modificado_en') n USING (key)
   WHERE o.value IS DISTINCT FROM n.value;
  IF v_ant IS NOT NULL THEN
    INSERT INTO bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
    VALUES (auth.uid(), NEW.corredor_id, 'UPDATE', NEW.origen, NEW.id, v_ant, v_nue);
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER tr_calificacion_update BEFORE UPDATE ON calificaciones
  FOR EACH ROW EXECUTE FUNCTION tg_calificacion_update();

CREATE OR REPLACE FUNCTION tg_bitacora_factor_update() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_c calificaciones%ROWTYPE;
BEGIN
  IF OLD.factor IS DISTINCT FROM NEW.factor OR OLD.monto IS DISTINCT FROM NEW.monto THEN
    SELECT * INTO v_c FROM calificaciones WHERE id = NEW.calificacion_id;
    INSERT INTO bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
    VALUES (auth.uid(), v_c.corredor_id, 'UPDATE', v_c.origen, NEW.calificacion_id,
            jsonb_build_object('columna', OLD.columna, 'monto', OLD.monto, 'factor', OLD.factor),
            jsonb_build_object('columna', NEW.columna, 'monto', NEW.monto, 'factor', NEW.factor));
    UPDATE calificaciones SET modificado_en = now() WHERE id = NEW.calificacion_id;  -- RF-07
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER tr_bitacora_factor_update AFTER UPDATE ON factores
  FOR EACH ROW EXECUTE FUNCTION tg_bitacora_factor_update();

-- Inalterabilidad: nadie, ni siquiera el dueño de la tabla, modifica o borra la bitácora
CREATE OR REPLACE FUNCTION tg_bitacora_inalterable() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'BITACORA_INALTERABLE: la bitácora es de solo inserción (RNF-05)' USING ERRCODE = '42501';
END $$;
CREATE TRIGGER tr_bitacora_inalterable BEFORE UPDATE OR DELETE ON bitacora
  FOR EACH ROW EXECUTE FUNCTION tg_bitacora_inalterable();
REVOKE UPDATE, DELETE, TRUNCATE ON bitacora FROM PUBLIC, anon, authenticated;

-- ---------- Vista de la grilla (HU-05): una fila por calificación -------
CREATE OR REPLACE VIEW v_grilla_calificaciones WITH (security_invoker = true) AS
SELECT c.id, c.ejercicio, c.mercado, c.instrumento, to_char(c.fecha_pago, 'DD-MM-YYYY') AS fecha_pago,
       c.descripcion, c.secuencia_evento, c.origen, c.isfut, c.factor_actualizacion, c.corredor_id,
       max(f.factor) FILTER (WHERE f.columna = 8) AS f08,
       max(f.factor) FILTER (WHERE f.columna = 9) AS f09,
       max(f.factor) FILTER (WHERE f.columna = 10) AS f10,
       max(f.factor) FILTER (WHERE f.columna = 11) AS f11,
       max(f.factor) FILTER (WHERE f.columna = 12) AS f12,
       max(f.factor) FILTER (WHERE f.columna = 13) AS f13,
       max(f.factor) FILTER (WHERE f.columna = 14) AS f14,
       max(f.factor) FILTER (WHERE f.columna = 15) AS f15,
       max(f.factor) FILTER (WHERE f.columna = 16) AS f16,
       max(f.factor) FILTER (WHERE f.columna = 17) AS f17,
       max(f.factor) FILTER (WHERE f.columna = 18) AS f18,
       max(f.factor) FILTER (WHERE f.columna = 19) AS f19,
       max(f.factor) FILTER (WHERE f.columna = 20) AS f20,
       max(f.factor) FILTER (WHERE f.columna = 21) AS f21,
       max(f.factor) FILTER (WHERE f.columna = 22) AS f22,
       max(f.factor) FILTER (WHERE f.columna = 23) AS f23,
       max(f.factor) FILTER (WHERE f.columna = 24) AS f24,
       max(f.factor) FILTER (WHERE f.columna = 25) AS f25,
       max(f.factor) FILTER (WHERE f.columna = 26) AS f26,
       max(f.factor) FILTER (WHERE f.columna = 27) AS f27,
       max(f.factor) FILTER (WHERE f.columna = 28) AS f28,
       max(f.factor) FILTER (WHERE f.columna = 29) AS f29,
       max(f.factor) FILTER (WHERE f.columna = 30) AS f30,
       max(f.factor) FILTER (WHERE f.columna = 31) AS f31,
       max(f.factor) FILTER (WHERE f.columna = 32) AS f32,
       max(f.factor) FILTER (WHERE f.columna = 33) AS f33,
       max(f.factor) FILTER (WHERE f.columna = 34) AS f34,
       max(f.factor) FILTER (WHERE f.columna = 35) AS f35,
       max(f.factor) FILTER (WHERE f.columna = 36) AS f36,
       max(f.factor) FILTER (WHERE f.columna = 37) AS f37
  FROM calificaciones c
  LEFT JOIN factores f ON f.calificacion_id = c.id
 GROUP BY c.id;

-- ===== 20261113202957_catalogos.sql =====
-- Origen: docs/02_diseno/sql/03_datos_prueba.sql (solo catálogos oficiales: mercados y columnas SII 8-37).
-- Son datos de referencia que también necesita producción. Corredoras, usuarios y calificaciones de prueba van en supabase/seed.sql.
-- Solo AC está confirmado en el mockup; los códigos de CFI y fondos mutuos
-- quedan pendientes de confirmar con el cliente (hallazgo 4 del informe).
INSERT INTO mercados (codigo, nombre, declaracion, calculo_automatico) VALUES
  ('AC', 'Acciones', 'DJ1949', true);

-- Nombres oficiales de las columnas 8 a 37 (HDU, hoja 3.2)
INSERT INTO columnas_sii (numero, nombre_oficial, tipo, en_suma_validacion) VALUES
  (8,  'Con crédito por IDPC generados a contar del 01.01.2017', 'FACTOR', true),
  (9,  'Con crédito por IDPC acumulados hasta el 31.12.2016', 'FACTOR', true),
  (10, 'Con derecho a crédito por pago de IDPC voluntario', 'FACTOR', true),
  (11, 'Sin derecho a crédito', 'FACTOR', true),
  (12, 'Rentas del registro RAP y diferencia inicial (ex Art. 14 TER A) LIR)', 'FACTOR', true),
  (13, 'Otras rentas percibidas sin prioridad en su orden de imputación', 'FACTOR', true),
  (14, 'Exceso distribuciones desproporcionadas (N°9 Art. 14 A)', 'FACTOR', true),
  (15, 'Utilidades afectadas con ISFUT Ley N°20.780', 'FACTOR', true),
  (16, 'Rentas hasta el 31.12.1983 y/o utilidades con ISFUT Ley N°21.210', 'FACTOR', true),
  (17, 'Rentas exentas de IGC (Art. 11 Ley 18.401), afectas a Impuesto Adicional', 'FACTOR', false),
  (18, 'Rentas exentas de IGC y/o Impuesto Adicional', 'FACTOR', false),
  (19, 'Ingresos no constitutivos de renta', 'FACTOR', false),
  (20, 'Rentas afectas · no sujetos a restitución hasta 31.12.2019 · sin derecho a devolución', 'CREDITO', false),
  (21, 'Rentas afectas · no sujetos a restitución hasta 31.12.2019 · con derecho a devolución', 'CREDITO', false),
  (22, 'Rentas afectas · no sujetos a restitución desde 01.01.2020 · sin derecho a devolución', 'CREDITO', false),
  (23, 'Rentas afectas · no sujetos a restitución desde 01.01.2020 · con derecho a devolución', 'CREDITO', false),
  (24, 'Rentas afectas · sujetos a restitución · sin derecho a devolución', 'CREDITO', false),
  (25, 'Rentas afectas · sujetos a restitución · con derecho a devolución', 'CREDITO', false),
  (26, 'Rentas exentas · sujetos a restitución · sin derecho a devolución', 'CREDITO', false),
  (27, 'Rentas exentas · sujetos a restitución · con derecho a devolución', 'CREDITO', false),
  (28, 'Crédito por IPE (acumulados desde 01.01.2017)', 'CREDITO', false),
  (29, 'Rentas afectas · sin derecho a devolución (hasta 31.12.2016)', 'CREDITO', false),
  (30, 'Rentas afectas · con derecho a devolución (hasta 31.12.2016)', 'CREDITO', false),
  (31, 'Rentas exentas (Art. 11 Ley 18.401) · sin derecho a devolución', 'CREDITO', false),
  (32, 'Rentas exentas (Art. 11 Ley 18.401) · con derecho a devolución', 'CREDITO', false),
  (33, 'Crédito por IPE (acumulados hasta 31.12.2016)', 'CREDITO', false),
  (34, 'Crédito por impuesto tasa adicional, Ex Art. 21 LIR', 'CREDITO', false),
  (35, 'Tasa efectiva del crédito del FUT (TEF)', 'CREDITO', false),
  (36, 'Tasa efectiva del crédito del FUNT (TEX)', 'CREDITO', false),
  (37, 'Devolución de capital Art. 17 N°7 LIR', 'CREDITO', false);

-- ===== 20261113203003_seguridad_rls.sql =====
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

-- ===== 20261113205140_endurecimiento_advisors.sql =====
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

-- ===== 20261113212917_sesion_vigente.sql =====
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

-- ===== 20261113213734_consentimiento.sql =====
-- =====================================================================
-- Consentimiento del primer ingreso (prototipo EV2, pantalla 04; Ley 19.628)
--
-- El usuario debe aceptar que sus acciones quedan en la bitácora antes de
-- operar. La columna usuarios.consentimiento_en ya existe (01_modelo), pero
-- el rol authenticated solo puede modificar rol, corredor_id y activo, y solo
-- si es administrador. Esta función deja que cada usuario registre SU propio
-- consentimiento, una sola vez, sin poder tocar ninguna otra columna ni fila.
-- =====================================================================

CREATE OR REPLACE FUNCTION registrar_consentimiento() RETURNS timestamptz
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_fecha timestamptz;
BEGIN
  IF auth.uid() IS NULL OR NOT sesion_vigente() THEN
    RAISE EXCEPTION 'SIN_SESION: se requiere una sesión vigente' USING ERRCODE = '42501';
  END IF;

  UPDATE usuarios
     SET consentimiento_en = coalesce(consentimiento_en, now())   -- idempotente: no reescribe la fecha original
   WHERE id = auth.uid() AND activo
  RETURNING consentimiento_en INTO v_fecha;

  IF v_fecha IS NULL THEN
    RAISE EXCEPTION 'SIN_CUENTA: el usuario no tiene una cuenta activa' USING ERRCODE = '42501';
  END IF;
  RETURN v_fecha;
END $$;

REVOKE EXECUTE ON FUNCTION registrar_consentimiento() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION registrar_consentimiento() TO authenticated;

-- ===== 20261113223749_sesion_unica_inactividad.sql =====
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

-- ===== 20261114020624_ajuste_local_corredora.sql =====
-- =====================================================================
-- HU-02 · RF-08 «Ajustar calificación oficial» (D14)
--
-- Escenario 1 del informe: la Bolsa publica una calificación; la corredora X
-- la modifica; X ve su propia versión con origen MANUAL y la corredora Y
-- sigue viendo la versión de la Bolsa. La versión de la corredora «prima
-- sobre la oficial solo para ella» (RF-08). La oficial nunca se modifica.
--
-- Todo es SECURITY INVOKER: las políticas RLS existentes (calif_insert,
-- fact_insert, calif_select…) siguen decidiendo quién puede hacer qué.
-- =====================================================================

-- ---------- T1 · Crear (o actualizar) el ajuste local de una oficial --------
-- p_factores: {"8": 0.5, "11": 0.5, ...} solo con las columnas que cambian;
-- las demás se copian de la oficial. Devuelve el id de la versión de la corredora.
CREATE OR REPLACE FUNCTION ajustar_calificacion_oficial(
  p_oficial_id  bigint,
  p_factores    jsonb DEFAULT '{}'::jsonb,
  p_descripcion text  DEFAULT NULL
) RETURNS bigint
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = public AS $$
DECLARE
  v_corredor  integer := mi_corredor();
  v_oficial   calificaciones%ROWTYPE;
  v_ajuste_id bigint;
  v_clave     text;
BEGIN
  IF v_corredor IS NULL OR NOT es_analista() THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ajustar una calificación oficial'
      USING ERRCODE = '42501';
  END IF;

  IF p_factores IS NULL OR jsonb_typeof(p_factores) <> 'object' THEN
    RAISE EXCEPTION 'FACTORES_INVALIDOS: se espera un objeto {"columna": factor}' USING ERRCODE = '22023';
  END IF;
  FOR v_clave IN SELECT jsonb_object_keys(p_factores) LOOP
    -- «8», no «08»: así se busca la columna después en p_factores
    IF v_clave !~ '^[1-9][0-9]?$' OR NOT EXISTS (SELECT 1 FROM columnas_sii WHERE numero = v_clave::smallint) THEN
      RAISE EXCEPTION 'COLUMNA_INEXISTENTE: la columna % no existe (8 a 37)', v_clave USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(p_factores -> v_clave) <> 'number' THEN
      RAISE EXCEPTION 'FACTOR_INVALIDO: el factor de la columna % debe ser numérico', v_clave USING ERRCODE = '22023';
    END IF;
  END LOOP;

  -- La oficial debe existir y ser visible para el usuario (RLS).
  SELECT * INTO v_oficial FROM calificaciones WHERE id = p_oficial_id AND corredor_id IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'OFICIAL_NO_ENCONTRADA: la calificación % no es una calificación oficial', p_oficial_id
      USING ERRCODE = 'P0002';
  END IF;

  SELECT id INTO v_ajuste_id FROM calificaciones
   WHERE calificacion_oficial_id = p_oficial_id AND corredor_id = v_corredor;

  IF v_ajuste_id IS NULL THEN
    -- Primera vez: se crea la versión de la corredora con los factores ya combinados,
    -- así la bitácora registra un solo INSERT con la foto completa.
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, calificacion_oficial_id, creado_por)
    VALUES (v_oficial.ejercicio, v_oficial.mercado, v_oficial.instrumento, v_oficial.fecha_pago,
            v_oficial.secuencia_evento, v_corredor, left(coalesce(p_descripcion, v_oficial.descripcion), 200),
            v_oficial.isfut, v_oficial.factor_actualizacion, 'MANUAL', v_oficial.id, auth.uid())
    RETURNING id INTO v_ajuste_id;

    INSERT INTO factores (calificacion_id, columna, monto, factor)
    SELECT v_ajuste_id, s.numero, f.monto,
           coalesce(round((p_factores ->> s.numero::text)::numeric, 8), f.factor, 0)
      FROM columnas_sii s
      LEFT JOIN factores f ON f.calificacion_id = v_oficial.id AND f.columna = s.numero;
  ELSE
    -- Ya existe: se actualiza su versión (la bitácora registra cada cambio).
    UPDATE factores f
       SET factor = round((p_factores ->> f.columna::text)::numeric, 8)
     WHERE f.calificacion_id = v_ajuste_id
       AND p_factores ? f.columna::text
       AND f.factor IS DISTINCT FROM round((p_factores ->> f.columna::text)::numeric, 8);
    IF p_descripcion IS NOT NULL THEN
      UPDATE calificaciones SET descripcion = left(p_descripcion, 200) WHERE id = v_ajuste_id;
    END IF;
  END IF;

  RETURN v_ajuste_id;
END $$;

REVOKE EXECUTE ON FUNCTION ajustar_calificacion_oficial(bigint, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION ajustar_calificacion_oficial(bigint, jsonb, text) TO authenticated;

-- ---------- T2 · Versión vigente para cada usuario ----------------------------
-- Igual que v_grilla_calificaciones, pero si la corredora del usuario ajustó una
-- oficial, la oficial se oculta y queda solo su versión (RF-08: «prima solo para
-- ella»). Auditor y administrador no tienen corredora: no se oculta nada.
-- security_invoker: la RLS de calificaciones/factores aplica también aquí.
CREATE OR REPLACE VIEW v_calificaciones_vigentes WITH (security_invoker = true) AS
SELECT g.*,
       c.calificacion_oficial_id,
       (c.calificacion_oficial_id IS NOT NULL) AS es_ajuste_local
  FROM v_grilla_calificaciones g
  JOIN calificaciones c ON c.id = g.id
 WHERE NOT (
   g.corredor_id IS NULL
   AND EXISTS (SELECT 1 FROM calificaciones a
                WHERE a.calificacion_oficial_id = g.id
                  AND a.corredor_id = (SELECT mi_corredor()))
 );

REVOKE ALL ON v_calificaciones_vigentes FROM PUBLIC, anon;
GRANT SELECT ON v_calificaciones_vigentes TO authenticated;

-- ===== 20261114024232_bitacora_consulta.sql =====
-- =====================================================================
-- HU-03 · Consulta de la bitácora (RF-17, RNF-05) · decisiones D16 y D17
-- Encargo: docs/03_construccion/encargos/HU-03_bitacora.md (T2b)
-- D17, revisión del 14-nov: llave vigente y números exactos, sin deuda técnica.
-- =====================================================================

-- ---------- 1. TRUNCATE también queda bloqueado -------------------------
-- tr_bitacora_inalterable cubre UPDATE y DELETE fila a fila, pero TRUNCATE no
-- dispara triggers de fila: solo lo impedía el REVOKE, y el dueño de la tabla
-- podía vaciarla. Este trigger de sentencia lo bloquea para todos.
CREATE TRIGGER tr_bitacora_sin_truncate BEFORE TRUNCATE ON bitacora
  FOR EACH STATEMENT EXECUTE FUNCTION tg_bitacora_inalterable();

-- ---------- 2. Valor vigente de la llave (D17, revisión del 14-nov) ------
-- Devuelve instrumento, mercado, ejercicio o secuencia_evento tal como estaba
-- en el momento del cambio registrado en p_fila. Usa el primero que exista:
--   1) valor_nuevo de la propia fila (UPDATE de cabecera que cambia la llave, INSERT);
--   2) valor_anterior de la propia fila (DELETE);
--   3) valor_nuevo del registro anterior más reciente de la misma calificación
--      que contenga el campo (UPDATE de un factor, o de cabecera sin la llave).
-- La bitácora es autosuficiente (D16): no se une con `calificaciones`.
-- SECURITY INVOKER: la subconsulta respeta la RLS de quien consulta.
CREATE FUNCTION bitacora_llave_vigente(p_fila public.bitacora, p_campo text)
RETURNS text
LANGUAGE sql STABLE PARALLEL SAFE SECURITY INVOKER SET search_path = '' AS $$
  SELECT coalesce(
    p_fila.valor_nuevo ->> p_campo,
    p_fila.valor_anterior ->> p_campo,
    (SELECT x.valor_nuevo ->> p_campo
       FROM public.bitacora x
      WHERE x.calificacion_id = p_fila.calificacion_id
        AND x.id < p_fila.id
        AND x.valor_nuevo ? p_campo
      ORDER BY x.id DESC
      LIMIT 1))
$$;

-- ---------- 3. Números exactos dentro del JSON (RNF-02) -----------------
-- Recorre objetos y arreglos (incluido `factores`) y convierte cada número JSON
-- en un string con su texto exacto: 0.60000000 → "0.60000000". Así la app
-- recibe JSON estándar y nunca convierte un factor o monto a punto flotante.
-- Los escalares se convierten en la misma pasada; la función solo se llama a
-- sí misma para objetos y arreglos anidados (una foto con 30 factores = 2 llamadas).
CREATE FUNCTION json_numeros_exactos(p jsonb)
RETURNS jsonb
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE SET search_path = '' AS $$
  SELECT CASE jsonb_typeof(p)
    WHEN 'number' THEN to_jsonb(p #>> '{}')
    WHEN 'object' THEN (
      SELECT coalesce(jsonb_object_agg(e.key, CASE jsonb_typeof(e.value)
                                                WHEN 'number' THEN to_jsonb(e.value #>> '{}')
                                                WHEN 'object' THEN public.json_numeros_exactos(e.value)
                                                WHEN 'array'  THEN public.json_numeros_exactos(e.value)
                                                ELSE e.value END), '{}'::jsonb)
        FROM jsonb_each(p) AS e)
    WHEN 'array' THEN (
      SELECT coalesce(jsonb_agg(CASE jsonb_typeof(e.value)
                                  WHEN 'number' THEN to_jsonb(e.value #>> '{}')
                                  WHEN 'object' THEN public.json_numeros_exactos(e.value)
                                  WHEN 'array'  THEN public.json_numeros_exactos(e.value)
                                  ELSE e.value END ORDER BY e.n), '[]'::jsonb)
        FROM jsonb_array_elements(p) WITH ORDINALITY AS e(value, n))
    ELSE p
  END
$$;

REVOKE EXECUTE ON FUNCTION bitacora_llave_vigente(public.bitacora, text), json_numeros_exactos(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION bitacora_llave_vigente(public.bitacora, text), json_numeros_exactos(jsonb) TO authenticated;

-- ---------- 4. Vista de consulta (D16, opción C) ------------------------
-- No se une con `calificaciones`: la RLS le ocultaría al administrador las
-- calificaciones de corredoras y las eliminadas ya no existen (D16).
-- security_invoker: solo administrador y auditor la ven (RLS bitacora_select).
CREATE OR REPLACE VIEW v_bitacora WITH (security_invoker = true) AS
SELECT b.id,
       b.fecha_hora,
       b.accion,
       b.origen,
       b.calificacion_id,
       b.usuario_id,
       u.nombre                                                      AS usuario_nombre,
       b.corredor_id,
       c.razon_social                                                AS corredor_nombre,
       public.bitacora_llave_vigente(b, 'instrumento')               AS instrumento,
       public.bitacora_llave_vigente(b, 'mercado')                   AS mercado,
       public.bitacora_llave_vigente(b, 'ejercicio')::smallint       AS ejercicio,
       public.bitacora_llave_vigente(b, 'secuencia_evento')::integer AS secuencia_evento,
       public.json_numeros_exactos(b.valor_anterior)                 AS valor_anterior,
       public.json_numeros_exactos(b.valor_nuevo)                    AS valor_nuevo
  FROM bitacora b
  LEFT JOIN usuarios   u ON u.id = b.usuario_id
  LEFT JOIN corredores c ON c.id = b.corredor_id;

REVOKE ALL ON v_bitacora FROM PUBLIC, anon;
GRANT SELECT ON v_bitacora TO authenticated;

-- ---------- 5. Índice para el valor vigente de la llave -----------------
-- Completo (calificacion_id, id): la búsqueda del registro anterior recorre el
-- índice hacia atrás desde la fila consultada. Reemplaza a ix_bitacora_calif
-- (solo calificacion_id), que queda cubierto por este y sería redundante.
DROP INDEX IF EXISTS ix_bitacora_calif;
CREATE INDEX ix_bitacora_calif_id ON bitacora (calificacion_id, id);

-- ===== 20261115205420_cuentas.sql =====
-- =====================================================================
-- HU-04 · Administrar las cuentas de usuario (RF-15, RF-16, D12) · D19
-- Encargo: docs/03_construccion/encargos/HU-04_cuentas.md (T0)
-- Jira: NUAM-24
--
-- Registrar es la Edge Function admin-crear-usuario (necesita service_role).
-- Desactivar y cerrar sesiones son funciones SQL: el estado de una cuenta
-- solo cambia por ellas (se revoca el UPDATE directo). La RLS no cambia.
-- =====================================================================

-- ---------- 1. RUT chileno: formato y dígito verificador (módulo 11) -----
-- Formato canónico con puntos y guion, dígito K en mayúscula:
--   «15.234.567-4», «9.000.001-2», «999.999-K». Acepta RUT menores de
--   1.000.000 (revisión del Tech Lead, adenda Z de D19). Quien escribe en la tabla normaliza antes
--   (la Edge Function y la app); la base solo acepta la forma canónica.
-- El CASE garantiza que el cálculo solo corre si el formato es correcto.
CREATE FUNCTION public.rut_valido(p_rut text) RETURNS boolean
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE SET search_path = '' AS $$
  SELECT CASE
    WHEN p_rut !~ '^[1-9][0-9]{0,2}(\.[0-9]{3}){1,2}-[0-9K]$' THEN false
    ELSE right(p_rut, 1) = (
      SELECT CASE 11 - s % 11 WHEN 11 THEN '0' WHEN 10 THEN 'K' ELSE (11 - s % 11)::text END
        FROM (SELECT sum(substr(c, length(c) - i + 1, 1)::int * (2 + (i - 1) % 6)) AS s
                FROM (SELECT replace(split_part(p_rut, '-', 1), '.', '') AS c) AS x,
                     generate_series(1, length(c)) AS i) AS y)
  END
$$;
REVOKE EXECUTE ON FUNCTION public.rut_valido(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rut_valido(text) TO authenticated;

-- ---------- 2. Corrección de los RUT de prueba (D19, adenda del 15-nov) --
-- Solo cambia el dígito verificador. Se actualiza por el RUT viejo (la llave
-- que es igual en todos los ambientes); en un ambiente nuevo, creado con el
-- seed ya corregido, estos UPDATE no encuentran filas y no hacen nada.
-- La bitácora no contiene estos RUT (verificado el 15-nov) y no se toca.
UPDATE public.usuarios   SET rut = '15.234.567-4' WHERE rut = '15.234.567-8';   -- María Pérez
UPDATE public.usuarios   SET rut = '16.345.678-8' WHERE rut = '16.345.678-9';   -- Andrés Soto
UPDATE public.usuarios   SET rut = '13.567.890-2' WHERE rut = '13.567.890-1';   -- Paula Díaz
UPDATE public.corredores SET rut = '76.000.001-9' WHERE rut = '76.000.001-1';   -- Corredora X
UPDATE public.corredores SET rut = '76.000.002-7' WHERE rut = '76.000.002-2';   -- Corredora Y

-- Sin NOT VALID: si quedara una fila inválida, la migración falla entera.
ALTER TABLE public.usuarios   ADD CONSTRAINT ck_usuarios_rut   CHECK (public.rut_valido(rut));
ALTER TABLE public.corredores ADD CONSTRAINT ck_corredores_rut CHECK (public.rut_valido(rut));

-- ---------- 3. Trazabilidad de cuentas (D19 punto 6) ---------------------
-- creado_por toma auth.uid() por omisión y el cliente no puede escribirlo:
-- el INSERT de authenticated se limita a las columnas de datos (punto 6).
-- Las cuentas creadas antes de esta HU (seed) quedan con creado_por nulo.
ALTER TABLE public.usuarios
  ADD COLUMN creado_por     uuid        DEFAULT auth.uid() REFERENCES public.usuarios (id) ON DELETE RESTRICT,
  ADD COLUMN desactivado_en timestamptz,
  ADD COLUMN desactivado_por uuid       REFERENCES public.usuarios (id) ON DELETE RESTRICT,
  -- activa: sin datos de desactivación; desactivada: con fecha y autor
  ADD CONSTRAINT ck_usuarios_desactivacion CHECK (
    (activo AND desactivado_en IS NULL AND desactivado_por IS NULL)
    OR (NOT activo AND desactivado_en IS NOT NULL AND desactivado_por IS NOT NULL));

-- ---------- 4. Desactivar una cuenta (RF-16, D19 punto 3) ----------------
-- Errores: 42501 si no es administrador con aal2; P0001 con HINT estable
-- (propia_cuenta, ultimo_administrador, no_existe, ya_inactiva) para que la
-- app muestre un mensaje humano sin depender del texto.
CREATE FUNCTION public.admin_desactivar_usuario(p_usuario uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_obj public.usuarios%ROWTYPE;
BEGIN
  IF NOT public.es_admin() THEN
    RAISE EXCEPTION USING ERRCODE = '42501',
      MESSAGE = 'Solo un administrador con segundo factor puede desactivar cuentas.';
  END IF;
  -- Serializa la administración de cuentas: dos administradores que se
  -- desactivan al mismo tiempo no pueden dejar el sistema sin ninguno.
  PERFORM pg_advisory_xact_lock(hashtextextended('nuam.admin_cuentas', 0));

  IF p_usuario = auth.uid() THEN
    RAISE EXCEPTION USING HINT = 'propia_cuenta', MESSAGE = 'No puedes desactivar tu propia cuenta.';
  END IF;
  SELECT * INTO v_obj FROM public.usuarios WHERE id = p_usuario;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING HINT = 'no_existe', MESSAGE = 'La cuenta no existe.';
  END IF;
  IF NOT v_obj.activo THEN
    RAISE EXCEPTION USING HINT = 'ya_inactiva', MESSAGE = 'La cuenta ya está desactivada.';
  END IF;
  IF v_obj.rol = 'administrador' AND NOT EXISTS (
       SELECT 1 FROM public.usuarios WHERE rol = 'administrador' AND activo AND id <> p_usuario) THEN
    RAISE EXCEPTION USING HINT = 'ultimo_administrador', MESSAGE = 'No se puede desactivar al último administrador activo.';
  END IF;

  UPDATE public.usuarios
     SET activo = false, desactivado_en = now(), desactivado_por = auth.uid()
   WHERE id = p_usuario;
  -- El token que ya tenía deja de servir (D10); en cascada se van sus
  -- refresh tokens y su fila de sesiones_actividad. La bitácora no se toca.
  DELETE FROM auth.sessions WHERE user_id = p_usuario;
END $$;

-- ---------- 5. Cerrar las sesiones de una cuenta (D12, D19 punto 4) ------
CREATE FUNCTION public.admin_cerrar_sesiones(p_usuario uuid) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_n integer;
BEGIN
  IF NOT public.es_admin() THEN
    RAISE EXCEPTION USING ERRCODE = '42501',
      MESSAGE = 'Solo un administrador con segundo factor puede cerrar sesiones.';
  END IF;
  IF p_usuario = auth.uid() THEN
    RAISE EXCEPTION USING HINT = 'propia_cuenta', MESSAGE = 'Para cerrar tu propia sesión usa «Cerrar sesión».';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.usuarios WHERE id = p_usuario) THEN
    RAISE EXCEPTION USING HINT = 'no_existe', MESSAGE = 'La cuenta no existe.';
  END IF;
  DELETE FROM auth.sessions WHERE user_id = p_usuario;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END $$;

REVOKE EXECUTE ON FUNCTION public.admin_desactivar_usuario(uuid), public.admin_cerrar_sesiones(uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.admin_desactivar_usuario(uuid), public.admin_cerrar_sesiones(uuid) TO authenticated;

-- ---------- 6. Superficie mínima (D19 punto 5) ---------------------------
-- Sin UPDATE directo: el estado de una cuenta solo cambia por las funciones
-- de arriba. Se revocan el privilegio de tabla y el de columnas.
-- La política usuarios_update queda sin efecto pero no se borra: la matriz
-- RLS del informe no cambia (DoD).
REVOKE UPDATE ON public.usuarios FROM authenticated;
REVOKE UPDATE (rol, corredor_id, activo) ON public.usuarios FROM authenticated;

-- El INSERT (con su política usuarios_insert) se mantiene, pero solo sobre
-- las columnas que el administrador informa. activo, creado_en, creado_por,
-- consentimiento_en y los datos de desactivación toman su valor por omisión
-- y no se pueden falsear desde el cliente.
REVOKE INSERT ON public.usuarios FROM authenticated;
GRANT  INSERT (id, rut, nombre, correo, rol, corredor_id) ON public.usuarios TO authenticated;

-- ===== 20261116200610_search_path_vacio.sql =====
-- =====================================================================
-- E1-R1 · Revisión de pares de la E1 (Matías Soto, 16-nov) · NUAM-21
--
-- Las 11 funciones SECURITY DEFINER de public que aún fijaban
-- search_path = public pasan a search_path = '' (la misma regla que ya
-- siguen sesion_vigente, registrar_actividad y las funciones de HU-04).
-- Con search_path vacío, un objeto sin esquema solo se busca en pg_catalog,
-- así que cada tabla, tipo y función propia va calificada con su esquema.
--
-- Sin cambio de comportamiento: misma firma, mismo tipo de retorno, misma
-- volatilidad y mismos cuerpos. CREATE OR REPLACE conserva el dueño, los
-- GRANT/REVOKE, los comentarios y los triggers y políticas que las usan.
-- No se editan las migraciones anteriores.
--
-- Prueba de regresión: Z1 en supabase/pruebas/pruebas_nube.sql.
-- =====================================================================

-- ---------- Funciones de rol (20261113203003_seguridad_rls.sql y
-- ---------- 20261113212917_sesion_vigente.sql) -----------------------
CREATE OR REPLACE FUNCTION public.mi_corredor() RETURNS integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT corredor_id FROM public.usuarios WHERE id = auth.uid() AND activo AND public.sesion_vigente()
$$;

CREATE OR REPLACE FUNCTION public.mi_rol() RETURNS public.rol_usuario
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT rol FROM public.usuarios WHERE id = auth.uid() AND activo AND public.sesion_vigente()
$$;

CREATE OR REPLACE FUNCTION public.es_admin() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT coalesce(public.mi_rol() = 'administrador' AND (auth.jwt() ->> 'aal') = 'aal2', false)
$$;

CREATE OR REPLACE FUNCTION public.es_auditor() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT coalesce(public.mi_rol() = 'auditor', false)
$$;

CREATE OR REPLACE FUNCTION public.es_analista() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT coalesce(public.mi_rol() = 'analista', false)
$$;

-- ---------- Consentimiento (20261113213734_consentimiento.sql) --------
CREATE OR REPLACE FUNCTION public.registrar_consentimiento() RETURNS timestamptz
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_fecha timestamptz;
BEGIN
  IF auth.uid() IS NULL OR NOT public.sesion_vigente() THEN
    RAISE EXCEPTION 'SIN_SESION: se requiere una sesión vigente' USING ERRCODE = '42501';
  END IF;

  UPDATE public.usuarios
     SET consentimiento_en = coalesce(consentimiento_en, now())   -- idempotente: no reescribe la fecha original
   WHERE id = auth.uid() AND activo
  RETURNING consentimiento_en INTO v_fecha;

  IF v_fecha IS NULL THEN
    RAISE EXCEPTION 'SIN_CUENTA: el usuario no tiene una cuenta activa' USING ERRCODE = '42501';
  END IF;
  RETURN v_fecha;
END $$;

-- ---------- Triggers de bitácora y validación (20261113202950_logica.sql) --
CREATE OR REPLACE FUNCTION public.tg_bitacora_insert() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
  VALUES (auth.uid(), NEW.corredor_id, 'INSERT', NEW.origen, NEW.id, NULL, public.fn_foto_calificacion(NEW.id));
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION public.tg_calificacion_update() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_ant jsonb; v_nue jsonb;
BEGIN
  NEW.modificado_en := now();
  SELECT jsonb_object_agg(o.key, o.value), jsonb_object_agg(o.key, n.value) INTO v_ant, v_nue
    FROM jsonb_each(to_jsonb(OLD) - 'modificado_en') o
    JOIN jsonb_each(to_jsonb(NEW) - 'modificado_en') n USING (key)
   WHERE o.value IS DISTINCT FROM n.value;
  IF v_ant IS NOT NULL THEN
    INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
    VALUES (auth.uid(), NEW.corredor_id, 'UPDATE', NEW.origen, NEW.id, v_ant, v_nue);
  END IF;
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public.tg_bitacora_delete() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
  VALUES (auth.uid(), OLD.corredor_id, 'DELETE', OLD.origen, OLD.id, public.fn_foto_calificacion(OLD.id), NULL);
  RETURN OLD;
END $$;

CREATE OR REPLACE FUNCTION public.tg_bitacora_factor_update() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_c public.calificaciones%ROWTYPE;
BEGIN
  IF OLD.factor IS DISTINCT FROM NEW.factor OR OLD.monto IS DISTINCT FROM NEW.monto THEN
    SELECT * INTO v_c FROM public.calificaciones WHERE id = NEW.calificacion_id;
    INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
    VALUES (auth.uid(), v_c.corredor_id, 'UPDATE', v_c.origen, NEW.calificacion_id,
            jsonb_build_object('columna', OLD.columna, 'monto', OLD.monto, 'factor', OLD.factor),
            jsonb_build_object('columna', NEW.columna, 'monto', NEW.monto, 'factor', NEW.factor));
    UPDATE public.calificaciones SET modificado_en = now() WHERE id = NEW.calificacion_id;  -- RF-07
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION public.tg_validar_suma_factores() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_suma numeric;
BEGIN
  SELECT coalesce(sum(f.factor), 0) INTO v_suma
    FROM public.factores f JOIN public.columnas_sii c ON c.numero = f.columna AND c.en_suma_validacion
   WHERE f.calificacion_id = NEW.calificacion_id;
  IF v_suma > 1 THEN
    RAISE EXCEPTION 'SUMA_FACTORES: la suma de los factores 8 al 16 es % y no puede superar 1',
      replace(v_suma::numeric(18,8)::text, '.', ',') USING ERRCODE = '23514';
  END IF;
  RETURN NULL;
END $$;

-- ===== 20261122150000_consulta_calificaciones.sql =====
-- =====================================================================
-- HU-05 · RF-03 «Consultar calificaciones» (D22 C-3 y adenda del 22-nov, C-7a a C-7d)
--
-- T0.1 · La grilla ordena por la fecha de pago real. v_grilla_calificaciones
--        entrega fecha_pago como texto DD-MM-YYYY (RNF-07), que no sirve para
--        ordenar. Se agrega fecha_pago_orden (date) AL FINAL de
--        v_calificaciones_vigentes: CREATE OR REPLACE VIEW solo permite
--        agregar columnas al final y conserva permisos, dueño y comentarios.
--        La vista sigue con security_invoker: la RLS de calificaciones y
--        factores decide qué filas ve cada usuario. v_grilla_calificaciones
--        no cambia.
--
-- T0.2 · Aviso de cambios por Broadcast privado (adenda de D22).
--        calificaciones NO entra a supabase_realtime: la RLS no se aplica a
--        los DELETE de Postgres Changes, que llegan con el id a cualquier
--        suscriptor, incluso sin sesión (C-7a).
--        En su lugar, un trigger envía un mensaje privado mínimo {op, id} al
--        tema de la fila (C-7b):
--          calificaciones:oficial          si corredor_id es nulo
--          calificaciones:corredor:<id>    si no
--        Un cambio de factor también avisa, porque tg_bitacora_factor_update
--        actualiza calificaciones.modificado_en.
--        Quién puede leer cada tema lo decide la RLS de realtime.messages
--        (C-7c). Nadie publica desde el cliente: no hay política de INSERT.
--
-- La matriz RLS de las tablas del negocio no cambia.
-- =====================================================================

-- ---------- T0.1 · fecha_pago_orden ------------------------------------
CREATE OR REPLACE VIEW v_calificaciones_vigentes WITH (security_invoker = true) AS
SELECT g.*,
       c.calificacion_oficial_id,
       (c.calificacion_oficial_id IS NOT NULL) AS es_ajuste_local,
       c.fecha_pago AS fecha_pago_orden
  FROM v_grilla_calificaciones g
  JOIN calificaciones c ON c.id = g.id
 WHERE NOT (
   g.corredor_id IS NULL
   AND EXISTS (SELECT 1 FROM calificaciones a
                WHERE a.calificacion_oficial_id = g.id
                  AND a.corredor_id = (SELECT mi_corredor()))
 );

-- ---------- T0.2 · Trigger de aviso (C-7b) ------------------------------
-- SECURITY DEFINER: realtime.send() escribe en realtime.messages, donde el
-- cliente no tiene permiso de INSERT. Nombres calificados y search_path vacío.
-- Si el envío falla, solo deja una advertencia: el cambio del negocio sigue.
CREATE OR REPLACE FUNCTION public.tg_calificaciones_aviso() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_id      bigint;
  v_temas   text[];
  v_tema    text;
BEGIN
  IF TG_OP = 'DELETE' THEN
    v_id := OLD.id;
    v_temas := ARRAY[CASE WHEN OLD.corredor_id IS NULL THEN 'calificaciones:oficial'
                          ELSE 'calificaciones:corredor:' || OLD.corredor_id END];
  ELSE
    v_id := NEW.id;
    v_temas := ARRAY[CASE WHEN NEW.corredor_id IS NULL THEN 'calificaciones:oficial'
                          ELSE 'calificaciones:corredor:' || NEW.corredor_id END];
    -- La RLS impide cambiar de corredora, pero si ocurriera se avisa a las dos.
    IF TG_OP = 'UPDATE' AND OLD.corredor_id IS DISTINCT FROM NEW.corredor_id THEN
      v_temas := v_temas || CASE WHEN OLD.corredor_id IS NULL THEN 'calificaciones:oficial'
                                 ELSE 'calificaciones:corredor:' || OLD.corredor_id END;
    END IF;
  END IF;

  FOREACH v_tema IN ARRAY v_temas LOOP
    BEGIN
      PERFORM realtime.send(jsonb_build_object('op', TG_OP, 'id', v_id), 'cambio', v_tema, true);
    EXCEPTION WHEN OTHERS THEN
      RAISE WARNING 'AVISO_REALTIME: no se pudo avisar el cambio de la calificación % (%)', v_id, SQLERRM;
    END;
  END LOOP;
  RETURN NULL;
END $$;

REVOKE EXECUTE ON FUNCTION public.tg_calificaciones_aviso() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER tr_calificaciones_aviso
  AFTER INSERT OR UPDATE OR DELETE ON public.calificaciones
  FOR EACH ROW EXECUTE FUNCTION public.tg_calificaciones_aviso();

-- ---------- T0.2 · Quién lee cada tema (C-7c) ---------------------------
-- Solo SELECT y solo para authenticated; anon no tiene política.
--   calificaciones:oficial        cualquier usuario activo con sesión vigente
--   calificaciones:corredor:<n>   su analista (n = mi_corredor()) o el auditor
CREATE POLICY calif_aviso_select ON realtime.messages FOR SELECT TO authenticated USING (
  realtime.messages.extension = 'broadcast'
  AND (
    ((SELECT realtime.topic()) = 'calificaciones:oficial' AND (SELECT public.mi_rol()) IS NOT NULL)
    OR ((SELECT realtime.topic()) LIKE 'calificaciones:corredor:%'
        AND ((SELECT public.es_auditor())
             OR (SELECT realtime.topic()) = 'calificaciones:corredor:' || (SELECT public.mi_corredor())))
  )
);

-- ===== 20261122230000_grilla_pivote_por_fila.sql =====
-- =====================================================================
-- HU-05 · R4 (D22, adenda del 22-nov noche, Z-1): la grilla pivota por fila
--
-- v_grilla_calificaciones juntaba los factores con GROUP BY c.id sobre toda
-- la tabla: Postgres armaba la fila completa de TODAS las calificaciones
-- visibles antes de filtrar, ordenar y cortar la página, y lo hacía dos veces
-- (la página y el conteo exacto). Con 10.000 filas, 1,2 s (R4 pide < 1 s).
--
-- Ahora cada fila pivota sus propios factores con LEFT JOIN LATERAL. Los
-- filtros, el orden y el LIMIT se aplican antes sobre calificaciones, solo se
-- pivotan las filas de la página, y el conteo no toca factores (el LATERAL
-- de una agregación sin GROUP BY devuelve siempre una fila y se descarta).
--
-- Mismas columnas, mismo orden y mismos tipos (CREATE OR REPLACE lo exige),
-- security_invoker = true: la RLS de calificaciones y factores no cambia.
-- v_calificaciones_vigentes no se toca y hereda la mejora.
-- =====================================================================

CREATE OR REPLACE VIEW v_grilla_calificaciones WITH (security_invoker = true) AS
SELECT c.id, c.ejercicio, c.mercado, c.instrumento, to_char(c.fecha_pago, 'DD-MM-YYYY') AS fecha_pago,
       c.descripcion, c.secuencia_evento, c.origen, c.isfut, c.factor_actualizacion, c.corredor_id,
       p.f08,
       p.f09,
       p.f10,
       p.f11,
       p.f12,
       p.f13,
       p.f14,
       p.f15,
       p.f16,
       p.f17,
       p.f18,
       p.f19,
       p.f20,
       p.f21,
       p.f22,
       p.f23,
       p.f24,
       p.f25,
       p.f26,
       p.f27,
       p.f28,
       p.f29,
       p.f30,
       p.f31,
       p.f32,
       p.f33,
       p.f34,
       p.f35,
       p.f36,
       p.f37
  FROM calificaciones c
  LEFT JOIN LATERAL (
    SELECT
           max(f.factor) FILTER (WHERE f.columna = 8) AS f08,
           max(f.factor) FILTER (WHERE f.columna = 9) AS f09,
           max(f.factor) FILTER (WHERE f.columna = 10) AS f10,
           max(f.factor) FILTER (WHERE f.columna = 11) AS f11,
           max(f.factor) FILTER (WHERE f.columna = 12) AS f12,
           max(f.factor) FILTER (WHERE f.columna = 13) AS f13,
           max(f.factor) FILTER (WHERE f.columna = 14) AS f14,
           max(f.factor) FILTER (WHERE f.columna = 15) AS f15,
           max(f.factor) FILTER (WHERE f.columna = 16) AS f16,
           max(f.factor) FILTER (WHERE f.columna = 17) AS f17,
           max(f.factor) FILTER (WHERE f.columna = 18) AS f18,
           max(f.factor) FILTER (WHERE f.columna = 19) AS f19,
           max(f.factor) FILTER (WHERE f.columna = 20) AS f20,
           max(f.factor) FILTER (WHERE f.columna = 21) AS f21,
           max(f.factor) FILTER (WHERE f.columna = 22) AS f22,
           max(f.factor) FILTER (WHERE f.columna = 23) AS f23,
           max(f.factor) FILTER (WHERE f.columna = 24) AS f24,
           max(f.factor) FILTER (WHERE f.columna = 25) AS f25,
           max(f.factor) FILTER (WHERE f.columna = 26) AS f26,
           max(f.factor) FILTER (WHERE f.columna = 27) AS f27,
           max(f.factor) FILTER (WHERE f.columna = 28) AS f28,
           max(f.factor) FILTER (WHERE f.columna = 29) AS f29,
           max(f.factor) FILTER (WHERE f.columna = 30) AS f30,
           max(f.factor) FILTER (WHERE f.columna = 31) AS f31,
           max(f.factor) FILTER (WHERE f.columna = 32) AS f32,
           max(f.factor) FILTER (WHERE f.columna = 33) AS f33,
           max(f.factor) FILTER (WHERE f.columna = 34) AS f34,
           max(f.factor) FILTER (WHERE f.columna = 35) AS f35,
           max(f.factor) FILTER (WHERE f.columna = 36) AS f36,
           max(f.factor) FILTER (WHERE f.columna = 37) AS f37
      FROM factores f
     WHERE f.calificacion_id = c.id
  ) p ON true;

-- ===== 20261123120000_vistas_solo_select.sql =====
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

-- ===== 20261123180000_ingreso_por_montos.sql =====
-- =====================================================================
-- HU-06 · RF-04 y RF-05 «Ingresar por montos y calcular factores» (D23)
--
-- Endurece el ingreso por montos con la MISMA firma y SECURITY INVOKER:
-- la RLS (calif_insert, fact_write, instr_insert) sigue decidiendo quién
-- escribe qué. La matriz RLS no cambia.
--
--  · validar_montos(jsonb)      nueva, auxiliar (D23 M-3)
--  · calcular_factores(jsonb)   valida antes de calcular (mismos mensajes
--                               MONTO_NEGATIVO y MONTOS_EN_CERO)
--  · ingresar_por_montos(...)   solo el analista (M-1), cabecera validada
--                               campo por campo (M-3), secuencia de RF-04 (M-4)
--
-- Cada rechazo empieza con un código estable que la app traduce a un
-- mensaje humano: CODIGO[:campo]: texto. Ningún error de entrada llega al
-- cliente como 22P02, 23502 o 23505.
-- =====================================================================

-- ---------- validar_montos (D23 M-3) ---------------------------------
-- Claves 8 a 37 (sin ceros a la izquierda). Valores: texto decimal (o
-- número JSON, que jsonb guarda exacto) >= 0, hasta 8 decimales y dentro de
-- NUMERIC(18,8): 10 dígitos enteros como máximo. Una clave ausente vale 0.
CREATE OR REPLACE FUNCTION public.validar_montos(p_montos jsonb) RETURNS void
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path = public AS $$
DECLARE
  v_clave text;
  v_valor jsonb;
  v_texto text;
BEGIN
  IF p_montos IS NULL OR jsonb_typeof(p_montos) <> 'object' THEN
    RAISE EXCEPTION 'MONTO_INVALIDO:montos: se espera un objeto {"columna": "monto"}' USING ERRCODE = '22023';
  END IF;
  FOR v_clave, v_valor IN SELECT key, value FROM jsonb_each(p_montos) LOOP
    IF v_clave !~ '^(8|9|[12][0-9]|3[0-7])$' THEN
      RAISE EXCEPTION 'MONTO_INVALIDO:%: la columna no existe (8 a 37)', left(v_clave, 10) USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(v_valor) NOT IN ('string', 'number') THEN
      RAISE EXCEPTION 'MONTO_INVALIDO:%: el monto debe ser un número', v_clave USING ERRCODE = '22023';
    END IF;
    v_texto := btrim(v_valor #>> '{}');
    IF v_texto ~ '^-[0-9]+(\.[0-9]+)?$' AND v_texto !~ '^-0+(\.0+)?$' THEN
      RAISE EXCEPTION 'MONTO_NEGATIVO: los montos no pueden ser negativos (columna %)', v_clave USING ERRCODE = '22003';
    END IF;
    IF v_texto !~ '^-?[0-9]{1,10}(\.[0-9]{1,8})?$' THEN
      RAISE EXCEPTION 'MONTO_INVALIDO:%: hasta 10 dígitos enteros y 8 decimales, sin signo', v_clave USING ERRCODE = '22023';
    END IF;
  END LOOP;
END $$;

-- ---------- calcular_factores (RF-05, RNF-02) --------------------------
-- Factor i = Monto i / (Monto 8 + ... + Monto 19), redondeado a 8 decimales.
CREATE OR REPLACE FUNCTION public.calcular_factores(p_montos jsonb)
RETURNS TABLE (columna smallint, monto numeric(18,8), factor numeric(18,8))
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = public AS $$
DECLARE
  v_total numeric;
  v_col   int;
BEGIN
  PERFORM validar_montos(p_montos);
  SELECT coalesce(sum((value #>> '{}')::numeric), 0) INTO v_total
    FROM jsonb_each(p_montos) WHERE key::int BETWEEN 8 AND 19;
  IF v_total = 0 THEN
    RAISE EXCEPTION 'MONTOS_EN_CERO: los montos de las columnas 8 a 19 suman cero; no se pueden calcular los factores'
      USING ERRCODE = '22012';
  END IF;
  -- Un crédito (columnas 20 a 37) mayor que la suma de 8 a 19 daría un factor > 1, que la
  -- tabla rechaza (CHECK factor BETWEEN 0 AND 1). Se avisa con su columna, no con un 23514.
  SELECT min(key::int) INTO v_col
    FROM jsonb_each(p_montos)
   WHERE round((value #>> '{}')::numeric / v_total, 8) > 1;
  IF v_col IS NOT NULL THEN
    RAISE EXCEPTION 'FACTOR_FUERA_DE_RANGO:%: el monto supera la suma de las columnas 8 a 19 (factor mayor que 1)', v_col
      USING ERRCODE = '22023';
  END IF;
  RETURN QUERY
    SELECT c.numero,
           coalesce((p_montos #>> ARRAY[c.numero::text])::numeric, 0)::numeric(18,8),
           round(coalesce((p_montos #>> ARRAY[c.numero::text])::numeric, 0) / v_total, 8)::numeric(18,8)
      FROM columnas_sii c
     ORDER BY c.numero;
END $$;

-- ---------- ingresar_por_montos (RF-04, RF-05; D23 M-1, M-3, M-4) ------
CREATE OR REPLACE FUNCTION public.ingresar_por_montos(p_cabecera jsonb, p_montos jsonb)
RETURNS bigint
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = public AS $$
DECLARE
  v_uid       uuid := auth.uid();
  v_corredor  integer;
  v_merc      text;
  v_ejer      text;
  v_nemo      text;
  v_fecha_txt text;
  v_fecha     date;
  v_desc      text;
  v_isfut     boolean := false;
  v_fact_txt  text;
  v_sec_txt   text;
  v_sec       integer;
  v_inscrito  boolean;
  v_merc_inst char(2);
  v_id        bigint;
BEGIN
  -- M-1 · solo el analista, para su corredora (nunca la de la cabecera)
  IF NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ingresar calificaciones' USING ERRCODE = '42501';
  END IF;
  v_corredor := mi_corredor();

  IF p_cabecera IS NULL OR jsonb_typeof(p_cabecera) <> 'object' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:cabecera: se espera un objeto con los datos de la calificación' USING ERRCODE = '22023';
  END IF;

  -- M-3 · cabecera, campo por campo
  v_merc := nullif(btrim(p_cabecera ->> 'mercado'), '');
  IF v_merc IS NULL OR v_merc !~ '^[A-Z]{2}$' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:mercado: indica el mercado' USING ERRCODE = '22023';
  END IF;

  v_ejer := nullif(btrim(p_cabecera ->> 'ejercicio'), '');
  IF v_ejer IS NULL OR v_ejer !~ '^[0-9]{4}$'
     OR v_ejer::int NOT BETWEEN 2000 AND extract(year FROM current_date)::int THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:ejercicio: el ejercicio debe ser un año entre 2000 y el actual' USING ERRCODE = '22023';
  END IF;

  v_nemo := upper(nullif(btrim(p_cabecera ->> 'instrumento'), ''));
  IF v_nemo IS NULL OR v_nemo !~ '^[A-Z0-9]{1,20}$' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:instrumento: solo letras y números, hasta 20' USING ERRCODE = '22023';
  END IF;

  v_fecha_txt := nullif(btrim(p_cabecera ->> 'fecha_pago'), '');
  IF v_fecha_txt IS NULL OR v_fecha_txt !~ '^[0-9]{2}-[0-9]{2}-[0-9]{4}$' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:fecha_pago: la fecha de pago va como DD-MM-YYYY' USING ERRCODE = '22023';
  END IF;
  BEGIN
    v_fecha := make_date(substr(v_fecha_txt, 7, 4)::int, substr(v_fecha_txt, 4, 2)::int, substr(v_fecha_txt, 1, 2)::int);
  EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:fecha_pago: la fecha de pago no existe' USING ERRCODE = '22023';
  END;

  v_desc := nullif(btrim(p_cabecera ->> 'descripcion'), '');
  IF v_desc IS NULL OR length(v_desc) > 200 THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:descripcion: indica la descripción (hasta 200 caracteres)' USING ERRCODE = '22023';
  END IF;

  IF p_cabecera ? 'isfut' AND jsonb_typeof(p_cabecera -> 'isfut') <> 'null' THEN
    IF jsonb_typeof(p_cabecera -> 'isfut') <> 'boolean' THEN
      RAISE EXCEPTION 'CABECERA_INCOMPLETA:isfut: ISFUT es sí o no' USING ERRCODE = '22023';
    END IF;
    v_isfut := (p_cabecera ->> 'isfut')::boolean;
  END IF;

  v_fact_txt := nullif(btrim(p_cabecera ->> 'factor_actualizacion'), '');
  IF v_fact_txt IS NOT NULL AND v_fact_txt !~ '^[0-9]{1,10}(\.[0-9]{1,8})?$' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:factor_actualizacion: número >= 0 con hasta 8 decimales' USING ERRCODE = '22023';
  END IF;

  -- M-3 · el mercado debe existir y calcular por montos
  IF NOT EXISTS (SELECT 1 FROM mercados WHERE codigo = v_merc AND calculo_automatico) THEN
    RAISE EXCEPTION 'MERCADO_SIN_CALCULO: el mercado % no admite el ingreso por montos', v_merc USING ERRCODE = '22023';
  END IF;

  -- Montos antes de escribir nada (mismos mensajes que calcular_factores)
  PERFORM validar_montos(p_montos);

  -- M-4 · instrumento y secuencia (RF-04)
  SELECT inscrito, mercado INTO v_inscrito, v_merc_inst FROM instrumentos WHERE nemo = v_nemo;
  IF FOUND AND v_merc_inst <> v_merc THEN
    RAISE EXCEPTION 'INSTRUMENTO_OTRO_MERCADO: el instrumento % pertenece al mercado %', v_nemo, v_merc_inst USING ERRCODE = '22023';
  END IF;
  IF NOT FOUND THEN
    INSERT INTO instrumentos (nemo, mercado, nombre, inscrito) VALUES (v_nemo, v_merc, left(v_desc, 120), false);
    v_inscrito := false;
  END IF;
  IF v_inscrito THEN
    v_sec_txt := nullif(btrim(p_cabecera ->> 'secuencia_evento'), '');
    IF v_sec_txt IS NULL OR v_sec_txt !~ '^[0-9]{1,9}$' OR v_sec_txt::int <= 0 THEN
      RAISE EXCEPTION 'CABECERA_INCOMPLETA:secuencia_evento: la secuencia es un entero mayor que 0' USING ERRCODE = '22023';
    END IF;
    v_sec := v_sec_txt::int;
  ELSE
    v_sec := nextval('seq_evento_no_inscrito');   -- no inscrito: se ignora la del cliente
  END IF;

  IF EXISTS (SELECT 1 FROM calificaciones
              WHERE ejercicio = v_ejer::smallint AND mercado = v_merc AND instrumento = v_nemo
                AND fecha_pago = v_fecha AND secuencia_evento = v_sec AND corredor_id = v_corredor) THEN
    RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
  END IF;

  BEGIN
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, creado_por)
    VALUES (v_ejer::smallint, v_merc, v_nemo, v_fecha, v_sec, v_corredor,
            v_desc, v_isfut, coalesce(v_fact_txt::numeric, 0), 'MANUAL', v_uid)
    RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN   -- carrera con otro ingreso idéntico
    RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
  END;

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT v_id, cf.columna, cf.monto, cf.factor FROM calcular_factores(p_montos) cf;
  RETURN v_id;
END $$;

REVOKE EXECUTE ON FUNCTION public.validar_montos(jsonb), public.calcular_factores(jsonb),
                           public.ingresar_por_montos(jsonb, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.validar_montos(jsonb), public.calcular_factores(jsonb),
                          public.ingresar_por_montos(jsonb, jsonb) TO authenticated;

-- ===== 20261125120000_ingreso_por_factores.sql =====
-- =====================================================================
-- HU-07 · RF-06 «Ingresar o corregir factores directamente» (D24, D1)
--
--  · esquema privado                    nuevo, NO expuesto por la API (F-2)
--  · privado.preparar_calificacion(...) la cabecera de D23 (M-1, M-3, M-4),
--                                       compartida por los dos ingresos (F-2)
--  · ingresar_por_montos(...)           misma firma y mismos códigos; ahora
--                                       usa preparar_calificacion (F-2)
--  · validar_factores(jsonb)            nueva (F-4)
--  · ingresar_por_factores(...)         nueva RPC (F-3)
--
-- Todo es SECURITY INVOKER con search_path = public: la RLS (calif_insert,
-- fact_write, instr_insert) sigue decidiendo quién escribe qué. La matriz RLS
-- no cambia. Cada rechazo empieza con un código estable (CODIGO[:campo]) que
-- la app traduce; ningún error de entrada llega como 22P02, 23502, 23505 ni
-- 23514. El trigger diferido ct_validar_suma_factores queda como última
-- barrera de la suma (D1).
-- =====================================================================

-- ---------- Esquema privado (D24 F-2) ---------------------------------
-- La API expone solo public y graphql_public (config.toml [api] schemas y la
-- configuración del proyecto). privado no se agrega a esa lista: sus funciones
-- no son RPC. authenticated necesita USAGE y EXECUTE porque las RPC son
-- SECURITY INVOKER y las llaman con sus propios privilegios.
CREATE SCHEMA IF NOT EXISTS privado;
REVOKE ALL ON SCHEMA privado FROM PUBLIC, anon;
GRANT USAGE ON SCHEMA privado TO authenticated;

-- ---------- privado.preparar_calificacion (D24 F-2; D23 M-1, M-3, M-4) ---
-- Valida la cabecera, registra el instrumento no inscrito, asigna la
-- secuencia y comprueba la llave duplicada. Devuelve los valores listos para
-- el INSERT en calificaciones como parámetros OUT: un record con tipos
-- exactos, sin volver a leer jsonb y sin crear un tipo compuesto aparte.
-- p_exige_calculo: el ingreso por montos exige un mercado con
-- calculo_automatico; el ingreso por factores solo exige que exista (F-3).
CREATE OR REPLACE FUNCTION privado.preparar_calificacion(
  p_cabecera jsonb,
  p_exige_calculo boolean,
  OUT o_ejercicio smallint,
  OUT o_mercado char(2),
  OUT o_instrumento text,
  OUT o_fecha_pago date,
  OUT o_secuencia integer,
  OUT o_corredor integer,
  OUT o_descripcion text,
  OUT o_isfut boolean,
  OUT o_factor_actualizacion numeric)
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = public AS $$
DECLARE
  v_merc      text;
  v_ejer      text;
  v_nemo      text;
  v_fecha_txt text;
  v_desc      text;
  v_fact_txt  text;
  v_sec_txt   text;
  v_inscrito  boolean;
  v_merc_inst char(2);
BEGIN
  -- M-1 · solo el analista, para su corredora (nunca la de la cabecera)
  IF NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ingresar calificaciones' USING ERRCODE = '42501';
  END IF;
  o_corredor := mi_corredor();

  IF p_cabecera IS NULL OR jsonb_typeof(p_cabecera) <> 'object' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:cabecera: se espera un objeto con los datos de la calificación' USING ERRCODE = '22023';
  END IF;

  -- M-3 · cabecera, campo por campo
  v_merc := nullif(btrim(p_cabecera ->> 'mercado'), '');
  IF v_merc IS NULL OR v_merc !~ '^[A-Z]{2}$' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:mercado: indica el mercado' USING ERRCODE = '22023';
  END IF;

  v_ejer := nullif(btrim(p_cabecera ->> 'ejercicio'), '');
  IF v_ejer IS NULL OR v_ejer !~ '^[0-9]{4}$'
     OR v_ejer::int NOT BETWEEN 2000 AND extract(year FROM current_date)::int THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:ejercicio: el ejercicio debe ser un año entre 2000 y el actual' USING ERRCODE = '22023';
  END IF;

  v_nemo := upper(nullif(btrim(p_cabecera ->> 'instrumento'), ''));
  IF v_nemo IS NULL OR v_nemo !~ '^[A-Z0-9]{1,20}$' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:instrumento: solo letras y números, hasta 20' USING ERRCODE = '22023';
  END IF;

  v_fecha_txt := nullif(btrim(p_cabecera ->> 'fecha_pago'), '');
  IF v_fecha_txt IS NULL OR v_fecha_txt !~ '^[0-9]{2}-[0-9]{2}-[0-9]{4}$' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:fecha_pago: la fecha de pago va como DD-MM-YYYY' USING ERRCODE = '22023';
  END IF;
  BEGIN
    o_fecha_pago := make_date(substr(v_fecha_txt, 7, 4)::int, substr(v_fecha_txt, 4, 2)::int, substr(v_fecha_txt, 1, 2)::int);
  EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:fecha_pago: la fecha de pago no existe' USING ERRCODE = '22023';
  END;

  v_desc := nullif(btrim(p_cabecera ->> 'descripcion'), '');
  IF v_desc IS NULL OR length(v_desc) > 200 THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:descripcion: indica la descripción (hasta 200 caracteres)' USING ERRCODE = '22023';
  END IF;

  o_isfut := false;
  IF p_cabecera ? 'isfut' AND jsonb_typeof(p_cabecera -> 'isfut') <> 'null' THEN
    IF jsonb_typeof(p_cabecera -> 'isfut') <> 'boolean' THEN
      RAISE EXCEPTION 'CABECERA_INCOMPLETA:isfut: ISFUT es sí o no' USING ERRCODE = '22023';
    END IF;
    o_isfut := (p_cabecera ->> 'isfut')::boolean;
  END IF;

  v_fact_txt := nullif(btrim(p_cabecera ->> 'factor_actualizacion'), '');
  IF v_fact_txt IS NOT NULL AND v_fact_txt !~ '^[0-9]{1,10}(\.[0-9]{1,8})?$' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:factor_actualizacion: número >= 0 con hasta 8 decimales' USING ERRCODE = '22023';
  END IF;

  -- M-3 · el mercado debe existir; por montos, además, calcular (F-3)
  IF p_exige_calculo THEN
    IF NOT EXISTS (SELECT 1 FROM mercados WHERE codigo = v_merc AND calculo_automatico) THEN
      RAISE EXCEPTION 'MERCADO_SIN_CALCULO: el mercado % no admite el ingreso por montos', v_merc USING ERRCODE = '22023';
    END IF;
  ELSIF NOT EXISTS (SELECT 1 FROM mercados WHERE codigo = v_merc) THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:mercado: el mercado % no existe', v_merc USING ERRCODE = '22023';
  END IF;

  -- M-4 · instrumento y secuencia (RF-04)
  SELECT inscrito, mercado INTO v_inscrito, v_merc_inst FROM instrumentos WHERE nemo = v_nemo;
  IF FOUND AND v_merc_inst <> v_merc THEN
    RAISE EXCEPTION 'INSTRUMENTO_OTRO_MERCADO: el instrumento % pertenece al mercado %', v_nemo, v_merc_inst USING ERRCODE = '22023';
  END IF;
  IF NOT FOUND THEN
    INSERT INTO instrumentos (nemo, mercado, nombre, inscrito) VALUES (v_nemo, v_merc, left(v_desc, 120), false);
    v_inscrito := false;
  END IF;
  IF v_inscrito THEN
    v_sec_txt := nullif(btrim(p_cabecera ->> 'secuencia_evento'), '');
    IF v_sec_txt IS NULL OR v_sec_txt !~ '^[0-9]{1,9}$' OR v_sec_txt::int <= 0 THEN
      RAISE EXCEPTION 'CABECERA_INCOMPLETA:secuencia_evento: la secuencia es un entero mayor que 0' USING ERRCODE = '22023';
    END IF;
    o_secuencia := v_sec_txt::int;
  ELSE
    o_secuencia := nextval('seq_evento_no_inscrito');   -- no inscrito: se ignora la del cliente
  END IF;

  o_ejercicio   := v_ejer::smallint;
  o_mercado     := v_merc;
  o_instrumento := v_nemo;
  o_descripcion := v_desc;
  o_factor_actualizacion := coalesce(v_fact_txt::numeric, 0);

  IF EXISTS (SELECT 1 FROM calificaciones
              WHERE ejercicio = o_ejercicio AND mercado = o_mercado AND instrumento = o_instrumento
                AND fecha_pago = o_fecha_pago AND secuencia_evento = o_secuencia AND corredor_id = o_corredor) THEN
    RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
  END IF;
END $$;

-- ---------- ingresar_por_montos (D23; D24 F-2: misma firma) -------------
CREATE OR REPLACE FUNCTION public.ingresar_por_montos(p_cabecera jsonb, p_montos jsonb)
RETURNS bigint
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = public AS $$
DECLARE
  v record;
  v_id bigint;
BEGIN
  SELECT * INTO v FROM privado.preparar_calificacion(p_cabecera, true);
  PERFORM validar_montos(p_montos);   -- mismos mensajes que calcular_factores

  BEGIN
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, creado_por)
    VALUES (v.o_ejercicio, v.o_mercado, v.o_instrumento, v.o_fecha_pago, v.o_secuencia, v.o_corredor,
            v.o_descripcion, v.o_isfut, v.o_factor_actualizacion, 'MANUAL', auth.uid())
    RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN   -- carrera con otro ingreso idéntico
    RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
  END;

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT v_id, cf.columna, cf.monto, cf.factor FROM calcular_factores(p_montos) cf;
  RETURN v_id;
END $$;

-- ---------- validar_factores (D24 F-4) ---------------------------------
-- Claves 8 a 37 (sin ceros a la izquierda); una clave ausente vale 0. Cada
-- valor es texto o número JSON (como D23 Z-4) entre 0 y 1 con hasta 8
-- decimales. La base NO redondea: 9 decimales son un error del cliente (F-6).
-- La suma usa columnas_sii.en_suma_validacion (8 a 16), no columnas fijas.
-- STABLE y no IMMUTABLE porque lee el catálogo columnas_sii.
CREATE OR REPLACE FUNCTION public.validar_factores(p_factores jsonb) RETURNS void
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = public AS $$
DECLARE
  v_clave text;
  v_valor jsonb;
  v_texto text;
  v_suma  numeric;
BEGIN
  IF p_factores IS NULL OR jsonb_typeof(p_factores) <> 'object' THEN
    RAISE EXCEPTION 'FACTOR_INVALIDO:factores: se espera un objeto {"columna": "factor"}' USING ERRCODE = '22023';
  END IF;
  FOR v_clave, v_valor IN SELECT key, value FROM jsonb_each(p_factores) LOOP
    IF v_clave !~ '^(8|9|[12][0-9]|3[0-7])$' THEN
      RAISE EXCEPTION 'FACTOR_INVALIDO:%: la columna no existe (8 a 37)', left(v_clave, 10) USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(v_valor) NOT IN ('string', 'number') THEN
      RAISE EXCEPTION 'FACTOR_INVALIDO:%: el factor debe ser un número', v_clave USING ERRCODE = '22023';
    END IF;
    v_texto := btrim(v_valor #>> '{}');
    IF v_texto !~ '^(0(\.[0-9]{1,8})?|1(\.0{1,8})?)$' THEN
      RAISE EXCEPTION 'FACTOR_INVALIDO:%: entre 0 y 1, con hasta 8 decimales', v_clave USING ERRCODE = '22023';
    END IF;
  END LOOP;

  IF NOT EXISTS (SELECT 1 FROM jsonb_each_text(p_factores) WHERE btrim(value)::numeric <> 0) THEN
    RAISE EXCEPTION 'FACTORES_EN_CERO: todos los factores están en cero' USING ERRCODE = '22023';
  END IF;

  SELECT coalesce(sum(btrim(f.value)::numeric), 0) INTO v_suma
    FROM jsonb_each_text(p_factores) f
    JOIN columnas_sii c ON c.numero = f.key::smallint
   WHERE c.en_suma_validacion;
  IF v_suma > 1 THEN
    RAISE EXCEPTION 'SUMA_FACTORES_EXCEDE:%: la suma de los factores 8 a 16 supera 1', v_suma::numeric(18,8)
      USING ERRCODE = '22023';
  END IF;
END $$;

-- ---------- ingresar_por_factores (D24 F-3) ------------------------------
-- Origen MANUAL, las 30 filas de factores con monto en null (no hay montos que
-- los respalden). El mercado no necesita calculo_automatico.
CREATE OR REPLACE FUNCTION public.ingresar_por_factores(p_cabecera jsonb, p_factores jsonb)
RETURNS bigint
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = public AS $$
DECLARE
  v record;
  v_id bigint;
BEGIN
  SELECT * INTO v FROM privado.preparar_calificacion(p_cabecera, false);
  PERFORM validar_factores(p_factores);

  BEGIN
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, creado_por)
    VALUES (v.o_ejercicio, v.o_mercado, v.o_instrumento, v.o_fecha_pago, v.o_secuencia, v.o_corredor,
            v.o_descripcion, v.o_isfut, v.o_factor_actualizacion, 'MANUAL', auth.uid())
    RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN   -- carrera con otro ingreso idéntico
    RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
  END;

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT v_id, c.numero, NULL, coalesce(btrim(p_factores #>> ARRAY[c.numero::text])::numeric, 0)::numeric(18,8)
    FROM columnas_sii c
   ORDER BY c.numero;
  RETURN v_id;
END $$;

-- ---------- Permisos (D24 F-2 y F-3) -------------------------------------
REVOKE EXECUTE ON FUNCTION privado.preparar_calificacion(jsonb, boolean),
                           public.ingresar_por_montos(jsonb, jsonb),
                           public.validar_factores(jsonb),
                           public.ingresar_por_factores(jsonb, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION privado.preparar_calificacion(jsonb, boolean),
                          public.ingresar_por_montos(jsonb, jsonb),
                          public.validar_factores(jsonb),
                          public.ingresar_por_factores(jsonb, jsonb) TO authenticated;

-- ===== 20261127120000_modificar_eliminar.sql =====
-- =====================================================================
-- HU-08 · Modificar y eliminar una calificación (D25 E-2 a E-5)
-- T1 (NUAM-55): privado.obtener_ajuste, ajustar_calificacion_oficial redefinida,
--               modificar_por_montos y modificar_por_factores.
-- T2 (NUAM-56): eliminar_calificacion.
--
-- Reglas que no cambian: la matriz RLS, ningún SECURITY DEFINER nuevo, ningún
-- service_role. Todas las funciones son SECURITY INVOKER con search_path=public,
-- así la RLS de calificaciones y factores decide qué ve y qué escribe cada uno.
-- Las modificaciones usan solo UPDATE de las filas que cambian: los triggers
-- existentes registran en la bitácora cada valor anterior y nuevo y actualizan
-- modificado_en (RF-07, RF-10). La eliminación es un DELETE físico (P6).
-- =====================================================================

-- ---------------------------------------------------------------------
-- Campos editables de la cabecera (D23 M-3): una sola regla para el ingreso
-- (preparar_calificacion) y la modificación. Devuelve NULL en un campo que no
-- viene en p_datos. p_exige_descripcion: el ingreso la exige; la modificación,
-- solo si viene.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.validar_campos_editables(
  p_datos jsonb,
  p_exige_descripcion boolean,
  OUT o_descripcion text,
  OUT o_isfut boolean,
  OUT o_factor_actualizacion numeric)
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public
AS $$
DECLARE
  v_fact_txt text;
BEGIN
  IF p_exige_descripcion OR p_datos ? 'descripcion' THEN
    o_descripcion := nullif(btrim(p_datos ->> 'descripcion'), '');
    IF o_descripcion IS NULL OR length(o_descripcion) > 200 THEN
      RAISE EXCEPTION 'CABECERA_INCOMPLETA:descripcion: indica la descripción (hasta 200 caracteres)' USING ERRCODE = '22023';
    END IF;
  END IF;

  IF p_datos ? 'isfut' THEN
    IF jsonb_typeof(p_datos -> 'isfut') = 'null' THEN
      o_isfut := false;
    ELSIF jsonb_typeof(p_datos -> 'isfut') <> 'boolean' THEN
      RAISE EXCEPTION 'CABECERA_INCOMPLETA:isfut: ISFUT es sí o no' USING ERRCODE = '22023';
    ELSE
      o_isfut := (p_datos ->> 'isfut')::boolean;
    END IF;
  END IF;

  IF p_datos ? 'factor_actualizacion' THEN
    v_fact_txt := nullif(btrim(p_datos ->> 'factor_actualizacion'), '');
    IF v_fact_txt IS NOT NULL AND v_fact_txt !~ '^[0-9]{1,10}(\.[0-9]{1,8})?$' THEN
      RAISE EXCEPTION 'CABECERA_INCOMPLETA:factor_actualizacion: número >= 0 con hasta 8 decimales' USING ERRCODE = '22023';
    END IF;
    o_factor_actualizacion := coalesce(v_fact_txt::numeric, 0);
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- preparar_calificacion (HU-06/HU-07): misma firma, mismos códigos y el mismo
-- orden de validación. Solo cambia que descripción, ISFUT y factor de
-- actualización se validan en privado.validar_campos_editables.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.preparar_calificacion(
  p_cabecera jsonb,
  p_exige_calculo boolean,
  OUT o_ejercicio smallint,
  OUT o_mercado char(2),
  OUT o_instrumento text,
  OUT o_fecha_pago date,
  OUT o_secuencia integer,
  OUT o_corredor integer,
  OUT o_descripcion text,
  OUT o_isfut boolean,
  OUT o_factor_actualizacion numeric)
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_merc      text;
  v_ejer      text;
  v_nemo      text;
  v_fecha_txt text;
  v_sec_txt   text;
  v_inscrito  boolean;
  v_merc_inst char(2);
  v_campos    record;
BEGIN
  -- M-1 · solo el analista, para su corredora (nunca la de la cabecera)
  IF NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ingresar calificaciones' USING ERRCODE = '42501';
  END IF;
  o_corredor := mi_corredor();

  IF p_cabecera IS NULL OR jsonb_typeof(p_cabecera) <> 'object' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:cabecera: se espera un objeto con los datos de la calificación' USING ERRCODE = '22023';
  END IF;

  -- M-3 · cabecera, campo por campo
  v_merc := nullif(btrim(p_cabecera ->> 'mercado'), '');
  IF v_merc IS NULL OR v_merc !~ '^[A-Z]{2}$' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:mercado: indica el mercado' USING ERRCODE = '22023';
  END IF;

  v_ejer := nullif(btrim(p_cabecera ->> 'ejercicio'), '');
  IF v_ejer IS NULL OR v_ejer !~ '^[0-9]{4}$'
     OR v_ejer::int NOT BETWEEN 2000 AND extract(year FROM current_date)::int THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:ejercicio: el ejercicio debe ser un año entre 2000 y el actual' USING ERRCODE = '22023';
  END IF;

  v_nemo := upper(nullif(btrim(p_cabecera ->> 'instrumento'), ''));
  IF v_nemo IS NULL OR v_nemo !~ '^[A-Z0-9]{1,20}$' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:instrumento: solo letras y números, hasta 20' USING ERRCODE = '22023';
  END IF;

  v_fecha_txt := nullif(btrim(p_cabecera ->> 'fecha_pago'), '');
  IF v_fecha_txt IS NULL OR v_fecha_txt !~ '^[0-9]{2}-[0-9]{2}-[0-9]{4}$' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:fecha_pago: la fecha de pago va como DD-MM-YYYY' USING ERRCODE = '22023';
  END IF;
  BEGIN
    o_fecha_pago := make_date(substr(v_fecha_txt, 7, 4)::int, substr(v_fecha_txt, 4, 2)::int, substr(v_fecha_txt, 1, 2)::int);
  EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:fecha_pago: la fecha de pago no existe' USING ERRCODE = '22023';
  END;

  -- descripción (obligatoria), ISFUT y factor de actualización, en ese orden
  SELECT * INTO v_campos FROM privado.validar_campos_editables(p_cabecera, true);
  o_descripcion := v_campos.o_descripcion;
  o_isfut := coalesce(v_campos.o_isfut, false);

  -- M-3 · el mercado debe existir; por montos, además, calcular (F-3)
  IF p_exige_calculo THEN
    IF NOT EXISTS (SELECT 1 FROM mercados WHERE codigo = v_merc AND calculo_automatico) THEN
      RAISE EXCEPTION 'MERCADO_SIN_CALCULO: el mercado % no admite el ingreso por montos', v_merc USING ERRCODE = '22023';
    END IF;
  ELSIF NOT EXISTS (SELECT 1 FROM mercados WHERE codigo = v_merc) THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:mercado: el mercado % no existe', v_merc USING ERRCODE = '22023';
  END IF;

  -- M-4 · instrumento y secuencia (RF-04)
  SELECT inscrito, mercado INTO v_inscrito, v_merc_inst FROM instrumentos WHERE nemo = v_nemo;
  IF FOUND AND v_merc_inst <> v_merc THEN
    RAISE EXCEPTION 'INSTRUMENTO_OTRO_MERCADO: el instrumento % pertenece al mercado %', v_nemo, v_merc_inst USING ERRCODE = '22023';
  END IF;
  IF NOT FOUND THEN
    INSERT INTO instrumentos (nemo, mercado, nombre, inscrito) VALUES (v_nemo, v_merc, left(o_descripcion, 120), false);
    v_inscrito := false;
  END IF;
  IF v_inscrito THEN
    v_sec_txt := nullif(btrim(p_cabecera ->> 'secuencia_evento'), '');
    IF v_sec_txt IS NULL OR v_sec_txt !~ '^[0-9]{1,9}$' OR v_sec_txt::int <= 0 THEN
      RAISE EXCEPTION 'CABECERA_INCOMPLETA:secuencia_evento: la secuencia es un entero mayor que 0' USING ERRCODE = '22023';
    END IF;
    o_secuencia := v_sec_txt::int;
  ELSE
    o_secuencia := nextval('seq_evento_no_inscrito');   -- no inscrito: se ignora la del cliente
  END IF;

  o_ejercicio   := v_ejer::smallint;
  o_mercado     := v_merc;
  o_instrumento := v_nemo;
  o_factor_actualizacion := coalesce(v_campos.o_factor_actualizacion, 0);

  IF EXISTS (SELECT 1 FROM calificaciones
              WHERE ejercicio = o_ejercicio AND mercado = o_mercado AND instrumento = o_instrumento
                AND fecha_pago = o_fecha_pago AND secuencia_evento = o_secuencia AND corredor_id = o_corredor) THEN
    RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- E-4 · Una sola lógica de ajuste. Devuelve el ajuste de la corredora del
-- usuario sobre la oficial p_oficial_id; si no existe, lo crea con la cabecera,
-- los montos y los factores de la oficial (origen MANUAL). Los cambios se le
-- aplican después con UPDATE, en la misma transacción.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.obtener_ajuste(p_oficial_id bigint)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_corredor  integer := mi_corredor();
  v_oficial   calificaciones%ROWTYPE;
  v_ajuste_id bigint;
BEGIN
  IF v_corredor IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ajustar una calificación oficial'
      USING ERRCODE = '42501';
  END IF;

  -- La oficial debe existir y ser visible para el usuario (RLS).
  SELECT * INTO v_oficial FROM calificaciones WHERE id = p_oficial_id AND corredor_id IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'OFICIAL_NO_ENCONTRADA: la calificación % no es una calificación oficial', p_oficial_id
      USING ERRCODE = 'P0002';
  END IF;

  SELECT id INTO v_ajuste_id FROM calificaciones
   WHERE calificacion_oficial_id = p_oficial_id AND corredor_id = v_corredor;
  IF v_ajuste_id IS NOT NULL THEN
    RETURN v_ajuste_id;
  END IF;

  BEGIN
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, calificacion_oficial_id, creado_por)
    VALUES (v_oficial.ejercicio, v_oficial.mercado, v_oficial.instrumento, v_oficial.fecha_pago,
            v_oficial.secuencia_evento, v_corredor, v_oficial.descripcion,
            v_oficial.isfut, v_oficial.factor_actualizacion, 'MANUAL', v_oficial.id, auth.uid())
    RETURNING id INTO v_ajuste_id;
  EXCEPTION WHEN unique_violation THEN
    -- Otra persona de la misma corredora lo creó al mismo tiempo: se usa ese.
    SELECT id INTO v_ajuste_id FROM calificaciones
     WHERE calificacion_oficial_id = p_oficial_id AND corredor_id = v_corredor;
    -- Adenda de D25, H-2: la llave la ocupa una calificación propia que no es ajuste
    IF v_ajuste_id IS NULL THEN
      RAISE EXCEPTION 'CALIFICACION_DUPLICADA: tu corredora ya tiene una calificación propia con la misma llave'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_ajuste_id;
  END;

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT v_ajuste_id, s.numero, f.monto, coalesce(f.factor, 0)
    FROM columnas_sii s
    LEFT JOIN factores f ON f.calificacion_id = v_oficial.id AND f.columna = s.numero;

  RETURN v_ajuste_id;
END $$;

-- ---------------------------------------------------------------------
-- ajustar_calificacion_oficial (HU-02, P4): misma firma, mismos códigos y el
-- mismo resultado. La búsqueda o creación del ajuste pasa a obtener_ajuste.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION ajustar_calificacion_oficial(
  p_oficial_id bigint,
  p_factores jsonb DEFAULT '{}'::jsonb,
  p_descripcion text DEFAULT NULL)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_corredor  integer := mi_corredor();
  v_ajuste_id bigint;
  v_clave     text;
BEGIN
  IF v_corredor IS NULL OR NOT es_analista() THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ajustar una calificación oficial'
      USING ERRCODE = '42501';
  END IF;

  IF p_factores IS NULL OR jsonb_typeof(p_factores) <> 'object' THEN
    RAISE EXCEPTION 'FACTORES_INVALIDOS: se espera un objeto {"columna": factor}' USING ERRCODE = '22023';
  END IF;
  FOR v_clave IN SELECT jsonb_object_keys(p_factores) LOOP
    -- «8», no «08»: así se busca la columna después en p_factores
    IF v_clave !~ '^[1-9][0-9]?$' OR NOT EXISTS (SELECT 1 FROM columnas_sii WHERE numero = v_clave::smallint) THEN
      RAISE EXCEPTION 'COLUMNA_INEXISTENTE: la columna % no existe (8 a 37)', v_clave USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(p_factores -> v_clave) <> 'number' THEN
      RAISE EXCEPTION 'FACTOR_INVALIDO: el factor de la columna % debe ser numérico', v_clave USING ERRCODE = '22023';
    END IF;
  END LOOP;

  v_ajuste_id := privado.obtener_ajuste(p_oficial_id);   -- OFICIAL_NO_ENCONTRADA si no es oficial

  UPDATE factores f
     SET factor = round((p_factores ->> f.columna::text)::numeric, 8)
   WHERE f.calificacion_id = v_ajuste_id
     AND p_factores ? f.columna::text
     AND f.factor IS DISTINCT FROM round((p_factores ->> f.columna::text)::numeric, 8);
  IF p_descripcion IS NOT NULL THEN
    UPDATE calificaciones SET descripcion = left(p_descripcion, 200) WHERE id = v_ajuste_id;
  END IF;

  RETURN v_ajuste_id;
END $$;

-- ---------------------------------------------------------------------
-- E-3 · Lo común de modificar_por_montos y modificar_por_factores: quién,
-- qué campos, la versión y la fila. No escribe nada.
-- o_id es p_id; o_es_oficial dice si hay que obtener el ajuste antes de escribir.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.preparar_modificacion(
  p_id bigint,
  p_cambios jsonb,
  OUT o_id bigint,
  OUT o_es_oficial boolean,
  OUT o_mercado char(2),
  OUT o_descripcion text,
  OUT o_isfut boolean,
  OUT o_factor_actualizacion numeric)
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_clave   text;
  v_version timestamptz;
  v_fila    calificaciones%ROWTYPE;
  v_campos  record;
BEGIN
  IF mi_corredor() IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede modificar calificaciones' USING ERRCODE = '42501';
  END IF;

  IF p_cambios IS NULL OR jsonb_typeof(p_cambios) <> 'object' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:cambios: se espera un objeto con los campos que cambian' USING ERRCODE = '22023';
  END IF;
  -- E-2 · la llave de negocio, la corredora, el origen y el autor no se editan
  FOR v_clave IN SELECT jsonb_object_keys(p_cambios) LOOP
    IF v_clave NOT IN ('descripcion', 'isfut', 'factor_actualizacion', 'version') THEN
      RAISE EXCEPTION 'CAMPO_NO_EDITABLE:%: ese campo no se puede modificar',
        coalesce(nullif(regexp_replace(lower(left(v_clave, 40)), '[^a-z0-9_]', '', 'g'), ''), 'campo')
        USING ERRCODE = '22023';
    END IF;
  END LOOP;

  v_version := privado.leer_version(p_cambios -> 'version');

  SELECT * INTO v_campos FROM privado.validar_campos_editables(p_cambios, false);
  o_descripcion := v_campos.o_descripcion;
  o_isfut := v_campos.o_isfut;
  o_factor_actualizacion := v_campos.o_factor_actualizacion;

  v_fila := privado.leer_fila(p_id, v_version);
  o_id := v_fila.id;
  o_es_oficial := v_fila.corredor_id IS NULL;
  o_mercado := v_fila.mercado;

  -- Adenda de D25, H-1: si la corredora ya tiene el ajuste de esta oficial, la
  -- pantalla quedó atrás (la grilla muestra el ajuste, no la oficial). No se
  -- escribe nada: hay que abrir el ajuste y comparar su propia versión.
  IF o_es_oficial AND EXISTS (SELECT 1 FROM calificaciones
                               WHERE calificacion_oficial_id = p_id AND corredor_id = mi_corredor()) THEN
    RAISE EXCEPTION 'CALIFICACION_DESACTUALIZADA: tu corredora ya tiene un ajuste de la calificación %; ábrelo para modificarlo', p_id
      USING ERRCODE = '22023';
  END IF;
END $$;

-- Adenda de D25, H-1 (carrera): el ajuste que obtiene una modificación de la
-- oficial debe haberse creado en esta misma transacción. Si otra persona de la
-- corredora lo creó entre la lectura y el INSERT, obtener_ajuste devuelve el de
-- ella y no se escribe sobre sus cambios.
CREATE OR REPLACE FUNCTION privado.exigir_ajuste_nuevo(p_ajuste_id bigint, p_oficial_id bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  PERFORM 1 FROM calificaciones WHERE id = p_ajuste_id FOR UPDATE;
  IF (SELECT creado_en FROM calificaciones WHERE id = p_ajuste_id) IS DISTINCT FROM now() THEN
    RAISE EXCEPTION 'CALIFICACION_DESACTUALIZADA: tu corredora ya tiene un ajuste de la calificación %; ábrelo para modificarlo', p_oficial_id
      USING ERRCODE = '22023';
  END IF;
END $$;

-- La versión es el texto exacto de coalesce(modificado_en, creado_en) que leyó la
-- pantalla; se compara como instante (microsegundos), sin depender del formato.
CREATE OR REPLACE FUNCTION privado.leer_version(p_version jsonb)
RETURNS timestamptz
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
  v_txt text;
BEGIN
  IF p_version IS NULL OR jsonb_typeof(p_version) <> 'string' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:version: falta la versión que leyó la pantalla' USING ERRCODE = '22023';
  END IF;
  v_txt := nullif(btrim(p_version #>> '{}'), '');
  IF v_txt IS NULL OR v_txt !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}[T ][0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]{1,6})?([+-][0-9]{2}(:?[0-9]{2})?|Z)$' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:version: la versión no es una fecha válida' USING ERRCODE = '22023';
  END IF;
  BEGIN
    RETURN v_txt::timestamptz;
  EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:version: la versión no es una fecha válida' USING ERRCODE = '22023';
  END;
END $$;

-- La fila que el usuario ve (RLS), bloqueada si es suya, y comparada con la
-- versión. Una oficial no se bloquea (la RLS de UPDATE no la deja al analista):
-- se lee y se compara; el que se bloquea es su ajuste.
CREATE OR REPLACE FUNCTION privado.leer_fila(p_id bigint, p_version timestamptz)
RETURNS calificaciones
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_fila calificaciones%ROWTYPE;
BEGIN
  SELECT * INTO v_fila FROM calificaciones WHERE id = p_id AND corredor_id = mi_corredor() FOR UPDATE;
  IF NOT FOUND THEN
    SELECT * INTO v_fila FROM calificaciones WHERE id = p_id AND corredor_id IS NULL;
  END IF;
  IF NOT FOUND THEN
    -- no existe, o es de otra corredora y la RLS la oculta: la misma respuesta
    RAISE EXCEPTION 'CALIFICACION_NO_ENCONTRADA: la calificación % no existe o no la puedes ver', p_id USING ERRCODE = 'P0002';
  END IF;
  IF coalesce(v_fila.modificado_en, v_fila.creado_en) IS DISTINCT FROM p_version THEN
    RAISE EXCEPTION 'CALIFICACION_DESACTUALIZADA: otra persona cambió la calificación % después de que la abriste', p_id
      USING ERRCODE = '22023';
  END IF;
  RETURN v_fila;
END $$;

-- Aplica descripción, ISFUT y factor de actualización solo si alguno cambia
-- (un UPDATE sin cambios movería modificado_en).
CREATE OR REPLACE FUNCTION privado.actualizar_cabecera(p_id bigint, p_descripcion text, p_isfut boolean, p_factor_actualizacion numeric)
RETURNS void
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  UPDATE calificaciones c
     SET descripcion = coalesce(p_descripcion, c.descripcion),
         isfut = coalesce(p_isfut, c.isfut),
         factor_actualizacion = coalesce(p_factor_actualizacion, c.factor_actualizacion)
   WHERE c.id = p_id
     AND (c.descripcion, c.isfut, c.factor_actualizacion)
         IS DISTINCT FROM (coalesce(p_descripcion, c.descripcion), coalesce(p_isfut, c.isfut),
                           coalesce(p_factor_actualizacion, c.factor_actualizacion));
END $$;

-- ---------------------------------------------------------------------
-- E-3 · Modificar por montos: recalcula en la base y guarda montos y factores.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION modificar_por_montos(p_id bigint, p_cambios jsonb, p_montos jsonb)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v    record;
  v_id bigint;
BEGIN
  SELECT * INTO v FROM privado.preparar_modificacion(p_id, p_cambios);
  IF NOT EXISTS (SELECT 1 FROM mercados WHERE codigo = v.o_mercado AND calculo_automatico) THEN
    RAISE EXCEPTION 'MERCADO_SIN_CALCULO: el mercado % no admite el ingreso por montos', v.o_mercado USING ERRCODE = '22023';
  END IF;
  -- validar_montos + MONTOS_EN_CERO + FACTOR_FUERA_DE_RANGO, antes de escribir nada
  PERFORM count(*) FROM calcular_factores(p_montos);

  v_id := CASE WHEN v.o_es_oficial THEN privado.obtener_ajuste(v.o_id) ELSE v.o_id END;
  IF v.o_es_oficial THEN
    PERFORM privado.exigir_ajuste_nuevo(v_id, v.o_id);
  END IF;

  PERFORM privado.actualizar_cabecera(v_id, v.o_descripcion, v.o_isfut, v.o_factor_actualizacion);
  UPDATE factores f
     SET monto = t.monto, factor = t.factor
    FROM calcular_factores(p_montos) t
   WHERE f.calificacion_id = v_id AND f.columna = t.columna
     AND (f.monto IS DISTINCT FROM t.monto OR f.factor IS DISTINCT FROM t.factor);
  RETURN v_id;
END $$;

-- ---------------------------------------------------------------------
-- E-3 · Modificar por factores: los montos quedan en null (D24 F-3); los
-- factores que no vienen valen 0, como en el ingreso.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION modificar_por_factores(p_id bigint, p_cambios jsonb, p_factores jsonb)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v    record;
  v_id bigint;
BEGIN
  SELECT * INTO v FROM privado.preparar_modificacion(p_id, p_cambios);
  PERFORM validar_factores(p_factores);   -- antes de escribir nada

  v_id := CASE WHEN v.o_es_oficial THEN privado.obtener_ajuste(v.o_id) ELSE v.o_id END;
  IF v.o_es_oficial THEN
    PERFORM privado.exigir_ajuste_nuevo(v_id, v.o_id);
  END IF;

  PERFORM privado.actualizar_cabecera(v_id, v.o_descripcion, v.o_isfut, v.o_factor_actualizacion);
  UPDATE factores f
     SET monto = NULL,
         factor = n.factor
    FROM (SELECT c.numero AS columna,
                 coalesce(btrim(p_factores #>> ARRAY[c.numero::text])::numeric, 0)::numeric(18,8) AS factor
            FROM columnas_sii c) n
   WHERE f.calificacion_id = v_id AND f.columna = n.columna
     AND (f.monto IS NOT NULL OR f.factor IS DISTINCT FROM n.factor);
  RETURN v_id;
END $$;

-- ---------------------------------------------------------------------
-- E-5 · Eliminar: DELETE físico; los factores se borran en cascada y la
-- bitácora guarda la foto (tr_bitacora_delete, P6).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION eliminar_calificacion(p_id bigint, p_version text)
RETURNS void
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_version timestamptz;
BEGIN
  IF mi_corredor() IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede eliminar calificaciones' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM calificaciones WHERE id = p_id) THEN
    RAISE EXCEPTION 'CALIFICACION_NO_ENCONTRADA: la calificación % no existe o no la puedes ver', p_id USING ERRCODE = 'P0002';
  END IF;
  IF EXISTS (SELECT 1 FROM calificaciones WHERE id = p_id AND corredor_id IS NULL) THEN
    RAISE EXCEPTION 'OFICIAL_NO_SE_ELIMINA: las calificaciones oficiales no se eliminan desde la corredora' USING ERRCODE = '42501';
  END IF;
  v_version := privado.leer_version(to_jsonb(p_version));
  PERFORM privado.leer_fila(p_id, v_version);   -- bloquea y compara la versión

  DELETE FROM calificaciones WHERE id = p_id;
END $$;

-- ---------------------------------------------------------------------
-- Permisos: nada para PUBLIC ni anon; EXECUTE para authenticated.
-- ---------------------------------------------------------------------
REVOKE ALL ON FUNCTION
  privado.validar_campos_editables(jsonb, boolean),
  privado.preparar_calificacion(jsonb, boolean),
  privado.obtener_ajuste(bigint),
  privado.preparar_modificacion(bigint, jsonb),
  privado.leer_version(jsonb),
  privado.leer_fila(bigint, timestamptz),
  privado.actualizar_cabecera(bigint, text, boolean, numeric),
  privado.exigir_ajuste_nuevo(bigint, bigint),
  public.ajustar_calificacion_oficial(bigint, jsonb, text),
  public.modificar_por_montos(bigint, jsonb, jsonb),
  public.modificar_por_factores(bigint, jsonb, jsonb),
  public.eliminar_calificacion(bigint, text)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION
  privado.validar_campos_editables(jsonb, boolean),
  privado.preparar_calificacion(jsonb, boolean),
  privado.obtener_ajuste(bigint),
  privado.preparar_modificacion(bigint, jsonb),
  privado.leer_version(jsonb),
  privado.leer_fila(bigint, timestamptz),
  privado.actualizar_cabecera(bigint, text, boolean, numeric),
  privado.exigir_ajuste_nuevo(bigint, bigint),
  public.ajustar_calificacion_oficial(bigint, jsonb, text),
  public.modificar_por_montos(bigint, jsonb, jsonb),
  public.modificar_por_factores(bigint, jsonb, jsonb),
  public.eliminar_calificacion(bigint, text)
TO authenticated;

-- ===== 20261201120000_carga_factores_csv.sql =====
-- =====================================================================
-- HU-11 · Carga masiva de factores por CSV (D27 y su adenda Z-1 a Z-4)
--
--  · Validadores por campo en privado (Z-4): devuelven «CODIGO:campo: mensaje»
--    o NULL. preparar_calificacion, validar_campos_editables y validar_factores
--    los usan y lanzan el primero con el mismo SQLSTATE 22023 y el mismo texto.
--  · validar_carga_factores: errores {fila, columna, codigo} por conjuntos,
--    sin bloques EXCEPTION y sin escribir.
--  · privado.crear_ajustes: única definición de la copia desde la oficial (Z-3);
--    obtener_ajuste la usa con un solo id.
--  · grabar_carga_factores: SET statement_timeout = '60s' (PostgREST lo aplica
--    antes de llamarla, Z-1), ruta de Storage verificada, upsert por llave por
--    conjuntos y todo en una transacción.
--  · Aviso de Realtime por sentencia (A-6 y Z-2): triggers FOR EACH STATEMENT
--    con tablas de transición, uno por evento, en calificaciones y factores.
--
-- Reglas que no cambian: la matriz RLS, ningún SECURITY DEFINER nuevo (el aviso
-- sigue en tg_calificaciones_aviso), ningún service_role.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Z-4 · Validadores por campo. plpgsql con IF anidados: ninguna conversión se
-- evalúa sobre un texto que no pasó su formato (sin plegado de constantes).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.error_mercado(p_mercado text)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = public AS $$
DECLARE v text := nullif(btrim(p_mercado), '');
BEGIN
  IF v IS NULL OR v !~ '^[A-Z]{2}$' THEN
    RETURN 'CABECERA_INCOMPLETA:mercado: indica el mercado';
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION privado.error_ejercicio(p_ejercicio text)
RETURNS text LANGUAGE plpgsql STABLE SET search_path = public AS $$
DECLARE v text := nullif(btrim(p_ejercicio), '');
BEGIN
  IF v IS NULL OR v !~ '^[0-9]{4}$' THEN
    RETURN 'CABECERA_INCOMPLETA:ejercicio: el ejercicio debe ser un año entre 2000 y el actual';
  END IF;
  IF v::int NOT BETWEEN 2000 AND extract(year FROM current_date)::int THEN
    RETURN 'CABECERA_INCOMPLETA:ejercicio: el ejercicio debe ser un año entre 2000 y el actual';
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION privado.error_instrumento(p_instrumento text)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = public AS $$
DECLARE v text := upper(nullif(btrim(p_instrumento), ''));
BEGIN
  IF v IS NULL OR v !~ '^[A-Z0-9]{1,20}$' THEN
    RETURN 'CABECERA_INCOMPLETA:instrumento: solo letras y números, hasta 20';
  END IF;
  RETURN NULL;
END $$;

-- DD-MM-YYYY que existe en el calendario, sin llamar a make_date con una fecha inválida
CREATE OR REPLACE FUNCTION privado.error_fecha_pago(p_fecha text)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = public AS $$
DECLARE
  v text := nullif(btrim(p_fecha), '');
  d int; m int; a int; dias int;
BEGIN
  IF v IS NULL OR v !~ '^[0-9]{2}-[0-9]{2}-[0-9]{4}$' THEN
    RETURN 'CABECERA_INCOMPLETA:fecha_pago: la fecha de pago va como DD-MM-YYYY';
  END IF;
  d := substr(v, 1, 2)::int; m := substr(v, 4, 2)::int; a := substr(v, 7, 4)::int;
  IF a < 1 OR m < 1 OR m > 12 OR d < 1 THEN
    RETURN 'CABECERA_INCOMPLETA:fecha_pago: la fecha de pago no existe';
  END IF;
  dias := CASE WHEN m = 2 THEN CASE WHEN (a % 4 = 0 AND a % 100 <> 0) OR a % 400 = 0 THEN 29 ELSE 28 END
               WHEN m IN (4, 6, 9, 11) THEN 30 ELSE 31 END;
  IF d > dias THEN
    RETURN 'CABECERA_INCOMPLETA:fecha_pago: la fecha de pago no existe';
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION privado.error_secuencia(p_secuencia text)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = public AS $$
DECLARE v text := nullif(btrim(p_secuencia), '');
BEGIN
  IF v IS NULL OR v !~ '^[0-9]{1,9}$' THEN
    RETURN 'CABECERA_INCOMPLETA:secuencia_evento: la secuencia es un entero mayor que 0';
  END IF;
  IF v::int <= 0 THEN
    RETURN 'CABECERA_INCOMPLETA:secuencia_evento: la secuencia es un entero mayor que 0';
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION privado.error_descripcion(p_descripcion text)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = public AS $$
DECLARE v text := nullif(btrim(p_descripcion), '');
BEGIN
  IF v IS NULL OR length(v) > 200 THEN
    RETURN 'CABECERA_INCOMPLETA:descripcion: indica la descripción (hasta 200 caracteres)';
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION privado.error_factor_actualizacion(p_factor text)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = public AS $$
DECLARE v text := nullif(btrim(p_factor), '');
BEGIN
  IF v IS NOT NULL AND v !~ '^[0-9]{1,10}(\.[0-9]{1,8})?$' THEN
    RETURN 'CABECERA_INCOMPLETA:factor_actualizacion: número >= 0 con hasta 8 decimales';
  END IF;
  RETURN NULL;
END $$;

-- El mercado debe existir; por montos, además, admitir el cálculo (D23 M-3, D24 F-3)
CREATE OR REPLACE FUNCTION privado.error_mercado_existe(p_mercado text, p_exige_calculo boolean)
RETURNS text LANGUAGE plpgsql STABLE SET search_path = public AS $$
DECLARE v text := nullif(btrim(p_mercado), '');
BEGIN
  IF p_exige_calculo THEN
    IF NOT EXISTS (SELECT 1 FROM mercados WHERE codigo = v AND calculo_automatico) THEN
      RETURN format('MERCADO_SIN_CALCULO: el mercado %s no admite el ingreso por montos', v);
    END IF;
  ELSIF NOT EXISTS (SELECT 1 FROM mercados WHERE codigo = v) THEN
    RETURN format('CABECERA_INCOMPLETA:mercado: el mercado %s no existe', v);
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION privado.error_instrumento_otro_mercado(p_nemo text, p_mercado_instrumento text, p_mercado text)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = public AS $$
BEGIN
  IF p_mercado_instrumento IS NOT NULL AND p_mercado_instrumento <> p_mercado THEN
    RETURN format('INSTRUMENTO_OTRO_MERCADO: el instrumento %s pertenece al mercado %s', p_nemo, p_mercado_instrumento);
  END IF;
  RETURN NULL;
END $$;

-- Las reglas de validar_factores (D24 F-4), devolviendo el primer error o NULL.
-- Una sola consulta (adenda 2 de D27, Z-6), con el mismo orden de detección que
-- el ciclo anterior: el primer factor mal escrito en el orden de jsonb_each
-- (columna, tipo y formato, en ese orden), luego todo en cero y luego la suma
-- de las columnas con en_suma_validacion. Ningún texto se convierte a número
-- antes de pasar su formato.
-- p_columnas_suma: las columnas con en_suma_validacion, si quien llama ya las
-- leyó de columnas_sii (la carga lo hace una vez para todas las filas, en vez de
-- una consulta con RLS por fila); si no, se leen aquí.
CREATE OR REPLACE FUNCTION privado.error_factores(p_factores jsonb, p_columnas_suma smallint[] DEFAULT NULL)
RETURNS text LANGUAGE plpgsql STABLE SET search_path = public AS $$
DECLARE
  v_error text;
  v_suma  text[] := coalesce(p_columnas_suma,
                             (SELECT array_agg(numero ORDER BY numero) FROM columnas_sii WHERE en_suma_validacion))::text[];
BEGIN
  IF p_factores IS NULL OR jsonb_typeof(p_factores) <> 'object' THEN
    RETURN 'FACTOR_INVALIDO:factores: se espera un objeto {"columna": "factor"}';
  END IF;

  WITH e AS (
    SELECT x.ord, x.key,
           CASE WHEN x.key !~ '^(8|9|[12][0-9]|3[0-7])$'
                  THEN format('FACTOR_INVALIDO:%s: la columna no existe (8 a 37)', left(x.key, 10))
                WHEN jsonb_typeof(x.value) NOT IN ('string', 'number')
                  THEN format('FACTOR_INVALIDO:%s: el factor debe ser un número', x.key)
                WHEN btrim(x.value #>> '{}') !~ '^(0(\.[0-9]{1,8})?|1(\.0{1,8})?)$'
                  THEN format('FACTOR_INVALIDO:%s: entre 0 y 1, con hasta 8 decimales', x.key)
           END AS error,
           x.value
      FROM jsonb_each(p_factores) WITH ORDINALITY AS x(key, value, ord)
  ),
  n AS (
    SELECT e.ord, e.key, e.error,
           CASE WHEN e.error IS NULL THEN btrim(e.value #>> '{}')::numeric END AS valor
      FROM e
  )
  SELECT coalesce(
           (SELECT n2.error FROM n n2 WHERE n2.error IS NOT NULL ORDER BY n2.ord LIMIT 1),
           CASE WHEN NOT coalesce(bool_or(n.valor <> 0), false) THEN 'FACTORES_EN_CERO: todos los factores están en cero' END,
           CASE WHEN coalesce(sum(n.valor) FILTER (WHERE n.key = ANY (v_suma)), 0) > 1
                THEN format('SUMA_FACTORES_EXCEDE:%s: la suma de los factores 8 a 16 supera 1',
                            (coalesce(sum(n.valor) FILTER (WHERE n.key = ANY (v_suma)), 0))::numeric(18,8)) END)
    INTO v_error
    FROM n;
  RETURN v_error;
END $$;

-- ---------------------------------------------------------------------
-- validar_factores (HU-07): misma firma, mismos códigos y textos (22023).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.validar_factores(p_factores jsonb)
RETURNS void LANGUAGE plpgsql STABLE SET search_path = public AS $$
DECLARE v text := privado.error_factores(p_factores);
BEGIN
  IF v IS NOT NULL THEN
    RAISE EXCEPTION '%', v USING ERRCODE = '22023';
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- validar_campos_editables (HU-08): mismas reglas, ahora desde los validadores.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.validar_campos_editables(
  p_datos jsonb,
  p_exige_descripcion boolean,
  OUT o_descripcion text,
  OUT o_isfut boolean,
  OUT o_factor_actualizacion numeric)
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public
AS $$
DECLARE
  v_error text;
  v_fact_txt text;
BEGIN
  IF p_exige_descripcion OR p_datos ? 'descripcion' THEN
    v_error := privado.error_descripcion(p_datos ->> 'descripcion');
    IF v_error IS NOT NULL THEN
      RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
    END IF;
    o_descripcion := btrim(p_datos ->> 'descripcion');
  END IF;

  IF p_datos ? 'isfut' THEN
    IF jsonb_typeof(p_datos -> 'isfut') = 'null' THEN
      o_isfut := false;
    ELSIF jsonb_typeof(p_datos -> 'isfut') <> 'boolean' THEN
      RAISE EXCEPTION 'CABECERA_INCOMPLETA:isfut: ISFUT es sí o no' USING ERRCODE = '22023';
    ELSE
      o_isfut := (p_datos ->> 'isfut')::boolean;
    END IF;
  END IF;

  IF p_datos ? 'factor_actualizacion' THEN
    v_error := privado.error_factor_actualizacion(p_datos ->> 'factor_actualizacion');
    IF v_error IS NOT NULL THEN
      RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
    END IF;
    v_fact_txt := nullif(btrim(p_datos ->> 'factor_actualizacion'), '');
    o_factor_actualizacion := coalesce(v_fact_txt::numeric, 0);
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- preparar_calificacion (HU-06/HU-07): misma firma, mismo orden, mismos
-- códigos y textos. Cada regla viene de su validador (Z-4).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.preparar_calificacion(
  p_cabecera jsonb,
  p_exige_calculo boolean,
  OUT o_ejercicio smallint,
  OUT o_mercado char(2),
  OUT o_instrumento text,
  OUT o_fecha_pago date,
  OUT o_secuencia integer,
  OUT o_corredor integer,
  OUT o_descripcion text,
  OUT o_isfut boolean,
  OUT o_factor_actualizacion numeric)
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_merc      text;
  v_nemo      text;
  v_fecha_txt text;
  v_inscrito  boolean;
  v_merc_inst char(2);
  v_campos    record;
  v_error     text;
BEGIN
  -- M-1 · solo el analista, para su corredora (nunca la de la cabecera)
  IF NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ingresar calificaciones' USING ERRCODE = '42501';
  END IF;
  o_corredor := mi_corredor();

  IF p_cabecera IS NULL OR jsonb_typeof(p_cabecera) <> 'object' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:cabecera: se espera un objeto con los datos de la calificación' USING ERRCODE = '22023';
  END IF;

  -- M-3 · cabecera, campo por campo y en este orden
  v_error := coalesce(privado.error_mercado(p_cabecera ->> 'mercado'),
                      privado.error_ejercicio(p_cabecera ->> 'ejercicio'),
                      privado.error_instrumento(p_cabecera ->> 'instrumento'),
                      privado.error_fecha_pago(p_cabecera ->> 'fecha_pago'));
  IF v_error IS NOT NULL THEN
    RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
  END IF;
  v_merc := btrim(p_cabecera ->> 'mercado');
  v_nemo := upper(btrim(p_cabecera ->> 'instrumento'));
  v_fecha_txt := btrim(p_cabecera ->> 'fecha_pago');
  o_fecha_pago := make_date(substr(v_fecha_txt, 7, 4)::int, substr(v_fecha_txt, 4, 2)::int, substr(v_fecha_txt, 1, 2)::int);

  -- descripción (obligatoria), ISFUT y factor de actualización, en ese orden
  SELECT * INTO v_campos FROM privado.validar_campos_editables(p_cabecera, true);
  o_descripcion := v_campos.o_descripcion;
  o_isfut := coalesce(v_campos.o_isfut, false);

  -- M-3 · el mercado debe existir; por montos, además, calcular (F-3)
  v_error := privado.error_mercado_existe(v_merc, p_exige_calculo);
  IF v_error IS NOT NULL THEN
    RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
  END IF;

  -- M-4 · instrumento y secuencia (RF-04)
  SELECT inscrito, mercado INTO v_inscrito, v_merc_inst FROM instrumentos WHERE nemo = v_nemo;
  v_error := privado.error_instrumento_otro_mercado(v_nemo, v_merc_inst, v_merc);
  IF v_error IS NOT NULL THEN
    RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
  END IF;
  IF v_merc_inst IS NULL THEN
    INSERT INTO instrumentos (nemo, mercado, nombre, inscrito) VALUES (v_nemo, v_merc, left(o_descripcion, 120), false);
    v_inscrito := false;
  END IF;
  IF v_inscrito THEN
    v_error := privado.error_secuencia(p_cabecera ->> 'secuencia_evento');
    IF v_error IS NOT NULL THEN
      RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
    END IF;
    o_secuencia := btrim(p_cabecera ->> 'secuencia_evento')::int;
  ELSE
    o_secuencia := nextval('seq_evento_no_inscrito');   -- no inscrito: se ignora la del cliente
  END IF;

  o_ejercicio   := btrim(p_cabecera ->> 'ejercicio')::smallint;
  o_mercado     := v_merc;
  o_instrumento := v_nemo;
  o_factor_actualizacion := coalesce(v_campos.o_factor_actualizacion, 0);

  IF EXISTS (SELECT 1 FROM calificaciones
              WHERE ejercicio = o_ejercicio AND mercado = o_mercado AND instrumento = o_instrumento
                AND fecha_pago = o_fecha_pago AND secuencia_evento = o_secuencia AND corredor_id = o_corredor) THEN
    RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- Z-3 · Única definición de la copia de una oficial: crea, por conjuntos, el
-- ajuste de mi_corredor() de cada oficial recibida, con su cabecera, sus montos
-- y sus factores (origen MANUAL, calificacion_oficial_id). Quien la llama
-- decide qué cambiar después con UPDATE. Una llave ya ocupada por la corredora
-- responde unique_violation (lo maneja quien llama).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.crear_ajustes(p_oficiales bigint[])
RETURNS TABLE (oficial_id bigint, ajuste_id bigint)
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_corredor integer := mi_corredor();
  v_ajustes  bigint[];
  v_oficiales bigint[];
BEGIN
  IF v_corredor IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ajustar una calificación oficial'
      USING ERRCODE = '42501';
  END IF;

  WITH nuevos AS (
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, calificacion_oficial_id, creado_por)
    SELECT o.ejercicio, o.mercado, o.instrumento, o.fecha_pago, o.secuencia_evento, v_corredor,
           o.descripcion, o.isfut, o.factor_actualizacion, 'MANUAL', o.id, auth.uid()
      FROM calificaciones o
     WHERE o.id = ANY (p_oficiales) AND o.corredor_id IS NULL
    RETURNING id, calificacion_oficial_id)
  SELECT array_agg(id), array_agg(calificacion_oficial_id) INTO v_ajustes, v_oficiales FROM nuevos;

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT a.ajuste, s.numero, f.monto, coalesce(f.factor, 0)
    FROM unnest(v_ajustes, v_oficiales) AS a(ajuste, oficial)
   CROSS JOIN columnas_sii s
    LEFT JOIN factores f ON f.calificacion_id = a.oficial AND f.columna = s.numero;

  RETURN QUERY SELECT a.oficial, a.ajuste FROM unnest(v_oficiales, v_ajustes) AS a(oficial, ajuste);
END $$;

-- ---------------------------------------------------------------------
-- obtener_ajuste (HU-08): misma firma y mismas respuestas; la copia la hace
-- crear_ajustes con un solo id (Z-3).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.obtener_ajuste(p_oficial_id bigint)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_corredor  integer := mi_corredor();
  v_ajuste_id bigint;
BEGIN
  IF v_corredor IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ajustar una calificación oficial'
      USING ERRCODE = '42501';
  END IF;

  -- La oficial debe existir y ser visible para el usuario (RLS).
  IF NOT EXISTS (SELECT 1 FROM calificaciones WHERE id = p_oficial_id AND corredor_id IS NULL) THEN
    RAISE EXCEPTION 'OFICIAL_NO_ENCONTRADA: la calificación % no es una calificación oficial', p_oficial_id
      USING ERRCODE = 'P0002';
  END IF;

  SELECT id INTO v_ajuste_id FROM calificaciones
   WHERE calificacion_oficial_id = p_oficial_id AND corredor_id = v_corredor;
  IF v_ajuste_id IS NOT NULL THEN
    RETURN v_ajuste_id;
  END IF;

  BEGIN
    SELECT a.ajuste_id INTO v_ajuste_id FROM privado.crear_ajustes(ARRAY[p_oficial_id]) a;
  EXCEPTION WHEN unique_violation THEN
    -- Otra persona de la misma corredora lo creó al mismo tiempo: se usa ese.
    SELECT id INTO v_ajuste_id FROM calificaciones
     WHERE calificacion_oficial_id = p_oficial_id AND corredor_id = v_corredor;
    -- Adenda de D25, H-2: la llave la ocupa una calificación propia que no es ajuste
    IF v_ajuste_id IS NULL THEN
      RAISE EXCEPTION 'CALIFICACION_DUPLICADA: tu corredora ya tiene una calificación propia con la misma llave'
        USING ERRCODE = '22023';
    END IF;
  END;
  RETURN v_ajuste_id;
END $$;

-- ---------------------------------------------------------------------
-- D27 A-4 · Validación de la carga, por conjuntos y sin escribir.
-- p_filas: [{fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion,
--            factores: {"8": "0.5", …}}], todo como texto.
-- Devuelve [{fila, columna, codigo, detalle, mensaje}] ordenado por fila.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.validar_carga_factores(p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = public
SET statement_timeout = '60s'   -- el cliente la llama directo en la vista previa (adenda 2 de D27, Z-6)
AS $$
DECLARE
  v_errores jsonb;
  v_suma    smallint[];
BEGIN
  IF mi_corredor() IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede cargar calificaciones' USING ERRCODE = '42501';
  END IF;
  -- Las columnas de la suma F8–F16 se leen una vez para todas las filas (Z-6)
  SELECT array_agg(numero ORDER BY numero) INTO v_suma FROM columnas_sii WHERE en_suma_validacion;
  IF p_filas IS NULL OR jsonb_typeof(p_filas) <> 'array' OR jsonb_array_length(p_filas) = 0 THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:filas: se espera un arreglo con al menos una fila' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(p_filas) > 10000 THEN
    RAISE EXCEPTION 'CARGA_DEMASIADO_GRANDE: la carga admite hasta 10.000 filas' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_filas) e
              WHERE jsonb_typeof(e) <> 'object' OR coalesce(e ->> 'fila', '') !~ '^[1-9][0-9]{0,5}$')
     OR (SELECT count(DISTINCT e ->> 'fila') FROM jsonb_array_elements(p_filas) e) <> jsonb_array_length(p_filas) THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:fila: cada fila lleva su número de línea, sin repetir' USING ERRCODE = '22023';
  END IF;

  WITH f AS (
    SELECT x.fila::int AS fila, x.ejercicio, x.mercado, x.nemo, x.fec_pago, x.sec_eve, x.descripcion,
           coalesce(x.factores, '{}'::jsonb) AS factores
      FROM jsonb_to_recordset(p_filas) AS x(fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                            sec_eve text, descripcion text, factores jsonb)
  ),
  -- formato de cada celda (reglas de D23 M-3 y D24 F-4)
  celdas AS (
    SELECT f.*,
           privado.error_mercado(f.mercado) AS e_mercado,
           privado.error_ejercicio(f.ejercicio) AS e_ejercicio,
           privado.error_instrumento(f.nemo) AS e_nemo,
           privado.error_fecha_pago(f.fec_pago) AS e_fecha,
           privado.error_secuencia(f.sec_eve) AS e_sec,
           privado.error_descripcion(f.descripcion) AS e_desc,
           privado.error_factores(f.factores, v_suma) AS e_factores
      FROM f
  ),
  -- lo que solo sabe la base: el mercado y el instrumento existen (sin crear instrumentos)
  -- una vez por cada mercado distinto del archivo, no por fila (Z-6)
  mercados_archivo AS (
    SELECT m.mercado, privado.error_mercado_existe(m.mercado, false) AS e_mercado_existe
      FROM (SELECT DISTINCT btrim(c.mercado) AS mercado FROM celdas c WHERE c.e_mercado IS NULL) m
  ),
  base AS (
    SELECT c.*,
           ma.e_mercado_existe,
           i.mercado AS mercado_instrumento
      FROM celdas c
      LEFT JOIN mercados_archivo ma ON c.e_mercado IS NULL AND ma.mercado = btrim(c.mercado)
      LEFT JOIN instrumentos i ON c.e_nemo IS NULL AND i.nemo = upper(btrim(c.nemo))
  ),
  -- llaves repetidas dentro del archivo (solo entre filas con la llave válida)
  llaves AS (
    SELECT b.fila,
           min(b.fila) OVER w AS primera,
           row_number() OVER w AS n
      FROM base b
     WHERE b.e_mercado IS NULL AND b.e_ejercicio IS NULL AND b.e_nemo IS NULL AND b.e_fecha IS NULL AND b.e_sec IS NULL
    WINDOW w AS (PARTITION BY btrim(b.ejercicio), btrim(b.mercado), upper(btrim(b.nemo)), btrim(b.fec_pago),
                              btrim(b.sec_eve)::int ORDER BY b.fila)
  ),
  errores AS (
    SELECT b.fila, e.orden, e.columna, e.mensaje
      FROM base b
      LEFT JOIN llaves l ON l.fila = b.fila
     CROSS JOIN LATERAL (VALUES
       (1, 'EJERCICIO', b.e_ejercicio),
       (2, 'MERCADO', coalesce(b.e_mercado, b.e_mercado_existe)),
       (3, 'NEMO', CASE WHEN b.e_nemo IS NOT NULL THEN b.e_nemo
                        WHEN b.e_mercado IS NOT NULL OR b.e_mercado_existe IS NOT NULL THEN NULL
                        WHEN b.mercado_instrumento IS NULL
                          THEN format('INSTRUMENTO_NO_EXISTE:nemo: el instrumento %s no existe; la carga no crea instrumentos',
                                      upper(btrim(b.nemo)))
                        ELSE privado.error_instrumento_otro_mercado(upper(btrim(b.nemo)), b.mercado_instrumento, btrim(b.mercado)) END),
       (4, 'FEC_PAGO', b.e_fecha),
       (5, 'SEC_EVE', b.e_sec),
       (6, 'DESCRIPCION', b.e_desc),
       (7, NULL, b.e_factores),
       (8, 'LLAVE', CASE WHEN l.n > 1
                         THEN format('LLAVE_REPETIDA:llave: la misma llave ya está en la fila %s', l.primera) END)
     ) AS e(orden, columna, mensaje)
     WHERE e.mensaje IS NOT NULL
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'fila', er.fila,
           'columna', CASE WHEN er.columna IS NOT NULL THEN er.columna
                           WHEN er.mensaje LIKE 'FACTOR_INVALIDO:%' AND split_part(split_part(er.mensaje, ': ', 1), ':', 2) ~ '^(8|9|[12][0-9]|3[0-7])$'
                             THEN 'F' || split_part(split_part(er.mensaje, ': ', 1), ':', 2)
                           WHEN er.mensaje LIKE 'SUMA_FACTORES_EXCEDE:%' THEN 'F8-F16'
                           WHEN er.mensaje LIKE 'FACTORES_EN_CERO%' THEN 'F8-F37'
                           ELSE 'FACTORES' END,
           'codigo', substring(er.mensaje FROM '^[A-Z_]+'),
           'detalle', nullif(split_part(split_part(er.mensaje, ': ', 1), ':', 2), ''),
           'mensaje', er.mensaje)
         ORDER BY er.fila, er.orden), '[]'::jsonb)
    INTO v_errores
    FROM errores er;
  RETURN v_errores;
END $$;

-- ---------------------------------------------------------------------
-- D27 A-5 · Grabado de la carga, por conjuntos y en una transacción.
-- SET statement_timeout = '60s': PostgREST lo aplica antes de llamarla (Z-1).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.grabar_carga_factores(p_nombre_archivo text, p_ruta text, p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_corredor integer := mi_corredor();
  v_nombre   text := nullif(btrim(p_nombre_archivo), '');
  v_errores  jsonb;
  v_carga    bigint;
  v_nuevas   integer;
  v_ajustes  integer;
  v_actualizadas integer;
BEGIN
  IF v_corredor IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede cargar calificaciones' USING ERRCODE = '42501';
  END IF;
  IF v_nombre IS NULL OR length(v_nombre) > 200 OR lower(v_nombre) !~ '\.csv$' THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:nombre_archivo: el nombre del archivo debe terminar en .csv (hasta 200 caracteres)' USING ERRCODE = '22023';
  END IF;
  -- La ruta es de la carpeta de su corredora, es .csv y existe en el bucket (RLS de storage.objects)
  IF p_ruta IS NULL OR p_ruta NOT LIKE v_corredor || '/%' OR lower(p_ruta) !~ '\.csv$' OR p_ruta LIKE '%..%'
     OR NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'cargas-csv' AND o.name = p_ruta) THEN
    RAISE EXCEPTION 'ARCHIVO_NO_ENCONTRADO: el archivo de la carga no está en la carpeta de tu corredora' USING ERRCODE = 'P0002';
  END IF;

  -- Se vuelve a validar todo: con un error, nada se graba
  v_errores := validar_carga_factores(p_filas);
  IF jsonb_array_length(v_errores) > 0 THEN
    RAISE EXCEPTION 'CARGA_CON_ERRORES:%: la carga tiene errores; corrígelos y vuelve a intentarlo', jsonb_array_length(v_errores)
      USING ERRCODE = '22023';
  END IF;

  INSERT INTO cargas_masivas (tipo, nombre_archivo, ruta_storage, filas_total, filas_error, estado, usuario_id, corredor_id)
  VALUES ('FACTOR', v_nombre, p_ruta, jsonb_array_length(p_filas), 0, 'GRABADA', auth.uid(), v_corredor)
  RETURNING id INTO v_carga;

  -- Las filas ya validadas, con su llave (temporal de esta transacción)
  CREATE TEMP TABLE IF NOT EXISTS carga_filas (
    fila integer, ejercicio smallint, mercado char(2), instrumento text, fecha_pago date, secuencia integer,
    descripcion text, factores jsonb, id_propia bigint, id_oficial bigint, nueva boolean NOT NULL DEFAULT false
  ) ON COMMIT DROP;
  TRUNCATE carga_filas;
  INSERT INTO carga_filas (fila, ejercicio, mercado, instrumento, fecha_pago, secuencia, descripcion, factores)
  SELECT x.fila::int, btrim(x.ejercicio)::smallint, btrim(x.mercado), upper(btrim(x.nemo)),
         make_date(substr(btrim(x.fec_pago), 7, 4)::int, substr(btrim(x.fec_pago), 4, 2)::int, substr(btrim(x.fec_pago), 1, 2)::int),
         btrim(x.sec_eve)::int, btrim(x.descripcion), coalesce(x.factores, '{}'::jsonb)
    FROM jsonb_to_recordset(p_filas) AS x(fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                          sec_eve text, descripcion text, factores jsonb);

  -- Llave de negocio: primero una calificación de la corredora (propia o su ajuste), luego la oficial
  UPDATE carga_filas t SET id_propia = c.id
    FROM calificaciones c
   WHERE c.corredor_id = v_corredor AND c.ejercicio = t.ejercicio AND c.mercado = t.mercado
     AND c.instrumento = t.instrumento AND c.fecha_pago = t.fecha_pago AND c.secuencia_evento = t.secuencia;
  UPDATE carga_filas t SET id_oficial = c.id
    FROM calificaciones c
   WHERE t.id_propia IS NULL AND c.corredor_id IS NULL AND c.ejercicio = t.ejercicio AND c.mercado = t.mercado
     AND c.instrumento = t.instrumento AND c.fecha_pago = t.fecha_pago AND c.secuencia_evento = t.secuencia;

  -- RF-08 · la llave de una oficial sin ajuste: se crea el ajuste (Z-3) y se actualiza como propio
  UPDATE carga_filas t SET id_propia = a.ajuste_id, nueva = true
    FROM privado.crear_ajustes((SELECT array_agg(id_oficial) FROM carga_filas WHERE id_oficial IS NOT NULL)) a
   WHERE t.id_oficial = a.oficial_id;
  GET DIAGNOSTICS v_ajustes = ROW_COUNT;

  -- Filas nuevas: INSERT por conjunto, origen ARCHIVO, montos en null
  WITH insertadas AS (
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, carga_id, creado_por)
    SELECT t.ejercicio, t.mercado, t.instrumento, t.fecha_pago, t.secuencia, v_corredor,
           t.descripcion, false, 0, 'ARCHIVO', v_carga, auth.uid()
      FROM carga_filas t
     WHERE t.id_propia IS NULL
    RETURNING id, ejercicio, mercado, instrumento, fecha_pago, secuencia_evento)
  UPDATE carga_filas t SET id_propia = i.id, nueva = true
    FROM insertadas i
   WHERE t.id_propia IS NULL AND i.ejercicio = t.ejercicio AND i.mercado = t.mercado AND i.instrumento = t.instrumento
     AND i.fecha_pago = t.fecha_pago AND i.secuencia_evento = t.secuencia;
  GET DIAGNOSTICS v_nuevas = ROW_COUNT;

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT t.id_propia, s.numero, NULL, coalesce(nullif(btrim(t.factores ->> s.numero::text), '')::numeric, 0)::numeric(18,8)
    FROM carga_filas t
   CROSS JOIN columnas_sii s
   WHERE t.nueva AND t.id_oficial IS NULL;

  -- Filas que ya existían (y los ajustes recién creados): cabecera y factores que cambian
  UPDATE calificaciones c
     SET descripcion = t.descripcion, origen = 'ARCHIVO', carga_id = v_carga
    FROM carga_filas t
   WHERE c.id = t.id_propia AND (t.id_oficial IS NOT NULL OR NOT t.nueva);
  UPDATE factores f
     SET monto = NULL, factor = n.factor
    FROM (SELECT t.id_propia AS id, s.numero AS columna,
                 coalesce(nullif(btrim(t.factores ->> s.numero::text), '')::numeric, 0)::numeric(18,8) AS factor
            FROM carga_filas t CROSS JOIN columnas_sii s
           WHERE t.id_oficial IS NOT NULL OR NOT t.nueva) n
   WHERE f.calificacion_id = n.id AND f.columna = n.columna
     AND (f.monto IS NOT NULL OR f.factor IS DISTINCT FROM n.factor);

  SELECT count(*) FILTER (WHERE NOT nueva) INTO v_actualizadas FROM carga_filas;
  RETURN jsonb_build_object('carga_id', v_carga, 'insertadas', v_nuevas + v_ajustes, 'actualizadas', v_actualizadas);
END $$;

-- ---------------------------------------------------------------------
-- D27 A-6 y Z-2 · Aviso de Realtime por sentencia. Misma función (ya
-- SECURITY DEFINER con search_path vacío, sin EXECUTE para el cliente), ahora
-- para triggers FOR EACH STATEMENT con tablas de transición en calificaciones
-- y factores. Envía {op, tabla, n} una vez por tema.
--  · Ignora lo que viene de otro trigger (pg_trigger_depth() > 1), como el
--    modificado_en que pone el trigger de factores.
--  · Sin marca de deduplicación (adenda 2 de D27, Z-5): realtime.send entrega
--    al hacer COMMIT y el cliente recarga una vez con espera, así que una carga
--    avisa un número constante de veces por tema, que no crece con las filas.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.tg_calificaciones_aviso()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
DECLARE
  v_temas  text[];
  v_n      bigint[];
  i        integer;
BEGIN
  IF pg_trigger_depth() > 1 THEN
    RETURN NULL;
  END IF;

  -- Cada evento tiene sus propias tablas de transición: una consulta por caso
  IF TG_TABLE_NAME = 'calificaciones' AND TG_OP = 'INSERT' THEN
    SELECT array_agg(t.tema), array_agg(t.n) INTO v_temas, v_n FROM (
      SELECT CASE WHEN x.corredor_id IS NULL THEN 'calificaciones:oficial' ELSE 'calificaciones:corredor:' || x.corredor_id END AS tema,
             count(*) AS n
        FROM nuevas x GROUP BY 1) t;
  ELSIF TG_TABLE_NAME = 'calificaciones' AND TG_OP = 'UPDATE' THEN
    -- la RLS impide cambiar de corredora, pero si ocurriera se avisa a las dos
    SELECT array_agg(t.tema), array_agg(t.n) INTO v_temas, v_n FROM (
      SELECT CASE WHEN y.corredor_id IS NULL THEN 'calificaciones:oficial' ELSE 'calificaciones:corredor:' || y.corredor_id END AS tema,
             count(DISTINCT y.id) AS n
        FROM (SELECT id, corredor_id FROM nuevas UNION ALL SELECT id, corredor_id FROM viejas) y GROUP BY 1) t;
  ELSIF TG_TABLE_NAME = 'calificaciones' AND TG_OP = 'DELETE' THEN
    SELECT array_agg(t.tema), array_agg(t.n) INTO v_temas, v_n FROM (
      SELECT CASE WHEN x.corredor_id IS NULL THEN 'calificaciones:oficial' ELSE 'calificaciones:corredor:' || x.corredor_id END AS tema,
             count(*) AS n
        FROM viejas x GROUP BY 1) t;
  ELSIF TG_TABLE_NAME = 'factores' AND TG_OP IN ('INSERT', 'UPDATE') THEN
    SELECT array_agg(t.tema), array_agg(t.n) INTO v_temas, v_n FROM (
      SELECT CASE WHEN c.corredor_id IS NULL THEN 'calificaciones:oficial' ELSE 'calificaciones:corredor:' || c.corredor_id END AS tema,
             count(*) AS n
        FROM nuevas x JOIN public.calificaciones c ON c.id = x.calificacion_id GROUP BY 1) t;
  ELSIF TG_TABLE_NAME = 'factores' AND TG_OP = 'DELETE' THEN
    SELECT array_agg(t.tema), array_agg(t.n) INTO v_temas, v_n FROM (
      SELECT CASE WHEN c.corredor_id IS NULL THEN 'calificaciones:oficial' ELSE 'calificaciones:corredor:' || c.corredor_id END AS tema,
             count(*) AS n
        FROM viejas x JOIN public.calificaciones c ON c.id = x.calificacion_id GROUP BY 1) t;
  END IF;

  FOR i IN 1 .. coalesce(array_length(v_temas, 1), 0) LOOP
    BEGIN
      PERFORM realtime.send(jsonb_build_object('op', TG_OP, 'tabla', TG_TABLE_NAME, 'n', v_n[i]), 'cambio', v_temas[i], true);
    EXCEPTION WHEN OTHERS THEN
      RAISE WARNING 'AVISO_REALTIME: no se pudo avisar el cambio en % (%)', v_temas[i], SQLERRM;
    END;
  END LOOP;
  RETURN NULL;
END $$;

DROP TRIGGER IF EXISTS tr_calificaciones_aviso ON public.calificaciones;

CREATE TRIGGER tr_calificaciones_aviso_insert AFTER INSERT ON public.calificaciones
  REFERENCING NEW TABLE AS nuevas FOR EACH STATEMENT EXECUTE FUNCTION public.tg_calificaciones_aviso();
CREATE TRIGGER tr_calificaciones_aviso_update AFTER UPDATE ON public.calificaciones
  REFERENCING OLD TABLE AS viejas NEW TABLE AS nuevas FOR EACH STATEMENT EXECUTE FUNCTION public.tg_calificaciones_aviso();
CREATE TRIGGER tr_calificaciones_aviso_delete AFTER DELETE ON public.calificaciones
  REFERENCING OLD TABLE AS viejas FOR EACH STATEMENT EXECUTE FUNCTION public.tg_calificaciones_aviso();

CREATE TRIGGER tr_factores_aviso_insert AFTER INSERT ON public.factores
  REFERENCING NEW TABLE AS nuevas FOR EACH STATEMENT EXECUTE FUNCTION public.tg_calificaciones_aviso();
CREATE TRIGGER tr_factores_aviso_update AFTER UPDATE ON public.factores
  REFERENCING OLD TABLE AS viejas NEW TABLE AS nuevas FOR EACH STATEMENT EXECUTE FUNCTION public.tg_calificaciones_aviso();
CREATE TRIGGER tr_factores_aviso_delete AFTER DELETE ON public.factores
  REFERENCING OLD TABLE AS viejas FOR EACH STATEMENT EXECUTE FUNCTION public.tg_calificaciones_aviso();

-- ---------------------------------------------------------------------
-- Permisos: nada para PUBLIC ni anon; EXECUTE para authenticated en las
-- funciones nuevas o redefinidas. El trigger de aviso sigue sin EXECUTE.
-- ---------------------------------------------------------------------
REVOKE ALL ON FUNCTION
  privado.error_mercado(text),
  privado.error_ejercicio(text),
  privado.error_instrumento(text),
  privado.error_fecha_pago(text),
  privado.error_secuencia(text),
  privado.error_descripcion(text),
  privado.error_factor_actualizacion(text),
  privado.error_mercado_existe(text, boolean),
  privado.error_instrumento_otro_mercado(text, text, text),
  privado.error_factores(jsonb, smallint[]),
  privado.validar_campos_editables(jsonb, boolean),
  privado.preparar_calificacion(jsonb, boolean),
  privado.crear_ajustes(bigint[]),
  privado.obtener_ajuste(bigint),
  public.validar_factores(jsonb),
  public.validar_carga_factores(jsonb),
  public.grabar_carga_factores(text, text, jsonb)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION
  privado.error_mercado(text),
  privado.error_ejercicio(text),
  privado.error_instrumento(text),
  privado.error_fecha_pago(text),
  privado.error_secuencia(text),
  privado.error_descripcion(text),
  privado.error_factor_actualizacion(text),
  privado.error_mercado_existe(text, boolean),
  privado.error_instrumento_otro_mercado(text, text, text),
  privado.error_factores(jsonb, smallint[]),
  privado.validar_campos_editables(jsonb, boolean),
  privado.preparar_calificacion(jsonb, boolean),
  privado.crear_ajustes(bigint[]),
  privado.obtener_ajuste(bigint),
  public.validar_factores(jsonb),
  public.validar_carga_factores(jsonb),
  public.grabar_carga_factores(text, text, jsonb)
TO authenticated;

REVOKE ALL ON FUNCTION public.tg_calificaciones_aviso() FROM PUBLIC, anon, authenticated;

-- ===== 20261203120000_ingreso_rechaza_llave_oficial.sql =====
-- =====================================================================
-- HU-10 · NUAM-68 · D28 C-6: el ingreso manual rechaza la llave de una oficial
--
-- Hallazgo (D28): preparar_calificacion solo buscaba la llave repetida en la
-- propia corredora. Una fila manual con la misma llave que una oficial se
-- grababa sin vínculo y la grilla mostraba las dos (rompe RF-09).
--
-- Cambio: después del IF EXISTS del duplicado propio, que no cambia, se busca
-- una oficial (corredor_id IS NULL) con la misma llave y se rechaza con
-- CALIFICACION_OFICIAL_EXISTE (SQLSTATE 22023). El resto del cuerpo es el de
-- 20261201120000_carga_factores_csv.sql, sin cambios (verificado contra la nube
-- el 3-dic: el cuerpo desplegado es idéntico al de esa migración).
--
-- Misma firma, SECURITY INVOKER y search_path = public. La RLS calif_select
-- deja al analista ver las oficiales, así que la búsqueda funciona en INVOKER.
--
-- Quién llama a privado.preparar_calificacion (pg_proc y migraciones, 3-dic):
--   · public.ingresar_por_montos(jsonb, jsonb)    (HU-06; INVOKER)
--   · public.ingresar_por_factores(jsonb, jsonb)  (HU-07; INVOKER)
-- Ninguna otra. La carga por CSV y las funciones de modificar no la usan, así
-- que no cambian. Los tipos generados no cambian (firma igual).
-- =====================================================================

CREATE OR REPLACE FUNCTION privado.preparar_calificacion(
  p_cabecera jsonb,
  p_exige_calculo boolean,
  OUT o_ejercicio smallint,
  OUT o_mercado char(2),
  OUT o_instrumento text,
  OUT o_fecha_pago date,
  OUT o_secuencia integer,
  OUT o_corredor integer,
  OUT o_descripcion text,
  OUT o_isfut boolean,
  OUT o_factor_actualizacion numeric)
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_merc      text;
  v_nemo      text;
  v_fecha_txt text;
  v_inscrito  boolean;
  v_merc_inst char(2);
  v_campos    record;
  v_error     text;
BEGIN
  -- M-1 · solo el analista, para su corredora (nunca la de la cabecera)
  IF NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ingresar calificaciones' USING ERRCODE = '42501';
  END IF;
  o_corredor := mi_corredor();

  IF p_cabecera IS NULL OR jsonb_typeof(p_cabecera) <> 'object' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:cabecera: se espera un objeto con los datos de la calificación' USING ERRCODE = '22023';
  END IF;

  -- M-3 · cabecera, campo por campo y en este orden
  v_error := coalesce(privado.error_mercado(p_cabecera ->> 'mercado'),
                      privado.error_ejercicio(p_cabecera ->> 'ejercicio'),
                      privado.error_instrumento(p_cabecera ->> 'instrumento'),
                      privado.error_fecha_pago(p_cabecera ->> 'fecha_pago'));
  IF v_error IS NOT NULL THEN
    RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
  END IF;
  v_merc := btrim(p_cabecera ->> 'mercado');
  v_nemo := upper(btrim(p_cabecera ->> 'instrumento'));
  v_fecha_txt := btrim(p_cabecera ->> 'fecha_pago');
  o_fecha_pago := make_date(substr(v_fecha_txt, 7, 4)::int, substr(v_fecha_txt, 4, 2)::int, substr(v_fecha_txt, 1, 2)::int);

  -- descripción (obligatoria), ISFUT y factor de actualización, en ese orden
  SELECT * INTO v_campos FROM privado.validar_campos_editables(p_cabecera, true);
  o_descripcion := v_campos.o_descripcion;
  o_isfut := coalesce(v_campos.o_isfut, false);

  -- M-3 · el mercado debe existir; por montos, además, calcular (F-3)
  v_error := privado.error_mercado_existe(v_merc, p_exige_calculo);
  IF v_error IS NOT NULL THEN
    RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
  END IF;

  -- M-4 · instrumento y secuencia (RF-04)
  SELECT inscrito, mercado INTO v_inscrito, v_merc_inst FROM instrumentos WHERE nemo = v_nemo;
  v_error := privado.error_instrumento_otro_mercado(v_nemo, v_merc_inst, v_merc);
  IF v_error IS NOT NULL THEN
    RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
  END IF;
  IF v_merc_inst IS NULL THEN
    INSERT INTO instrumentos (nemo, mercado, nombre, inscrito) VALUES (v_nemo, v_merc, left(o_descripcion, 120), false);
    v_inscrito := false;
  END IF;
  IF v_inscrito THEN
    v_error := privado.error_secuencia(p_cabecera ->> 'secuencia_evento');
    IF v_error IS NOT NULL THEN
      RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
    END IF;
    o_secuencia := btrim(p_cabecera ->> 'secuencia_evento')::int;
  ELSE
    o_secuencia := nextval('seq_evento_no_inscrito');   -- no inscrito: se ignora la del cliente
  END IF;

  o_ejercicio   := btrim(p_cabecera ->> 'ejercicio')::smallint;
  o_mercado     := v_merc;
  o_instrumento := v_nemo;
  o_factor_actualizacion := coalesce(v_campos.o_factor_actualizacion, 0);

  IF EXISTS (SELECT 1 FROM calificaciones
              WHERE ejercicio = o_ejercicio AND mercado = o_mercado AND instrumento = o_instrumento
                AND fecha_pago = o_fecha_pago AND secuencia_evento = o_secuencia AND corredor_id = o_corredor) THEN
    RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
  END IF;

  -- D28 C-6 · tampoco la llave de una oficial: se ajusta con Modificar (D25)
  IF EXISTS (SELECT 1 FROM calificaciones
              WHERE ejercicio = o_ejercicio AND mercado = o_mercado AND instrumento = o_instrumento
                AND fecha_pago = o_fecha_pago AND secuencia_evento = o_secuencia AND corredor_id IS NULL) THEN
    RAISE EXCEPTION 'CALIFICACION_OFICIAL_EXISTE: Ya existe una calificación oficial de la Bolsa con ese ejercicio, instrumento, fecha de pago y secuencia. Para ajustarla, selecciónala en la grilla y usa Modificar.' USING ERRCODE = '22023';
  END IF;
END $$;

-- Permisos sin cambios (D24 F-2). CREATE OR REPLACE los conserva; se repiten
-- para que la migración sea explícita.
REVOKE EXECUTE ON FUNCTION privado.preparar_calificacion(jsonb, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION privado.preparar_calificacion(jsonb, boolean) TO authenticated;

-- ===== 20261203180000_publicar_oficiales.sql =====
-- =====================================================================
-- HU-14 · NUAM-34 (T1a de NUAM-65, T2 de NUAM-66) · D29 y sus adendas 1 y 2
-- Publicar, corregir y retirar las calificaciones oficiales de la Bolsa.
--
-- Lo que hace (revisado contra la nube el 3-dic con SQL de solo lectura):
--   P-2/P-3 · privado.preparar_calificacion(jsonb, boolean, boolean): la
--            cabecera se sigue validando en UN solo lugar (D24 F-2). Con
--            p_oficial = true exige es_admin() (SOLO_ADMIN), acepta solo
--            instrumentos inscritos (INSTRUMENTO_NO_INSCRITO, sin crearlos),
--            busca el duplicado entre las oficiales y omite C-6 de D28.
--            Con false, el cuerpo es el de 20261203120000, sin cambios.
--          · Z-3 (b) de la adenda 2: la versión de 2 parámetros queda como
--            envoltura de una línea que llama con false. No hay DROP ni
--            DEFAULT, así que ingresar_por_montos e ingresar_por_factores
--            (las únicas que la llaman) y HU07-J5 no cambian.
--          · public.publicar_por_montos y public.publicar_por_factores:
--            INVOKER, graban corredor_id nulo, origen SISTEMA y creado_por =
--            auth.uid(), y devuelven {id, vinculadas}.
--   P-4    · privado.vincular_propias(bigint): la ÚNICA función SECURITY
--            DEFINER nueva (search_path = '', nombres calificados). Vuelve a
--            comprobar es_admin() y que el id sea una oficial, toma la llave de
--            esa fila y vincula, en un solo UPDATE, las filas de corredoras con
--            la llave exacta y sin vínculo. Resuelve Z-2 de D28. Es DEFINER
--            porque la RLS no deja al administrador ver ni escribir filas de
--            corredoras. EXECUTE para authenticated porque la llama una RPC
--            INVOKER (Q-5); el esquema privado no lo expone la API.
--   P-5    · Q-1: preparar_modificacion acepta es_admin(); modificar_por_*
--            escriben en la misma oficial cuando llama el administrador
--            (o_es_oficial AND NOT es_admin()). Las firmas no cambian y la rama
--            del analista (crear o usar su ajuste) queda igual.
--          · Q-2: leer_fila tiene una rama para el administrador que lee la
--            oficial con FOR UPDATE. La del analista no cambia: con FOR UPDATE,
--            la RLS de UPDATE le escondería la oficial.
--   P-6    · Q-3: eliminar_calificacion deja al administrador retirar una
--            oficial. Como no ve los ajustes (RLS), no se consulta: se apoya en
--            la FK calificacion_oficial_id ON DELETE RESTRICT y reconoce SOLO esa
--            restricción por su nombre (GET STACKED DIAGNOSTICS CONSTRAINT_NAME)
--            para responder OFICIAL_CON_AJUSTES. Cualquier otra falla se vuelve
--            a lanzar tal cual. La rama del analista (SOLO_ANALISTA y
--            OFICIAL_NO_SE_ELIMINA) no cambia.
--
-- Quién llama a lo que cambia (pg_proc, 3-dic):
--   · preparar_calificacion(jsonb, boolean): ingresar_por_montos e
--     ingresar_por_factores. Sigue existiendo con la misma firma.
--   · preparar_modificacion: modificar_por_montos y modificar_por_factores.
--   · leer_fila: preparar_modificacion y eliminar_calificacion.
-- Realtime (P-7) no cambia: los avisos por sentencia ya cubren el INSERT, el
-- UPDATE del vínculo y el DELETE.
-- =====================================================================

-- ---------------------------------------------------------------------
-- P-2 y P-3 · La cabecera, en un solo lugar
-- ---------------------------------------------------------------------
CREATE FUNCTION privado.preparar_calificacion(
  p_cabecera jsonb,
  p_exige_calculo boolean,
  p_oficial boolean,
  OUT o_ejercicio smallint,
  OUT o_mercado char(2),
  OUT o_instrumento text,
  OUT o_fecha_pago date,
  OUT o_secuencia integer,
  OUT o_corredor integer,
  OUT o_descripcion text,
  OUT o_isfut boolean,
  OUT o_factor_actualizacion numeric)
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_merc      text;
  v_nemo      text;
  v_fecha_txt text;
  v_inscrito  boolean;
  v_merc_inst char(2);
  v_campos    record;
  v_error     text;
BEGIN
  IF p_oficial THEN
    -- D29 P-1 · solo el administrador, con segundo factor (es_admin exige aal2)
    IF NOT coalesce(es_admin(), false) THEN
      RAISE EXCEPTION 'SOLO_ADMIN: solo el administrador de la Bolsa, con segundo factor, puede publicar calificaciones oficiales' USING ERRCODE = '42501';
    END IF;
    o_corredor := NULL;
  ELSE
    -- M-1 · solo el analista, para su corredora (nunca la de la cabecera)
    IF NOT coalesce(es_analista(), false) THEN
      RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ingresar calificaciones' USING ERRCODE = '42501';
    END IF;
    o_corredor := mi_corredor();
  END IF;

  IF p_cabecera IS NULL OR jsonb_typeof(p_cabecera) <> 'object' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:cabecera: se espera un objeto con los datos de la calificación' USING ERRCODE = '22023';
  END IF;

  -- M-3 · cabecera, campo por campo y en este orden
  v_error := coalesce(privado.error_mercado(p_cabecera ->> 'mercado'),
                      privado.error_ejercicio(p_cabecera ->> 'ejercicio'),
                      privado.error_instrumento(p_cabecera ->> 'instrumento'),
                      privado.error_fecha_pago(p_cabecera ->> 'fecha_pago'));
  IF v_error IS NOT NULL THEN
    RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
  END IF;
  v_merc := btrim(p_cabecera ->> 'mercado');
  v_nemo := upper(btrim(p_cabecera ->> 'instrumento'));
  v_fecha_txt := btrim(p_cabecera ->> 'fecha_pago');
  o_fecha_pago := make_date(substr(v_fecha_txt, 7, 4)::int, substr(v_fecha_txt, 4, 2)::int, substr(v_fecha_txt, 1, 2)::int);

  -- descripción (obligatoria), ISFUT y factor de actualización, en ese orden
  SELECT * INTO v_campos FROM privado.validar_campos_editables(p_cabecera, true);
  o_descripcion := v_campos.o_descripcion;
  o_isfut := coalesce(v_campos.o_isfut, false);

  -- M-3 · el mercado debe existir; por montos, además, calcular (F-3)
  v_error := privado.error_mercado_existe(v_merc, p_exige_calculo);
  IF v_error IS NOT NULL THEN
    RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
  END IF;

  -- M-4 · instrumento y secuencia (RF-04)
  SELECT inscrito, mercado INTO v_inscrito, v_merc_inst FROM instrumentos WHERE nemo = v_nemo;
  v_error := privado.error_instrumento_otro_mercado(v_nemo, v_merc_inst, v_merc);
  IF v_error IS NOT NULL THEN
    RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
  END IF;
  IF p_oficial THEN
    -- D29 P-3 · la Bolsa publica solo instrumentos inscritos; inscribir queda fuera de alcance (D23 M-7)
    IF v_merc_inst IS NULL OR NOT coalesce(v_inscrito, false) THEN
      RAISE EXCEPTION 'INSTRUMENTO_NO_INSCRITO: el instrumento % no está inscrito; solo se publican calificaciones de instrumentos inscritos', v_nemo
        USING ERRCODE = '22023';
    END IF;
  ELSIF v_merc_inst IS NULL THEN
    INSERT INTO instrumentos (nemo, mercado, nombre, inscrito) VALUES (v_nemo, v_merc, left(o_descripcion, 120), false);
    v_inscrito := false;
  END IF;
  IF v_inscrito THEN
    v_error := privado.error_secuencia(p_cabecera ->> 'secuencia_evento');
    IF v_error IS NOT NULL THEN
      RAISE EXCEPTION '%', v_error USING ERRCODE = '22023';
    END IF;
    o_secuencia := btrim(p_cabecera ->> 'secuencia_evento')::int;
  ELSE
    o_secuencia := nextval('seq_evento_no_inscrito');   -- no inscrito: se ignora la del cliente
  END IF;

  o_ejercicio   := btrim(p_cabecera ->> 'ejercicio')::smallint;
  o_mercado     := v_merc;
  o_instrumento := v_nemo;
  o_factor_actualizacion := coalesce(v_campos.o_factor_actualizacion, 0);

  IF p_oficial THEN
    -- D29 P-3 · la llave repetida se busca entre las oficiales; C-6 de D28 no aplica
    IF EXISTS (SELECT 1 FROM calificaciones
                WHERE ejercicio = o_ejercicio AND mercado = o_mercado AND instrumento = o_instrumento
                  AND fecha_pago = o_fecha_pago AND secuencia_evento = o_secuencia AND corredor_id IS NULL) THEN
      RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
    END IF;
  ELSE
    IF EXISTS (SELECT 1 FROM calificaciones
                WHERE ejercicio = o_ejercicio AND mercado = o_mercado AND instrumento = o_instrumento
                  AND fecha_pago = o_fecha_pago AND secuencia_evento = o_secuencia AND corredor_id = o_corredor) THEN
      RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
    END IF;

    -- D28 C-6 · tampoco la llave de una oficial: se ajusta con Modificar (D25)
    IF EXISTS (SELECT 1 FROM calificaciones
                WHERE ejercicio = o_ejercicio AND mercado = o_mercado AND instrumento = o_instrumento
                  AND fecha_pago = o_fecha_pago AND secuencia_evento = o_secuencia AND corredor_id IS NULL) THEN
      RAISE EXCEPTION 'CALIFICACION_OFICIAL_EXISTE: Ya existe una calificación oficial de la Bolsa con ese ejercicio, instrumento, fecha de pago y secuencia. Para ajustarla, selecciónala en la grilla y usa Modificar.' USING ERRCODE = '22023';
    END IF;
  END IF;
END $$;

REVOKE EXECUTE ON FUNCTION privado.preparar_calificacion(jsonb, boolean, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION privado.preparar_calificacion(jsonb, boolean, boolean) TO authenticated;

-- Z-3 (b) de la adenda 2 · la versión de 2 parámetros es una envoltura: la
-- validación vive solo en la de 3. Misma firma, INVOKER y search_path = public.
CREATE OR REPLACE FUNCTION privado.preparar_calificacion(
  p_cabecera jsonb,
  p_exige_calculo boolean,
  OUT o_ejercicio smallint,
  OUT o_mercado char(2),
  OUT o_instrumento text,
  OUT o_fecha_pago date,
  OUT o_secuencia integer,
  OUT o_corredor integer,
  OUT o_descripcion text,
  OUT o_isfut boolean,
  OUT o_factor_actualizacion numeric)
LANGUAGE sql
SET search_path = public
AS $$
  SELECT * FROM privado.preparar_calificacion(p_cabecera, p_exige_calculo, false)
$$;

REVOKE EXECUTE ON FUNCTION privado.preparar_calificacion(jsonb, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION privado.preparar_calificacion(jsonb, boolean) TO authenticated;

-- ---------------------------------------------------------------------
-- P-4 · Las filas propias con la misma llave quedan como ajuste (Z-2 de D28)
-- ---------------------------------------------------------------------
CREATE FUNCTION privado.vincular_propias(p_oficial bigint)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_oficial public.calificaciones%ROWTYPE;
  v_n       integer;
BEGIN
  IF NOT coalesce(public.es_admin(), false) THEN
    RAISE EXCEPTION 'SOLO_ADMIN: solo el administrador de la Bolsa, con segundo factor, puede publicar calificaciones oficiales' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_oficial FROM public.calificaciones WHERE id = p_oficial AND corredor_id IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'OFICIAL_NO_ENCONTRADA: la calificación % no es una calificación oficial', p_oficial USING ERRCODE = 'P0002';
  END IF;

  -- Solo el vínculo: los datos, el origen y la corredora de cada fila no cambian.
  -- tg_calificacion_update deja el UPDATE en la bitácora y los avisos por
  -- sentencia notifican el tema de cada corredora (P-7).
  UPDATE public.calificaciones c
     SET calificacion_oficial_id = v_oficial.id
   WHERE c.ejercicio = v_oficial.ejercicio
     AND c.mercado = v_oficial.mercado
     AND c.instrumento = v_oficial.instrumento
     AND c.fecha_pago = v_oficial.fecha_pago
     AND c.secuencia_evento = v_oficial.secuencia_evento
     AND c.corredor_id IS NOT NULL
     AND c.calificacion_oficial_id IS NULL;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END $$;

REVOKE EXECUTE ON FUNCTION privado.vincular_propias(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION privado.vincular_propias(bigint) TO authenticated;

-- ---------------------------------------------------------------------
-- P-2 · Publicar por montos y por factores
-- ---------------------------------------------------------------------
CREATE FUNCTION public.publicar_por_montos(p_cabecera jsonb, p_montos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v    record;
  v_id bigint;
BEGIN
  SELECT * INTO v FROM privado.preparar_calificacion(p_cabecera, true, true);
  PERFORM validar_montos(p_montos);   -- mismos mensajes que calcular_factores

  BEGIN
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, creado_por)
    VALUES (v.o_ejercicio, v.o_mercado, v.o_instrumento, v.o_fecha_pago, v.o_secuencia, NULL,
            v.o_descripcion, v.o_isfut, v.o_factor_actualizacion, 'SISTEMA', auth.uid())
    RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN   -- carrera con otra publicación idéntica
    RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
  END;

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT v_id, cf.columna, cf.monto, cf.factor FROM calcular_factores(p_montos) cf;
  RETURN jsonb_build_object('id', v_id, 'vinculadas', privado.vincular_propias(v_id));
END $$;

CREATE FUNCTION public.publicar_por_factores(p_cabecera jsonb, p_factores jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v    record;
  v_id bigint;
BEGIN
  SELECT * INTO v FROM privado.preparar_calificacion(p_cabecera, false, true);
  PERFORM validar_factores(p_factores);

  BEGIN
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, creado_por)
    VALUES (v.o_ejercicio, v.o_mercado, v.o_instrumento, v.o_fecha_pago, v.o_secuencia, NULL,
            v.o_descripcion, v.o_isfut, v.o_factor_actualizacion, 'SISTEMA', auth.uid())
    RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN   -- carrera con otra publicación idéntica
    RAISE EXCEPTION 'CALIFICACION_DUPLICADA: ya existe esa calificación (ejercicio, instrumento, fecha y secuencia)' USING ERRCODE = '22023';
  END;

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT v_id, c.numero, NULL, coalesce(btrim(p_factores #>> ARRAY[c.numero::text])::numeric, 0)::numeric(18,8)
    FROM columnas_sii c
   ORDER BY c.numero;
  RETURN jsonb_build_object('id', v_id, 'vinculadas', privado.vincular_propias(v_id));
END $$;

REVOKE EXECUTE ON FUNCTION public.publicar_por_montos(jsonb, jsonb) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.publicar_por_factores(jsonb, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.publicar_por_montos(jsonb, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.publicar_por_factores(jsonb, jsonb) TO authenticated;

-- ---------------------------------------------------------------------
-- Q-2 · leer_fila: el administrador lee la oficial con bloqueo
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.leer_fila(p_id bigint, p_version timestamptz)
RETURNS calificaciones
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_fila calificaciones%ROWTYPE;
BEGIN
  IF coalesce(es_admin(), false) THEN
    -- D29 P-5 y P-6 · el administrador corrige o retira la oficial: se bloquea
    -- para que dos correcciones no se pisen. La RLS solo le muestra oficiales.
    SELECT * INTO v_fila FROM calificaciones WHERE id = p_id AND corredor_id IS NULL FOR UPDATE;
  ELSE
    SELECT * INTO v_fila FROM calificaciones WHERE id = p_id AND corredor_id = mi_corredor() FOR UPDATE;
    IF NOT FOUND THEN
      SELECT * INTO v_fila FROM calificaciones WHERE id = p_id AND corredor_id IS NULL;
    END IF;
  END IF;
  IF NOT FOUND THEN
    -- no existe, o es de otra corredora y la RLS la oculta: la misma respuesta
    RAISE EXCEPTION 'CALIFICACION_NO_ENCONTRADA: la calificación % no existe o no la puedes ver', p_id USING ERRCODE = 'P0002';
  END IF;
  IF coalesce(v_fila.modificado_en, v_fila.creado_en) IS DISTINCT FROM p_version THEN
    RAISE EXCEPTION 'CALIFICACION_DESACTUALIZADA: otra persona cambió la calificación % después de que la abriste', p_id
      USING ERRCODE = '22023';
  END IF;
  RETURN v_fila;
END $$;

-- ---------------------------------------------------------------------
-- Q-1 · preparar_modificacion acepta al administrador (solo cambia el rol)
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.preparar_modificacion(
  p_id bigint,
  p_cambios jsonb,
  OUT o_id bigint,
  OUT o_es_oficial boolean,
  OUT o_mercado char(2),
  OUT o_descripcion text,
  OUT o_isfut boolean,
  OUT o_factor_actualizacion numeric)
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_clave   text;
  v_version timestamptz;
  v_fila    calificaciones%ROWTYPE;
  v_campos  record;
BEGIN
  -- D29 P-5 · el administrador corrige oficiales; el analista, lo de su corredora
  IF NOT (coalesce(es_admin(), false) OR (mi_corredor() IS NOT NULL AND coalesce(es_analista(), false))) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede modificar calificaciones' USING ERRCODE = '42501';
  END IF;

  IF p_cambios IS NULL OR jsonb_typeof(p_cambios) <> 'object' THEN
    RAISE EXCEPTION 'CABECERA_INCOMPLETA:cambios: se espera un objeto con los campos que cambian' USING ERRCODE = '22023';
  END IF;
  -- E-2 · la llave de negocio, la corredora, el origen y el autor no se editan
  FOR v_clave IN SELECT jsonb_object_keys(p_cambios) LOOP
    IF v_clave NOT IN ('descripcion', 'isfut', 'factor_actualizacion', 'version') THEN
      RAISE EXCEPTION 'CAMPO_NO_EDITABLE:%: ese campo no se puede modificar',
        coalesce(nullif(regexp_replace(lower(left(v_clave, 40)), '[^a-z0-9_]', '', 'g'), ''), 'campo')
        USING ERRCODE = '22023';
    END IF;
  END LOOP;

  v_version := privado.leer_version(p_cambios -> 'version');

  SELECT * INTO v_campos FROM privado.validar_campos_editables(p_cambios, false);
  o_descripcion := v_campos.o_descripcion;
  o_isfut := v_campos.o_isfut;
  o_factor_actualizacion := v_campos.o_factor_actualizacion;

  v_fila := privado.leer_fila(p_id, v_version);
  o_id := v_fila.id;
  o_es_oficial := v_fila.corredor_id IS NULL;
  o_mercado := v_fila.mercado;

  -- Adenda de D25, H-1: si la corredora ya tiene el ajuste de esta oficial, la
  -- pantalla quedó atrás (la grilla muestra el ajuste, no la oficial). No se
  -- escribe nada: hay que abrir el ajuste y comparar su propia versión.
  -- (Para el administrador mi_corredor() es nulo y esto no aplica.)
  IF o_es_oficial AND EXISTS (SELECT 1 FROM calificaciones
                               WHERE calificacion_oficial_id = p_id AND corredor_id = mi_corredor()) THEN
    RAISE EXCEPTION 'CALIFICACION_DESACTUALIZADA: tu corredora ya tiene un ajuste de la calificación %; ábrelo para modificarlo', p_id
      USING ERRCODE = '22023';
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- Q-1 · modificar_por_*: el administrador escribe en la misma oficial
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.modificar_por_montos(p_id bigint, p_cambios jsonb, p_montos jsonb)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v       record;
  v_id    bigint;
  v_ajuste boolean;
BEGIN
  SELECT * INTO v FROM privado.preparar_modificacion(p_id, p_cambios);
  IF NOT EXISTS (SELECT 1 FROM mercados WHERE codigo = v.o_mercado AND calculo_automatico) THEN
    RAISE EXCEPTION 'MERCADO_SIN_CALCULO: el mercado % no admite el ingreso por montos', v.o_mercado USING ERRCODE = '22023';
  END IF;
  -- validar_montos + MONTOS_EN_CERO + FACTOR_FUERA_DE_RANGO, antes de escribir nada
  PERFORM count(*) FROM calcular_factores(p_montos);

  -- D25: el analista que modifica una oficial escribe en su ajuste.
  -- D29 P-5: el administrador corrige la oficial misma; los ajustes no se tocan.
  v_ajuste := v.o_es_oficial AND NOT coalesce(es_admin(), false);
  v_id := CASE WHEN v_ajuste THEN privado.obtener_ajuste(v.o_id) ELSE v.o_id END;
  IF v_ajuste THEN
    PERFORM privado.exigir_ajuste_nuevo(v_id, v.o_id);
  END IF;

  PERFORM privado.actualizar_cabecera(v_id, v.o_descripcion, v.o_isfut, v.o_factor_actualizacion);
  UPDATE factores f
     SET monto = t.monto, factor = t.factor
    FROM calcular_factores(p_montos) t
   WHERE f.calificacion_id = v_id AND f.columna = t.columna
     AND (f.monto IS DISTINCT FROM t.monto OR f.factor IS DISTINCT FROM t.factor);
  RETURN v_id;
END $$;

CREATE OR REPLACE FUNCTION public.modificar_por_factores(p_id bigint, p_cambios jsonb, p_factores jsonb)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v       record;
  v_id    bigint;
  v_ajuste boolean;
BEGIN
  SELECT * INTO v FROM privado.preparar_modificacion(p_id, p_cambios);
  PERFORM validar_factores(p_factores);   -- antes de escribir nada

  -- D25: el analista que modifica una oficial escribe en su ajuste.
  -- D29 P-5: el administrador corrige la oficial misma; los ajustes no se tocan.
  v_ajuste := v.o_es_oficial AND NOT coalesce(es_admin(), false);
  v_id := CASE WHEN v_ajuste THEN privado.obtener_ajuste(v.o_id) ELSE v.o_id END;
  IF v_ajuste THEN
    PERFORM privado.exigir_ajuste_nuevo(v_id, v.o_id);
  END IF;

  PERFORM privado.actualizar_cabecera(v_id, v.o_descripcion, v.o_isfut, v.o_factor_actualizacion);
  UPDATE factores f
     SET monto = NULL,
         factor = n.factor
    FROM (SELECT c.numero AS columna,
                 coalesce(btrim(p_factores #>> ARRAY[c.numero::text])::numeric, 0)::numeric(18,8) AS factor
            FROM columnas_sii c) n
   WHERE f.calificacion_id = v_id AND f.columna = n.columna
     AND (f.monto IS NOT NULL OR f.factor IS DISTINCT FROM n.factor);
  RETURN v_id;
END $$;

-- ---------------------------------------------------------------------
-- Q-3 · eliminar_calificacion: el administrador retira una oficial
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.eliminar_calificacion(p_id bigint, p_version text)
RETURNS void
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_version     timestamptz;
  v_admin       boolean := coalesce(es_admin(), false);
  v_restriccion text;
BEGIN
  IF NOT v_admin AND (mi_corredor() IS NULL OR NOT coalesce(es_analista(), false)) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede eliminar calificaciones' USING ERRCODE = '42501';
  END IF;
  -- Para el administrador la RLS solo muestra oficiales: una fila de corredora
  -- responde lo mismo que una que no existe (adenda 1 de D29, prueba h).
  IF NOT EXISTS (SELECT 1 FROM calificaciones WHERE id = p_id) THEN
    RAISE EXCEPTION 'CALIFICACION_NO_ENCONTRADA: la calificación % no existe o no la puedes ver', p_id USING ERRCODE = 'P0002';
  END IF;
  IF NOT v_admin AND EXISTS (SELECT 1 FROM calificaciones WHERE id = p_id AND corredor_id IS NULL) THEN
    RAISE EXCEPTION 'OFICIAL_NO_SE_ELIMINA: las calificaciones oficiales no se eliminan desde la corredora' USING ERRCODE = '42501';
  END IF;
  v_version := privado.leer_version(to_jsonb(p_version));
  PERFORM privado.leer_fila(p_id, v_version);   -- bloquea y compara la versión

  IF NOT v_admin THEN
    DELETE FROM calificaciones WHERE id = p_id;
    RETURN;
  END IF;

  -- D29 P-6 · retirar solo si ninguna corredora la ajustó. El administrador no
  -- ve los ajustes (RLS), así que decide la FK ON DELETE RESTRICT, que es
  -- atómica frente a un ajuste creado al mismo tiempo. Se reconoce por el NOMBRE
  -- de la restricción, nunca por el texto; cualquier otra falla sigue tal cual.
  -- El registro de la bitácora (BEFORE DELETE) se revierte con el subbloque.
  BEGIN
    DELETE FROM calificaciones WHERE id = p_id;
  EXCEPTION WHEN foreign_key_violation THEN
    GET STACKED DIAGNOSTICS v_restriccion = CONSTRAINT_NAME;
    IF v_restriccion = 'calificaciones_calificacion_oficial_id_fkey' THEN
      RAISE EXCEPTION 'OFICIAL_CON_AJUSTES: No se puede retirar: hay corredoras que la ajustaron.' USING ERRCODE = '23503';
    END IF;
    RAISE;
  END;
END $$;

-- Permisos de las funciones redefinidas: CREATE OR REPLACE los conserva; se
-- repiten para que la migración sea explícita.
REVOKE EXECUTE ON FUNCTION privado.leer_fila(bigint, timestamptz) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION privado.preparar_modificacion(bigint, jsonb) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.modificar_por_montos(bigint, jsonb, jsonb) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.modificar_por_factores(bigint, jsonb, jsonb) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.eliminar_calificacion(bigint, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION privado.leer_fila(bigint, timestamptz) TO authenticated;
GRANT EXECUTE ON FUNCTION privado.preparar_modificacion(bigint, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.modificar_por_montos(bigint, jsonb, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.modificar_por_factores(bigint, jsonb, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.eliminar_calificacion(bigint, text) TO authenticated;

-- ===== 20261205120000_carga_montos_csv.sql =====
-- =====================================================================
-- HU-13 · Carga masiva de montos (D31 y su adenda 1; adenda de D1)
--
--  · Z-1 · Dos validadores de montos que se componen, sin parámetro booleano:
--      privado.error_montos          reglas de validar_montos
--      privado.error_calculo_montos  error_montos, luego MONTOS_EN_CERO y
--                                    FACTOR_FUERA_DE_RANGO:<columna mínima>
--    Z-5 · Entregan código, columna y detalle como campos separados; el
--    mensaje se arma a partir de ellos, letra por letra igual que hoy.
--  · Z-2 · privado.sqlstate_montos: la única tabla código → SQLSTATE.
--    validar_montos y calcular_factores levantan el mismo SQLSTATE de hoy.
--  · Z-3 · privado.factores_de_montos: mayor resto para F8 a F19 (suman
--    exactamente 1) y redondeo simple para F20 a F37. calcular_factores la
--    usa: es el único cambio de comportamiento en las funciones existentes.
--  · C-5 · previsualizar_carga_montos: errores {fila, columna, codigo,
--    detalle, mensaje} y los 30 factores de cada fila sin errores. No escribe.
--  · C-6 · La grabación de la HU-11 pasa a privado.grabar_filas_carga, que
--    recibe el tipo y las filas con sus factores (y sus montos, si son de
--    montos). grabar_carga_factores y grabar_carga_montos la llaman.
--  · Sin duplicar la validación de la cabecera: privado.verificar_filas_carga,
--    privado.errores_cabecera_carga y privado.verificar_archivo_carga salen
--    de validar_carga_factores y grabar_carga_factores, con el mismo orden,
--    los mismos códigos y los mismos textos.
--
-- Reglas que no cambian: la matriz RLS, las políticas de Storage, ningún
-- SECURITY DEFINER nuevo, ningún service_role.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Z-2 · Única tabla código → SQLSTATE de los errores de montos.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.sqlstate_montos(p_codigo text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = public AS $$
  SELECT CASE p_codigo
           WHEN 'MONTO_NEGATIVO' THEN '22003'
           WHEN 'MONTOS_EN_CERO' THEN '22012'
           ELSE '22023'
         END
$$;

-- ---------------------------------------------------------------------
-- Z-1 y Z-5 · Reglas de validar_montos, devolviendo el primer error o NULL
-- en los cuatro campos. Mismo recorrido que hoy (orden de jsonb_each) y, en
-- cada columna, el mismo orden: columna, tipo, negativo y formato.
--  o_codigo   MONTO_INVALIDO | MONTO_NEGATIVO
--  o_columna  número de la columna (8 a 37) cuando la columna existe
--  o_detalle  lo que va entre «CODIGO:» y «: » en el mensaje (NULL si no hay)
--  o_mensaje  el texto de hoy, armado desde los campos anteriores
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.error_montos(
  p_montos jsonb,
  OUT o_codigo text,
  OUT o_columna smallint,
  OUT o_detalle text,
  OUT o_mensaje text)
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public
AS $$
DECLARE
  v_clave text;
  v_valor jsonb;
  v_texto text;
BEGIN
  IF p_montos IS NULL OR jsonb_typeof(p_montos) <> 'object' THEN
    o_codigo  := 'MONTO_INVALIDO';
    o_detalle := 'montos';
    o_mensaje := format('%s:%s: se espera un objeto {"columna": "monto"}', o_codigo, o_detalle);
    RETURN;
  END IF;
  FOR v_clave, v_valor IN SELECT key, value FROM jsonb_each(p_montos) LOOP
    IF v_clave !~ '^(8|9|[12][0-9]|3[0-7])$' THEN
      o_codigo  := 'MONTO_INVALIDO';
      o_detalle := left(v_clave, 10);
      o_mensaje := format('%s:%s: la columna no existe (8 a 37)', o_codigo, o_detalle);
      RETURN;
    END IF;
    IF jsonb_typeof(v_valor) NOT IN ('string', 'number') THEN
      o_codigo  := 'MONTO_INVALIDO';
      o_columna := v_clave::smallint;
      o_detalle := v_clave;
      o_mensaje := format('%s:%s: el monto debe ser un número', o_codigo, o_detalle);
      RETURN;
    END IF;
    v_texto := btrim(v_valor #>> '{}');
    IF v_texto ~ '^-[0-9]+(\.[0-9]+)?$' AND v_texto !~ '^-0+(\.0+)?$' THEN
      o_codigo  := 'MONTO_NEGATIVO';
      o_columna := v_clave::smallint;
      o_mensaje := format('%s: los montos no pueden ser negativos (columna %s)', o_codigo, o_columna);
      RETURN;
    END IF;
    IF v_texto !~ '^-?[0-9]{1,10}(\.[0-9]{1,8})?$' THEN
      o_codigo  := 'MONTO_INVALIDO';
      o_columna := v_clave::smallint;
      o_detalle := v_clave;
      o_mensaje := format('%s:%s: hasta 10 dígitos enteros y 8 decimales, sin signo', o_codigo, o_detalle);
      RETURN;
    END IF;
  END LOOP;
END $$;

-- ---------------------------------------------------------------------
-- Z-1 · Reglas de calcular_factores: primero error_montos, después la suma
-- de 8 a 19 en cero y, al final, un crédito que daría un factor mayor que 1
-- (la misma expresión de hoy). Mismos campos que error_montos.
--  o_codigo  además MONTOS_EN_CERO (sin columna) | FACTOR_FUERA_DE_RANGO
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.error_calculo_montos(
  p_montos jsonb,
  OUT o_codigo text,
  OUT o_columna smallint,
  OUT o_detalle text,
  OUT o_mensaje text)
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public
AS $$
DECLARE
  v_total numeric;
  v_col   int;
BEGIN
  SELECT e.o_codigo, e.o_columna, e.o_detalle, e.o_mensaje
    INTO o_codigo, o_columna, o_detalle, o_mensaje
    FROM privado.error_montos(p_montos) e;
  IF o_codigo IS NOT NULL THEN
    RETURN;
  END IF;

  SELECT coalesce(sum((value #>> '{}')::numeric), 0) INTO v_total
    FROM jsonb_each(p_montos) WHERE key::int BETWEEN 8 AND 19;
  IF v_total = 0 THEN
    o_codigo  := 'MONTOS_EN_CERO';
    o_mensaje := format('%s: los montos de las columnas 8 a 19 suman cero; no se pueden calcular los factores', o_codigo);
    RETURN;
  END IF;

  SELECT min(key::int) INTO v_col
    FROM jsonb_each(p_montos)
   WHERE round((value #>> '{}')::numeric / v_total, 8) > 1;
  IF v_col IS NOT NULL THEN
    o_codigo  := 'FACTOR_FUERA_DE_RANGO';
    o_columna := v_col;
    o_detalle := v_col::text;
    o_mensaje := format('%s:%s: el monto supera la suma de las columnas 8 a 19 (factor mayor que 1)', o_codigo, o_detalle);
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- Z-3 (adenda de D1) · Los 30 factores como texto exacto, {"8": "0.52277431", …}.
--  · F8 a F19: cada factor se trunca a 8 decimales con aritmética exacta
--    (div y mod sobre monto × 10^8 y la suma) y las unidades de 0,00000001
--    que faltan para sumar 1 van, una por columna, a las de mayor resto;
--    con restos iguales, primero la columna de número menor.
--  · F20 a F37: round(monto / suma, 8), la misma expresión de hoy.
-- Devuelve NULL si la suma de 8 a 19 es 0 (nunca divide por cero). Solo se
-- llama con montos que ya pasaron error_calculo_montos: es SQL, sin EXCEPTION,
-- y un texto que no sea número haría fallar la conversión.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.factores_de_montos(p_montos jsonb)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = public AS $$
  SELECT jsonb_object_agg(
           b.columna::text,
           (CASE WHEN b.columna <= 19
                 THEN (b.unidades + CASE WHEN b.puesto <= b.faltan THEN 1 ELSE 0 END) / 100000000.0
                 ELSE round(b.monto / b.total, 8) END)::numeric(18,8)::text)
    FROM (SELECT m.columna, m.monto, t.total, d.unidades,
                 100000000 - sum(d.unidades) OVER () AS faltan,
                 row_number() OVER (ORDER BY d.resto DESC NULLS LAST, m.columna) AS puesto
            FROM (SELECT g.n AS columna, coalesce(btrim(p_montos ->> g.n::text)::numeric, 0) AS monto
                    FROM generate_series(8, 37) AS g(n)) m
           CROSS JOIN (SELECT nullif(sum(coalesce(btrim(p_montos ->> g.n::text)::numeric, 0)), 0) AS total
                         FROM generate_series(8, 19) AS g(n)) t
           CROSS JOIN LATERAL (SELECT CASE WHEN m.columna <= 19 THEN div(m.monto * 100000000, t.total) END AS unidades,
                                      CASE WHEN m.columna <= 19 THEN mod(m.monto * 100000000, t.total) END AS resto) d) b
   WHERE b.total IS NOT NULL
$$;

-- ---------------------------------------------------------------------
-- validar_montos (HU-06): misma firma, mismos códigos, textos y SQLSTATE.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.validar_montos(p_montos jsonb)
RETURNS void
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public
AS $$
DECLARE e record;
BEGIN
  SELECT * INTO e FROM privado.error_montos(p_montos);
  IF e.o_codigo IS NOT NULL THEN
    RAISE EXCEPTION '%', e.o_mensaje USING ERRCODE = privado.sqlstate_montos(e.o_codigo);
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- calcular_factores (HU-06): misma firma, mismos errores y SQLSTATE; los
-- factores salen de factores_de_montos (mayor resto, Z-3).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.calcular_factores(p_montos jsonb)
RETURNS TABLE(columna smallint, monto numeric, factor numeric)
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
  e    record;
  v_f  jsonb;
BEGIN
  SELECT * INTO e FROM privado.error_calculo_montos(p_montos);
  IF e.o_codigo IS NOT NULL THEN
    RAISE EXCEPTION '%', e.o_mensaje USING ERRCODE = privado.sqlstate_montos(e.o_codigo);
  END IF;
  v_f := privado.factores_de_montos(p_montos);
  RETURN QUERY
    SELECT c.numero,
           coalesce((p_montos #>> ARRAY[c.numero::text])::numeric, 0)::numeric(18,8),
           (v_f ->> c.numero::text)::numeric(18,8)
      FROM columnas_sii c
     ORDER BY c.numero;
END $$;

-- ---------------------------------------------------------------------
-- Comprobaciones de entrada de una carga, sacadas de validar_carga_factores
-- con el mismo orden, códigos y textos: solo el analista, un arreglo de 1 a
-- 10.000 objetos y cada uno con su número de línea, sin repetir.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.verificar_filas_carga(p_filas jsonb)
RETURNS void
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
BEGIN
  IF mi_corredor() IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede cargar calificaciones' USING ERRCODE = '42501';
  END IF;
  IF p_filas IS NULL OR jsonb_typeof(p_filas) <> 'array' OR jsonb_array_length(p_filas) = 0 THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:filas: se espera un arreglo con al menos una fila' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(p_filas) > 10000 THEN
    RAISE EXCEPTION 'CARGA_DEMASIADO_GRANDE: la carga admite hasta 10.000 filas' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_filas) e
              WHERE jsonb_typeof(e) <> 'object' OR coalesce(e ->> 'fila', '') !~ '^[1-9][0-9]{0,5}$')
     OR (SELECT count(DISTINCT e ->> 'fila') FROM jsonb_array_elements(p_filas) e) <> jsonb_array_length(p_filas) THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:fila: cada fila lleva su número de línea, sin repetir' USING ERRCODE = '22023';
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- Errores de la cabecera de una carga, por conjuntos y sin escribir, sacados
-- de validar_carga_factores (orden 1 a 6 y 8; el 7 lo pone quien llama con
-- los valores de la fila). p_exige_calculo: el mercado debe admitir el
-- cálculo por montos (MERCADO_SIN_CALCULO), igual que en el ingreso.
-- El código y el detalle salen del texto de los validadores de cabecera,
-- como hoy en validar_carga_factores.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.errores_cabecera_carga(p_filas jsonb, p_exige_calculo boolean)
RETURNS TABLE (fila integer, orden integer, columna text, codigo text, detalle text, mensaje text)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
  WITH f AS (
    SELECT x.fila::int AS fila, x.ejercicio, x.mercado, x.nemo, x.fec_pago, x.sec_eve, x.descripcion
      FROM jsonb_to_recordset(p_filas) AS x(fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                            sec_eve text, descripcion text)
  ),
  -- formato de cada celda (reglas de D23 M-3)
  celdas AS (
    SELECT f.*,
           privado.error_mercado(f.mercado) AS e_mercado,
           privado.error_ejercicio(f.ejercicio) AS e_ejercicio,
           privado.error_instrumento(f.nemo) AS e_nemo,
           privado.error_fecha_pago(f.fec_pago) AS e_fecha,
           privado.error_secuencia(f.sec_eve) AS e_sec,
           privado.error_descripcion(f.descripcion) AS e_desc
      FROM f
  ),
  -- lo que solo sabe la base: el mercado y el instrumento existen (sin crear instrumentos),
  -- una vez por cada mercado distinto del archivo, no por fila (Z-6 de D27)
  mercados_archivo AS (
    SELECT m.mercado, privado.error_mercado_existe(m.mercado, p_exige_calculo) AS e_mercado_existe
      FROM (SELECT DISTINCT btrim(c.mercado) AS mercado FROM celdas c WHERE c.e_mercado IS NULL) m
  ),
  base AS (
    SELECT c.*,
           ma.e_mercado_existe,
           i.mercado AS mercado_instrumento
      FROM celdas c
      LEFT JOIN mercados_archivo ma ON c.e_mercado IS NULL AND ma.mercado = btrim(c.mercado)
      LEFT JOIN instrumentos i ON c.e_nemo IS NULL AND i.nemo = upper(btrim(c.nemo))
  ),
  -- llaves repetidas dentro del archivo (solo entre filas con la llave válida)
  llaves AS (
    SELECT b.fila,
           min(b.fila) OVER w AS primera,
           row_number() OVER w AS n
      FROM base b
     WHERE b.e_mercado IS NULL AND b.e_ejercicio IS NULL AND b.e_nemo IS NULL AND b.e_fecha IS NULL AND b.e_sec IS NULL
    WINDOW w AS (PARTITION BY btrim(b.ejercicio), btrim(b.mercado), upper(btrim(b.nemo)), btrim(b.fec_pago),
                              btrim(b.sec_eve)::int ORDER BY b.fila)
  )
  SELECT b.fila, e.orden, e.columna,
         substring(e.mensaje FROM '^[A-Z_]+'),
         nullif(split_part(split_part(e.mensaje, ': ', 1), ':', 2), ''),
         e.mensaje
    FROM base b
    LEFT JOIN llaves l ON l.fila = b.fila
   CROSS JOIN LATERAL (VALUES
     (1, 'EJERCICIO', b.e_ejercicio),
     (2, 'MERCADO', coalesce(b.e_mercado, b.e_mercado_existe)),
     (3, 'NEMO', CASE WHEN b.e_nemo IS NOT NULL THEN b.e_nemo
                      WHEN b.e_mercado IS NOT NULL OR b.e_mercado_existe IS NOT NULL THEN NULL
                      WHEN b.mercado_instrumento IS NULL
                        THEN format('INSTRUMENTO_NO_EXISTE:nemo: el instrumento %s no existe; la carga no crea instrumentos',
                                    upper(btrim(b.nemo)))
                      ELSE privado.error_instrumento_otro_mercado(upper(btrim(b.nemo)), b.mercado_instrumento, btrim(b.mercado)) END),
     (4, 'FEC_PAGO', b.e_fecha),
     (5, 'SEC_EVE', b.e_sec),
     (6, 'DESCRIPCION', b.e_desc),
     (8, 'LLAVE', CASE WHEN l.n > 1
                       THEN format('LLAVE_REPETIDA:llave: la misma llave ya está en la fila %s', l.primera) END)
   ) AS e(orden, columna, mensaje)
   WHERE e.mensaje IS NOT NULL
$$;

-- ---------------------------------------------------------------------
-- validar_carga_factores (HU-11): misma firma, mismas respuestas. La entrada
-- y la cabecera vienen de las dos funciones anteriores; los factores, de
-- error_factores, con el mismo mapeo de columna de hoy.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.validar_carga_factores(p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = public
SET statement_timeout = '60s'   -- el cliente la llama directo en la vista previa (adenda 2 de D27, Z-6)
AS $$
DECLARE
  v_errores jsonb;
  v_suma    smallint[];
BEGIN
  PERFORM privado.verificar_filas_carga(p_filas);
  -- Las columnas de la suma F8–F16 se leen una vez para todas las filas (Z-6)
  SELECT array_agg(numero ORDER BY numero) INTO v_suma FROM columnas_sii WHERE en_suma_validacion;

  WITH errores AS (
    SELECT c.fila, c.orden, c.columna, c.codigo, c.detalle, c.mensaje
      FROM privado.errores_cabecera_carga(p_filas, false) c
    UNION ALL
    SELECT x.fila::int, 7,
           CASE WHEN e.mensaje LIKE 'FACTOR_INVALIDO:%' AND split_part(split_part(e.mensaje, ': ', 1), ':', 2) ~ '^(8|9|[12][0-9]|3[0-7])$'
                  THEN 'F' || split_part(split_part(e.mensaje, ': ', 1), ':', 2)
                WHEN e.mensaje LIKE 'SUMA_FACTORES_EXCEDE:%' THEN 'F8-F16'
                WHEN e.mensaje LIKE 'FACTORES_EN_CERO%' THEN 'F8-F37'
                ELSE 'FACTORES' END,
           substring(e.mensaje FROM '^[A-Z_]+'),
           nullif(split_part(split_part(e.mensaje, ': ', 1), ':', 2), ''),
           e.mensaje
      FROM jsonb_to_recordset(p_filas) AS x(fila text, factores jsonb)
     CROSS JOIN LATERAL (SELECT privado.error_factores(coalesce(x.factores, '{}'::jsonb), v_suma) AS mensaje) e
     WHERE e.mensaje IS NOT NULL
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'fila', er.fila, 'columna', er.columna, 'codigo', er.codigo, 'detalle', er.detalle, 'mensaje', er.mensaje)
         ORDER BY er.fila, er.orden), '[]'::jsonb)
    INTO v_errores
    FROM errores er;
  RETURN v_errores;
END $$;

-- ---------------------------------------------------------------------
-- C-5 (T1, NUAM-63) · Vista previa de la carga de montos. No escribe nada.
-- p_filas: [{fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion,
--            montos: {"8": "192770580", …}}], todo como texto; un monto
--            ausente vale 0 (Z-6).
-- Devuelve {errores: [{fila, columna, codigo, detalle, mensaje}],
--           factores: [{fila, f: [30 textos, F8 a F37]}]}; solo las filas sin
-- ningún error traen factores. Orden de los errores de una fila: cabecera
-- (1 a 6), montos (7), llave (8) y la defensa de D1 (9).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.previsualizar_carga_montos(p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_suma      smallint[];
  v_resultado jsonb;
BEGIN
  PERFORM privado.verificar_filas_carga(p_filas);
  SELECT array_agg(numero ORDER BY numero) INTO v_suma FROM columnas_sii WHERE en_suma_validacion;

  WITH m AS (
    SELECT x.fila::int AS fila, coalesce(x.montos, '{}'::jsonb) AS montos
      FROM jsonb_to_recordset(p_filas) AS x(fila text, montos jsonb)
  ),
  -- Z-1 y Z-5 · error de montos de cada fila, con código y columna como campos
  em AS (
    SELECT m.fila, m.montos, e.o_codigo, e.o_columna, e.o_detalle, e.o_mensaje
      FROM m CROSS JOIN LATERAL privado.error_calculo_montos(m.montos) e
  ),
  -- Z-3 · factores de las filas con montos válidos y, como defensa, la regla de D1
  ef AS (
    SELECT x.fila, x.factores, privado.error_factores(x.factores, v_suma) AS mensaje
      FROM (SELECT em.fila, privado.factores_de_montos(em.montos) AS factores FROM em WHERE em.o_codigo IS NULL) x
  ),
  errores AS (
    SELECT c.fila, c.orden, c.columna, c.codigo, c.detalle, c.mensaje
      FROM privado.errores_cabecera_carga(p_filas, true) c
    UNION ALL
    SELECT em.fila, 7,
           CASE WHEN em.o_columna IS NOT NULL THEN 'M' || em.o_columna
                WHEN em.o_codigo = 'MONTOS_EN_CERO' THEN 'M8-M19'
                ELSE 'MONTOS' END,
           em.o_codigo, em.o_detalle, em.o_mensaje
      FROM em
     WHERE em.o_codigo IS NOT NULL
    UNION ALL
    SELECT ef.fila, 9,
           CASE WHEN ef.mensaje LIKE 'SUMA_FACTORES_EXCEDE:%' THEN 'M8-M16' ELSE 'MONTOS' END,
           substring(ef.mensaje FROM '^[A-Z_]+'),
           nullif(split_part(split_part(ef.mensaje, ': ', 1), ':', 2), ''),
           ef.mensaje
      FROM ef
     WHERE ef.mensaje IS NOT NULL
  )
  SELECT jsonb_build_object(
           'errores', coalesce((SELECT jsonb_agg(jsonb_build_object(
                                         'fila', er.fila, 'columna', er.columna, 'codigo', er.codigo,
                                         'detalle', er.detalle, 'mensaje', er.mensaje)
                                       ORDER BY er.fila, er.orden)
                                  FROM errores er), '[]'::jsonb),
           'factores', coalesce((SELECT jsonb_agg(jsonb_build_object(
                                          'fila', ef.fila,
                                          'f', (SELECT jsonb_agg(ef.factores ->> g.n::text ORDER BY g.n)
                                                  FROM generate_series(8, 37) AS g(n)))
                                        ORDER BY ef.fila)
                                   FROM ef
                                  WHERE NOT EXISTS (SELECT 1 FROM errores er WHERE er.fila = ef.fila)), '[]'::jsonb))
    INTO v_resultado;
  RETURN v_resultado;
END $$;

-- ---------------------------------------------------------------------
-- Comprobaciones de archivo antes de grabar, sacadas de grabar_carga_factores
-- con el mismo orden, códigos y textos: solo el analista, el nombre y la ruta
-- en la carpeta de su corredora (RLS de storage.objects). Devuelve el nombre
-- limpio.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.verificar_archivo_carga(p_nombre_archivo text, p_ruta text)
RETURNS text
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
  v_corredor integer := mi_corredor();
  v_nombre   text := nullif(btrim(p_nombre_archivo), '');
BEGIN
  IF v_corredor IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede cargar calificaciones' USING ERRCODE = '42501';
  END IF;
  IF v_nombre IS NULL OR length(v_nombre) > 200 OR lower(v_nombre) !~ '\.csv$' THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:nombre_archivo: el nombre del archivo debe terminar en .csv (hasta 200 caracteres)' USING ERRCODE = '22023';
  END IF;
  IF p_ruta IS NULL OR p_ruta NOT LIKE v_corredor || '/%' OR lower(p_ruta) !~ '\.csv$' OR p_ruta LIKE '%..%'
     OR NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'cargas-csv' AND o.name = p_ruta) THEN
    RAISE EXCEPTION 'ARCHIVO_NO_ENCONTRADO: el archivo de la carga no está en la carpeta de tu corredora' USING ERRCODE = 'P0002';
  END IF;
  RETURN v_nombre;
END $$;

-- ---------------------------------------------------------------------
-- C-6 · Grabación de una carga ya validada, por conjuntos y en la
-- transacción de quien llama (cuerpo de grabar_carga_factores de la HU-11).
-- p_tipo  'FACTOR' | 'MONTO' (cargas_masivas.tipo)
-- p_filas las filas con su cabecera, `factores` {"8": "0.5", …} y, si el
--         tipo es MONTO, `montos` {"8": "192770580", …} (ausente = 0).
-- Con FACTOR el monto queda NULL, como hoy; con MONTO se guarda igual que
-- calcular_factores. El UPDATE de factores toca solo lo que cambia.
-- No vuelve a validar: la llaman grabar_carga_factores y grabar_carga_montos
-- después de validar todo. La corredora sale de la sesión.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.grabar_filas_carga(p_tipo text, p_nombre_archivo text, p_ruta text, p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_corredor integer := mi_corredor();
  v_carga    bigint;
  v_nuevas   integer;
  v_ajustes  integer;
  v_actualizadas integer;
BEGIN
  IF v_corredor IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede cargar calificaciones' USING ERRCODE = '42501';
  END IF;
  IF p_tipo IS NULL OR p_tipo NOT IN ('FACTOR', 'MONTO') THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:tipo: el tipo de carga es FACTOR o MONTO' USING ERRCODE = '22023';
  END IF;

  INSERT INTO cargas_masivas (tipo, nombre_archivo, ruta_storage, filas_total, filas_error, estado, usuario_id, corredor_id)
  VALUES (p_tipo, p_nombre_archivo, p_ruta, jsonb_array_length(p_filas), 0, 'GRABADA', auth.uid(), v_corredor)
  RETURNING id INTO v_carga;

  -- Las filas ya validadas, con su llave (temporal de esta transacción)
  CREATE TEMP TABLE IF NOT EXISTS carga_filas (
    fila integer, ejercicio smallint, mercado char(2), instrumento text, fecha_pago date, secuencia integer,
    descripcion text, factores jsonb, montos jsonb, id_propia bigint, id_oficial bigint, nueva boolean NOT NULL DEFAULT false
  ) ON COMMIT DROP;
  TRUNCATE carga_filas;
  INSERT INTO carga_filas (fila, ejercicio, mercado, instrumento, fecha_pago, secuencia, descripcion, factores, montos)
  SELECT x.fila::int, btrim(x.ejercicio)::smallint, btrim(x.mercado), upper(btrim(x.nemo)),
         make_date(substr(btrim(x.fec_pago), 7, 4)::int, substr(btrim(x.fec_pago), 4, 2)::int, substr(btrim(x.fec_pago), 1, 2)::int),
         btrim(x.sec_eve)::int, btrim(x.descripcion), coalesce(x.factores, '{}'::jsonb),
         CASE WHEN p_tipo = 'MONTO' THEN coalesce(x.montos, '{}'::jsonb) END
    FROM jsonb_to_recordset(p_filas) AS x(fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                          sec_eve text, descripcion text, factores jsonb, montos jsonb);

  -- Llave de negocio: primero una calificación de la corredora (propia o su ajuste), luego la oficial
  UPDATE carga_filas t SET id_propia = c.id
    FROM calificaciones c
   WHERE c.corredor_id = v_corredor AND c.ejercicio = t.ejercicio AND c.mercado = t.mercado
     AND c.instrumento = t.instrumento AND c.fecha_pago = t.fecha_pago AND c.secuencia_evento = t.secuencia;
  UPDATE carga_filas t SET id_oficial = c.id
    FROM calificaciones c
   WHERE t.id_propia IS NULL AND c.corredor_id IS NULL AND c.ejercicio = t.ejercicio AND c.mercado = t.mercado
     AND c.instrumento = t.instrumento AND c.fecha_pago = t.fecha_pago AND c.secuencia_evento = t.secuencia;

  -- RF-08 · la llave de una oficial sin ajuste: se crea el ajuste (Z-3 de D27) y se actualiza como propio
  UPDATE carga_filas t SET id_propia = a.ajuste_id, nueva = true
    FROM privado.crear_ajustes((SELECT array_agg(id_oficial) FROM carga_filas WHERE id_oficial IS NOT NULL)) a
   WHERE t.id_oficial = a.oficial_id;
  GET DIAGNOSTICS v_ajustes = ROW_COUNT;

  -- Filas nuevas: INSERT por conjunto, origen ARCHIVO
  WITH insertadas AS (
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, carga_id, creado_por)
    SELECT t.ejercicio, t.mercado, t.instrumento, t.fecha_pago, t.secuencia, v_corredor,
           t.descripcion, false, 0, 'ARCHIVO', v_carga, auth.uid()
      FROM carga_filas t
     WHERE t.id_propia IS NULL
    RETURNING id, ejercicio, mercado, instrumento, fecha_pago, secuencia_evento)
  UPDATE carga_filas t SET id_propia = i.id, nueva = true
    FROM insertadas i
   WHERE t.id_propia IS NULL AND i.ejercicio = t.ejercicio AND i.mercado = t.mercado AND i.instrumento = t.instrumento
     AND i.fecha_pago = t.fecha_pago AND i.secuencia_evento = t.secuencia;
  GET DIAGNOSTICS v_nuevas = ROW_COUNT;

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT t.id_propia, s.numero,
         CASE WHEN p_tipo = 'MONTO' THEN coalesce(nullif(btrim(t.montos ->> s.numero::text), '')::numeric, 0)::numeric(18,8) END,
         coalesce(nullif(btrim(t.factores ->> s.numero::text), '')::numeric, 0)::numeric(18,8)
    FROM carga_filas t
   CROSS JOIN columnas_sii s
   WHERE t.nueva AND t.id_oficial IS NULL;

  -- Filas que ya existían (y los ajustes recién creados): cabecera, montos y factores que cambian
  UPDATE calificaciones c
     SET descripcion = t.descripcion, origen = 'ARCHIVO', carga_id = v_carga
    FROM carga_filas t
   WHERE c.id = t.id_propia AND (t.id_oficial IS NOT NULL OR NOT t.nueva);
  UPDATE factores f
     SET monto = n.monto, factor = n.factor
    FROM (SELECT t.id_propia AS id, s.numero AS columna,
                 CASE WHEN p_tipo = 'MONTO' THEN coalesce(nullif(btrim(t.montos ->> s.numero::text), '')::numeric, 0)::numeric(18,8) END AS monto,
                 coalesce(nullif(btrim(t.factores ->> s.numero::text), '')::numeric, 0)::numeric(18,8) AS factor
            FROM carga_filas t CROSS JOIN columnas_sii s
           WHERE t.id_oficial IS NOT NULL OR NOT t.nueva) n
   WHERE f.calificacion_id = n.id AND f.columna = n.columna
     AND (f.monto IS DISTINCT FROM n.monto OR f.factor IS DISTINCT FROM n.factor);

  SELECT count(*) FILTER (WHERE NOT nueva) INTO v_actualizadas FROM carga_filas;
  RETURN jsonb_build_object('carga_id', v_carga, 'insertadas', v_nuevas + v_ajustes, 'actualizadas', v_actualizadas);
END $$;

-- ---------------------------------------------------------------------
-- grabar_carga_factores (HU-11): misma firma, mismos códigos y el mismo
-- comportamiento; el cuerpo vive en las funciones internas.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.grabar_carga_factores(p_nombre_archivo text, p_ruta text, p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_nombre  text;
  v_errores jsonb;
BEGIN
  v_nombre := privado.verificar_archivo_carga(p_nombre_archivo, p_ruta);
  -- Se vuelve a validar todo: con un error, nada se graba
  v_errores := validar_carga_factores(p_filas);
  IF jsonb_array_length(v_errores) > 0 THEN
    RAISE EXCEPTION 'CARGA_CON_ERRORES:%: la carga tiene errores; corrígelos y vuelve a intentarlo', jsonb_array_length(v_errores)
      USING ERRCODE = '22023';
  END IF;
  -- Con FACTOR, grabar_filas_carga ignora cualquier «montos» y deja el monto en NULL, como hoy
  RETURN privado.grabar_filas_carga('FACTOR', v_nombre, p_ruta, p_filas);
END $$;

-- ---------------------------------------------------------------------
-- C-6 (T2, NUAM-64) · Grabado de la carga de montos. Vuelve a validar todo y
-- a calcular los factores en la misma transacción; nunca usa factores del
-- cliente. Con un error responde CARGA_CON_ERRORES y no graba nada.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.grabar_carga_montos(p_nombre_archivo text, p_ruta text, p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_nombre text;
  v_vista  jsonb;
  v_filas  jsonb;
BEGIN
  v_nombre := privado.verificar_archivo_carga(p_nombre_archivo, p_ruta);
  v_vista := previsualizar_carga_montos(p_filas);
  IF jsonb_array_length(v_vista -> 'errores') > 0 THEN
    RAISE EXCEPTION 'CARGA_CON_ERRORES:%: la carga tiene errores; corrígelos y vuelve a intentarlo', jsonb_array_length(v_vista -> 'errores')
      USING ERRCODE = '22023';
  END IF;

  -- Cada fila con los factores que acaba de calcular la base (reemplaza cualquier «factores» del cliente)
  SELECT jsonb_agg(e.fila_json || jsonb_build_object('factores', fx.factores) ORDER BY fx.fila)
    INTO v_filas
    FROM jsonb_array_elements(p_filas) AS e(fila_json)
    JOIN (SELECT (v ->> 'fila')::int AS fila,
                 (SELECT jsonb_object_agg((7 + a.i)::text, a.t)
                    FROM jsonb_array_elements_text(v -> 'f') WITH ORDINALITY AS a(t, i)) AS factores
            FROM jsonb_array_elements(v_vista -> 'factores') AS v) fx
      ON fx.fila = (e.fila_json ->> 'fila')::int;

  RETURN privado.grabar_filas_carga('MONTO', v_nombre, p_ruta, v_filas);
END $$;

-- ---------------------------------------------------------------------
-- C-7 · Permisos: nada para PUBLIC ni anon; EXECUTE para authenticated en
-- las funciones nuevas o redefinidas (mismo patrón que la HU-11).
-- ---------------------------------------------------------------------
REVOKE ALL ON FUNCTION
  privado.sqlstate_montos(text),
  privado.error_montos(jsonb),
  privado.error_calculo_montos(jsonb),
  privado.factores_de_montos(jsonb),
  privado.verificar_filas_carga(jsonb),
  privado.errores_cabecera_carga(jsonb, boolean),
  privado.verificar_archivo_carga(text, text),
  privado.grabar_filas_carga(text, text, text, jsonb),
  public.validar_montos(jsonb),
  public.calcular_factores(jsonb),
  public.validar_carga_factores(jsonb),
  public.previsualizar_carga_montos(jsonb),
  public.grabar_carga_factores(text, text, jsonb),
  public.grabar_carga_montos(text, text, jsonb)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION
  privado.sqlstate_montos(text),
  privado.error_montos(jsonb),
  privado.error_calculo_montos(jsonb),
  privado.factores_de_montos(jsonb),
  privado.verificar_filas_carga(jsonb),
  privado.errores_cabecera_carga(jsonb, boolean),
  privado.verificar_archivo_carga(text, text),
  privado.grabar_filas_carga(text, text, text, jsonb),
  public.validar_montos(jsonb),
  public.calcular_factores(jsonb),
  public.validar_carga_factores(jsonb),
  public.previsualizar_carga_montos(jsonb),
  public.grabar_carga_factores(text, text, jsonb),
  public.grabar_carga_montos(text, text, jsonb)
TO authenticated;

-- ===== 20261206120000_calculo_montos_lote.sql =====
-- =====================================================================
-- HU-13 · Z-7, puntos 1 y 2 (adendas 4 y 5 de D31)
--
--  · Punto 1 · privado.calculo_montos_lote: la ÚNICA definición de las
--    reglas de montos, por conjuntos. Para cada posición del arreglo devuelve
--    el primer error (etapa, código, columna, detalle y mensaje) o, si los
--    montos pasan la etapa MONTOS, sus 30 factores. Mismo orden de detección y
--    mismos textos que la migración 20261205120000.
--    error_montos, error_calculo_montos y factores_de_montos quedan como
--    envolturas de una fila sobre ella, con su firma de hoy.
--  · Sin la defensa con error_factores en la vista previa ni en el grabado de
--    montos (adenda 4): con mayor resto F8 a F19 suman 1, FACTOR_FUERA_DE_RANGO
--    cubre los créditos y ct_validar_suma_factores sigue al grabar.
--  · privado.revisar_carga_montos: los errores y los factores de una carga de
--    montos, una sola vez. La usan la vista previa y el grabado.
--  · Punto 2 · privado.grabar_filas_carga se sigue usando, para los dos tipos.
--    Cambia cómo recibe las filas: la temporal carga_filas, que llena
--    privado.cargar_filas_carga (el mismo INSERT de hoy, sacado de ella). El
--    grabado de montos pone en carga_filas los factores que acaba de calcular
--    la base, sin rearmar el jsonb de la carga.
--
-- Reglas que no cambian: la matriz RLS, la bitácora, los triggers, ningún
-- SECURITY DEFINER nuevo, ningún service_role.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Punto 1 · Reglas de montos por conjuntos.
-- p_montos  un objeto {"columna": "monto"} por posición; NULL o algo que no
--           sea objeto es MONTO_INVALIDO:montos.
-- etapa     'MONTOS'  (reglas de validar_montos: en cada par, en el orden de
--                      jsonb_each, columna, tipo, negativo y formato)
--           'CALCULO' (después: MONTOS_EN_CERO y FACTOR_FUERA_DE_RANGO con la
--                      columna menor)
--           NULL      sin error
-- factores  {"8": "0.52277431", …} cuando la etapa MONTOS pasa y la suma de 8
--           a 19 no es 0 (también con FACTOR_FUERA_DE_RANGO). F8 a F19 por
--           mayor resto (suman exactamente 1; con restos iguales, la columna
--           menor) y F20 a F37 con round(monto / suma, 8).
-- ---------------------------------------------------------------------
CREATE FUNCTION privado.calculo_montos_lote(p_montos jsonb[])
RETURNS TABLE (posicion integer, etapa text, codigo text, columna smallint, detalle text, mensaje text, factores jsonb)
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  WITH entrada AS (
    SELECT u.posicion::int AS posicion, u.montos,
           coalesce(jsonb_typeof(u.montos) = 'object', false) AS es_objeto
      FROM unnest(p_montos) WITH ORDINALITY AS u(montos, posicion)
  ),
  -- Etapa MONTOS: cada par, leído una sola vez, con la primera regla que no cumple
  pares AS MATERIALIZED (
    SELECT e.posicion, p.orden, p.clave, p.texto,
           CASE
             -- atajo del caso común: columna válida y monto positivo con formato (solo string o number calzan)
             WHEN p.clave ~ '^(8|9|[12][0-9]|3[0-7])$' AND p.texto ~ '^[0-9]{1,10}(\.[0-9]{1,8})?$' THEN NULL
             WHEN p.clave !~ '^(8|9|[12][0-9]|3[0-7])$' THEN 1
             WHEN p.tipo NOT IN ('string', 'number') THEN 2
             WHEN p.texto ~ '^-[0-9]+(\.[0-9]+)?$' AND p.texto !~ '^-0+(\.0+)?$' THEN 3
             WHEN p.texto !~ '^-?[0-9]{1,10}(\.[0-9]{1,8})?$' THEN 4
           END AS regla
      FROM entrada e
     CROSS JOIN LATERAL (SELECT j.key AS clave, jsonb_typeof(j.value) AS tipo, btrim(j.value #>> '{}') AS texto, j.orden
                           FROM jsonb_each(e.montos) WITH ORDINALITY AS j(key, value, orden)) p
     WHERE e.es_objeto
  ),
  primer_par AS (
    SELECT DISTINCT ON (pa.posicion) pa.posicion, pa.clave, pa.regla
      FROM pares pa
     WHERE pa.regla IS NOT NULL
     ORDER BY pa.posicion, pa.orden
  ),
  error_montos AS MATERIALIZED (
    SELECT e.posicion,
           CASE WHEN NOT e.es_objeto THEN 'MONTO_INVALIDO'
                WHEN pp.regla = 3 THEN 'MONTO_NEGATIVO'
                WHEN pp.regla IS NOT NULL THEN 'MONTO_INVALIDO' END AS codigo,
           CASE WHEN e.es_objeto AND pp.regla IN (2, 3, 4) THEN pp.clave::smallint END AS columna,
           CASE WHEN NOT e.es_objeto THEN 'montos'
                WHEN pp.regla = 1 THEN left(pp.clave, 10)
                WHEN pp.regla IN (2, 4) THEN pp.clave END AS detalle,
           pp.regla
      FROM entrada e
      LEFT JOIN primer_par pp ON pp.posicion = e.posicion
  ),
  -- Los montos presentes de las filas que pasan la etapa MONTOS (un monto ausente vale 0)
  montos AS MATERIALIZED (
    SELECT pa.posicion, pa.clave::int AS columna, pa.texto::numeric AS monto
      FROM pares pa
      JOIN error_montos em ON em.posicion = pa.posicion AND em.codigo IS NULL
  ),
  totales AS MATERIALIZED (
    SELECT m.posicion, nullif(sum(m.monto) FILTER (WHERE m.columna <= 19), 0) AS total
      FROM montos m
     GROUP BY m.posicion
  ),
  partes AS MATERIALIZED (
    SELECT m.posicion, m.columna, m.monto, t.total,
           CASE WHEN m.columna <= 19 THEN div(m.monto * 100000000, t.total) END AS unidades,
           CASE WHEN m.columna <= 19 THEN mod(m.monto * 100000000, t.total) END AS resto
      FROM montos m
      JOIN totales t ON t.posicion = m.posicion
     WHERE t.total IS NOT NULL
  ),
  -- Mayor resto: una columna ausente tiene resto 0 y nunca recibe una unidad
  -- (las columnas con resto mayor que 0 siempre son más que las unidades que faltan)
  puestos AS (
    SELECT p.*,
           100000000 - sum(p.unidades) OVER (PARTITION BY p.posicion) AS faltan,
           row_number() OVER (PARTITION BY p.posicion ORDER BY p.resto DESC NULLS LAST, p.columna) AS puesto
      FROM partes p
  ),
  -- Los factores calculados de cada fila, una vez
  factores AS MATERIALIZED (
    SELECT p.posicion,
           count(*) AS presentes,
           jsonb_object_agg(
             p.columna::text,
             (CASE WHEN p.columna <= 19
                   THEN (p.unidades + CASE WHEN p.puesto <= p.faltan THEN 1 ELSE 0 END) / 100000000.0
                   ELSE round(p.monto / p.total, 8) END)::numeric(18,8)::text) AS calculados,
           min(p.columna) FILTER (WHERE round(p.monto / p.total, 8) > 1) AS fuera_de_rango
      FROM puestos p
     GROUP BY p.posicion
  ),
  calculo AS (
    SELECT em.posicion,
           f.posicion IS NULL AS en_cero,
           f.fuera_de_rango
      FROM error_montos em
      LEFT JOIN factores f ON f.posicion = em.posicion
     WHERE em.codigo IS NULL
  ),
  errores AS (
    SELECT em.posicion,
           CASE WHEN em.codigo IS NOT NULL THEN 'MONTOS'
                WHEN ca.en_cero OR ca.fuera_de_rango IS NOT NULL THEN 'CALCULO' END AS etapa,
           coalesce(em.codigo,
                    CASE WHEN ca.en_cero THEN 'MONTOS_EN_CERO'
                         WHEN ca.fuera_de_rango IS NOT NULL THEN 'FACTOR_FUERA_DE_RANGO' END) AS codigo,
           CASE WHEN em.codigo IS NOT NULL THEN em.columna
                WHEN NOT ca.en_cero THEN ca.fuera_de_rango::smallint END AS columna,
           CASE WHEN em.codigo IS NOT NULL THEN em.detalle
                WHEN NOT ca.en_cero THEN ca.fuera_de_rango::text END AS detalle,
           em.regla
      FROM error_montos em
      LEFT JOIN calculo ca ON ca.posicion = em.posicion
  )
  SELECT er.posicion, er.etapa, er.codigo, er.columna, er.detalle,
         CASE
           WHEN er.codigo = 'MONTO_INVALIDO' AND er.regla IS NULL
             THEN format('%s:%s: se espera un objeto {"columna": "monto"}', er.codigo, er.detalle)
           WHEN er.regla = 1 THEN format('%s:%s: la columna no existe (8 a 37)', er.codigo, er.detalle)
           WHEN er.regla = 2 THEN format('%s:%s: el monto debe ser un número', er.codigo, er.detalle)
           WHEN er.regla = 3 THEN format('%s: los montos no pueden ser negativos (columna %s)', er.codigo, er.columna)
           WHEN er.regla = 4 THEN format('%s:%s: hasta 10 dígitos enteros y 8 decimales, sin signo', er.codigo, er.detalle)
           WHEN er.codigo = 'MONTOS_EN_CERO'
             THEN format('%s: los montos de las columnas 8 a 19 suman cero; no se pueden calcular los factores', er.codigo)
           WHEN er.codigo = 'FACTOR_FUERA_DE_RANGO'
             THEN format('%s:%s: el monto supera la suma de las columnas 8 a 19 (factor mayor que 1)', er.codigo, er.detalle)
         END,
         -- las 30 columnas: si faltan (montos ausentes), van en 0
         CASE WHEN f.presentes = 30 THEN f.calculados
              WHEN f.posicion IS NOT NULL THEN '{"8": "0.00000000", "9": "0.00000000", "10": "0.00000000", "11": "0.00000000", "12": "0.00000000", "13": "0.00000000", "14": "0.00000000", "15": "0.00000000", "16": "0.00000000", "17": "0.00000000", "18": "0.00000000", "19": "0.00000000", "20": "0.00000000", "21": "0.00000000", "22": "0.00000000", "23": "0.00000000", "24": "0.00000000", "25": "0.00000000", "26": "0.00000000", "27": "0.00000000", "28": "0.00000000", "29": "0.00000000", "30": "0.00000000", "31": "0.00000000", "32": "0.00000000", "33": "0.00000000", "34": "0.00000000", "35": "0.00000000", "36": "0.00000000", "37": "0.00000000"}'::jsonb || f.calculados END
    FROM errores er
    LEFT JOIN factores f ON f.posicion = er.posicion
   ORDER BY er.posicion
$$;

-- ---------------------------------------------------------------------
-- Envolturas de una fila: misma firma y mismo comportamiento que hoy.
-- error_montos: solo la etapa MONTOS (validar_montos, HU-06).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.error_montos(
  p_montos jsonb,
  OUT o_codigo text,
  OUT o_columna smallint,
  OUT o_detalle text,
  OUT o_mensaje text)
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  SELECT CASE WHEN l.etapa = 'MONTOS' THEN l.codigo END,
         CASE WHEN l.etapa = 'MONTOS' THEN l.columna END,
         CASE WHEN l.etapa = 'MONTOS' THEN l.detalle END,
         CASE WHEN l.etapa = 'MONTOS' THEN l.mensaje END
    FROM privado.calculo_montos_lote(ARRAY[p_montos]) l
$$;

-- error_calculo_montos: el primer error de las dos etapas (calcular_factores, HU-06)
CREATE OR REPLACE FUNCTION privado.error_calculo_montos(
  p_montos jsonb,
  OUT o_codigo text,
  OUT o_columna smallint,
  OUT o_detalle text,
  OUT o_mensaje text)
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  SELECT l.codigo, l.columna, l.detalle, l.mensaje
    FROM privado.calculo_montos_lote(ARRAY[p_montos]) l
$$;

-- factores_de_montos: los 30 factores de montos que ya pasaron
-- error_calculo_montos; NULL si la suma de 8 a 19 es 0.
CREATE OR REPLACE FUNCTION privado.factores_de_montos(p_montos jsonb)
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  SELECT l.factores FROM privado.calculo_montos_lote(ARRAY[p_montos]) l
$$;

-- ---------------------------------------------------------------------
-- Errores y factores de una carga de montos, calculados una sola vez.
-- Una fila por error (orden 1 a 6 cabecera, 7 montos, 8 llave) y una fila
-- con los factores de cada fila cuyos montos no tienen error. Un monto
-- ausente vale 0, y una fila sin «montos» se lee como {} (Z-6), como hoy.
-- Quien la llama ya pasó privado.verificar_filas_carga.
-- ---------------------------------------------------------------------
CREATE FUNCTION privado.revisar_carga_montos(p_filas jsonb)
RETURNS TABLE (fila integer, orden integer, columna text, codigo text, detalle text, mensaje text, factores jsonb)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
  WITH m AS MATERIALIZED (
    SELECT x.fila::int AS fila, coalesce(x.montos, '{}'::jsonb) AS montos, x.posicion::int AS posicion
      FROM ROWS FROM (jsonb_to_recordset(p_filas) AS (fila text, montos jsonb)) WITH ORDINALITY AS x(fila, montos, posicion)
  ),
  l AS MATERIALIZED (
    SELECT * FROM privado.calculo_montos_lote((SELECT array_agg(m.montos ORDER BY m.posicion) FROM m))
  )
  SELECT c.fila, c.orden, c.columna, c.codigo, c.detalle, c.mensaje, NULL::jsonb
    FROM privado.errores_cabecera_carga(p_filas, true) c
  UNION ALL
  SELECT m.fila, 7,
         CASE WHEN l.columna IS NOT NULL THEN 'M' || l.columna
              WHEN l.codigo = 'MONTOS_EN_CERO' THEN 'M8-M19'
              ELSE 'MONTOS' END,
         l.codigo, l.detalle, l.mensaje, NULL::jsonb
    FROM m JOIN l ON l.posicion = m.posicion
   WHERE l.codigo IS NOT NULL
  UNION ALL
  SELECT m.fila, NULL, NULL, NULL, NULL, NULL, l.factores
    FROM m JOIN l ON l.posicion = m.posicion
   WHERE l.codigo IS NULL
$$;

-- ---------------------------------------------------------------------
-- C-5 · Vista previa de la carga de montos. Misma firma y misma respuesta:
-- {errores: [{fila, columna, codigo, detalle, mensaje}],
--  factores: [{fila, f: [30 textos, F8 a F37]}]}; solo las filas sin ningún
-- error traen factores. Orden de los errores de una fila: cabecera (1 a 6),
-- montos (7) y llave (8). Sin la defensa de error_factores (adenda 4 de D31).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.previsualizar_carga_montos(p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_resultado jsonb;
BEGIN
  PERFORM privado.verificar_filas_carga(p_filas);

  WITH r AS MATERIALIZED (
    SELECT * FROM privado.revisar_carga_montos(p_filas)
  ),
  errores AS (
    SELECT * FROM r WHERE r.codigo IS NOT NULL
  )
  SELECT jsonb_build_object(
           'errores', coalesce((SELECT jsonb_agg(jsonb_build_object(
                                         'fila', er.fila, 'columna', er.columna, 'codigo', er.codigo,
                                         'detalle', er.detalle, 'mensaje', er.mensaje)
                                       ORDER BY er.fila, er.orden)
                                  FROM errores er), '[]'::jsonb),
           'factores', coalesce((SELECT jsonb_agg(jsonb_build_object(
                                          'fila', fx.fila,
                                          'f', (SELECT jsonb_agg(fx.factores ->> g.n::text ORDER BY g.n)
                                                  FROM generate_series(8, 37) AS g(n)))
                                        ORDER BY fx.fila)
                                   FROM r fx
                                  WHERE fx.factores IS NOT NULL
                                    AND NOT EXISTS (SELECT 1 FROM errores er WHERE er.fila = fx.fila)), '[]'::jsonb))
    INTO v_resultado;
  RETURN v_resultado;
END $$;

-- ---------------------------------------------------------------------
-- Punto 2 · Las filas ya validadas de una carga, en la temporal carga_filas
-- de esta transacción (el INSERT que estaba al comienzo de
-- grabar_filas_carga). Con MONTO no se leen los «factores» del cliente:
-- grabar_carga_montos pone los que calcula la base.
-- ---------------------------------------------------------------------
CREATE FUNCTION privado.cargar_filas_carga(p_tipo text, p_filas jsonb)
RETURNS void
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF p_tipo IS NULL OR p_tipo NOT IN ('FACTOR', 'MONTO') THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:tipo: el tipo de carga es FACTOR o MONTO' USING ERRCODE = '22023';
  END IF;
  CREATE TEMP TABLE IF NOT EXISTS carga_filas (
    fila integer, ejercicio smallint, mercado char(2), instrumento text, fecha_pago date, secuencia integer,
    descripcion text, factores jsonb, montos jsonb, id_propia bigint, id_oficial bigint, nueva boolean NOT NULL DEFAULT false
  ) ON COMMIT DROP;
  TRUNCATE carga_filas;
  INSERT INTO carga_filas (fila, ejercicio, mercado, instrumento, fecha_pago, secuencia, descripcion, factores, montos)
  SELECT x.fila::int, btrim(x.ejercicio)::smallint, btrim(x.mercado), upper(btrim(x.nemo)),
         make_date(substr(btrim(x.fec_pago), 7, 4)::int, substr(btrim(x.fec_pago), 4, 2)::int, substr(btrim(x.fec_pago), 1, 2)::int),
         btrim(x.sec_eve)::int, btrim(x.descripcion),
         CASE WHEN p_tipo = 'FACTOR' THEN coalesce(x.factores, '{}'::jsonb) END,
         CASE WHEN p_tipo = 'MONTO' THEN coalesce(x.montos, '{}'::jsonb) END
    FROM jsonb_to_recordset(p_filas) AS x(fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                          sec_eve text, descripcion text, factores jsonb, montos jsonb);
END $$;

-- ---------------------------------------------------------------------
-- C-6 · Grabación de una carga ya validada, por conjuntos y en la
-- transacción de quien llama. Lee las filas de carga_filas (llenada con
-- privado.cargar_filas_carga y, con MONTO, con sus factores). El resto es
-- igual que hoy: llave propia, llave oficial y ajuste, INSERT de las nuevas,
-- UPDATE solo de lo que cambia. La corredora sale de la sesión.
-- ---------------------------------------------------------------------
DROP FUNCTION privado.grabar_filas_carga(text, text, text, jsonb);

CREATE FUNCTION privado.grabar_filas_carga(p_tipo text, p_nombre_archivo text, p_ruta text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_corredor integer := mi_corredor();
  v_carga    bigint;
  v_nuevas   integer;
  v_ajustes  integer;
  v_actualizadas integer;
BEGIN
  IF v_corredor IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede cargar calificaciones' USING ERRCODE = '42501';
  END IF;
  IF p_tipo IS NULL OR p_tipo NOT IN ('FACTOR', 'MONTO') THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:tipo: el tipo de carga es FACTOR o MONTO' USING ERRCODE = '22023';
  END IF;

  INSERT INTO cargas_masivas (tipo, nombre_archivo, ruta_storage, filas_total, filas_error, estado, usuario_id, corredor_id)
  VALUES (p_tipo, p_nombre_archivo, p_ruta, (SELECT count(*) FROM carga_filas), 0, 'GRABADA', auth.uid(), v_corredor)
  RETURNING id INTO v_carga;

  -- Llave de negocio: primero una calificación de la corredora (propia o su ajuste), luego la oficial
  UPDATE carga_filas t SET id_propia = c.id
    FROM calificaciones c
   WHERE c.corredor_id = v_corredor AND c.ejercicio = t.ejercicio AND c.mercado = t.mercado
     AND c.instrumento = t.instrumento AND c.fecha_pago = t.fecha_pago AND c.secuencia_evento = t.secuencia;
  UPDATE carga_filas t SET id_oficial = c.id
    FROM calificaciones c
   WHERE t.id_propia IS NULL AND c.corredor_id IS NULL AND c.ejercicio = t.ejercicio AND c.mercado = t.mercado
     AND c.instrumento = t.instrumento AND c.fecha_pago = t.fecha_pago AND c.secuencia_evento = t.secuencia;

  -- RF-08 · la llave de una oficial sin ajuste: se crea el ajuste (Z-3 de D27) y se actualiza como propio
  UPDATE carga_filas t SET id_propia = a.ajuste_id, nueva = true
    FROM privado.crear_ajustes((SELECT array_agg(id_oficial) FROM carga_filas WHERE id_oficial IS NOT NULL)) a
   WHERE t.id_oficial = a.oficial_id;
  GET DIAGNOSTICS v_ajustes = ROW_COUNT;

  -- Filas nuevas: INSERT por conjunto, origen ARCHIVO
  WITH insertadas AS (
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, carga_id, creado_por)
    SELECT t.ejercicio, t.mercado, t.instrumento, t.fecha_pago, t.secuencia, v_corredor,
           t.descripcion, false, 0, 'ARCHIVO', v_carga, auth.uid()
      FROM carga_filas t
     WHERE t.id_propia IS NULL
    RETURNING id, ejercicio, mercado, instrumento, fecha_pago, secuencia_evento)
  UPDATE carga_filas t SET id_propia = i.id, nueva = true
    FROM insertadas i
   WHERE t.id_propia IS NULL AND i.ejercicio = t.ejercicio AND i.mercado = t.mercado AND i.instrumento = t.instrumento
     AND i.fecha_pago = t.fecha_pago AND i.secuencia_evento = t.secuencia;
  GET DIAGNOSTICS v_nuevas = ROW_COUNT;

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT t.id_propia, s.numero,
         CASE WHEN p_tipo = 'MONTO' THEN coalesce(nullif(btrim(t.montos ->> s.numero::text), '')::numeric, 0)::numeric(18,8) END,
         coalesce(nullif(btrim(t.factores ->> s.numero::text), '')::numeric, 0)::numeric(18,8)
    FROM carga_filas t
   CROSS JOIN columnas_sii s
   WHERE t.nueva AND t.id_oficial IS NULL;

  -- Filas que ya existían (y los ajustes recién creados): cabecera, montos y factores que cambian
  UPDATE calificaciones c
     SET descripcion = t.descripcion, origen = 'ARCHIVO', carga_id = v_carga
    FROM carga_filas t
   WHERE c.id = t.id_propia AND (t.id_oficial IS NOT NULL OR NOT t.nueva);
  UPDATE factores f
     SET monto = n.monto, factor = n.factor
    FROM (SELECT t.id_propia AS id, s.numero AS columna,
                 CASE WHEN p_tipo = 'MONTO' THEN coalesce(nullif(btrim(t.montos ->> s.numero::text), '')::numeric, 0)::numeric(18,8) END AS monto,
                 coalesce(nullif(btrim(t.factores ->> s.numero::text), '')::numeric, 0)::numeric(18,8) AS factor
            FROM carga_filas t CROSS JOIN columnas_sii s
           WHERE t.id_oficial IS NOT NULL OR NOT t.nueva) n
   WHERE f.calificacion_id = n.id AND f.columna = n.columna
     AND (f.monto IS DISTINCT FROM n.monto OR f.factor IS DISTINCT FROM n.factor);

  SELECT count(*) FILTER (WHERE NOT nueva) INTO v_actualizadas FROM carga_filas;
  RETURN jsonb_build_object('carga_id', v_carga, 'insertadas', v_nuevas + v_ajustes, 'actualizadas', v_actualizadas);
END $$;

-- ---------------------------------------------------------------------
-- grabar_carga_factores (HU-11): misma firma, mismos códigos y el mismo
-- comportamiento; las filas pasan por carga_filas.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.grabar_carga_factores(p_nombre_archivo text, p_ruta text, p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_nombre  text;
  v_errores jsonb;
BEGIN
  v_nombre := privado.verificar_archivo_carga(p_nombre_archivo, p_ruta);
  -- Se vuelve a validar todo: con un error, nada se graba
  v_errores := validar_carga_factores(p_filas);
  IF jsonb_array_length(v_errores) > 0 THEN
    RAISE EXCEPTION 'CARGA_CON_ERRORES:%: la carga tiene errores; corrígelos y vuelve a intentarlo', jsonb_array_length(v_errores)
      USING ERRCODE = '22023';
  END IF;
  -- Con FACTOR se ignora cualquier «montos» y el monto queda en NULL, como hoy
  PERFORM privado.cargar_filas_carga('FACTOR', p_filas);
  RETURN privado.grabar_filas_carga('FACTOR', v_nombre, p_ruta);
END $$;

-- ---------------------------------------------------------------------
-- C-6 · Grabado de la carga de montos. Vuelve a validar todo y a calcular
-- los factores en la misma transacción, una sola vez; nunca usa factores del
-- cliente. Con un error responde CARGA_CON_ERRORES y no graba nada.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.grabar_carga_montos(p_nombre_archivo text, p_ruta text, p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_nombre  text;
  v_errores integer;
BEGIN
  v_nombre := privado.verificar_archivo_carga(p_nombre_archivo, p_ruta);
  PERFORM privado.verificar_filas_carga(p_filas);

  -- Los errores y los factores de la base, una sola vez
  CREATE TEMP TABLE IF NOT EXISTS carga_revision (fila integer, codigo text, factores jsonb) ON COMMIT DROP;
  TRUNCATE carga_revision;
  INSERT INTO carga_revision (fila, codigo, factores)
  SELECT r.fila, r.codigo, r.factores FROM privado.revisar_carga_montos(p_filas) r;

  SELECT count(*) INTO v_errores FROM carga_revision WHERE codigo IS NOT NULL;
  IF v_errores > 0 THEN
    RAISE EXCEPTION 'CARGA_CON_ERRORES:%: la carga tiene errores; corrígelos y vuelve a intentarlo', v_errores
      USING ERRCODE = '22023';
  END IF;

  -- Cada fila con los factores que acaba de calcular la base
  PERFORM privado.cargar_filas_carga('MONTO', p_filas);
  UPDATE carga_filas t SET factores = r.factores
    FROM carga_revision r
   WHERE r.fila = t.fila AND r.factores IS NOT NULL;

  RETURN privado.grabar_filas_carga('MONTO', v_nombre, p_ruta);
END $$;

-- ---------------------------------------------------------------------
-- C-7 · Permisos: nada para PUBLIC ni anon; EXECUTE para authenticated en
-- las funciones nuevas o redefinidas (mismo patrón que la HU-11 y la HU-13).
-- ---------------------------------------------------------------------
REVOKE ALL ON FUNCTION
  privado.calculo_montos_lote(jsonb[]),
  privado.error_montos(jsonb),
  privado.error_calculo_montos(jsonb),
  privado.factores_de_montos(jsonb),
  privado.revisar_carga_montos(jsonb),
  privado.cargar_filas_carga(text, jsonb),
  privado.grabar_filas_carga(text, text, text),
  public.previsualizar_carga_montos(jsonb),
  public.grabar_carga_factores(text, text, jsonb),
  public.grabar_carga_montos(text, text, jsonb)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION
  privado.calculo_montos_lote(jsonb[]),
  privado.error_montos(jsonb),
  privado.error_calculo_montos(jsonb),
  privado.factores_de_montos(jsonb),
  privado.revisar_carga_montos(jsonb),
  privado.cargar_filas_carga(text, jsonb),
  privado.grabar_filas_carga(text, text, text),
  public.previsualizar_carga_montos(jsonb),
  public.grabar_carga_factores(text, text, jsonb),
  public.grabar_carga_montos(text, text, jsonb)
TO authenticated;

-- ===== 20261206130000_suma_bitacora_por_conjunto.sql =====
-- =====================================================================
-- HU-13 · Z-8 · Suma F8–F16 y bitácora de INSERT por conjunto (NUAM-33)
-- Adenda 6 de D31: S1 y B1 aprobadas con condiciones; F2 rechazada.
--
-- Hoy, al confirmar un grabado de 10.000 calificaciones, se disparan 90.000
-- veces ct_validar_suma_factores (una por factor de F8 a F16, que recalcula la
-- suma de toda la calificación) y 10.000 veces ct_bitacora_insert (un INSERT
-- de una fila en bitácora cada vez). Los triggers siguen siendo los mismos:
-- de restricción, diferidos y por fila. Solo cambia el cuerpo de las dos
-- funciones, y unos triggers por sentencia (INVOKER) anotan en colas
-- temporales qué cambió. El primer disparo del COMMIT hace el trabajo de
-- todas las calificaciones de la cola en una sola sentencia; los demás
-- comprueban que la suya ya está hecha y salen.
--
-- Colas (tablas temporales: solo existen en esta sesión y se borran en el
-- COMMIT o en el ROLLBACK de la transacción o del SAVEPOINT que las creó):
--   pg_temp.suma_factores_cola       calificaciones con cambios en F8–F16 que
--                                    falta revisar, en el orden de sus disparos;
--   pg_temp.suma_factores_en_curso   una fila nula por cada sentencia sobre
--                                    factores que está corriendo, y las
--                                    calificaciones revisadas mientras corría;
--   pg_temp.bitacora_insert_cola     calificaciones insertadas, con la
--                                    corredora y el origen con que se
--                                    insertaron, en el orden de sus disparos.
-- Las crea el trigger por sentencia con el rol que escribe y se dan a PUBLIC:
-- en una misma transacción el rol puede cambiar (SET ROLE), y ninguna otra
-- sesión puede abrir las tablas temporales de esta.
--
-- S1 · tg_validar_suma_factores, por cada disparo de su calificación K:
--   · Si hay una sentencia sobre factores en curso, el disparo es inmediato
--     (SET CONSTRAINTS … IMMEDIATE): corre al terminar la sentencia y antes del
--     trigger por sentencia que encola, así que no puede confiar en la cola.
--     Revisa K sola, como siempre, y anota que la revisó.
--   · Si no, toda sentencia ya terminó y encoló sus calificaciones. Si K no
--     está en la cola, ya se revisó después de su último cambio: sale. Si
--     está, revisa de una vez todas las de la cola y la vacía.
--   · Ante varias inválidas informa la del primer disparo pendiente, como hoy:
--     la cola guarda el orden de los disparos. Mismo SQLSTATE (23514) y mismo
--     mensaje.
-- B1 · tg_bitacora_insert, por cada disparo de su calificación:
--   · Si su entrada INSERT ya existe, sale.
--   · Si no, escribe en un solo INSERT las entradas de la cola que todavía no
--     existen, en el orden de sus disparos, y vacía la cola. Si su propia
--     entrada sigue faltando (disparo inmediato, antes de encolar), la escribe
--     sola, como siempre.
--   · Cada entrada es la de hoy: el usuario (auth.uid()), la corredora y el
--     origen con que se insertó la fila, la hora de la transacción y la foto
--     tomada al disparar (en el COMMIT). Una calificación insertada y borrada
--     antes del COMMIT deja la entrada INSERT con la foto nula, igual que hoy
--     (prueba B1-0).
--
-- No se crea ningún SECURITY DEFINER nuevo: las dos funciones de los triggers
-- de restricción ya lo eran; las tres nuevas son INVOKER. No cambian la RLS,
-- las políticas, las llaves foráneas ni los índices.
-- Equivalencia: supabase/pruebas/equivalencia_z8.sql (0 diferencias).
-- =====================================================================

-- ---------- S1 · Al empezar una sentencia sobre factores --------------
CREATE OR REPLACE FUNCTION public.tg_suma_factores_inicio() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
BEGIN
  IF to_regclass('pg_temp.suma_factores_cola') IS NULL THEN
    CREATE TEMP TABLE suma_factores_cola (
      orden                 bigint  GENERATED ALWAYS AS IDENTITY,
      calificacion_id       bigint  NOT NULL,
      revisada_en_sentencia boolean NOT NULL
    ) ON COMMIT DROP;
    CREATE INDEX ON pg_temp.suma_factores_cola (calificacion_id);
    GRANT SELECT, INSERT, DELETE ON pg_temp.suma_factores_cola TO PUBLIC;
  END IF;
  IF to_regclass('pg_temp.suma_factores_en_curso') IS NULL THEN
    CREATE TEMP TABLE suma_factores_en_curso (calificacion_id bigint) ON COMMIT DROP;
    GRANT SELECT, INSERT, DELETE ON pg_temp.suma_factores_en_curso TO PUBLIC;
  END IF;
  INSERT INTO pg_temp.suma_factores_en_curso (calificacion_id) VALUES (NULL);   -- una sentencia más en curso
  RETURN NULL;
END $$;

-- ---------- S1 · Al terminar una sentencia sobre factores: encolar ----
-- Una fila por calificación con algún factor de F8 a F16 insertado o
-- actualizado (los mismos que disparan ct_validar_suma_factores), en el orden
-- de su primer factor en la sentencia. revisada_en_sentencia: ya la revisó un
-- disparo inmediato de esta sentencia; sigue pendiente (se vuelve a revisar),
-- pero no cuenta para decidir el orden de los errores.
CREATE OR REPLACE FUNCTION public.tg_suma_factores_encolar() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
BEGIN
  INSERT INTO pg_temp.suma_factores_cola (calificacion_id, revisada_en_sentencia)
  SELECT n.calificacion_id,
         EXISTS (SELECT 1 FROM pg_temp.suma_factores_en_curso e WHERE e.calificacion_id = n.calificacion_id)
    FROM (SELECT t.calificacion_id, min(t.posicion) AS primera
            FROM (SELECT x.calificacion_id, x.columna, row_number() OVER () AS posicion FROM nuevas x) t
           WHERE t.columna BETWEEN 8 AND 16
           GROUP BY t.calificacion_id) n
   ORDER BY n.primera;
  DELETE FROM pg_temp.suma_factores_en_curso WHERE calificacion_id IS NOT NULL;
  DELETE FROM pg_temp.suma_factores_en_curso                                    -- una sentencia menos en curso
   WHERE ctid = (SELECT e.ctid FROM pg_temp.suma_factores_en_curso e WHERE e.calificacion_id IS NULL LIMIT 1);
  RETURN NULL;
END $$;

-- ---------- S1 · El disparo diferido por fila (mismo trigger de hoy) --
CREATE OR REPLACE FUNCTION public.tg_validar_suma_factores() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_suma numeric;
  v_id   bigint;
BEGIN
  -- Sentencia en curso (disparo inmediato) o sin cola: esta calificación sola, como siempre
  IF to_regclass('pg_temp.suma_factores_cola') IS NULL
     OR to_regclass('pg_temp.suma_factores_en_curso') IS NULL
     OR EXISTS (SELECT 1 FROM pg_temp.suma_factores_en_curso e WHERE e.calificacion_id IS NULL) THEN
    SELECT coalesce(sum(f.factor), 0) INTO v_suma
      FROM public.factores f JOIN public.columnas_sii c ON c.numero = f.columna AND c.en_suma_validacion
     WHERE f.calificacion_id = NEW.calificacion_id;
    IF v_suma > 1 THEN
      RAISE EXCEPTION 'SUMA_FACTORES: la suma de los factores 8 al 16 es % y no puede superar 1',
        replace(v_suma::numeric(18,8)::text, '.', ',') USING ERRCODE = '23514';
    END IF;
    IF to_regclass('pg_temp.suma_factores_en_curso') IS NOT NULL THEN
      INSERT INTO pg_temp.suma_factores_en_curso (calificacion_id) VALUES (NEW.calificacion_id);
    END IF;
    RETURN NULL;
  END IF;

  -- Fuera de la cola: ya se revisó después de su último cambio
  IF NOT EXISTS (SELECT 1 FROM pg_temp.suma_factores_cola q WHERE q.calificacion_id = NEW.calificacion_id) THEN
    RETURN NULL;
  END IF;

  -- En la cola: se revisan todas las pendientes de una vez; la primera inválida
  -- en el orden de los disparos es la que se informa
  SELECT s.calificacion_id, s.suma INTO v_id, v_suma
    FROM (SELECT p.calificacion_id, p.primera, sum(f.factor) AS suma
            FROM (SELECT q.calificacion_id,
                         coalesce(min(q.orden) FILTER (WHERE NOT q.revisada_en_sentencia), min(q.orden)) AS primera
                    FROM pg_temp.suma_factores_cola q
                   GROUP BY q.calificacion_id) p
            JOIN public.factores f ON f.calificacion_id = p.calificacion_id
            JOIN public.columnas_sii c ON c.numero = f.columna AND c.en_suma_validacion
           GROUP BY p.calificacion_id, p.primera) s
   WHERE s.suma > 1
   ORDER BY s.primera
   LIMIT 1;
  DELETE FROM pg_temp.suma_factores_cola;
  IF v_id IS NOT NULL THEN
    RAISE EXCEPTION 'SUMA_FACTORES: la suma de los factores 8 al 16 es % y no puede superar 1',
      replace(v_suma::numeric(18,8)::text, '.', ',') USING ERRCODE = '23514';
  END IF;
  RETURN NULL;
END $$;

-- ---------- B1 · Al terminar un INSERT en calificaciones: encolar -----
CREATE OR REPLACE FUNCTION public.tg_bitacora_encolar() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
BEGIN
  IF to_regclass('pg_temp.bitacora_insert_cola') IS NULL THEN
    CREATE TEMP TABLE bitacora_insert_cola (
      orden           bigint  GENERATED ALWAYS AS IDENTITY,
      calificacion_id bigint  NOT NULL,
      corredor_id     integer,
      origen          public.origen_calif
    ) ON COMMIT DROP;
    GRANT SELECT, INSERT, DELETE ON pg_temp.bitacora_insert_cola TO PUBLIC;
  END IF;
  INSERT INTO pg_temp.bitacora_insert_cola (calificacion_id, corredor_id, origen)
  SELECT t.id, t.corredor_id, t.origen
    FROM (SELECT x.id, x.corredor_id, x.origen, row_number() OVER () AS posicion FROM nuevas x) t
   ORDER BY t.posicion;
  RETURN NULL;
END $$;

-- ---------- B1 · El disparo diferido por fila (mismo trigger de hoy) --
CREATE OR REPLACE FUNCTION public.tg_bitacora_insert() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.bitacora b WHERE b.calificacion_id = NEW.id AND b.accion = 'INSERT') THEN
    RETURN NULL;
  END IF;
  IF to_regclass('pg_temp.bitacora_insert_cola') IS NOT NULL THEN
    INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
    SELECT auth.uid(), q.corredor_id, 'INSERT', q.origen, q.calificacion_id, NULL, public.fn_foto_calificacion(q.calificacion_id)
      FROM pg_temp.bitacora_insert_cola q
     WHERE NOT EXISTS (SELECT 1 FROM public.bitacora b WHERE b.calificacion_id = q.calificacion_id AND b.accion = 'INSERT')
     ORDER BY q.orden;
    DELETE FROM pg_temp.bitacora_insert_cola;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.bitacora b WHERE b.calificacion_id = NEW.id AND b.accion = 'INSERT') THEN
    INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
    VALUES (auth.uid(), NEW.corredor_id, 'INSERT', NEW.origen, NEW.id, NULL, public.fn_foto_calificacion(NEW.id));
  END IF;
  RETURN NULL;
END $$;

-- ---------- Triggers por sentencia -----------------------------------
CREATE TRIGGER tr_factores_suma_inicio
  BEFORE INSERT OR UPDATE ON public.factores
  FOR EACH STATEMENT EXECUTE FUNCTION public.tg_suma_factores_inicio();
CREATE TRIGGER tr_factores_suma_cola_insert
  AFTER INSERT ON public.factores REFERENCING NEW TABLE AS nuevas
  FOR EACH STATEMENT EXECUTE FUNCTION public.tg_suma_factores_encolar();
CREATE TRIGGER tr_factores_suma_cola_update
  AFTER UPDATE ON public.factores REFERENCING NEW TABLE AS nuevas
  FOR EACH STATEMENT EXECUTE FUNCTION public.tg_suma_factores_encolar();
CREATE TRIGGER tr_calificaciones_bitacora_cola
  AFTER INSERT ON public.calificaciones REFERENCING NEW TABLE AS nuevas
  FOR EACH STATEMENT EXECUTE FUNCTION public.tg_bitacora_encolar();

-- Funciones de trigger: nadie las llama directamente (mismo patrón que tg_calificaciones_aviso)
REVOKE EXECUTE ON FUNCTION public.tg_suma_factores_inicio(), public.tg_suma_factores_encolar(),
                           public.tg_bitacora_encolar()
  FROM PUBLIC, anon, authenticated;

-- ===== 20261206140000_vista_previa_montos.sql =====
-- =====================================================================
-- HU-13 · Z-9, P1 a P5 (adenda 7 de D31)
--
--  · P1 · privado.calculo_montos_lote recorre cada objeto de montos una sola
--    vez: en la misma pasada saca el primer par con error, las columnas, los
--    montos y la suma de 8 a 19. Mismas reglas, mismo orden de detección y
--    mismos textos que la Z-7.
--  · P2 · El mayor resto se ordena por fila, solo con números (columna,
--    unidades y resto, a lo más 30 por fila), y el jsonb se arma después. Ya
--    no hay un orden de 300.000 filas que vaya a disco.
--  · P3 · public.previsualizar_carga_montos arma «f» con jsonb_build_array de
--    las 30 columnas. Misma respuesta.
--  · P4 · p_filas se lee una vez para los datos: revisar_carga_montos saca en
--    una pasada la cabecera y los montos de cada fila. verificar_filas_carga
--    revisa los elementos en una pasada (antes, dos). Esta lectura no se
--    puede juntar con la de los datos: debe rechazar un elemento que no es
--    objeto antes de que jsonb_to_recordset falle con otro mensaje.
--  · P5 · privado.errores_cabecera_lote: la cabecera por conjuntos sobre
--    arreglos ya leídos, con cada validador de formato llamado una vez por
--    valor distinto (ejercicio, mercado, instrumento y fecha de pago) y no
--    una vez por fila. errores_cabecera_carga queda como envoltura con su
--    firma de hoy, y validar_carga_factores (HU-11) no cambia.
--
-- Reglas que no cambian: la matriz RLS, la bitácora, los triggers, ningún
-- SECURITY DEFINER nuevo, ningún service_role, los mismos permisos.
-- =====================================================================

-- ---------------------------------------------------------------------
-- P1 y P2 · Reglas de montos por conjuntos, una pasada por objeto.
-- Misma firma, mismo contrato y mismos resultados que la Z-7.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.calculo_montos_lote(p_montos jsonb[])
RETURNS TABLE (posicion integer, etapa text, codigo text, columna smallint, detalle text, mensaje text, factores jsonb)
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  WITH filas AS MATERIALIZED (
    SELECT u.posicion::int AS posicion,
           coalesce(jsonb_typeof(u.montos) = 'object', false) AS es_objeto,
           r.regla, r.clave, r.columnas, r.montos, nullif(r.total, 0) AS total
      FROM unnest(p_montos) WITH ORDINALITY AS u(montos, posicion)
      LEFT JOIN LATERAL (
        -- Etapa MONTOS: cada par leído una sola vez; la primera regla que no cumple
        -- (en el orden de jsonb_each) y, de los pares sin error, columna y monto
        SELECT (array_agg(p.regla ORDER BY p.orden) FILTER (WHERE p.regla IS NOT NULL))[1] AS regla,
               (array_agg(p.clave ORDER BY p.orden) FILTER (WHERE p.regla IS NOT NULL))[1] AS clave,
               array_agg(p.columna) FILTER (WHERE p.regla IS NULL) AS columnas,
               array_agg(p.monto) FILTER (WHERE p.regla IS NULL) AS montos,
               sum(p.monto) FILTER (WHERE p.regla IS NULL AND p.columna <= 19) AS total
          FROM (SELECT q.orden, q.clave, q.regla,
                       CASE WHEN q.regla IS NULL THEN q.clave::int END AS columna,
                       CASE WHEN q.regla IS NULL THEN q.texto::numeric END AS monto
                  FROM (SELECT t.orden, t.clave, t.texto,
                               CASE
                                 -- atajo del caso común: columna válida y monto positivo con formato
                                 WHEN t.clave ~ '^(8|9|[12][0-9]|3[0-7])$' AND t.texto ~ '^[0-9]{1,10}(\.[0-9]{1,8})?$' THEN NULL
                                 WHEN t.clave !~ '^(8|9|[12][0-9]|3[0-7])$' THEN 1
                                 WHEN t.tipo NOT IN ('string', 'number') THEN 2
                                 WHEN t.texto ~ '^-[0-9]+(\.[0-9]+)?$' AND t.texto !~ '^-0+(\.0+)?$' THEN 3
                                 WHEN t.texto !~ '^-?[0-9]{1,10}(\.[0-9]{1,8})?$' THEN 4
                               END AS regla
                          FROM (SELECT j.orden, j.key AS clave, jsonb_typeof(j.value) AS tipo, btrim(j.value #>> '{}') AS texto
                                  -- jsonb_each solo sobre objetos: con NULL no devuelve pares
                                  FROM jsonb_each(CASE WHEN jsonb_typeof(u.montos) = 'object' THEN u.montos END)
                                       WITH ORDINALITY AS j(key, value, orden)
                                OFFSET 0) t   -- OFFSET 0: texto y tipo se calculan una vez por par
                        OFFSET 0) q) p        -- y la regla, una vez por par
      ) r ON true
  ),
  error_montos AS (
    SELECT f.posicion,
           CASE WHEN NOT f.es_objeto THEN 'MONTO_INVALIDO'
                WHEN f.regla = 3 THEN 'MONTO_NEGATIVO'
                WHEN f.regla IS NOT NULL THEN 'MONTO_INVALIDO' END AS codigo,
           CASE WHEN f.es_objeto AND f.regla IN (2, 3, 4) THEN f.clave::smallint END AS columna,
           CASE WHEN NOT f.es_objeto THEN 'montos'
                WHEN f.regla = 1 THEN left(f.clave, 10)
                WHEN f.regla IN (2, 4) THEN f.clave END AS detalle,
           f.regla, f.columnas, f.montos, f.total
      FROM filas f
  ),
  -- Los factores de cada fila que pasa la etapa MONTOS y cuya suma de 8 a 19
  -- no es 0. El mayor resto se ordena dentro de la fila y solo con números
  -- (una columna ausente tiene resto 0 y nunca recibe una unidad).
  factores AS MATERIALIZED (
    SELECT em.posicion, k.presentes, k.calculados, k.fuera_de_rango
      FROM error_montos em
     CROSS JOIN LATERAL (
       SELECT count(*) AS presentes,
              jsonb_object_agg(
                z.columna::text,
                (CASE WHEN z.columna <= 19
                      THEN (z.unidades + CASE WHEN z.puesto <= z.faltan THEN 1 ELSE 0 END) / 100000000.0
                      ELSE round(z.monto / em.total, 8) END)::numeric(18,8)::text) AS calculados,
              min(z.columna) FILTER (WHERE round(z.monto / em.total, 8) > 1) AS fuera_de_rango
         FROM (SELECT y.*,
                      100000000 - sum(y.unidades) OVER () AS faltan,
                      row_number() OVER (ORDER BY y.resto DESC NULLS LAST, y.columna) AS puesto
                 FROM (SELECT c.columna, c.monto,
                              CASE WHEN c.columna <= 19 THEN div(c.monto * 100000000, em.total) END AS unidades,
                              CASE WHEN c.columna <= 19 THEN mod(c.monto * 100000000, em.total) END AS resto
                         FROM unnest(em.columnas, em.montos) AS c(columna, monto)
                       OFFSET 0) y) z
     ) k
     WHERE em.codigo IS NULL AND em.total IS NOT NULL
  ),
  errores AS (
    SELECT em.posicion,
           CASE WHEN em.codigo IS NOT NULL THEN 'MONTOS'
                WHEN f.posicion IS NULL OR f.fuera_de_rango IS NOT NULL THEN 'CALCULO' END AS etapa,
           coalesce(em.codigo,
                    CASE WHEN f.posicion IS NULL THEN 'MONTOS_EN_CERO'
                         WHEN f.fuera_de_rango IS NOT NULL THEN 'FACTOR_FUERA_DE_RANGO' END) AS codigo,
           CASE WHEN em.codigo IS NOT NULL THEN em.columna
                WHEN f.posicion IS NOT NULL THEN f.fuera_de_rango::smallint END AS columna,
           CASE WHEN em.codigo IS NOT NULL THEN em.detalle
                WHEN f.posicion IS NOT NULL THEN f.fuera_de_rango::text END AS detalle,
           em.regla,
           f.posicion AS con_factores, f.presentes, f.calculados
      FROM error_montos em
      LEFT JOIN factores f ON f.posicion = em.posicion
  )
  SELECT er.posicion, er.etapa, er.codigo, er.columna, er.detalle,
         CASE
           WHEN er.codigo = 'MONTO_INVALIDO' AND er.regla IS NULL
             THEN format('%s:%s: se espera un objeto {"columna": "monto"}', er.codigo, er.detalle)
           WHEN er.regla = 1 THEN format('%s:%s: la columna no existe (8 a 37)', er.codigo, er.detalle)
           WHEN er.regla = 2 THEN format('%s:%s: el monto debe ser un número', er.codigo, er.detalle)
           WHEN er.regla = 3 THEN format('%s: los montos no pueden ser negativos (columna %s)', er.codigo, er.columna)
           WHEN er.regla = 4 THEN format('%s:%s: hasta 10 dígitos enteros y 8 decimales, sin signo', er.codigo, er.detalle)
           WHEN er.codigo = 'MONTOS_EN_CERO'
             THEN format('%s: los montos de las columnas 8 a 19 suman cero; no se pueden calcular los factores', er.codigo)
           WHEN er.codigo = 'FACTOR_FUERA_DE_RANGO'
             THEN format('%s:%s: el monto supera la suma de las columnas 8 a 19 (factor mayor que 1)', er.codigo, er.detalle)
         END,
         -- las 30 columnas: si faltan (montos ausentes), van en 0
         CASE WHEN er.presentes = 30 THEN er.calculados
              WHEN er.con_factores IS NOT NULL THEN '{"8": "0.00000000", "9": "0.00000000", "10": "0.00000000", "11": "0.00000000", "12": "0.00000000", "13": "0.00000000", "14": "0.00000000", "15": "0.00000000", "16": "0.00000000", "17": "0.00000000", "18": "0.00000000", "19": "0.00000000", "20": "0.00000000", "21": "0.00000000", "22": "0.00000000", "23": "0.00000000", "24": "0.00000000", "25": "0.00000000", "26": "0.00000000", "27": "0.00000000", "28": "0.00000000", "29": "0.00000000", "30": "0.00000000", "31": "0.00000000", "32": "0.00000000", "33": "0.00000000", "34": "0.00000000", "35": "0.00000000", "36": "0.00000000", "37": "0.00000000"}'::jsonb || er.calculados END
    FROM errores er
   ORDER BY er.posicion
$$;

-- ---------------------------------------------------------------------
-- P4 · Los elementos de p_filas se revisan en una pasada. Mismo orden de
-- comprobaciones, mismos códigos y textos.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.verificar_filas_carga(p_filas jsonb)
RETURNS void
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
  v_malas     boolean;
  v_distintas bigint;
BEGIN
  IF mi_corredor() IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede cargar calificaciones' USING ERRCODE = '42501';
  END IF;
  IF p_filas IS NULL OR jsonb_typeof(p_filas) <> 'array' OR jsonb_array_length(p_filas) = 0 THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:filas: se espera un arreglo con al menos una fila' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(p_filas) > 10000 THEN
    RAISE EXCEPTION 'CARGA_DEMASIADO_GRANDE: la carga admite hasta 10.000 filas' USING ERRCODE = '22023';
  END IF;
  SELECT bool_or(jsonb_typeof(e) <> 'object' OR coalesce(e ->> 'fila', '') !~ '^[1-9][0-9]{0,5}$'),
         count(DISTINCT e ->> 'fila')
    INTO v_malas, v_distintas
    FROM jsonb_array_elements(p_filas) e;
  IF v_malas OR v_distintas <> jsonb_array_length(p_filas) THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:fila: cada fila lleva su número de línea, sin repetir' USING ERRCODE = '22023';
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- P5 · Errores de la cabecera sobre arreglos ya leídos (uno por campo, en el
-- mismo orden). Mismas reglas y textos que errores_cabecera_carga; cada
-- validador de formato del ejercicio, el mercado, el instrumento y la fecha
-- de pago corre una vez por valor distinto (y una vez para NULL).
-- ---------------------------------------------------------------------
CREATE FUNCTION privado.errores_cabecera_lote(
  p_fila integer[], p_ejercicio text[], p_mercado text[], p_nemo text[],
  p_fec_pago text[], p_sec_eve text[], p_descripcion text[], p_exige_calculo boolean)
RETURNS TABLE (fila integer, orden integer, columna text, codigo text, detalle text, mensaje text)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
  WITH f AS MATERIALIZED (
    SELECT u.fila, u.ejercicio, u.mercado, u.nemo, u.fec_pago, u.sec_eve, u.descripcion
      FROM unnest(p_fila, p_ejercicio, p_mercado, p_nemo, p_fec_pago, p_sec_eve, p_descripcion)
           AS u(fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion)
  ),
  v_ejercicio AS (SELECT d.v, privado.error_ejercicio(d.v) AS e
                    FROM (SELECT DISTINCT f.ejercicio AS v FROM f WHERE f.ejercicio IS NOT NULL) d),
  v_mercado AS (SELECT d.v, privado.error_mercado(d.v) AS e
                  FROM (SELECT DISTINCT f.mercado AS v FROM f WHERE f.mercado IS NOT NULL) d),
  v_nemo AS (SELECT d.v, privado.error_instrumento(d.v) AS e
               FROM (SELECT DISTINCT f.nemo AS v FROM f WHERE f.nemo IS NOT NULL) d),
  v_fecha AS (SELECT d.v, privado.error_fecha_pago(d.v) AS e
                FROM (SELECT DISTINCT f.fec_pago AS v FROM f WHERE f.fec_pago IS NOT NULL) d),
  -- formato de cada celda (reglas de D23 M-3)
  celdas AS (
    SELECT f.*,
           CASE WHEN f.mercado IS NULL THEN (SELECT privado.error_mercado(NULL::text)) ELSE vm.e END AS e_mercado,
           CASE WHEN f.ejercicio IS NULL THEN (SELECT privado.error_ejercicio(NULL::text)) ELSE ve.e END AS e_ejercicio,
           CASE WHEN f.nemo IS NULL THEN (SELECT privado.error_instrumento(NULL::text)) ELSE vn.e END AS e_nemo,
           CASE WHEN f.fec_pago IS NULL THEN (SELECT privado.error_fecha_pago(NULL::text)) ELSE vf.e END AS e_fecha,
           privado.error_secuencia(f.sec_eve) AS e_sec,
           privado.error_descripcion(f.descripcion) AS e_desc
      FROM f
      LEFT JOIN v_mercado vm ON vm.v = f.mercado
      LEFT JOIN v_ejercicio ve ON ve.v = f.ejercicio
      LEFT JOIN v_nemo vn ON vn.v = f.nemo
      LEFT JOIN v_fecha vf ON vf.v = f.fec_pago
  ),
  -- lo que solo sabe la base: el mercado y el instrumento existen (sin crear instrumentos),
  -- una vez por cada mercado distinto del archivo, no por fila (Z-6 de D27)
  mercados_archivo AS (
    SELECT m.mercado, privado.error_mercado_existe(m.mercado, p_exige_calculo) AS e_mercado_existe
      FROM (SELECT DISTINCT btrim(c.mercado) AS mercado FROM celdas c WHERE c.e_mercado IS NULL) m
  ),
  base AS (
    SELECT c.*,
           ma.e_mercado_existe,
           i.mercado AS mercado_instrumento
      FROM celdas c
      LEFT JOIN mercados_archivo ma ON c.e_mercado IS NULL AND ma.mercado = btrim(c.mercado)
      LEFT JOIN instrumentos i ON c.e_nemo IS NULL AND i.nemo = upper(btrim(c.nemo))
  ),
  -- llaves repetidas dentro del archivo (solo entre filas con la llave válida)
  llaves AS (
    SELECT b.fila,
           min(b.fila) OVER w AS primera,
           row_number() OVER w AS n
      FROM base b
     WHERE b.e_mercado IS NULL AND b.e_ejercicio IS NULL AND b.e_nemo IS NULL AND b.e_fecha IS NULL AND b.e_sec IS NULL
    WINDOW w AS (PARTITION BY btrim(b.ejercicio), btrim(b.mercado), upper(btrim(b.nemo)), btrim(b.fec_pago),
                              btrim(b.sec_eve)::int ORDER BY b.fila)
  )
  SELECT b.fila, e.orden, e.columna,
         substring(e.mensaje FROM '^[A-Z_]+'),
         nullif(split_part(split_part(e.mensaje, ': ', 1), ':', 2), ''),
         e.mensaje
    FROM base b
    LEFT JOIN llaves l ON l.fila = b.fila
   CROSS JOIN LATERAL (VALUES
     (1, 'EJERCICIO', b.e_ejercicio),
     (2, 'MERCADO', coalesce(b.e_mercado, b.e_mercado_existe)),
     (3, 'NEMO', CASE WHEN b.e_nemo IS NOT NULL THEN b.e_nemo
                      WHEN b.e_mercado IS NOT NULL OR b.e_mercado_existe IS NOT NULL THEN NULL
                      WHEN b.mercado_instrumento IS NULL
                        THEN format('INSTRUMENTO_NO_EXISTE:nemo: el instrumento %s no existe; la carga no crea instrumentos',
                                    upper(btrim(b.nemo)))
                      ELSE privado.error_instrumento_otro_mercado(upper(btrim(b.nemo)), b.mercado_instrumento, btrim(b.mercado)) END),
     (4, 'FEC_PAGO', b.e_fecha),
     (5, 'SEC_EVE', b.e_sec),
     (6, 'DESCRIPCION', b.e_desc),
     (8, 'LLAVE', CASE WHEN l.n > 1
                       THEN format('LLAVE_REPETIDA:llave: la misma llave ya está en la fila %s', l.primera) END)
   ) AS e(orden, columna, mensaje)
   WHERE e.mensaje IS NOT NULL
$$;

-- errores_cabecera_carga: misma firma; lee p_filas una vez y usa la de arriba.
-- La usan validar_carga_factores (HU-11) y quien necesite la cabecera sola.
CREATE OR REPLACE FUNCTION privado.errores_cabecera_carga(p_filas jsonb, p_exige_calculo boolean)
RETURNS TABLE (fila integer, orden integer, columna text, codigo text, detalle text, mensaje text)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
  SELECT c.*
    FROM (SELECT array_agg(x.fila::int) AS fila, array_agg(x.ejercicio) AS ejercicio, array_agg(x.mercado) AS mercado,
                 array_agg(x.nemo) AS nemo, array_agg(x.fec_pago) AS fec_pago, array_agg(x.sec_eve) AS sec_eve,
                 array_agg(x.descripcion) AS descripcion
            FROM jsonb_to_recordset(p_filas) AS x(fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                                  sec_eve text, descripcion text)) a
   CROSS JOIN LATERAL privado.errores_cabecera_lote(a.fila, a.ejercicio, a.mercado, a.nemo, a.fec_pago, a.sec_eve,
                                                    a.descripcion, p_exige_calculo) c
$$;

-- ---------------------------------------------------------------------
-- P4 · Errores y factores de una carga de montos con una sola lectura de
-- p_filas: la cabecera y los montos salen de la misma pasada. Misma firma y
-- mismo resultado que la Z-7.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.revisar_carga_montos(p_filas jsonb)
RETURNS TABLE (fila integer, orden integer, columna text, codigo text, detalle text, mensaje text, factores jsonb)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
  WITH a AS MATERIALIZED (
    SELECT array_agg(x.fila::int ORDER BY x.posicion) AS fila,
           array_agg(x.ejercicio ORDER BY x.posicion) AS ejercicio,
           array_agg(x.mercado ORDER BY x.posicion) AS mercado,
           array_agg(x.nemo ORDER BY x.posicion) AS nemo,
           array_agg(x.fec_pago ORDER BY x.posicion) AS fec_pago,
           array_agg(x.sec_eve ORDER BY x.posicion) AS sec_eve,
           array_agg(x.descripcion ORDER BY x.posicion) AS descripcion,
           array_agg(coalesce(x.montos, '{}'::jsonb) ORDER BY x.posicion) AS montos
      FROM ROWS FROM (jsonb_to_recordset(p_filas) AS (fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                                      sec_eve text, descripcion text, montos jsonb))
           WITH ORDINALITY AS x(fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion, montos, posicion)
  ),
  l AS MATERIALIZED (
    SELECT a.fila[c.posicion] AS fila, c.*
      FROM a CROSS JOIN LATERAL privado.calculo_montos_lote(a.montos) c
  )
  SELECT c.fila, c.orden, c.columna, c.codigo, c.detalle, c.mensaje, NULL::jsonb
    FROM a CROSS JOIN LATERAL privado.errores_cabecera_lote(a.fila, a.ejercicio, a.mercado, a.nemo, a.fec_pago,
                                                            a.sec_eve, a.descripcion, true) c
  UNION ALL
  SELECT l.fila, 7,
         CASE WHEN l.columna IS NOT NULL THEN 'M' || l.columna
              WHEN l.codigo = 'MONTOS_EN_CERO' THEN 'M8-M19'
              ELSE 'MONTOS' END,
         l.codigo, l.detalle, l.mensaje, NULL::jsonb
    FROM l
   WHERE l.codigo IS NOT NULL
  UNION ALL
  SELECT l.fila, NULL, NULL, NULL, NULL, NULL, l.factores
    FROM l
   WHERE l.codigo IS NULL
$$;

-- ---------------------------------------------------------------------
-- P3 · Vista previa de la carga de montos: misma firma y misma respuesta;
-- «f» se arma con jsonb_build_array de las 30 columnas, F8 a F37.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.previsualizar_carga_montos(p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_resultado jsonb;
BEGIN
  PERFORM privado.verificar_filas_carga(p_filas);

  WITH r AS MATERIALIZED (
    SELECT * FROM privado.revisar_carga_montos(p_filas)
  ),
  errores AS (
    SELECT * FROM r WHERE r.codigo IS NOT NULL
  )
  SELECT jsonb_build_object(
           'errores', coalesce((SELECT jsonb_agg(jsonb_build_object(
                                         'fila', er.fila, 'columna', er.columna, 'codigo', er.codigo,
                                         'detalle', er.detalle, 'mensaje', er.mensaje)
                                       ORDER BY er.fila, er.orden)
                                  FROM errores er), '[]'::jsonb),
           'factores', coalesce((SELECT jsonb_agg(jsonb_build_object(
                                          'fila', fx.fila,
                                          'f', jsonb_build_array(
                                                 fx.factores ->> '8',  fx.factores ->> '9',  fx.factores ->> '10',
                                                 fx.factores ->> '11', fx.factores ->> '12', fx.factores ->> '13',
                                                 fx.factores ->> '14', fx.factores ->> '15', fx.factores ->> '16',
                                                 fx.factores ->> '17', fx.factores ->> '18', fx.factores ->> '19',
                                                 fx.factores ->> '20', fx.factores ->> '21', fx.factores ->> '22',
                                                 fx.factores ->> '23', fx.factores ->> '24', fx.factores ->> '25',
                                                 fx.factores ->> '26', fx.factores ->> '27', fx.factores ->> '28',
                                                 fx.factores ->> '29', fx.factores ->> '30', fx.factores ->> '31',
                                                 fx.factores ->> '32', fx.factores ->> '33', fx.factores ->> '34',
                                                 fx.factores ->> '35', fx.factores ->> '36', fx.factores ->> '37'))
                                        ORDER BY fx.fila)
                                   FROM r fx
                                  WHERE fx.factores IS NOT NULL
                                    AND NOT EXISTS (SELECT 1 FROM errores er WHERE er.fila = fx.fila)), '[]'::jsonb))
    INTO v_resultado;
  RETURN v_resultado;
END $$;

-- ---------------------------------------------------------------------
-- Permisos: los mismos. La función nueva sigue el patrón de la Z-7: nada
-- para PUBLIC ni anon, EXECUTE para authenticated. CREATE OR REPLACE
-- conserva los permisos de las que ya existían.
-- ---------------------------------------------------------------------
REVOKE ALL ON FUNCTION
  privado.errores_cabecera_lote(integer[], text[], text[], text[], text[], text[], text[], boolean)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION
  privado.errores_cabecera_lote(integer[], text[], text[], text[], text[], text[], text[], boolean)
TO authenticated;

-- ===== 20261206150000_carga_filas_una_lectura.sql =====
-- =====================================================================
-- HU-13 · Z-11, propuesta C (adenda 8 de D31)
--
-- public.grabar_carga_montos llena la temporal carga_filas con la misma
-- lectura de p_filas que usa para los errores y los factores. Antes la leía
-- dos veces para los datos: una en revisar_carga_montos y otra en
-- cargar_filas_carga('MONTO', …), y después copiaba los factores con un
-- UPDATE desde la temporal carga_revision. Ahora:
--   · una sentencia lee p_filas una vez, en arreglos, como revisar_carga_montos
--     de la Z-9;
--   · cuenta los errores con las mismas dos funciones que usa
--     revisar_carga_montos: errores_cabecera_lote (cabecera y llaves, con
--     p_exige_calculo = true) y calculo_montos_lote (montos), contando solo
--     las filas con código, como hasta hoy;
--   · si no hay errores, en la misma sentencia inserta cada fila en
--     carga_filas con los factores que acaba de calcular la base. Si hay
--     errores no inserta nada, y la función responde CARGA_CON_ERRORES igual
--     que hoy.
-- carga_filas se crea con privado.cargar_filas_carga (llamada con un arreglo
-- vacío), así su definición sigue en un solo lugar. Las conversiones de cada
-- campo son las de cargar_filas_carga.
--
-- Lo que no cambia: la firma, los códigos y los mensajes, el orden de las
-- verificaciones (archivo, filas, errores, grabado), privado.grabar_filas_carga,
-- la vista previa, la matriz RLS, la bitácora, los triggers. Ningún SECURITY
-- DEFINER nuevo; CREATE OR REPLACE conserva los permisos (nada para PUBLIC ni
-- anon, EXECUTE para authenticated). verificar_filas_carga sigue leyendo
-- p_filas antes (desviación de P4 aceptada en la adenda 8).
-- =====================================================================

CREATE OR REPLACE FUNCTION public.grabar_carga_montos(p_nombre_archivo text, p_ruta text, p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_nombre  text;
  v_errores integer;
BEGIN
  v_nombre := privado.verificar_archivo_carga(p_nombre_archivo, p_ruta);
  PERFORM privado.verificar_filas_carga(p_filas);

  -- carga_filas vacía, con su definición de siempre
  PERFORM privado.cargar_filas_carga('MONTO', '[]'::jsonb);

  -- Una lectura de p_filas: los errores y, si no hay, las filas con sus factores
  WITH a AS MATERIALIZED (
    SELECT array_agg(x.fila::int ORDER BY x.posicion) AS fila,
           array_agg(x.ejercicio ORDER BY x.posicion) AS ejercicio,
           array_agg(x.mercado ORDER BY x.posicion) AS mercado,
           array_agg(x.nemo ORDER BY x.posicion) AS nemo,
           array_agg(x.fec_pago ORDER BY x.posicion) AS fec_pago,
           array_agg(x.sec_eve ORDER BY x.posicion) AS sec_eve,
           array_agg(x.descripcion ORDER BY x.posicion) AS descripcion,
           array_agg(coalesce(x.montos, '{}'::jsonb) ORDER BY x.posicion) AS montos
      FROM ROWS FROM (jsonb_to_recordset(p_filas) AS (fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                                      sec_eve text, descripcion text, montos jsonb))
           WITH ORDINALITY AS x(fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion, montos, posicion)
  ),
  l AS MATERIALIZED (
    SELECT c.posicion, c.codigo, c.factores
      FROM a CROSS JOIN LATERAL privado.calculo_montos_lote(a.montos) c
  ),
  e AS MATERIALIZED (
    SELECT (SELECT count(*)
              FROM a CROSS JOIN LATERAL privado.errores_cabecera_lote(a.fila, a.ejercicio, a.mercado, a.nemo, a.fec_pago,
                                                                      a.sec_eve, a.descripcion, true) c
             WHERE c.codigo IS NOT NULL)
         + (SELECT count(*) FROM l WHERE l.codigo IS NOT NULL) AS n
  ),
  cargadas AS (
    INSERT INTO carga_filas (fila, ejercicio, mercado, instrumento, fecha_pago, secuencia, descripcion, factores, montos)
    SELECT u.fila, btrim(u.ejercicio)::smallint, btrim(u.mercado), upper(btrim(u.nemo)),
           make_date(substr(btrim(u.fec_pago), 7, 4)::int, substr(btrim(u.fec_pago), 4, 2)::int, substr(btrim(u.fec_pago), 1, 2)::int),
           btrim(u.sec_eve)::int, btrim(u.descripcion), l.factores, u.montos
      FROM a
     CROSS JOIN LATERAL unnest(a.fila, a.ejercicio, a.mercado, a.nemo, a.fec_pago, a.sec_eve, a.descripcion, a.montos)
           WITH ORDINALITY AS u(fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion, montos, posicion)
      JOIN l ON l.posicion = u.posicion
     WHERE (SELECT e.n FROM e) = 0      -- con un error no se convierte ni se inserta ninguna fila
  )
  SELECT e.n INTO v_errores FROM e;

  IF v_errores > 0 THEN
    RAISE EXCEPTION 'CARGA_CON_ERRORES:%: la carga tiene errores; corrígelos y vuelve a intentarlo', v_errores
      USING ERRCODE = '22023';
  END IF;

  RETURN privado.grabar_filas_carga('MONTO', v_nombre, p_ruta);
END $$;

-- ===== 20261207120000_safeupdate_colas.sql =====
-- =====================================================================
-- HU-13 · Z-12 · Colas de la Z-8 compatibles con safeupdate (NUAM-33)
-- Adenda 11 de D31.
--
-- El rol authenticator de la nube carga safeupdate
-- (session_preload_libraries=supautils, safeupdate), que rechaza todo DELETE
-- y UPDATE sin WHERE con el error 21000, también dentro de las funciones.
-- La Z-8 (20261206130000) dejó dos DELETE sin WHERE que vacían las colas
-- temporales en el COMMIT, y por eso falla por la API toda transacción que
-- inserta calificaciones o inserta o modifica factores.
--
-- Esta migración redefine SOLO las dos funciones de trigger, con el cuerpo
-- idéntico al que tiene hoy la nube (pg_get_functiondef), salvo dos líneas:
--   tg_validar_suma_factores: DELETE FROM pg_temp.suma_factores_cola WHERE true;
--   tg_bitacora_insert:       DELETE FROM pg_temp.bitacora_insert_cola WHERE true;
-- CREATE OR REPLACE conserva el dueño (postgres) y los permisos (EXECUTE solo
-- para postgres y service_role); siguen SECURITY DEFINER y search_path ''.
-- No se usa TRUNCATE (bloqueo exclusivo; falla si la tabla está en uso en la
-- misma sesión). No se edita la Z-8.
-- =====================================================================

CREATE OR REPLACE FUNCTION public.tg_validar_suma_factores()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_suma numeric;
  v_id   bigint;
BEGIN
  -- Sentencia en curso (disparo inmediato) o sin cola: esta calificación sola, como siempre
  IF to_regclass('pg_temp.suma_factores_cola') IS NULL
     OR to_regclass('pg_temp.suma_factores_en_curso') IS NULL
     OR EXISTS (SELECT 1 FROM pg_temp.suma_factores_en_curso e WHERE e.calificacion_id IS NULL) THEN
    SELECT coalesce(sum(f.factor), 0) INTO v_suma
      FROM public.factores f JOIN public.columnas_sii c ON c.numero = f.columna AND c.en_suma_validacion
     WHERE f.calificacion_id = NEW.calificacion_id;
    IF v_suma > 1 THEN
      RAISE EXCEPTION 'SUMA_FACTORES: la suma de los factores 8 al 16 es % y no puede superar 1',
        replace(v_suma::numeric(18,8)::text, '.', ',') USING ERRCODE = '23514';
    END IF;
    IF to_regclass('pg_temp.suma_factores_en_curso') IS NOT NULL THEN
      INSERT INTO pg_temp.suma_factores_en_curso (calificacion_id) VALUES (NEW.calificacion_id);
    END IF;
    RETURN NULL;
  END IF;

  -- Fuera de la cola: ya se revisó después de su último cambio
  IF NOT EXISTS (SELECT 1 FROM pg_temp.suma_factores_cola q WHERE q.calificacion_id = NEW.calificacion_id) THEN
    RETURN NULL;
  END IF;

  -- En la cola: se revisan todas las pendientes de una vez; la primera inválida
  -- en el orden de los disparos es la que se informa
  SELECT s.calificacion_id, s.suma INTO v_id, v_suma
    FROM (SELECT p.calificacion_id, p.primera, sum(f.factor) AS suma
            FROM (SELECT q.calificacion_id,
                         coalesce(min(q.orden) FILTER (WHERE NOT q.revisada_en_sentencia), min(q.orden)) AS primera
                    FROM pg_temp.suma_factores_cola q
                   GROUP BY q.calificacion_id) p
            JOIN public.factores f ON f.calificacion_id = p.calificacion_id
            JOIN public.columnas_sii c ON c.numero = f.columna AND c.en_suma_validacion
           GROUP BY p.calificacion_id, p.primera) s
   WHERE s.suma > 1
   ORDER BY s.primera
   LIMIT 1;
  DELETE FROM pg_temp.suma_factores_cola WHERE true;
  IF v_id IS NOT NULL THEN
    RAISE EXCEPTION 'SUMA_FACTORES: la suma de los factores 8 al 16 es % y no puede superar 1',
      replace(v_suma::numeric(18,8)::text, '.', ',') USING ERRCODE = '23514';
  END IF;
  RETURN NULL;
END $function$;

CREATE OR REPLACE FUNCTION public.tg_bitacora_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF EXISTS (SELECT 1 FROM public.bitacora b WHERE b.calificacion_id = NEW.id AND b.accion = 'INSERT') THEN
    RETURN NULL;
  END IF;
  IF to_regclass('pg_temp.bitacora_insert_cola') IS NOT NULL THEN
    INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
    SELECT auth.uid(), q.corredor_id, 'INSERT', q.origen, q.calificacion_id, NULL, public.fn_foto_calificacion(q.calificacion_id)
      FROM pg_temp.bitacora_insert_cola q
     WHERE NOT EXISTS (SELECT 1 FROM public.bitacora b WHERE b.calificacion_id = q.calificacion_id AND b.accion = 'INSERT')
     ORDER BY q.orden;
    DELETE FROM pg_temp.bitacora_insert_cola WHERE true;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.bitacora b WHERE b.calificacion_id = NEW.id AND b.accion = 'INSERT') THEN
    INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
    VALUES (auth.uid(), NEW.corredor_id, 'INSERT', NEW.origen, NEW.id, NULL, public.fn_foto_calificacion(NEW.id));
  END IF;
  RETURN NULL;
END $function$;

-- ===== 20261208120000_carga_montos_por_lotes.sql =====
-- =====================================================================
-- HU-13 · Z-13, opciones 1 y 2 (adenda 15 de D31)
--
-- La carga de montos deja de mandar las 10.000 filas en un solo JSON de
-- ~10 MB, que en la instancia Nano degrada la API y llegó a reiniciar la
-- máquina (diagnóstico Z-13):
--   · el navegador envía las filas en lotes de hasta 1.000 a la tabla de
--     preparación public.carga_preparacion (preparar_lote_montos);
--   · la base revisa toda la carga desde esa tabla, sin recibir JSON
--     (revisar_carga_preparada), y guarda los errores de cada fila;
--   · la pantalla pide solo la página visible, con sus errores y sus
--     factores calculados (pagina_carga_montos);
--   · grabar_carga_preparada graba en una sola llamada, atómica: vuelve a
--     validar y a calcular todo desde la tabla (C-6: los factores siempre
--     los calcula la base al grabar), exige que estén exactamente las filas
--     1..p_total (un lote perdido nunca se graba como archivo parcial) y
--     borra la carga preparada;
--   · descartar_carga_preparada borra una carga que no se va a grabar.
-- Sin pg_cron: preparar_lote_montos, al empezar una carga nueva, borra las
-- otras cargas del analista y las suyas de más de 2 horas.
--
-- Se eliminan public.previsualizar_carga_montos(jsonb),
-- public.grabar_carga_montos(text, text, jsonb) y la función interna que
-- solo usaba la primera, privado.revisar_carga_montos(jsonb).
--
-- Reglas: ningún SECURITY DEFINER nuevo (todas INVOKER, la RLS manda);
-- search_path fijo; nada para PUBLIC ni anon; todo DELETE y UPDATE con
-- WHERE (safeupdate de la API). Mismos códigos y mensajes de error que
-- las funciones que reemplazan, más CARGA_NO_ENCONTRADA y CARGA_INCOMPLETA.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1 · Tabla de preparación. Una fila por fila del archivo. posicion es el
-- orden en el archivo (1..total) y fila, su número de línea en el CSV.
-- Los campos van como texto, tal como vienen: la revisión y el grabado los
-- validan con las mismas funciones de siempre. errores lo llena la revisión
-- (NULL = sin errores en la última revisión).
-- ---------------------------------------------------------------------
CREATE TABLE public.carga_preparacion (
  carga_id    uuid         NOT NULL,
  posicion    integer      NOT NULL CHECK (posicion BETWEEN 1 AND 10000),
  fila        integer      NOT NULL CHECK (fila BETWEEN 1 AND 999999),
  usuario_id  uuid         NOT NULL DEFAULT auth.uid() REFERENCES public.usuarios (id) ON DELETE CASCADE,
  corredor_id integer      NOT NULL DEFAULT public.mi_corredor() REFERENCES public.corredores (id) ON DELETE CASCADE,
  ejercicio   text         CHECK (length(ejercicio) <= 1000),
  mercado     text         CHECK (length(mercado) <= 1000),
  nemo        text         CHECK (length(nemo) <= 1000),
  fec_pago    text         CHECK (length(fec_pago) <= 1000),
  sec_eve     text         CHECK (length(sec_eve) <= 1000),
  descripcion text         CHECK (length(descripcion) <= 1000),
  montos      jsonb        NOT NULL CHECK (pg_column_size(montos) <= 8192),
  errores     jsonb,
  creado_en   timestamptz  NOT NULL DEFAULT now(),
  PRIMARY KEY (carga_id, posicion),
  UNIQUE (carga_id, fila)
);

COMMENT ON TABLE public.carga_preparacion IS
  'HU-13 · filas de una carga de montos en preparación (adenda 15 de D31). Las escribe y las lee solo su analista; se borran al grabar, al empezar otra carga o al descartar.';

CREATE INDEX carga_preparacion_usuario ON public.carga_preparacion (usuario_id, creado_en);
CREATE INDEX carga_preparacion_corredor ON public.carga_preparacion (corredor_id);

ALTER TABLE public.carga_preparacion ENABLE ROW LEVEL SECURITY;

-- Mismo patrón que calif_insert: solo el analista dueño, en su corredora
CREATE POLICY prep_select ON public.carga_preparacion FOR SELECT TO authenticated
  USING ((SELECT public.es_analista()) AND usuario_id = (SELECT auth.uid()) AND corredor_id = (SELECT public.mi_corredor()));
CREATE POLICY prep_insert ON public.carga_preparacion FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.es_analista()) AND usuario_id = (SELECT auth.uid()) AND corredor_id = (SELECT public.mi_corredor()));
CREATE POLICY prep_update ON public.carga_preparacion FOR UPDATE TO authenticated
  USING      ((SELECT public.es_analista()) AND usuario_id = (SELECT auth.uid()) AND corredor_id = (SELECT public.mi_corredor()))
  WITH CHECK ((SELECT public.es_analista()) AND usuario_id = (SELECT auth.uid()) AND corredor_id = (SELECT public.mi_corredor()));
CREATE POLICY prep_delete ON public.carga_preparacion FOR DELETE TO authenticated
  USING ((SELECT public.es_analista()) AND usuario_id = (SELECT auth.uid()) AND corredor_id = (SELECT public.mi_corredor()));

REVOKE ALL ON TABLE public.carga_preparacion FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.carga_preparacion TO authenticated;

-- ---------------------------------------------------------------------
-- 2 · Se eliminan las funciones de la carga en un solo JSON
-- ---------------------------------------------------------------------
DROP FUNCTION public.previsualizar_carga_montos(jsonb);
DROP FUNCTION public.grabar_carga_montos(text, text, jsonb);
DROP FUNCTION privado.revisar_carga_montos(jsonb);

-- ---------------------------------------------------------------------
-- 3 · Errores de una carga preparada (cabecera, llaves y montos), una fila
-- por error, con su posición. Mismas reglas, columnas, órdenes y textos que
-- la revisión de la vista previa: errores_cabecera_lote (con
-- p_exige_calculo) y calculo_montos_lote. Las llaves repetidas se buscan en
-- toda la carga, no por lote. Además entrega los factores de las filas sin
-- error de montos (los usa grabar_carga_preparada).
-- ---------------------------------------------------------------------
CREATE FUNCTION privado.revisar_carga_preparada(p_carga uuid)
RETURNS TABLE (posicion integer, fila integer, orden integer, columna text, codigo text, detalle text, mensaje text, factores jsonb)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
  WITH a AS MATERIALIZED (
    SELECT array_agg(p.posicion ORDER BY p.posicion) AS posicion,
           array_agg(p.fila ORDER BY p.posicion) AS fila,
           array_agg(p.ejercicio ORDER BY p.posicion) AS ejercicio,
           array_agg(p.mercado ORDER BY p.posicion) AS mercado,
           array_agg(p.nemo ORDER BY p.posicion) AS nemo,
           array_agg(p.fec_pago ORDER BY p.posicion) AS fec_pago,
           array_agg(p.sec_eve ORDER BY p.posicion) AS sec_eve,
           array_agg(p.descripcion ORDER BY p.posicion) AS descripcion,
           array_agg(p.montos ORDER BY p.posicion) AS montos
      FROM carga_preparacion p
     WHERE p.carga_id = p_carga
  ),
  l AS MATERIALIZED (
    SELECT a.posicion[c.posicion] AS pos, a.fila[c.posicion] AS fila, c.codigo, c.columna, c.detalle, c.mensaje, c.factores
      FROM a CROSS JOIN LATERAL privado.calculo_montos_lote(a.montos) c
  ),
  pf AS (
    SELECT u.posicion, u.fila FROM a CROSS JOIN LATERAL unnest(a.posicion, a.fila) AS u(posicion, fila)
  )
  SELECT pf.posicion, c.fila, c.orden, c.columna, c.codigo, c.detalle, c.mensaje, NULL::jsonb
    FROM a CROSS JOIN LATERAL privado.errores_cabecera_lote(a.fila, a.ejercicio, a.mercado, a.nemo, a.fec_pago,
                                                            a.sec_eve, a.descripcion, true) c
    JOIN pf ON pf.fila = c.fila
  UNION ALL
  SELECT l.pos, l.fila, 7,
         CASE WHEN l.columna IS NOT NULL THEN 'M' || l.columna
              WHEN l.codigo = 'MONTOS_EN_CERO' THEN 'M8-M19'
              ELSE 'MONTOS' END,
         l.codigo, l.detalle, l.mensaje, NULL::jsonb
    FROM l
   WHERE l.codigo IS NOT NULL
  UNION ALL
  SELECT l.pos, l.fila, NULL, NULL, NULL, NULL, NULL, l.factores
    FROM l
   WHERE l.codigo IS NULL
$$;

-- La carga debe existir y ser del analista (la RLS solo deja ver las propias)
CREATE FUNCTION privado.verificar_carga_preparada(p_carga uuid)
RETURNS void
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
BEGIN
  IF mi_corredor() IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede cargar calificaciones' USING ERRCODE = '42501';
  END IF;
  IF p_carga IS NULL OR NOT EXISTS (SELECT 1 FROM carga_preparacion p WHERE p.carga_id = p_carga) THEN
    RAISE EXCEPTION 'CARGA_NO_ENCONTRADA: la carga ya no está preparada; vuelve a elegir el archivo' USING ERRCODE = 'P0002';
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- 4 · Preparar un lote. p_inicio es la posición de la primera fila del lote
-- en el archivo (1, 1001, 2001, …). Al empezar una carga nueva borra las
-- otras cargas del analista y las suyas de más de 2 horas.
-- ---------------------------------------------------------------------
CREATE FUNCTION public.preparar_lote_montos(p_carga uuid, p_inicio integer, p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_n     integer;
  v_total integer;
BEGIN
  -- analista, arreglo no vacío, hasta 10.000, número de línea válido y sin repetir en el lote
  PERFORM privado.verificar_filas_carga(p_filas);
  v_n := jsonb_array_length(p_filas);
  IF p_carga IS NULL THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:carga: falta el identificador de la carga' USING ERRCODE = '22023';
  END IF;
  IF v_n > 1000 THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:lote: un lote lleva hasta 1.000 filas' USING ERRCODE = '22023';
  END IF;
  IF p_inicio IS NULL OR p_inicio < 1 OR p_inicio + v_n - 1 > 10000 THEN
    RAISE EXCEPTION 'CARGA_DEMASIADO_GRANDE: la carga admite hasta 10.000 filas' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM carga_preparacion p WHERE p.carga_id = p_carga) THEN
    DELETE FROM carga_preparacion p
     WHERE p.usuario_id = (SELECT auth.uid())
       AND (p.carga_id <> p_carga OR p.creado_en < now() - interval '2 hours');
  END IF;

  BEGIN
    INSERT INTO carga_preparacion (carga_id, posicion, fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion, montos)
    SELECT p_carga, p_inicio + x.orden::int - 1, x.fila::int, x.ejercicio, x.mercado, x.nemo, x.fec_pago, x.sec_eve,
           x.descripcion, coalesce(x.montos, '{}'::jsonb)
      FROM ROWS FROM (jsonb_to_recordset(p_filas) AS (fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                                      sec_eve text, descripcion text, montos jsonb))
           WITH ORDINALITY AS x(fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion, montos, orden);
  EXCEPTION
    WHEN unique_violation THEN
      RAISE EXCEPTION 'CARGA_INVALIDA:fila: cada fila lleva su número de línea, sin repetir' USING ERRCODE = '22023';
    WHEN check_violation THEN
      RAISE EXCEPTION 'CARGA_INVALIDA:filas: una fila trae un campo demasiado largo' USING ERRCODE = '22023';
  END;

  SELECT count(*) INTO v_total FROM carga_preparacion p WHERE p.carga_id = p_carga;
  RETURN jsonb_build_object('recibidas', v_n, 'total', v_total);
END $$;

-- ---------------------------------------------------------------------
-- 5 · Revisar toda la carga preparada (opción 2: la respuesta es corta).
-- Guarda los errores de cada fila y responde el resumen; los errores y
-- los factores de cada fila se piden por página.
-- ---------------------------------------------------------------------
CREATE FUNCTION public.revisar_carga_preparada(p_carga uuid)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_filas   integer;
  v_errores integer;
  v_lista   integer[];
BEGIN
  PERFORM privado.verificar_carga_preparada(p_carga);

  UPDATE carga_preparacion p SET errores = NULL WHERE p.carga_id = p_carga AND p.errores IS NOT NULL;

  WITH r AS MATERIALIZED (
    SELECT * FROM privado.revisar_carga_preparada(p_carga) x WHERE x.codigo IS NOT NULL
  ),
  por_fila AS (
    SELECT r.posicion,
           jsonb_agg(jsonb_build_object('fila', r.fila, 'columna', r.columna, 'codigo', r.codigo,
                                        'detalle', r.detalle, 'mensaje', r.mensaje) ORDER BY r.orden) AS errores
      FROM r GROUP BY r.posicion
  )
  UPDATE carga_preparacion p SET errores = pf.errores
    FROM por_fila pf
   WHERE p.carga_id = p_carga AND p.posicion = pf.posicion;

  SELECT count(*), coalesce(sum(jsonb_array_length(p.errores)), 0),
         coalesce(array_agg(p.fila ORDER BY p.posicion) FILTER (WHERE p.errores IS NOT NULL), '{}')
    INTO v_filas, v_errores, v_lista
    FROM carga_preparacion p
   WHERE p.carga_id = p_carga;

  RETURN jsonb_build_object('filas', v_filas, 'filas_con_error', cardinality(v_lista),
                            'errores', v_errores, 'filas_error', to_jsonb(v_lista));
END $$;

-- ---------------------------------------------------------------------
-- 6 · Una página de la vista previa: hasta 200 filas desde la posición
-- p_desde. Misma forma que la vista previa de antes: errores (de la última
-- revisión) y los 30 factores, F8 a F37, de las filas sin error, que se
-- calculan aquí solo para la página.
-- ---------------------------------------------------------------------
CREATE FUNCTION public.pagina_carga_montos(p_carga uuid, p_desde integer, p_cantidad integer)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
  v_resultado jsonb;
BEGIN
  PERFORM privado.verificar_carga_preparada(p_carga);
  IF p_desde IS NULL OR p_desde < 1 OR p_cantidad IS NULL OR p_cantidad < 1 OR p_cantidad > 200 THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:pagina: se piden de 1 a 200 filas desde la posición 1' USING ERRCODE = '22023';
  END IF;

  WITH p AS MATERIALIZED (
    SELECT x.posicion, x.fila, x.montos, x.errores
      FROM carga_preparacion x
     WHERE x.carga_id = p_carga AND x.posicion BETWEEN p_desde AND p_desde + p_cantidad - 1
  ),
  a AS MATERIALIZED (
    SELECT array_agg(p.fila ORDER BY p.posicion) AS fila, array_agg(p.montos ORDER BY p.posicion) AS montos
      FROM p WHERE p.errores IS NULL
  ),
  fx AS (
    SELECT a.fila[c.posicion] AS fila, c.factores
      FROM a CROSS JOIN LATERAL privado.calculo_montos_lote(a.montos) c
     WHERE a.montos IS NOT NULL AND c.codigo IS NULL
  )
  SELECT jsonb_build_object(
           'errores', coalesce((SELECT jsonb_agg(e ORDER BY p.posicion, o.n)
                                  FROM p CROSS JOIN LATERAL jsonb_array_elements(p.errores) WITH ORDINALITY AS o(e, n)
                                 WHERE p.errores IS NOT NULL), '[]'::jsonb),
           'factores', coalesce((SELECT jsonb_agg(jsonb_build_object(
                                          'fila', fx.fila,
                                          'f', jsonb_build_array(
                                                 fx.factores ->> '8',  fx.factores ->> '9',  fx.factores ->> '10',
                                                 fx.factores ->> '11', fx.factores ->> '12', fx.factores ->> '13',
                                                 fx.factores ->> '14', fx.factores ->> '15', fx.factores ->> '16',
                                                 fx.factores ->> '17', fx.factores ->> '18', fx.factores ->> '19',
                                                 fx.factores ->> '20', fx.factores ->> '21', fx.factores ->> '22',
                                                 fx.factores ->> '23', fx.factores ->> '24', fx.factores ->> '25',
                                                 fx.factores ->> '26', fx.factores ->> '27', fx.factores ->> '28',
                                                 fx.factores ->> '29', fx.factores ->> '30', fx.factores ->> '31',
                                                 fx.factores ->> '32', fx.factores ->> '33', fx.factores ->> '34',
                                                 fx.factores ->> '35', fx.factores ->> '36', fx.factores ->> '37'))
                                        ORDER BY fx.fila)
                                   FROM fx), '[]'::jsonb))
    INTO v_resultado;
  RETURN v_resultado;
END $$;

-- ---------------------------------------------------------------------
-- 7 · Grabar la carga preparada, en una sola llamada y atómica. Orden de
-- las verificaciones: archivo, carga, filas completas, errores, grabado.
-- Vuelve a validar y a calcular todo desde la tabla (no usa errores ni
-- factores guardados) y, si graba, borra la carga preparada.
-- ---------------------------------------------------------------------
CREATE FUNCTION public.grabar_carga_preparada(p_nombre_archivo text, p_ruta text, p_carga uuid, p_total integer)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_nombre  text;
  v_n       integer;
  v_dentro  integer;
  v_max     integer;
  v_errores integer;
  v_r       jsonb;
BEGIN
  v_nombre := privado.verificar_archivo_carga(p_nombre_archivo, p_ruta);
  PERFORM privado.verificar_carga_preparada(p_carga);
  IF p_total IS NULL OR p_total < 1 OR p_total > 10000 THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:total: el total de filas va de 1 a 10.000' USING ERRCODE = '22023';
  END IF;

  -- Exactamente las posiciones 1..p_total, sin huecos ni sobrantes (la llave
  -- primaria impide repetidas). v_dentro cuenta las que caen en 1..p_total.
  SELECT count(*), count(*) FILTER (WHERE p.posicion <= p_total), max(p.posicion) INTO v_n, v_dentro, v_max
    FROM carga_preparacion p WHERE p.carga_id = p_carga;
  IF v_n <> p_total OR v_dentro <> p_total OR v_max <> p_total THEN
    RAISE EXCEPTION 'CARGA_INCOMPLETA:%: faltan % de % filas de la carga preparada; vuelve a elegir el archivo',
      p_total - v_dentro, p_total - v_dentro, p_total
      USING ERRCODE = '22023';
  END IF;

  -- carga_filas vacía, con su definición de siempre
  PERFORM privado.cargar_filas_carga('MONTO', '[]'::jsonb);

  WITH r AS MATERIALIZED (
    SELECT * FROM privado.revisar_carga_preparada(p_carga)
  ),
  e AS MATERIALIZED (
    SELECT count(*) FILTER (WHERE r.codigo IS NOT NULL) AS n FROM r
  ),
  cargadas AS (
    INSERT INTO carga_filas (fila, ejercicio, mercado, instrumento, fecha_pago, secuencia, descripcion, factores, montos)
    SELECT p.fila, btrim(p.ejercicio)::smallint, btrim(p.mercado), upper(btrim(p.nemo)),
           make_date(substr(btrim(p.fec_pago), 7, 4)::int, substr(btrim(p.fec_pago), 4, 2)::int, substr(btrim(p.fec_pago), 1, 2)::int),
           btrim(p.sec_eve)::int, btrim(p.descripcion), r.factores, p.montos
      FROM carga_preparacion p
      JOIN r ON r.posicion = p.posicion AND r.codigo IS NULL AND r.factores IS NOT NULL
     WHERE p.carga_id = p_carga
       AND (SELECT e.n FROM e) = 0      -- con un error no se convierte ni se inserta ninguna fila
  )
  SELECT e.n INTO v_errores FROM e;

  IF v_errores > 0 THEN
    RAISE EXCEPTION 'CARGA_CON_ERRORES:%: la carga tiene errores; corrígelos y vuelve a intentarlo', v_errores
      USING ERRCODE = '22023';
  END IF;

  v_r := privado.grabar_filas_carga('MONTO', v_nombre, p_ruta);
  DELETE FROM carga_preparacion p WHERE p.carga_id = p_carga AND p.usuario_id = (SELECT auth.uid());
  RETURN v_r;
END $$;

-- ---------------------------------------------------------------------
-- 8 · Descartar una carga preparada (otro archivo, salir de la página)
-- ---------------------------------------------------------------------
CREATE FUNCTION public.descartar_carga_preparada(p_carga uuid)
RETURNS void
LANGUAGE sql
SET search_path = public
AS $$
  DELETE FROM carga_preparacion p WHERE p.carga_id = p_carga AND p.usuario_id = (SELECT auth.uid());
$$;

-- ---------------------------------------------------------------------
-- 9 · Permisos: nada para PUBLIC ni anon; EXECUTE para authenticated
-- ---------------------------------------------------------------------
REVOKE ALL ON FUNCTION
  privado.revisar_carga_preparada(uuid),
  privado.verificar_carga_preparada(uuid),
  public.preparar_lote_montos(uuid, integer, jsonb),
  public.revisar_carga_preparada(uuid),
  public.pagina_carga_montos(uuid, integer, integer),
  public.grabar_carga_preparada(text, text, uuid, integer),
  public.descartar_carga_preparada(uuid)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION
  privado.revisar_carga_preparada(uuid),
  privado.verificar_carga_preparada(uuid),
  public.preparar_lote_montos(uuid, integer, jsonb),
  public.revisar_carga_preparada(uuid),
  public.pagina_carga_montos(uuid, integer, integer),
  public.grabar_carga_preparada(text, text, uuid, integer),
  public.descartar_carga_preparada(uuid)
TO authenticated;

-- ===== 20261209120000_bitacora_conteo_sin_fila.sql =====
-- =====================================================================
-- HU-03 · Bitácora del auditor responde 500 (defecto del 9-dic, prioridad alta)
--
-- Causa (EXPLAIN ANALYZE con el auditor y la sesión real):
--   La pantalla pide la página con count=exact y PostgREST cuenta con
--   «SELECT 1 FROM v_bitacora WHERE fecha_hora …» sobre todo el rango. Los LEFT
--   JOIN de la vista a usuarios y corredores se eliminan del plan (no aportan
--   columnas al conteo), pero el escaneo de bitacora queda pidiendo la fila
--   completa: «Index Scan using ix_bitacora_fecha», Output con las 9 columnas,
--   ~39.000 bloques del heap para 67.230 registros de la semana. Pasa igual sin
--   RLS (postgres: 39.191 bloques). Contar sobre la tabla, aun con la RLS del
--   auditor, usa «Index Only Scan» y lee 856 bloques. Con la memoria fría ese
--   recorrido de ~105 MB tardó 6–10 s y chocó con el statement_timeout de 8 s
--   de authenticated (9-dic 17:31:34 y 17:31:44 UTC).
--   No es bitacora_llave_vigente: la primera página son 50 DELETE con la llave
--   en su propia foto, y el conteo no calcula columnas.
--
-- Corrección (sin bajar metas ni tocar datos; la bitácora sigue inmutable):
--   1. v_bitacora toma el nombre del usuario y de la corredora con subconsultas
--      escalares en vez de LEFT JOIN. Mismas columnas, mismo orden, mismos tipos,
--      mismo resultado (comparado fila a fila con la vista actual), la misma RLS
--      sobre usuarios y corredores (security_invoker). El conteo ya no necesita
--      la fila: «Index Only Scan», 199 bloques.
--   2. Índice (fecha_hora DESC, id DESC) INCLUDE (accion, corredor_id,
--      usuario_id, calificacion_id), que reemplaza a ix_bitacora_fecha: el conteo
--      con los filtros de la pantalla (acción, corredora, bolsa, usuario,
--      calificación) también se resuelve sin leer el heap, y el orden de la
--      página (fecha_hora DESC, id DESC) sale del índice sin ordenar.
--      Costo: ~20 MB (2.620 páginas para 127.314 registros) contra los ~2 MB del
--      índice que reemplaza; cuenta para la regla de tamaño de la nube.
-- Prueba: B7 en supabase/pruebas/pruebas_nube.sql (falla hoy, pasa con esto).
-- =====================================================================

CREATE OR REPLACE VIEW public.v_bitacora WITH (security_invoker = true) AS
SELECT b.id,
       b.fecha_hora,
       b.accion,
       b.origen,
       b.calificacion_id,
       b.usuario_id,
       (SELECT u.nombre FROM public.usuarios u WHERE u.id = b.usuario_id)          AS usuario_nombre,
       b.corredor_id,
       (SELECT c.razon_social FROM public.corredores c WHERE c.id = b.corredor_id) AS corredor_nombre,
       public.bitacora_llave_vigente(b, 'instrumento')               AS instrumento,
       public.bitacora_llave_vigente(b, 'mercado')                   AS mercado,
       public.bitacora_llave_vigente(b, 'ejercicio')::smallint       AS ejercicio,
       public.bitacora_llave_vigente(b, 'secuencia_evento')::integer AS secuencia_evento,
       public.json_numeros_exactos(b.valor_anterior)                 AS valor_anterior,
       public.json_numeros_exactos(b.valor_nuevo)                    AS valor_nuevo
  FROM public.bitacora b;

-- Los permisos se conservan con CREATE OR REPLACE; se repiten por claridad (20261123120000).
REVOKE ALL ON public.v_bitacora FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.v_bitacora TO authenticated;

CREATE INDEX ix_bitacora_fecha_id ON public.bitacora (fecha_hora DESC, id DESC)
  INCLUDE (accion, corredor_id, usuario_id, calificacion_id);
DROP INDEX public.ix_bitacora_fecha;

-- ===== 20261210120000_carga_bitacora_en_bloque.sql =====
-- =====================================================================
-- HU-13 · Z-13 · adenda 16 de D31: optimizar y medir (NUAM-33)
--
-- Medido el 10-dic con 10.000 filas nuevas por montos (30 montos de 19
-- caracteres), como analista y dentro de BEGIN … ROLLBACK (nada quedó).
-- Tiempos del servidor, sin red:
--
--   grabar_carga_preparada (sin los diferidos) ......... 45,9 s
--     · revisar + llenar carga_filas ............ 29,5–32,3 s  ← (2)
--     · INSERT de 300.000 factores ................ 9,0–11,0 s
--       (4,8 s son las dos llaves foráneas, fila por fila)
--   diferido ct_bitacora_insert .................. 12,3–17,1 s  ← (1) y (4)
--     · fotos con fn_foto_calificacion ............... 1,24 s
--     · las mismas fotos por conjunto ................ 0,67 s (0 diferencias)
--     · INSERT en la tabla bitacora real ...... 11,5–13,9 s
--       (en una copia con el mismo índice GIN vacío: 0,9 s)
--     · los 10.000 disparos, con su entrada ya escrita: 0,13–0,29 s
--   diferido ct_validar_suma_factores ............. 1,9–3,6 s
--   preparar_lote_montos (1.000 filas) .......... 0,36–0,54 s  ← (3)
--   revisar_carga_preparada ........................ 3,1 s
--     · calculo_montos_lote ......................... 2,5 s
--     · errores_cabecera_lote ....................... 0,3 s
--
-- (1) Bitácora de la carga en bloque. Desde la Z-8 el primer disparo de
--     ct_bitacora_insert ya escribe todas las entradas INSERT de la
--     transacción en un solo INSERT. Ahora además toma las fotos por
--     conjunto, con la misma expresión de fn_foto_calificacion escrita
--     en línea, sin una llamada por calificación. Lo hace el trigger que ya
--     existe, que es SECURITY DEFINER: authenticated no puede escribir en
--     bitacora, y la regla de siempre es no crear SECURITY DEFINER nuevos.
--     La foto se sigue tomando en el COMMIT: las entradas son las de hoy.
--     Las operaciones de una sola calificación pasan por la misma rama de
--     siempre. Equivalencia: prueba B9 de pruebas_nube.sql.
-- (2) grabar_carga_preparada: el JOIN entre carga_preparacion y la revisión
--     (10.000 filas en un CTE) se resolvía con un Nested Loop: 99.990.000
--     filas descartadas y 7,6 millones de bloques temporales releídos. El
--     planificador estima 1 fila en carga_preparacion, que casi siempre está
--     vacía. Ahora cada fila revisada busca la suya por la llave primaria
--     (LATERAL con OFFSET 0, que el planificador no puede reordenar).
--     Mismas filas, mismo resultado.
-- (3) preparar_lote_montos: usuario_id y corredor_id se calculan una vez por
--     lote y no con los DEFAULT de cada fila (mi_corredor() revisa la
--     sesión vigente en cada llamada). La RLS de INSERT sigue exigiendo
--     que sean los del analista.
-- (4) ix_bitacora_jsonb: DECISIÓN DEL TECH LEAD, ver la sección 4.
--
-- Reglas: ningún SECURITY DEFINER nuevo; mismos nombres, firmas, permisos,
-- códigos y mensajes de error; search_path fijo; todo DELETE y UPDATE con
-- WHERE (safeupdate de la API).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1 · Bitácora de INSERT en bloque, con fotos por conjunto
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.tg_bitacora_insert() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.bitacora b WHERE b.calificacion_id = NEW.id AND b.accion = 'INSERT') THEN
    RETURN NULL;
  END IF;
  IF to_regclass('pg_temp.bitacora_insert_cola') IS NOT NULL THEN
    -- La foto es la de fn_foto_calificacion, en línea: la fila sin creado_en ni
    -- modificado_en, más sus factores distintos de 0 ordenados por columna.
    -- Si la calificación ya no existe (insertada y borrada antes del COMMIT),
    -- la foto es nula, igual que fn_foto_calificacion.
    INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
    SELECT auth.uid(), q.corredor_id, 'INSERT', q.origen, q.calificacion_id, NULL,
           CASE WHEN c.id IS NOT NULL THEN
             to_jsonb(c) - 'creado_en' - 'modificado_en'
             || jsonb_build_object('factores',
                  (SELECT coalesce(jsonb_object_agg(f.columna, f.factor ORDER BY f.columna) FILTER (WHERE f.factor <> 0), '{}'::jsonb)
                     FROM public.factores f WHERE f.calificacion_id = c.id))
           END
      FROM pg_temp.bitacora_insert_cola q
      LEFT JOIN public.calificaciones c ON c.id = q.calificacion_id
     WHERE NOT EXISTS (SELECT 1 FROM public.bitacora b WHERE b.calificacion_id = q.calificacion_id AND b.accion = 'INSERT')
     ORDER BY q.orden;
    DELETE FROM pg_temp.bitacora_insert_cola WHERE true;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.bitacora b WHERE b.calificacion_id = NEW.id AND b.accion = 'INSERT') THEN
    INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
    VALUES (auth.uid(), NEW.corredor_id, 'INSERT', NEW.origen, NEW.id, NULL, public.fn_foto_calificacion(NEW.id));
  END IF;
  RETURN NULL;
END $$;

-- ---------------------------------------------------------------------
-- 2 · Grabar la carga preparada sin Nested Loop (cuerpo de 20261208120000;
-- solo cambia el INSERT en carga_filas)
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.grabar_carga_preparada(p_nombre_archivo text, p_ruta text, p_carga uuid, p_total integer)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_nombre  text;
  v_n       integer;
  v_dentro  integer;
  v_max     integer;
  v_errores integer;
  v_r       jsonb;
BEGIN
  v_nombre := privado.verificar_archivo_carga(p_nombre_archivo, p_ruta);
  PERFORM privado.verificar_carga_preparada(p_carga);
  IF p_total IS NULL OR p_total < 1 OR p_total > 10000 THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:total: el total de filas va de 1 a 10.000' USING ERRCODE = '22023';
  END IF;

  -- Exactamente las posiciones 1..p_total, sin huecos ni sobrantes (la llave
  -- primaria impide repetidas). v_dentro cuenta las que caen en 1..p_total.
  SELECT count(*), count(*) FILTER (WHERE p.posicion <= p_total), max(p.posicion) INTO v_n, v_dentro, v_max
    FROM carga_preparacion p WHERE p.carga_id = p_carga;
  IF v_n <> p_total OR v_dentro <> p_total OR v_max <> p_total THEN
    RAISE EXCEPTION 'CARGA_INCOMPLETA:%: faltan % de % filas de la carga preparada; vuelve a elegir el archivo',
      p_total - v_dentro, p_total - v_dentro, p_total
      USING ERRCODE = '22023';
  END IF;

  -- carga_filas vacía, con su definición de siempre
  PERFORM privado.cargar_filas_carga('MONTO', '[]'::jsonb);

  -- Cada fila revisada sin error busca la suya en carga_preparacion. OFFSET 0
  -- impide que el planificador aplane el LATERAL y vuelva al Nested Loop que
  -- recorría la revisión entera por cada fila. La búsqueda va por posición y
  -- por fila (las dos salen de la misma fila de carga_preparacion): así es
  -- exacta con cualquiera de los dos índices únicos, aunque el planificador
  -- crea que la tabla está vacía (con solo la posición eligió (carga_id, fila)
  -- y recorría las 10.000 filas de la carga en cada búsqueda).
  WITH r AS MATERIALIZED (
    SELECT * FROM privado.revisar_carga_preparada(p_carga)
  ),
  e AS MATERIALIZED (
    SELECT count(*) FILTER (WHERE r.codigo IS NOT NULL) AS n FROM r
  ),
  cargadas AS (
    INSERT INTO carga_filas (fila, ejercicio, mercado, instrumento, fecha_pago, secuencia, descripcion, factores, montos)
    SELECT p.fila, btrim(p.ejercicio)::smallint, btrim(p.mercado), upper(btrim(p.nemo)),
           make_date(substr(btrim(p.fec_pago), 7, 4)::int, substr(btrim(p.fec_pago), 4, 2)::int, substr(btrim(p.fec_pago), 1, 2)::int),
           btrim(p.sec_eve)::int, btrim(p.descripcion), r.factores, p.montos
      FROM r
     CROSS JOIN LATERAL (SELECT x.* FROM carga_preparacion x
                          WHERE x.carga_id = p_carga AND x.posicion = r.posicion AND x.fila = r.fila
                         OFFSET 0) p
     WHERE r.codigo IS NULL AND r.factores IS NOT NULL
       AND (SELECT e.n FROM e) = 0      -- con un error no se convierte ni se inserta ninguna fila
  )
  SELECT e.n INTO v_errores FROM e;

  IF v_errores > 0 THEN
    RAISE EXCEPTION 'CARGA_CON_ERRORES:%: la carga tiene errores; corrígelos y vuelve a intentarlo', v_errores
      USING ERRCODE = '22023';
  END IF;

  v_r := privado.grabar_filas_carga('MONTO', v_nombre, p_ruta);
  DELETE FROM carga_preparacion p WHERE p.carga_id = p_carga AND p.usuario_id = (SELECT auth.uid());
  RETURN v_r;
END $$;

-- ---------------------------------------------------------------------
-- 3 · Preparar un lote con el usuario y la corredora calculados una vez
-- (cuerpo de 20261208120000; solo cambia el INSERT)
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.preparar_lote_montos(p_carga uuid, p_inicio integer, p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_n        integer;
  v_total    integer;
  v_usuario  uuid;
  v_corredor integer;
BEGIN
  -- analista, arreglo no vacío, hasta 10.000, número de línea válido y sin repetir en el lote
  PERFORM privado.verificar_filas_carga(p_filas);
  v_n := jsonb_array_length(p_filas);
  IF p_carga IS NULL THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:carga: falta el identificador de la carga' USING ERRCODE = '22023';
  END IF;
  IF v_n > 1000 THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:lote: un lote lleva hasta 1.000 filas' USING ERRCODE = '22023';
  END IF;
  IF p_inicio IS NULL OR p_inicio < 1 OR p_inicio + v_n - 1 > 10000 THEN
    RAISE EXCEPTION 'CARGA_DEMASIADO_GRANDE: la carga admite hasta 10.000 filas' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM carga_preparacion p WHERE p.carga_id = p_carga) THEN
    DELETE FROM carga_preparacion p
     WHERE p.usuario_id = (SELECT auth.uid())
       AND (p.carga_id <> p_carga OR p.creado_en < now() - interval '2 hours');
  END IF;

  -- Los mismos valores que los DEFAULT de la tabla, una vez por lote
  v_usuario := auth.uid();
  v_corredor := mi_corredor();

  BEGIN
    INSERT INTO carga_preparacion (carga_id, posicion, fila, usuario_id, corredor_id, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion, montos)
    SELECT p_carga, p_inicio + x.orden::int - 1, x.fila::int, v_usuario, v_corredor, x.ejercicio, x.mercado, x.nemo, x.fec_pago, x.sec_eve,
           x.descripcion, coalesce(x.montos, '{}'::jsonb)
      FROM ROWS FROM (jsonb_to_recordset(p_filas) AS (fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                                      sec_eve text, descripcion text, montos jsonb))
           WITH ORDINALITY AS x(fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion, montos, orden);
  EXCEPTION
    WHEN unique_violation THEN
      RAISE EXCEPTION 'CARGA_INVALIDA:fila: cada fila lleva su número de línea, sin repetir' USING ERRCODE = '22023';
    WHEN check_violation THEN
      RAISE EXCEPTION 'CARGA_INVALIDA:filas: una fila trae un campo demasiado largo' USING ERRCODE = '22023';
  END;

  SELECT count(*) INTO v_total FROM carga_preparacion p WHERE p.carga_id = p_carga;
  RETURN jsonb_build_object('recibidas', v_n, 'total', v_total);
END $$;

-- ---------------------------------------------------------------------
-- 4 · DECISIÓN DEL TECH LEAD: ix_bitacora_jsonb
-- Índice GIN (jsonb_path_ops) sobre valor_nuevo, de 38 MB y 0 usos: la app
-- filtra la bitácora por fecha, acción, usuario, corredora y calificación,
-- nunca por el contenido de la foto. Cada carga de 10.000 filas lo mantiene
-- dentro de la transacción del usuario: el INSERT en bloque de la bitácora
-- tomó 11,5–13,9 s con el índice; 3,4 s sin él; y 2,9 s con una lista de
-- pendientes de 64 MB (opción B, que deja el resto del trabajo a VACUUM).
--   Opción A (la que va aquí): se elimina.
--   Opción B: ALTER INDEX public.ix_bitacora_jsonb SET (gin_pending_list_limit = 65536);
-- Si el Tech Lead elige conservarlo tal cual, se borra esta sección.
-- ---------------------------------------------------------------------
DROP INDEX public.ix_bitacora_jsonb;

-- ===== 20261210140000_limite_carga_montos.sql =====
-- =====================================================================
-- HU-13 · Adenda 17 de D31 (Z-13): la carga por MONTOS admite hasta 3.000
-- filas. La carga por FACTORES (HU-11) sigue en 10.000 y no cambia.
--
-- Con 10.000 filas la vista previa no cumplía 5 s (mediana 10,0 s por la API,
-- 10-dic, instancia Nano). Medida solo la vista previa (preparar en lotes de
-- 1.000 de a 2, revisar y primera página; sin grabar), 3 corridas por tamaño:
--   4.000 → 7,2 · 4,1 · 5,8 s (mediana 5,8: no cumple)
--   3.500 → 6,8 · 4,9 · 17,9 s (mediana 6,8: no cumple)
--   3.000 → 4,3 · 3,4 · 2,9 s (mediana 3,4: cumple)
-- El grabado ya cumplía con 10.000 (mediana 26,7 s de 45 s).
--
-- Funciones vivas con 10000 en su cuerpo (pg_proc.prosrc, 10-dic), clasificadas:
--   · public.preparar_lote_montos ........ montos   → cambia (CARGA_DEMASIADO_GRANDE)
--   · public.grabar_carga_preparada ...... montos   → cambia (CARGA_INVALIDA:total)
--   · privado.verificar_filas_carga ...... factores → NO cambia: es el tope de
--     validar_carga_factores (y de grabar_carga_factores, que la llama por ella);
--     preparar_lote_montos también la usa, pero con lotes de 1.000 nunca llega
--     a ese tope, y el de montos lo pone su propia regla de posición.
--   · privado.calculo_montos_lote ........ ninguna: solo coincide con 100000000
--     (la escala de 8 decimales), no es un límite de filas.
-- Más el CHECK de posicion de carga_preparacion (montos). No quedan funciones
-- vivas de montos sin uso con este límite.
--
-- Los cuerpos son los de 20261210120000 (iguales a los vivos, comparados el
-- 10-dic); solo cambian el tope, su mensaje y un comentario. CREATE OR REPLACE
-- conserva los permisos.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1 · CHECK de posicion: 1 a 3.000. carga_preparacion es temporal (se vacía al
-- grabar o descartar); si al aplicar quedara alguna carga con posiciones sobre
-- 3.000, el ALTER falla y no se aplica nada.
-- ---------------------------------------------------------------------
ALTER TABLE public.carga_preparacion
  DROP CONSTRAINT carga_preparacion_posicion_check,
  ADD CONSTRAINT carga_preparacion_posicion_check CHECK (posicion BETWEEN 1 AND 3000);

-- ---------------------------------------------------------------------
-- 2 · Grabar la carga preparada: total de 1 a 3.000
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.grabar_carga_preparada(p_nombre_archivo text, p_ruta text, p_carga uuid, p_total integer)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_nombre  text;
  v_n       integer;
  v_dentro  integer;
  v_max     integer;
  v_errores integer;
  v_r       jsonb;
BEGIN
  v_nombre := privado.verificar_archivo_carga(p_nombre_archivo, p_ruta);
  PERFORM privado.verificar_carga_preparada(p_carga);
  IF p_total IS NULL OR p_total < 1 OR p_total > 3000 THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:total: el total de filas va de 1 a 3.000' USING ERRCODE = '22023';
  END IF;

  -- Exactamente las posiciones 1..p_total, sin huecos ni sobrantes (la llave
  -- primaria impide repetidas). v_dentro cuenta las que caen en 1..p_total.
  SELECT count(*), count(*) FILTER (WHERE p.posicion <= p_total), max(p.posicion) INTO v_n, v_dentro, v_max
    FROM carga_preparacion p WHERE p.carga_id = p_carga;
  IF v_n <> p_total OR v_dentro <> p_total OR v_max <> p_total THEN
    RAISE EXCEPTION 'CARGA_INCOMPLETA:%: faltan % de % filas de la carga preparada; vuelve a elegir el archivo',
      p_total - v_dentro, p_total - v_dentro, p_total
      USING ERRCODE = '22023';
  END IF;

  -- carga_filas vacía, con su definición de siempre
  PERFORM privado.cargar_filas_carga('MONTO', '[]'::jsonb);

  -- Cada fila revisada sin error busca la suya en carga_preparacion. OFFSET 0
  -- impide que el planificador aplane el LATERAL y vuelva al Nested Loop que
  -- recorría la revisión entera por cada fila. La búsqueda va por posición y
  -- por fila (las dos salen de la misma fila de carga_preparacion): así es
  -- exacta con cualquiera de los dos índices únicos, aunque el planificador
  -- crea que la tabla está vacía (con solo la posición eligió (carga_id, fila)
  -- y recorría todas las filas de la carga en cada búsqueda).
  WITH r AS MATERIALIZED (
    SELECT * FROM privado.revisar_carga_preparada(p_carga)
  ),
  e AS MATERIALIZED (
    SELECT count(*) FILTER (WHERE r.codigo IS NOT NULL) AS n FROM r
  ),
  cargadas AS (
    INSERT INTO carga_filas (fila, ejercicio, mercado, instrumento, fecha_pago, secuencia, descripcion, factores, montos)
    SELECT p.fila, btrim(p.ejercicio)::smallint, btrim(p.mercado), upper(btrim(p.nemo)),
           make_date(substr(btrim(p.fec_pago), 7, 4)::int, substr(btrim(p.fec_pago), 4, 2)::int, substr(btrim(p.fec_pago), 1, 2)::int),
           btrim(p.sec_eve)::int, btrim(p.descripcion), r.factores, p.montos
      FROM r
     CROSS JOIN LATERAL (SELECT x.* FROM carga_preparacion x
                          WHERE x.carga_id = p_carga AND x.posicion = r.posicion AND x.fila = r.fila
                         OFFSET 0) p
     WHERE r.codigo IS NULL AND r.factores IS NOT NULL
       AND (SELECT e.n FROM e) = 0      -- con un error no se convierte ni se inserta ninguna fila
  )
  SELECT e.n INTO v_errores FROM e;

  IF v_errores > 0 THEN
    RAISE EXCEPTION 'CARGA_CON_ERRORES:%: la carga tiene errores; corrígelos y vuelve a intentarlo', v_errores
      USING ERRCODE = '22023';
  END IF;

  v_r := privado.grabar_filas_carga('MONTO', v_nombre, p_ruta);
  DELETE FROM carga_preparacion p WHERE p.carga_id = p_carga AND p.usuario_id = (SELECT auth.uid());
  RETURN v_r;
END $$;

-- ---------------------------------------------------------------------
-- 3 · Preparar un lote: la carga admite hasta 3.000 filas
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.preparar_lote_montos(p_carga uuid, p_inicio integer, p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_n        integer;
  v_total    integer;
  v_usuario  uuid;
  v_corredor integer;
BEGIN
  -- analista, arreglo no vacío, número de línea válido y sin repetir en el lote (su tope de
  -- 10.000 es el de factores; aquí manda el de 1.000 por lote y el de 3.000 por carga)
  PERFORM privado.verificar_filas_carga(p_filas);
  v_n := jsonb_array_length(p_filas);
  IF p_carga IS NULL THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:carga: falta el identificador de la carga' USING ERRCODE = '22023';
  END IF;
  IF v_n > 1000 THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:lote: un lote lleva hasta 1.000 filas' USING ERRCODE = '22023';
  END IF;
  IF p_inicio IS NULL OR p_inicio < 1 OR p_inicio + v_n - 1 > 3000 THEN
    RAISE EXCEPTION 'CARGA_DEMASIADO_GRANDE: la carga admite hasta 3.000 filas' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM carga_preparacion p WHERE p.carga_id = p_carga) THEN
    DELETE FROM carga_preparacion p
     WHERE p.usuario_id = (SELECT auth.uid())
       AND (p.carga_id <> p_carga OR p.creado_en < now() - interval '2 hours');
  END IF;

  -- Los mismos valores que los DEFAULT de la tabla, una vez por lote
  v_usuario := auth.uid();
  v_corredor := mi_corredor();

  BEGIN
    INSERT INTO carga_preparacion (carga_id, posicion, fila, usuario_id, corredor_id, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion, montos)
    SELECT p_carga, p_inicio + x.orden::int - 1, x.fila::int, v_usuario, v_corredor, x.ejercicio, x.mercado, x.nemo, x.fec_pago, x.sec_eve,
           x.descripcion, coalesce(x.montos, '{}'::jsonb)
      FROM ROWS FROM (jsonb_to_recordset(p_filas) AS (fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                                      sec_eve text, descripcion text, montos jsonb))
           WITH ORDINALITY AS x(fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion, montos, orden);
  EXCEPTION
    WHEN unique_violation THEN
      RAISE EXCEPTION 'CARGA_INVALIDA:fila: cada fila lleva su número de línea, sin repetir' USING ERRCODE = '22023';
    WHEN check_violation THEN
      RAISE EXCEPTION 'CARGA_INVALIDA:filas: una fila trae un campo demasiado largo' USING ERRCODE = '22023';
  END;

  SELECT count(*) INTO v_total FROM carga_preparacion p WHERE p.carga_id = p_carga;
  RETURN jsonb_build_object('recibidas', v_n, 'total', v_total);
END $$;

-- ===== 20261210160000_limite_carga_factores.sql =====
-- =====================================================================
-- HU-11 · Adenda 3 de D27: la carga por FACTORES admite hasta 3.000 filas,
-- igual que la de montos (adenda 17 de D31).
--
-- Con 10.000 filas del peor caso (30 factores con 8 decimales, descripción de
-- 200 caracteres; 8,44 MB por envío) validar_carga_factores no cumplía 5 s
-- por la API: 10,3 · 10,0 · 16,4 s en el servidor (mediana 10,3 s; 10-dic,
-- instancia Nano). El grabado sí cumplía: 24,2 s por SQL (meta 45 s).
--
-- Quién usa privado.verificar_filas_carga (pg_proc.prosrc, solo lectura, 10-dic):
--   · public.validar_carga_factores ...... factores → hereda el tope nuevo
--     (y grabar_carga_factores, que llama a validar_carga_factores)
--   · public.preparar_lote_montos ........ montos   → sus lotes son de 1.000 y
--     su carga de 3.000: nunca llega a este tope. Solo cambia su comentario,
--     que hablaba del tope de 10.000.
--   Ninguna otra función ni vista la usa.
-- Funciones vivas con 10000 en su cuerpo: verificar_filas_carga (el tope),
-- el comentario de preparar_lote_montos y privado.calculo_montos_lote, donde
-- solo coincide con 100000000 (la escala de 8 decimales): no es un límite.
--
-- Los cuerpos son los vivos (md5 de prosrc igual al de 20261206140000 y
-- 20261210140000, comparados el 10-dic); solo cambian el tope, su mensaje y
-- un comentario. CREATE OR REPLACE conserva dueño y permisos, pero NO los SET:
-- los reemplaza por los de esta definición, que repite los vivos
-- (verificar_filas_carga: search_path; preparar_lote_montos: search_path y
-- statement_timeout = '60s').
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1 · El tope de validar_carga_factores (y de grabar_carga_factores): 3.000
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.verificar_filas_carga(p_filas jsonb)
RETURNS void
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
  v_malas     boolean;
  v_distintas bigint;
BEGIN
  IF mi_corredor() IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede cargar calificaciones' USING ERRCODE = '42501';
  END IF;
  IF p_filas IS NULL OR jsonb_typeof(p_filas) <> 'array' OR jsonb_array_length(p_filas) = 0 THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:filas: se espera un arreglo con al menos una fila' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(p_filas) > 3000 THEN
    RAISE EXCEPTION 'CARGA_DEMASIADO_GRANDE: la carga admite hasta 3.000 filas' USING ERRCODE = '22023';
  END IF;
  SELECT bool_or(jsonb_typeof(e) <> 'object' OR coalesce(e ->> 'fila', '') !~ '^[1-9][0-9]{0,5}$'),
         count(DISTINCT e ->> 'fila')
    INTO v_malas, v_distintas
    FROM jsonb_array_elements(p_filas) e;
  IF v_malas OR v_distintas <> jsonb_array_length(p_filas) THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:fila: cada fila lleva su número de línea, sin repetir' USING ERRCODE = '22023';
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- 2 · preparar_lote_montos: el mismo cuerpo; solo el comentario del tope
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.preparar_lote_montos(p_carga uuid, p_inicio integer, p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_n        integer;
  v_total    integer;
  v_usuario  uuid;
  v_corredor integer;
BEGIN
  -- analista, arreglo no vacío, número de línea válido y sin repetir en el lote (su tope de
  -- 3.000 por llamada no alcanza a actuar: aquí mandan el de 1.000 por lote y el de 3.000 por carga)
  PERFORM privado.verificar_filas_carga(p_filas);
  v_n := jsonb_array_length(p_filas);
  IF p_carga IS NULL THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:carga: falta el identificador de la carga' USING ERRCODE = '22023';
  END IF;
  IF v_n > 1000 THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:lote: un lote lleva hasta 1.000 filas' USING ERRCODE = '22023';
  END IF;
  IF p_inicio IS NULL OR p_inicio < 1 OR p_inicio + v_n - 1 > 3000 THEN
    RAISE EXCEPTION 'CARGA_DEMASIADO_GRANDE: la carga admite hasta 3.000 filas' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM carga_preparacion p WHERE p.carga_id = p_carga) THEN
    DELETE FROM carga_preparacion p
     WHERE p.usuario_id = (SELECT auth.uid())
       AND (p.carga_id <> p_carga OR p.creado_en < now() - interval '2 hours');
  END IF;

  -- Los mismos valores que los DEFAULT de la tabla, una vez por lote
  v_usuario := auth.uid();
  v_corredor := mi_corredor();

  BEGIN
    INSERT INTO carga_preparacion (carga_id, posicion, fila, usuario_id, corredor_id, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion, montos)
    SELECT p_carga, p_inicio + x.orden::int - 1, x.fila::int, v_usuario, v_corredor, x.ejercicio, x.mercado, x.nemo, x.fec_pago, x.sec_eve,
           x.descripcion, coalesce(x.montos, '{}'::jsonb)
      FROM ROWS FROM (jsonb_to_recordset(p_filas) AS (fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                                      sec_eve text, descripcion text, montos jsonb))
           WITH ORDINALITY AS x(fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion, montos, orden);
  EXCEPTION
    WHEN unique_violation THEN
      RAISE EXCEPTION 'CARGA_INVALIDA:fila: cada fila lleva su número de línea, sin repetir' USING ERRCODE = '22023';
    WHEN check_violation THEN
      RAISE EXCEPTION 'CARGA_INVALIDA:filas: una fila trae un campo demasiado largo' USING ERRCODE = '22023';
  END;

  SELECT count(*) INTO v_total FROM carga_preparacion p WHERE p.carga_id = p_carga;
  RETURN jsonb_build_object('recibidas', v_n, 'total', v_total);
END $$;

-- ===== 20261211140000_bitacora_llave_indice.sql =====
-- =====================================================================
-- HU-03 · Bitácora del auditor: la página de solo UPDATE y la sesión vencida
--
-- Causa 1, la página de solo UPDATE (828 ms medidos por el Tech Lead):
--   Ningún UPDATE de la bitácora trae la llave en valor_nuevo (0 de 41.205),
--   así que bitacora_llave_vigente busca cada campo hacia atrás en la historia
--   de la calificación, leyendo el JSON de cada fila anterior hasta encontrarlo.
--   Son 4 búsquedas por fila (instrumento, mercado, ejercicio, secuencia) y su
--   costo crece con el largo de la historia (la calificación 170 tiene 72 UPDATE
--   después de su único INSERT). La función tiene SET search_path, por lo que
--   Postgres no la integra a la consulta: cada una de las 200 llamadas por página
--   es una consulta aparte que vuelve a evaluar la RLS de bitácora
--   (es_admin() y es_auditor() → mi_rol() → sesion_vigente()).
--
-- Causa 2, el 500 con la sesión vencida:
--   Si la RLS da falso, el filtro elimina cada fila del rango, pero el recorrido
--   del índice igual lee el rango completo antes de devolver 0 filas:
--   72.003 bloques y 33 s para 30 días (statement_timeout de authenticated: 8 s).
--
-- Corrección (sin tocar datos; la bitácora sigue inalterable y D17 no cambia):
--   1. Índice parcial ix_bitacora_calif_llave: solo las filas cuyo valor_nuevo
--      trae algún campo de la llave (los INSERT y los UPDATE que la cambian).
--      La búsqueda hacia atrás llega en 1 o 2 pasos en vez de recorrer la historia.
--   2. v_bitacora calcula la llave con subconsultas propias, con el mismo
--      predicado del índice, en vez de llamar a bitacora_llave_vigente: así la
--      RLS de bitácora se evalúa una vez por consulta y no 200 veces por página.
--      Mismas columnas, mismo orden, mismos tipos y misma regla D17:
--      164.648 comparaciones (41.162 UPDATE × 4 campos) contra la función
--      anterior en la copia restaurada, 0 diferencias.
--   3. v_bitacora corta al inicio si quien consulta no puede ver la bitácora:
--      «WHERE (SELECT es_admin()) OR (SELECT es_auditor())» no depende de la
--      fila, así que Postgres lo evalúa una sola vez (One-Time Filter) y, si da
--      falso, no recorre el índice. Es la misma condición de la política
--      bitacora_select, que sigue igual; la vista no agrega ni quita filas.
--   4. bitacora_llave_vigente lleva el mismo predicado del índice. Ya no la llama
--      la vista; queda como la regla de referencia de D17.
--
-- Mediciones como Jorge (auditor) en la copia restaurada (nuam-restauracion),
-- con la caché caliente, mejor de 3:
--   página de solo UPDATE (7 días)     4.350 bloques · 175 ms  →  1.122 bloques · 12,5 ms
--   UPDATE de la calificación 170      9.647 bloques · 238 ms  →  1.143 bloques · 11,3 ms
--   sesión no vigente (30 días)       72.003 bloques · 33,4 s  →      4 bloques · 1,2 ms
-- Pruebas: B3c, B3d y B3e (D17), B11 (calificación 170) y B12 (sesión no vigente)
-- en supabase/pruebas/pruebas_nube.sql.
-- =====================================================================

CREATE INDEX ix_bitacora_calif_llave ON public.bitacora (calificacion_id, id)
  WHERE valor_nuevo ?| array['instrumento', 'mercado', 'ejercicio', 'secuencia_evento'];

-- CREATE OR REPLACE conserva los permisos pero reemplaza los SET: se repite
-- SET search_path = '' (verificar proconfig después del push).
CREATE OR REPLACE FUNCTION public.bitacora_llave_vigente(p_fila public.bitacora, p_campo text)
RETURNS text
LANGUAGE sql STABLE PARALLEL SAFE SECURITY INVOKER SET search_path = '' AS $$
  SELECT coalesce(
    p_fila.valor_nuevo ->> p_campo,
    p_fila.valor_anterior ->> p_campo,
    (SELECT x.valor_nuevo ->> p_campo
       FROM public.bitacora x
      WHERE x.calificacion_id = p_fila.calificacion_id
        AND x.id < p_fila.id
        AND x.valor_nuevo ?| array['instrumento', 'mercado', 'ejercicio', 'secuencia_evento']
        AND x.valor_nuevo ? p_campo
      ORDER BY x.id DESC
      LIMIT 1))
$$;

REVOKE EXECUTE ON FUNCTION public.bitacora_llave_vigente(public.bitacora, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.bitacora_llave_vigente(public.bitacora, text) TO authenticated;

CREATE OR REPLACE VIEW public.v_bitacora WITH (security_invoker = true) AS
SELECT b.id,
       b.fecha_hora,
       b.accion,
       b.origen,
       b.calificacion_id,
       b.usuario_id,
       (SELECT u.nombre FROM public.usuarios u WHERE u.id = b.usuario_id)          AS usuario_nombre,
       b.corredor_id,
       (SELECT c.razon_social FROM public.corredores c WHERE c.id = b.corredor_id) AS corredor_nombre,
       coalesce(b.valor_nuevo ->> 'instrumento', b.valor_anterior ->> 'instrumento',
         (SELECT x.valor_nuevo ->> 'instrumento' FROM public.bitacora x
           WHERE x.calificacion_id = b.calificacion_id AND x.id < b.id
             AND x.valor_nuevo ?| array['instrumento', 'mercado', 'ejercicio', 'secuencia_evento']
             AND x.valor_nuevo ? 'instrumento'
           ORDER BY x.id DESC LIMIT 1))                                            AS instrumento,
       coalesce(b.valor_nuevo ->> 'mercado', b.valor_anterior ->> 'mercado',
         (SELECT x.valor_nuevo ->> 'mercado' FROM public.bitacora x
           WHERE x.calificacion_id = b.calificacion_id AND x.id < b.id
             AND x.valor_nuevo ?| array['instrumento', 'mercado', 'ejercicio', 'secuencia_evento']
             AND x.valor_nuevo ? 'mercado'
           ORDER BY x.id DESC LIMIT 1))                                            AS mercado,
       coalesce(b.valor_nuevo ->> 'ejercicio', b.valor_anterior ->> 'ejercicio',
         (SELECT x.valor_nuevo ->> 'ejercicio' FROM public.bitacora x
           WHERE x.calificacion_id = b.calificacion_id AND x.id < b.id
             AND x.valor_nuevo ?| array['instrumento', 'mercado', 'ejercicio', 'secuencia_evento']
             AND x.valor_nuevo ? 'ejercicio'
           ORDER BY x.id DESC LIMIT 1))::smallint                                  AS ejercicio,
       coalesce(b.valor_nuevo ->> 'secuencia_evento', b.valor_anterior ->> 'secuencia_evento',
         (SELECT x.valor_nuevo ->> 'secuencia_evento' FROM public.bitacora x
           WHERE x.calificacion_id = b.calificacion_id AND x.id < b.id
             AND x.valor_nuevo ?| array['instrumento', 'mercado', 'ejercicio', 'secuencia_evento']
             AND x.valor_nuevo ? 'secuencia_evento'
           ORDER BY x.id DESC LIMIT 1))::integer                                   AS secuencia_evento,
       public.json_numeros_exactos(b.valor_anterior)                               AS valor_anterior,
       public.json_numeros_exactos(b.valor_nuevo)                                  AS valor_nuevo
  FROM public.bitacora b
 WHERE (SELECT public.es_admin()) OR (SELECT public.es_auditor());

-- Los permisos se conservan con CREATE OR REPLACE; se repiten por claridad (20261209120000).
REVOKE ALL ON public.v_bitacora FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.v_bitacora TO authenticated;

-- ===== 20261212120000_quitar_llave_vigente.sql =====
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

-- ===== seed.sql =====
-- =====================================================================
-- Datos ficticios de prueba para el proyecto Supabase del equipo.
-- Nunca datos reales de inversionistas. Origen: docs/02_diseno/sql/03_datos_prueba.sql
--
-- Se aplica con:  npm run db:seed   (supabase db push --remote --include-seed)
--
-- ANTES de aplicarlo, crea estos 4 usuarios en el dashboard de Supabase
-- (Authentication → Users → Add user → Create new user, con "Auto Confirm User"):
--   maria.perez@corredorax.cl   analista · Corredora X
--   andres.soto@corredoray.cl   analista · Corredora Y
--   jorge.silva@nuam.example    auditor
--   paula.diaz@nuam.example     administrador (debe enrolar TOTP para obtener aal2)
-- Las contraseñas se eligen en el dashboard y NO se guardan en el repositorio.
-- Este script enlaza cada usuario por su correo; si falta alguno, se detiene.
--
-- Es idempotente: se puede ejecutar dos veces sin duplicar datos.
-- =====================================================================

DO $$
DECLARE
  v_faltan text;
BEGIN
  SELECT string_agg(e, ', ') INTO v_faltan
    FROM unnest(ARRAY['maria.perez@corredorax.cl', 'andres.soto@corredoray.cl',
                      'jorge.silva@nuam.example', 'paula.diaz@nuam.example']) AS e
   WHERE NOT EXISTS (SELECT 1 FROM auth.users u WHERE lower(u.email) = e);
  IF v_faltan IS NOT NULL THEN
    RAISE EXCEPTION 'SEED: faltan usuarios en Authentication → Users: %', v_faltan;
  END IF;
END $$;

INSERT INTO corredores (rut, razon_social) VALUES
  ('76.000.001-9', 'Corredora X'),
  ('76.000.002-7', 'Corredora Y')
ON CONFLICT (rut) DO NOTHING;

INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id, consentimiento_en)
SELECT a.id, s.rut, s.nombre, s.correo, s.rol::rol_usuario,
       (SELECT c.id FROM corredores c WHERE c.rut = s.rut_corredora), now()
  FROM (VALUES
    ('15.234.567-4', 'María Pérez', 'maria.perez@corredorax.cl', 'analista',      '76.000.001-9'),
    ('16.345.678-8', 'Andrés Soto', 'andres.soto@corredoray.cl', 'analista',      '76.000.002-7'),
    ('12.456.789-0', 'Jorge Silva', 'jorge.silva@nuam.example',  'auditor',       NULL),
    ('13.567.890-2', 'Paula Díaz',  'paula.diaz@nuam.example',   'administrador', NULL)
  ) AS s(rut, nombre, correo, rol, rut_corredora)
  JOIN auth.users a ON lower(a.email) = s.correo
ON CONFLICT (id) DO NOTHING;

-- Instrumentos y calificaciones oficiales de la Bolsa (filas del mockup del HDU)
INSERT INTO instrumentos (nemo, mercado, nombre) VALUES
  ('ADP', 'AC', 'ADP'), ('ADPCL', 'AC', 'ADP CL'), ('AGG', 'AC', 'AGG'), ('AIG', 'AC', 'AIG')
ON CONFLICT (nemo) DO NOTHING;

-- La bitácora registra a la administradora como autora de las calificaciones oficiales
SELECT set_config('request.jwt.claim.sub',
                  (SELECT id::text FROM usuarios WHERE correo = 'paula.diaz@nuam.example'), true);

INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
SELECT v.ejercicio, 'AC', v.nemo, v.fecha::date, v.sec, NULL, v.descripcion, 'SISTEMA',
       (SELECT id FROM usuarios WHERE correo = 'paula.diaz@nuam.example')
  FROM (VALUES
    (2025::smallint, 'ADP',   '2025-04-01', 133947, 'DIVIDENDO US$ 1,54'),
    (2025::smallint, 'ADPCL', '2025-04-01', 133948, 'DIVIDENDO INF US$ 1,54'),
    (2025::smallint, 'AGG',   '2025-03-06', 135010, 'DIVIDENDO US$ 0,304188'),
    (2025::smallint, 'AIG',   '2025-03-31', 134636, 'DIVIDENDO US$ 0,4')
  ) AS v(ejercicio, nemo, fecha, sec, descripcion)
ON CONFLICT ON CONSTRAINT uq_calificacion_llave DO NOTHING;

INSERT INTO factores (calificacion_id, columna, factor)
SELECT c.id, s.numero, 0
  FROM calificaciones c CROSS JOIN columnas_sii s
 WHERE c.corredor_id IS NULL
ON CONFLICT (calificacion_id, columna) DO NOTHING;
