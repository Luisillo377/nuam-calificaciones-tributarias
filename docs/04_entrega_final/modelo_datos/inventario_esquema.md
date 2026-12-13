# Inventario del esquema de base de datos — nuam

- **Proyecto:** Mantenedor de Calificaciones Tributarias nuam (INACAP TIHV43)
- **Jira:** NUAM-69 (EVA 4, ítem 4 y sección 4.1 del informe final)
- **Fecha:** 12 de diciembre de 2026 (actualizado con migraciones #30 a #34)
- **Fuente de verdad:** las 34 migraciones de `supabase/migrations/`, desde `20261113202944_modelo.sql` hasta `20261212120000_quitar_llave_vigente.sql`.
- **Motor:** PostgreSQL (Supabase), con Row Level Security (RLS) habilitada en las 11 tablas permanentes del esquema `public`.

---

## 1. Resumen cuantitativo del esquema

| Elemento | Cantidad | Detalle |
|---|---|---|
| Tablas permanentes en `public` | **11** | `corredores`, `mercados`, `instrumentos`, `columnas_sii`, `usuarios`, `sesiones_actividad`, `cargas_masivas`, `carga_preparacion`, `calificaciones`, `factores`, `bitacora` |
| Tablas externas referenciadas (`auth`) | **2** | `auth.users`, `auth.sessions` (gestionadas por Supabase Auth) |
| Claves foráneas (FK) en `public` | **21** | 18 entre tablas de `public` (incluidas 3 autorreferencias) y 3 hacia el esquema `auth` |
| Tablas con RLS activa en `public` | **11** | 100 % de las tablas permanentes de `public` |
| Políticas RLS | **30 + 3** | **30** en `public` (incluidas 4 en `carga_preparacion`) + **3** adicionales en `storage.objects` (2) y `realtime.messages` (1) |
| Vistas en `public` | **3** | `v_grilla_calificaciones`, `v_calificaciones_vigentes`, `v_bitacora` (todas `security_invoker = true`) |
| Tipos ENUM en `public` | **2** | `rol_usuario`, `origen_calif` |
| Secuencias explícitas en `public` | **1** | `seq_evento_no_inscrito` (`START 100000809`) |
| Esquemas propios adicionales | **1** | `privado` (creado en `20261125120000`, solo funciones internas, no expuesto por la API) |

> **Nota sobre tablas temporales (`pg_temp`):** las funciones y triggers de carga masiva crean tablas temporales `ON COMMIT DROP` que existen únicamente durante la transacción (`pg_temp.carga_filas`, `pg_temp.suma_factores_cola`, `pg_temp.suma_factores_en_curso` y `pg_temp.bitacora_insert_cola`). No forman parte del esquema permanente `public`.

---

## 2. Tipos enumerados (`ENUM`) en `public`

| Tipo | Valores permitidos | Migración |
|---|---|---|
| `public.rol_usuario` | `'analista'`, `'administrador'`, `'auditor'` | `20261113202944_modelo.sql` |
| `public.origen_calif` | `'SISTEMA'`, `'MANUAL'`, `'ARCHIVO'` | `20261113202944_modelo.sql` |

---

## 3. Tablas de Supabase Auth referenciadas (`auth`)

Estas tablas son administradas por Supabase Auth (no se definen en `supabase/migrations/`, pero reciben claves foráneas desde `public`):

- **`auth.users`**: almacena las credenciales y metadatos de autenticación de cada cuenta (`id uuid PK`, `email`, contraseña cifrada, `created_at`, etc.). Es referenciada por `public.usuarios.id` (`ON DELETE RESTRICT`) y `public.sesiones_actividad.usuario_id` (`ON DELETE CASCADE`).
- **`auth.sessions`**: almacena las sesiones activas emitidas por Supabase Auth (`id uuid PK`, `user_id uuid -> auth.users.id`, `not_after`, etc.). Es referenciada por `public.sesiones_actividad.session_id` (`ON DELETE CASCADE`) y consultada por `public.sesion_vigente()`.

---

## 4. Tablas permanentes del esquema `public`

### Grupo A · Catálogos

#### 4.1 `public.corredores`
Catálogo de corredoras de bolsa autorizadas. RLS activa.

| Columna | Tipo | NOT NULL | DEFAULT | Notas |
|---|---|---|---|---|
| `id` | `serial` (`integer`) | Sí | secuencia serial | Clave primaria |
| `rut` | `varchar(12)` | Sí | — | RUT chileno canónico (`XX.XXX.XXX-X`) |
| `razon_social` | `varchar(120)` | Sí | — | Razón social de la corredora |
| `activo` | `boolean` | Sí | `true` | Estado de vigencia |

- **PK:** `(id)`
- **FK:** ninguna
- **UNIQUE:** `(rut)`
- **CHECK:**
  - `ck_corredores_rut`: `public.rut_valido(rut)` (agregada en `20261115205420_cuentas.sql`)

#### 4.2 `public.mercados`
Catálogo de mercados financieros y su declaración jurada SII asociada. RLS activa.

| Columna | Tipo | NOT NULL | DEFAULT | Notas |
|---|---|---|---|---|
| `codigo` | `char(2)` | Sí | — | Código de 2 caracteres (p. ej. `'AC'`) |
| `nombre` | `varchar(30)` | Sí | — | Nombre del mercado |
| `declaracion` | `varchar(6)` | Sí | — | Declaración jurada asociada |
| `calculo_automatico` | `boolean` | Sí | `false` | Habilita cálculo automático por montos (`true` para `'AC'`) |

- **PK:** `(codigo)`
- **FK:** ninguna
- **UNIQUE:** solo PK
- **CHECK:**
  - `declaracion IN ('DJ1949', 'DJ1922')`

#### 4.3 `public.instrumentos`
Catálogo de instrumentos financieros por mercado. RLS activa.

| Columna | Tipo | NOT NULL | DEFAULT | Notas |
|---|---|---|---|---|
| `nemo` | `varchar(20)` | Sí | — | Nemotécnico del instrumento |
| `mercado` | `char(2)` | Sí | — | Mercado al que pertenece |
| `nombre` | `varchar(120)` | No | — | Descripción/nombre del instrumento |
| `inscrito` | `boolean` | Sí | `true` | `false` si fue creado como instrumento no inscrito |

- **PK:** `(nemo)`
- **FK:**
  - `mercado` → `public.mercados (codigo)` `ON UPDATE CASCADE ON DELETE RESTRICT`
- **UNIQUE:** solo PK
- **CHECK:** ninguno

#### 4.4 `public.columnas_sii`
Catálogo oficial de las 30 columnas tributarias del SII (factores y créditos, columnas 8 a 37). RLS activa.

| Columna | Tipo | NOT NULL | DEFAULT | Notas |
|---|---|---|---|---|
| `numero` | `smallint` | Sí | — | Número oficial de columna (8 a 37) |
| `nombre_oficial` | `varchar(160)` | Sí | — | Glosa oficial SII |
| `tipo` | `varchar(8)` | Sí | — | Clasificación de la columna |
| `en_suma_validacion` | `boolean` | Sí | `false` | `true` para columnas 8 a 16 (regla Σ F8–F16 ≤ 1) |

- **PK:** `(numero)`
- **FK:** ninguna
- **UNIQUE:** solo PK
- **CHECK:**
  - `numero BETWEEN 8 AND 37`
  - `tipo IN ('FACTOR', 'CREDITO')`

---

### Grupo B · Usuarios y seguridad

#### 4.5 `public.usuarios`
Perfil maestro de cada usuario del sistema, en relación 1:1 con `auth.users`. Incluye trazabilidad de creación, consentimiento (Ley 19.628) y desactivación lógica (las cuentas no se borran). RLS activa.

| Columna | Tipo | NOT NULL | DEFAULT | Notas |
|---|---|---|---|---|
| `id` | `uuid` | Sí | — | Mismo UUID que `auth.users.id` |
| `rut` | `varchar(12)` | Sí | — | RUT chileno canónico |
| `nombre` | `varchar(100)` | Sí | — | Nombre completo |
| `correo` | `varchar(120)` | Sí | — | Correo institucional |
| `rol` | `rol_usuario` | Sí | — | `'analista'`, `'administrador'` o `'auditor'` |
| `corredor_id` | `integer` | No | — | Obligatorio para analista; `NULL` para administrador y auditor |
| `activo` | `boolean` | Sí | `true` | `false` cuando la cuenta fue desactivada |
| `consentimiento_en` | `timestamptz` | No | — | Fecha/hora de aceptación de bitácora (primer ingreso) |
| `creado_en` | `timestamptz` | Sí | `now()` | Fecha/hora de alta |
| `creado_por` | `uuid` | No | `auth.uid()` | Agregada en `20261115205420_cuentas.sql` (`NULL` en usuarios del seed) |
| `desactivado_en` | `timestamptz` | No | — | Agregada en `20261115205420_cuentas.sql` |
| `desactivado_por` | `uuid` | No | — | Agregada en `20261115205420_cuentas.sql` |

- **PK:** `(id)`
- **FK:**
  - `id` → `auth.users (id)` `ON DELETE RESTRICT`
  - `corredor_id` → `public.corredores (id)` `ON DELETE RESTRICT`
  - `creado_por` → `public.usuarios (id)` `ON DELETE RESTRICT` (agregada en `20261115205420_cuentas.sql`)
  - `desactivado_por` → `public.usuarios (id)` `ON DELETE RESTRICT` (agregada en `20261115205420_cuentas.sql`)
- **UNIQUE:** `(rut)`
- **CHECK:**
  - `ck_usuarios_corredor`: `(rol = 'analista') = (corredor_id IS NOT NULL)`
  - `ck_usuarios_rut`: `public.rut_valido(rut)` (agregada en `20261115205420_cuentas.sql`)
  - `ck_usuarios_desactivacion`: `(activo AND desactivado_en IS NULL AND desactivado_por IS NULL) OR (NOT activo AND desactivado_en IS NOT NULL AND desactivado_por IS NOT NULL)` (agregada en `20261115205420_cuentas.sql`)
- **Índices:** `ix_usuarios_corredor (corredor_id)`

#### 4.6 `public.sesiones_actividad`
Control de sesión única por usuario y expiración por inactividad de 30 minutos (D12). Creada en `20261113223749_sesion_unica_inactividad.sql`. RLS activa y todos los privilegios revocados para `PUBLIC`, `anon` y `authenticated` (solo acceden funciones `SECURITY DEFINER`).

| Columna | Tipo | NOT NULL | DEFAULT | Notas |
|---|---|---|---|---|
| `session_id` | `uuid` | Sí | — | Identificador de sesión de `auth.sessions` |
| `usuario_id` | `uuid` | Sí | — | Usuario propietario de la sesión |
| `creada_en` | `timestamptz` | Sí | `now()` | Inicio de actividad registrada |
| `ultima_actividad` | `timestamptz` | Sí | `now()` | Última acción real del usuario |
| `navegador` | `varchar(80)` | No | — | Descripción del navegador |

- **PK:** `(session_id)`
- **FK:**
  - `session_id` → `auth.sessions (id)` `ON DELETE CASCADE`
  - `usuario_id` → `auth.users (id)` `ON DELETE CASCADE`
- **UNIQUE:** solo PK
- **CHECK:** ninguno
- **Índices:** `ix_sesiones_actividad_usuario (usuario_id)`

---

### Grupo C · Cargas CSV

#### 4.7 `public.cargas_masivas`
Registro de cada carga masiva de archivo CSV (por factores o por montos), vinculada al archivo original almacenado en el bucket privado `cargas-csv` de Supabase Storage. RLS activa.

| Columna | Tipo | NOT NULL | DEFAULT | Notas |
|---|---|---|---|---|
| `id` | `bigint` | Sí | `GENERATED ALWAYS AS IDENTITY` | Clave primaria |
| `tipo` | `varchar(6)` | Sí | — | `'FACTOR'` o `'MONTO'` |
| `nombre_archivo` | `varchar(200)` | Sí | — | Nombre original del CSV |
| `ruta_storage` | `text` | Sí | — | Ruta en bucket `cargas-csv`: `{corredor_id}/{archivo}` o `bolsa/{archivo}` |
| `filas_total` | `integer` | Sí | — | Total de filas procesadas |
| `filas_error` | `integer` | Sí | `0` | Cantidad de filas con error |
| `estado` | `varchar(10)` | Sí | — | `'VALIDADA'`, `'GRABADA'` o `'RECHAZADA'` |
| `usuario_id` | `uuid` | Sí | — | Usuario que ejecutó la carga |
| `corredor_id` | `integer` | No | — | Corredora propietaria; `NULL` = carga oficial de la Bolsa |
| `creado_en` | `timestamptz` | Sí | `now()` | Fecha/hora de la carga |

- **PK:** `(id)`
- **FK:**
  - `usuario_id` → `public.usuarios (id)` `ON DELETE RESTRICT`
  - `corredor_id` → `public.corredores (id)` `ON DELETE RESTRICT`
- **UNIQUE:** solo PK
- **CHECK:**
  - `tipo IN ('FACTOR', 'MONTO')`
  - `filas_total >= 0`
  - `filas_error >= 0`
  - `estado IN ('VALIDADA', 'GRABADA', 'RECHAZADA')`
- **Índices:** `ix_cargas_corredor (corredor_id)`, `ix_cargas_usuario (usuario_id)`

#### 4.8 `public.carga_preparacion`
Tabla de preparación por lotes para la carga masiva de montos (HU-13 · Z-13, creada en `20261208120000_carga_montos_por_lotes.sql` y acotada a 3.000 filas en `20261210140000_limite_carga_montos.sql`, D31 adenda 17; la carga por factores quedó también en 3.000 filas en `20261210160000_limite_carga_factores.sql`, D27 adenda 3, unificando el tope para ambas cargas). Almacena temporalmente las filas enviadas en lotes de hasta 1.000 para revisar y paginar sin transferir un único JSON gigante; se limpia al grabar, al iniciar una carga nueva del mismo analista, tras 2 horas o al descartar. RLS activa con 4 políticas (`prep_select`, `prep_insert`, `prep_update`, `prep_delete`: solo el analista dueño en su corredora).

| Columna | Tipo | NOT NULL | DEFAULT | Notas |
|---|---|---|---|---|
| `carga_id` | `uuid` | Sí | — | Identificador de la carga en preparación (parte de PK) |
| `posicion` | `integer` | Sí | — | Posición secuencial en el archivo `1..3000` (parte de PK; acotada en migración #31) |
| `fila` | `integer` | Sí | — | Número de línea en el CSV (`1..999999`) |
| `usuario_id` | `uuid` | Sí | `auth.uid()` | Analista propietario de la carga en preparación |
| `corredor_id` | `integer` | Sí | `public.mi_corredor()` | Corredora del analista |
| `ejercicio` | `text` | No | — | Texto crudo del archivo (máx. 1.000 caracteres) |
| `mercado` | `text` | No | — | Texto crudo del archivo (máx. 1.000 caracteres) |
| `nemo` | `text` | No | — | Texto crudo del archivo (máx. 1.000 caracteres) |
| `fec_pago` | `text` | No | — | Texto crudo del archivo (máx. 1.000 caracteres) |
| `sec_eve` | `text` | No | — | Texto crudo del archivo (máx. 1.000 caracteres) |
| `descripcion` | `text` | No | — | Texto crudo del archivo (máx. 1.000 caracteres) |
| `montos` | `jsonb` | Sí | — | Objeto JSONB con montos crudos (`<= 8.192` bytes) |
| `errores` | `jsonb` | No | — | Errores detectados por `revisar_carga_preparada` (`NULL` = sin errores) |
| `creado_en` | `timestamptz` | Sí | `now()` | Fecha/hora de preparación del lote |

- **PK:** `(carga_id, posicion)`
- **FK:**
  - `usuario_id` → `public.usuarios (id)` `ON DELETE CASCADE`
  - `corredor_id` → `public.corredores (id)` `ON DELETE CASCADE`
- **UNIQUE:** `(carga_id, fila)`
- **CHECK:**
  - `carga_preparacion_posicion_check`: `posicion BETWEEN 1 AND 3000` (actualizada desde `1..10000` en `20261210140000_limite_carga_montos.sql`; restricción del plan Free de Supabase, unificada también en 3.000 filas para la carga por factores en `20261210160000_limite_carga_factores.sql`)
  - `fila BETWEEN 1 AND 999999`
  - `length(ejercicio) <= 1000`, `length(mercado) <= 1000`, `length(nemo) <= 1000`, `length(fec_pago) <= 1000`, `length(sec_eve) <= 1000`, `length(descripcion) <= 1000`
  - `pg_column_size(montos) <= 8192`
- **Índices:** `carga_preparacion_usuario (usuario_id, creado_en)`, `carga_preparacion_corredor (corredor_id)`

---

### Grupo D · Calificaciones y factores

#### 4.9 `public.calificaciones`
Entidad central del sistema: cabecera de cada calificación tributaria (tanto versiones oficiales de la Bolsa con `corredor_id IS NULL` como registros propios o ajustes locales de cada corredora). RLS activa.

| Columna | Tipo | NOT NULL | DEFAULT | Notas |
|---|---|---|---|---|
| `id` | `bigint` | Sí | `GENERATED ALWAYS AS IDENTITY` | Clave primaria |
| `ejercicio` | `smallint` | Sí | — | Año tributario (2000 a 2100) |
| `mercado` | `char(2)` | Sí | — | Código de mercado |
| `instrumento` | `varchar(20)` | Sí | — | Nemotécnico del instrumento |
| `fecha_pago` | `date` | Sí | — | Fecha de pago del evento |
| `secuencia_evento` | `integer` | Sí | — | Secuencia del evento (> 0; `> 10.000` si no inscrito) |
| `corredor_id` | `integer` | No | — | `NULL` = calificación oficial publicada por la Bolsa |
| `descripcion` | `varchar(200)` | Sí | — | Descripción del evento |
| `isfut` | `boolean` | Sí | `false` | Indicador ISFUT |
| `factor_actualizacion` | `numeric(18,8)` | Sí | `0` | Factor de actualización |
| `origen` | `origen_calif` | Sí | — | `'SISTEMA'`, `'MANUAL'` o `'ARCHIVO'` |
| `calificacion_oficial_id` | `bigint` | No | — | Si no es `NULL`, referencia a la oficial que esta fila ajusta localmente |
| `carga_id` | `bigint` | No | — | Carga masiva que originó la fila (si `origen = 'ARCHIVO'`) |
| `creado_por` | `uuid` | Sí | — | Usuario creador |
| `creado_en` | `timestamptz` | Sí | `now()` | Fecha/hora de creación |
| `modificado_en` | `timestamptz` | No | — | Actualizada por triggers en cambios de cabecera o factores |

- **PK:** `(id)`
- **FK:**
  - `mercado` → `public.mercados (codigo)` `ON UPDATE CASCADE ON DELETE RESTRICT`
  - `instrumento` → `public.instrumentos (nemo)` `ON UPDATE CASCADE ON DELETE RESTRICT`
  - `corredor_id` → `public.corredores (id)` `ON DELETE RESTRICT`
  - `calificacion_oficial_id` → `public.calificaciones (id)` `ON DELETE RESTRICT`
  - `carga_id` → `public.cargas_masivas (id)` `ON DELETE RESTRICT`
  - `creado_por` → `public.usuarios (id)` `ON DELETE RESTRICT`
- **UNIQUE:**
  - `uq_calificacion_llave`: `UNIQUE NULLS NOT DISTINCT (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id)`
- **CHECK:**
  - `ejercicio BETWEEN 2000 AND 2100`
  - `secuencia_evento > 0`
  - `ck_ajuste_local`: `calificacion_oficial_id IS NULL OR corredor_id IS NOT NULL`
  - `ck_origen_archivo`: `(origen = 'ARCHIVO') = (carga_id IS NOT NULL)`
- **Índices:**
  - `ix_calif_filtros (corredor_id, mercado, ejercicio)`
  - `ix_calif_oficial (calificacion_oficial_id) WHERE calificacion_oficial_id IS NOT NULL`
  - `ix_calif_instrumento (instrumento)`
  - `ix_calif_creado_por (creado_por)`
  - `ix_calif_carga (carga_id) WHERE carga_id IS NOT NULL`

#### 4.10 `public.factores`
Detalle en composición 1:N de los montos (opcionales, solo en ingreso/carga por montos) y factores tributarios (columnas 8 a 37) pertenecientes a cada calificación. RLS activa.

| Columna | Tipo | NOT NULL | DEFAULT | Notas |
|---|---|---|---|---|
| `calificacion_id` | `bigint` | Sí | — | Calificación padre (parte de PK) |
| `columna` | `smallint` | Sí | — | Columna SII 8 a 37 (parte de PK) |
| `monto` | `numeric(18,8)` | No | — | Monto base (`NULL` si fue ingresada por factores) |
| `factor` | `numeric(18,8)` | Sí | — | Factor resultante entre 0 y 1 |

- **PK:** `(calificacion_id, columna)`
- **FK:**
  - `calificacion_id` → `public.calificaciones (id)` `ON DELETE CASCADE`
  - `columna` → `public.columnas_sii (numero)` `ON DELETE RESTRICT`
- **UNIQUE:** solo PK compuesta
- **CHECK:**
  - `factor BETWEEN 0 AND 1`
- **Restricción por trigger diferido (`DEFERRABLE INITIALLY DEFERRED`):**
  - `ct_validar_suma_factores` (`tg_validar_suma_factores()`): garantiza que la suma de `factor` para las columnas con `columnas_sii.en_suma_validacion = true` (columnas 8 a 16) sea `<= 1` (SQLSTATE `23514`).

---

### Grupo E · Bitácora

#### 4.11 `public.bitacora`
Registro inalterable de solo inserción (`append-only`, RNF-05) que audita todo `INSERT`, `UPDATE` y `DELETE` sobre `calificaciones` y `UPDATE` sobre `factores`. Solo se escribe mediante triggers `SECURITY DEFINER`; `UPDATE`, `DELETE` y `TRUNCATE` están bloqueados por privilegios (`REVOKE`) y por triggers (`tr_bitacora_inalterable` y `tr_bitacora_sin_truncate`). RLS activa (lectura solo para administrador y auditor).

| Columna | Tipo | NOT NULL | DEFAULT | Notas |
|---|---|---|---|---|
| `id` | `bigint` | Sí | `GENERATED ALWAYS AS IDENTITY` | Clave primaria |
| `fecha_hora` | `timestamptz` | Sí | `now()` | Marca temporal del evento |
| `usuario_id` | `uuid` | No | — | Usuario que realizó la operación (`auth.uid()`) |
| `corredor_id` | `integer` | No | — | Corredora afectada (`NULL` si es oficial de la Bolsa) |
| `accion` | `varchar(6)` | Sí | — | `'INSERT'`, `'UPDATE'` o `'DELETE'` |
| `origen` | `origen_calif` | No | — | Origen de la calificación (`'SISTEMA'`, `'MANUAL'`, `'ARCHIVO'`) |
| `calificacion_id` | `bigint` | No | — | **Sin FK a propósito:** el registro sobrevive si la calificación se elimina |
| `valor_anterior` | `jsonb` | No | — | Foto o campos previos (en `UPDATE` y `DELETE`) |
| `valor_nuevo` | `jsonb` | No | — | Foto o campos nuevos (en `INSERT` y `UPDATE`) |

- **PK:** `(id)`
- **FK:**
  - `usuario_id` → `public.usuarios (id)` `ON DELETE RESTRICT`
  - `corredor_id` → `public.corredores (id)` `ON DELETE RESTRICT`
- **UNIQUE:** solo PK
- **CHECK:**
  - `accion IN ('INSERT', 'UPDATE', 'DELETE')`
- **Índices:**
  - `ix_bitacora_calif_id (calificacion_id, id)` (reemplazó a `ix_bitacora_calif` en `20261114024232_bitacora_consulta.sql`)
  - `ix_bitacora_calif_llave (calificacion_id, id) WHERE valor_nuevo ?| array['instrumento', 'mercado', 'ejercicio', 'secuencia_evento']` (índice parcial agregado en `20261211140000_bitacora_llave_indice.sql` para resolver la llave vigente en `v_bitacora`)
  - `ix_bitacora_fecha_id (fecha_hora DESC, id DESC) INCLUDE (accion, corredor_id, usuario_id, calificacion_id)` (índice cubriente que reemplazó a `ix_bitacora_fecha` en `20261209120000_bitacora_conteo_sin_fila.sql`)
  - `ix_bitacora_usuario (usuario_id)`
  - `ix_bitacora_corredor (corredor_id)`
  - *Desviación documentada del EV2 (`01_modelo.sql`):* el índice GIN `ix_bitacora_jsonb (valor_nuevo jsonb_path_ops)` fue eliminado en `20261210120000_carga_bitacora_en_bloque.sql` (D31 adenda 16 §7) por registrar 0 usos, ocupar ~100 MB y triplicar el tiempo del `INSERT` en bloque en bitácora.

---

## 5. Vistas en `public` (no son tablas)

Todas las vistas usan `WITH (security_invoker = true)`, por lo que respetan las políticas RLS del usuario que las consulta, y conceden únicamente `SELECT` al rol `authenticated` (sin privilegios para `PUBLIC` ni `anon`).

| Vista | Origen y propósito | Columnas expuestas | Migraciones |
|---|---|---|---|
| `public.v_grilla_calificaciones` | Pivota los 30 factores de `factores` (columnas 8 a 37) en una sola fila por calificación usando `LEFT JOIN LATERAL` para optimizar paginación y filtros. | `id`, `ejercicio`, `mercado`, `instrumento`, `fecha_pago` (texto `DD-MM-YYYY`), `descripcion`, `secuencia_evento`, `origen`, `isfut`, `factor_actualizacion`, `corredor_id`, `f08` … `f37` | Creada en `20261113202950`, optimizada con `LATERAL` en `20261122230000` |
| `public.v_calificaciones_vigentes` | Extiende `v_grilla_calificaciones` ocultando la calificación oficial (`corredor_id IS NULL`) cuando la corredora del analista ya tiene un ajuste local sobre ella (RF-08). Agrega la fecha real para ordenamiento. | Todas las de `v_grilla_calificaciones`, más `calificacion_oficial_id`, `es_ajuste_local` (`boolean`) y `fecha_pago_orden` (`date`) | Creada en `20261114020624`, columna `fecha_pago_orden` en `20261122150000`, solo `SELECT` en `20261123120000` |
| `public.v_bitacora` | Consulta enriquecida y autosuficiente de `bitacora` con subconsultas escalares a `usuarios` y `corredores` (reemplazaron a los `LEFT JOIN` en `20261209120000` para resolver conteos con *Index Only Scan*), reconstruyendo la llave vigente (D17) con subconsultas propias sobre el índice parcial `ix_bitacora_calif_llave` (desde `20261211140000`; antes, con la función `bitacora_llave_vigente()`, eliminada en `20261212120000`), cortando al inicio si quien consulta no es administrador ni auditor, y formateando los números del JSONB como texto exacto con `json_numeros_exactos()`. | `id`, `fecha_hora`, `accion`, `origen`, `calificacion_id`, `usuario_id`, `usuario_nombre`, `corredor_id`, `corredor_nombre`, `instrumento`, `mercado`, `ejercicio`, `secuencia_evento`, `valor_anterior`, `valor_nuevo` | Creada en `20261114024232`, solo `SELECT` en `20261123120000`, optimizada con subconsultas escalares en `20261209120000`; llave con subconsultas propias y corte al inicio en `20261211140000` |

---

## 6. Evolución por migración (las 34 migraciones en orden)

| # | Archivo de migración | Cambios en el esquema (tablas, columnas, restricciones, vistas, índices y lógica relevante) |
|---|---|---|
| 1 | `20261113202944_modelo.sql` | Crea los tipos `rol_usuario` y `origen_calif`; crea 9 tablas (`corredores`, `mercados`, `instrumentos`, `columnas_sii`, `usuarios`, `cargas_masivas`, `calificaciones`, `factores`, `bitacora`) con sus PK, 15 FK iniciales, UNIQUE (`uq_calificacion_llave`, `rut`), CHECK y 5 índices iniciales (`ix_calif_filtros`, `ix_calif_oficial`, `ix_bitacora_calif`, `ix_bitacora_fecha`, `ix_bitacora_jsonb`). |
| 2 | `20261113202950_logica.sql` | Crea secuencia `seq_evento_no_inscrito`; funciones `calcular_factores`, `ingresar_por_montos`, `fn_foto_calificacion`; triggers de suma (`ct_validar_suma_factores`) y bitácora (`ct_bitacora_insert`, `tr_bitacora_delete`, `tr_calificacion_update`, `tr_bitacora_factor_update`, `tr_bitacora_inalterable`); crea la vista `v_grilla_calificaciones`. |
| 3 | `20261113202957_catalogos.sql` | DML de referencia: inserta el mercado `'AC'` en `mercados` y las 30 columnas (8 a 37) en `columnas_sii`. Sin cambios DDL. |
| 4 | `20261113203003_seguridad_rls.sql` | Habilita RLS en las 9 tablas iniciales; crea funciones de rol (`mi_corredor`, `mi_rol`, `es_admin`, `es_auditor`, `es_analista`), políticas RLS en tablas y en `storage.objects`; crea el bucket privado `cargas-csv`; ajusta privilegios base y revoca `EXECUTE` a `anon`. |
| 5 | `20261113205140_endurecimiento_advisors.sql` | Endurece `EXECUTE` y `search_path`; divide `fact_write` en 3 políticas (`fact_insert`, `fact_update`, `fact_delete`); agrega 8 índices en FK (`ix_calif_instrumento`, `ix_calif_creado_por`, `ix_calif_carga`, `ix_bitacora_usuario`, `ix_bitacora_corredor`, `ix_cargas_corredor`, `ix_cargas_usuario`, `ix_usuarios_corredor`). |
| 6 | `20261113212917_sesion_vigente.sql` | Crea `sesion_vigente()` (consulta `auth.sessions`); actualiza `mi_corredor()`, `mi_rol()` y la política `usuarios_select`. Sin cambios en tablas. |
| 7 | `20261113213734_consentimiento.sql` | Crea la función `registrar_consentimiento()` que actualiza `usuarios.consentimiento_en` de forma idempotente. Sin cambios en tablas. |
| 8 | `20261113223749_sesion_unica_inactividad.sql` | **Crea la 10.ª tabla:** `public.sesiones_actividad` (con PK/FK `session_id -> auth.sessions`, FK `usuario_id -> auth.users`, índice `ix_sesiones_actividad_usuario`, RLS activa y `REVOKE ALL`); crea `limite_inactividad()` y `registrar_actividad()`; actualiza `sesion_vigente()`. |
| 9 | `20261114020624_ajuste_local_corredora.sql` | Crea la función `ajustar_calificacion_oficial()` y la **2.ª vista** `public.v_calificaciones_vigentes`. Sin cambios en tablas. |
| 10 | `20261114024232_bitacora_consulta.sql` | Agrega trigger `tr_bitacora_sin_truncate`; crea `bitacora_llave_vigente()` y `json_numeros_exactos()`; crea la **3.ª vista** `public.v_bitacora`; reemplaza `ix_bitacora_calif` por el índice compuesto `ix_bitacora_calif_id (calificacion_id, id)`. |
| 11 | `20261115205420_cuentas.sql` | **Altera `public.usuarios` y `public.corredores`:** crea `rut_valido()`; agrega `ck_usuarios_rut` y `ck_corredores_rut`; agrega a `usuarios` las columnas `creado_por` (FK a `usuarios.id`), `desactivado_en` y `desactivado_por` (FK a `usuarios.id`) y la restricción `ck_usuarios_desactivacion`; crea `admin_desactivar_usuario()` y `admin_cerrar_sesiones()`; revoca `UPDATE` directo en `usuarios` y restringe `INSERT` a 6 columnas. |
| 12 | `20261116200610_search_path_vacio.sql` | Redefine 11 funciones `SECURITY DEFINER` de `public` fijando `search_path = ''` con nombres calificados. Sin cambios en tablas ni vistas. |
| 13 | `20261122150000_consulta_calificaciones.sql` | **Altera la vista `v_calificaciones_vigentes`** agregando la columna `fecha_pago_orden` (`date`); crea trigger `tr_calificaciones_aviso` (`tg_calificaciones_aviso()`) y política `calif_aviso_select` en `realtime.messages`. Sin cambios en tablas. |
| 14 | `20261122230000_grilla_pivote_por_fila.sql` | Redefine `v_grilla_calificaciones` cambiando `GROUP BY` por `LEFT JOIN LATERAL` (mismas columnas y tipos). Sin cambios en tablas. |
| 15 | `20261123120000_vistas_solo_select.sql` | Revoca privilegios sobrantes y deja únicamente `SELECT` para `authenticated` en `v_calificaciones_vigentes` y `v_bitacora`. Sin cambios en tablas ni columnas. |
| 16 | `20261123180000_ingreso_por_montos.sql` | Agrega `validar_montos()` y endurece `calcular_factores()` e `ingresar_por_montos()`. Sin cambios en tablas ni vistas. |
| 17 | `20261125120000_ingreso_por_factores.sql` | Crea el esquema interno **`privado`**; crea `privado.preparar_calificacion()`, `validar_factores()` e `ingresar_por_factores()`. Sin cambios en tablas ni vistas. |
| 18 | `20261127120000_modificar_eliminar.sql` | Agrega funciones de edición y eliminación (`privado.obtener_ajuste`, `modificar_por_montos`, `modificar_por_factores`, `eliminar_calificacion`, etc.). Sin cambios en tablas ni vistas. |
| 19 | `20261201120000_carga_factores_csv.sql` | Agrega validadores en `privado`, `validar_carga_factores()` y `grabar_carga_factores()` (usa tabla temporal `pg_temp.carga_filas`); reemplaza `tr_calificaciones_aviso` por 6 triggers `FOR EACH STATEMENT` en `calificaciones` y `factores`. Sin cambios en tablas permanentes ni vistas. |
| 20 | `20261203120000_ingreso_rechaza_llave_oficial.sql` | Actualiza `privado.preparar_calificacion()` para rechazar ingreso manual con llave de oficial existente. Sin cambios en tablas ni vistas. |
| 21 | `20261203180000_publicar_oficiales.sql` | Agrega `publicar_por_montos()`, `publicar_por_factores()`, `privado.vincular_propias()` (`SECURITY DEFINER`) y funciones de corrección/retiro de oficiales. Sin cambios en tablas ni vistas. |
| 22 | `20261205120000_carga_montos_csv.sql` | Agrega validadores/cálculo de montos con mayor resto (F8–F19), `previsualizar_carga_montos()`, `grabar_carga_montos()` y `privado.grabar_filas_carga()`. Sin cambios en tablas permanentes ni vistas. |
| 23 | `20261206120000_calculo_montos_lote.sql` | Optimización Z-7: agrega `privado.calculo_montos_lote()`, `privado.revisar_carga_montos()` y `privado.cargar_filas_carga()` usando tablas temporales `ON COMMIT DROP`. Sin cambios en tablas permanentes ni vistas. |
| 24 | `20261206130000_suma_bitacora_por_conjunto.sql` | Optimización Z-8: redefine `tg_validar_suma_factores()` y `tg_bitacora_insert()` con colas temporales en `pg_temp`, y agrega 4 triggers `FOR EACH STATEMENT` (`tr_factores_suma_inicio`, `tr_factores_suma_cola_insert`, `tr_factores_suma_cola_update`, `tr_calificaciones_bitacora_cola`). Sin cambios en tablas permanentes ni vistas. |
| 25 | `20261206140000_vista_previa_montos.sql` | Optimización Z-9: mejora `privado.calculo_montos_lote()`, `privado.revisar_carga_montos()`, `privado.errores_cabecera_lote()` y `previsualizar_carga_montos()`. Sin cambios en tablas ni vistas. |
| 26 | `20261206150000_carga_filas_una_lectura.sql` | Optimización Z-11: redefine `grabar_carga_montos()` para llenar `pg_temp.carga_filas` en una sola lectura sin `carga_revision`. Sin cambios en tablas permanentes ni vistas. |
| 27 | `20261207120000_safeupdate_colas.sql` | Corrección Z-12: redefine `tg_validar_suma_factores()` y `tg_bitacora_insert()` agregando `WHERE true` a los dos `DELETE` sobre colas temporales (`pg_temp`) por compatibilidad con `safeupdate`. Sin cambios en tablas, columnas, restricciones ni vistas. |
| 28 | `20261208120000_carga_montos_por_lotes.sql` | **Crea la 11.ª tabla:** `public.carga_preparacion` (PK `(carga_id, posicion)`, UNIQUE `(carga_id, fila)`, 2 FK `ON DELETE CASCADE`, 8 CHECK, 2 índices, RLS activa y 4 políticas `prep_select`/`prep_insert`/`prep_update`/`prep_delete`); elimina `previsualizar_carga_montos`, `grabar_carga_montos` y `privado.revisar_carga_montos`, y crea el flujo por lotes (`preparar_lote_montos`, `revisar_carga_preparada`, `pagina_carga_montos`, `grabar_carga_preparada`, `descartar_carga_preparada`). |
| 29 | `20261209120000_bitacora_conteo_sin_fila.sql` | Redefine `public.v_bitacora` cambiando `LEFT JOIN` por subconsultas escalares (mismas columnas y `security_invoker = true`); crea el índice cubriente `ix_bitacora_fecha_id (fecha_hora DESC, id DESC) INCLUDE (accion, corredor_id, usuario_id, calificacion_id)` y elimina `ix_bitacora_fecha`. |
| 30 | `20261210120000_carga_bitacora_en_bloque.sql` | Optimización adenda 16 (Z-13): redefine `tg_bitacora_insert()` (fotos por conjunto en bloque), `grabar_carga_preparada()` (`LATERAL … OFFSET 0` para evitar Nested Loop) y `preparar_lote_montos()` (`auth.uid()` y `mi_corredor()` una vez por lote); **elimina el índice GIN `public.ix_bitacora_jsonb`** (desviación documentada del EV2). Sin cambios en tablas, columnas, FK ni políticas RLS. |
| 31 | `20261210140000_limite_carga_montos.sql` | Límite de carga por montos (adenda 17 de D31): modifica el CHECK `carga_preparacion_posicion_check` de `1..10000` a **`1..3000`** y actualiza el tope y mensajes de `grabar_carga_preparada()` y `preparar_lote_montos()` a **3.000 filas** (restricción del plan Free de Supabase). Sin cambios en tablas, columnas, FK ni políticas RLS. |
| 32 | `20261210160000_limite_carga_factores.sql` | Límite de carga por factores (adenda 3 de D27): actualiza `privado.verificar_filas_carga()` de 10.000 a **3.000 filas** (unificando el tope en 3.000 para ambas cargas masivas en el plan Free de Supabase) y ajusta el comentario del tope en `preparar_lote_montos()`. Sin cambios en tablas, columnas, FK, CHECK ni políticas RLS. |
| 33 | `20261211140000_bitacora_llave_indice.sql` | Rendimiento de la bitácora (HU-03): crea el índice parcial `ix_bitacora_calif_llave (calificacion_id, id) WHERE valor_nuevo ?\| array['instrumento','mercado','ejercicio','secuencia_evento']`; redefine `v_bitacora` con la llave vigente en subconsultas propias (misma regla D17, mismas columnas) y con `WHERE (SELECT es_admin()) OR (SELECT es_auditor())`, que corta la consulta al inicio con la sesión no vigente; redefine `bitacora_llave_vigente()` con el mismo predicado y `search_path = ''`. |
| 34 | `20261212120000_quitar_llave_vigente.sql` | Elimina `bitacora_llave_vigente()` (`DROP` sin `CASCADE`): desde la migración 33 ninguna vista, función, política ni la app la usa. |
