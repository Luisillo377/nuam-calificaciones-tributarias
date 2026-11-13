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
