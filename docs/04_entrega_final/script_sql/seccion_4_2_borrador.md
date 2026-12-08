# 4.2 Script de base de datos (DDL y DML)

Para respaldar la reproducibilidad del sistema en la entrega final, el repositorio incluye el script consolidado `script_bd_nuam.sql` (`docs/04_entrega_final/script_sql/script_bd_nuam.sql`), el cual reúne en un único archivo ejecutable tanto la definición completa del esquema (**DDL**) como la carga inicial de catálogos y datos ficticios de demostración (**DML**).

### Estructura y regeneración determinista

El archivo se construye automáticamente mediante el comando `npm run db:script` (ejecutado por `scripts/generar_script_bd.mjs` sin dependencias externas), concatenando en orden cronológico de *timestamp* las **27 migraciones** de `supabase/migrations/` (desde `20261113202944_modelo.sql` hasta `20261207120000_safeupdate_colas.sql`) seguidas por `supabase/seed.sql`, sin alterar el contenido de ningún archivo fuente y anteponiendo separadores identificatorios por archivo. Esta estrategia evita discrepancias entre el entorno en producción y el entregable: ante cualquier cambio en migraciones basta volver a ejecutar el generador para reconstruir la base desde cero en un proyecto PostgreSQL/Supabase limpio, previo alta de los cuatro usuarios ficticios en *Supabase Auth* exigidos por el bloque inicial de `seed.sql`.

> *[Insertar Figura 4.2.1 — `capturas/01_ejecucion_script.png`: ejecución completa de `script_bd_nuam.sql` con estado «Success» en el SQL Editor de un proyecto Supabase independiente]*

### Selección de tipos de datos

La elección de tipos responde a la precisión numérica exigida en materia tributaria y a la eficiencia en PostgreSQL:

- **`NUMERIC(18,8)`** en `factores.monto`, `factores.factor` y `calificaciones.factor_actualizacion`: almacena aritmética decimal exacta a ocho decimales y elimina los errores binarios de redondeo propios de `float`/`double precision` (requisito crítico en el cálculo por mayor resto de F8–F19 y en la validación de suma).
- **`UUID` y `BIGINT GENERATED ALWAYS AS IDENTITY`:** `UUID` vincula `usuarios` y `sesiones_actividad` directamente con `auth.users` y `auth.sessions`; `BIGINT` de identidad evita agotamiento de llaves en tablas de alto crecimiento (`calificaciones`, `cargas_masivas`, `bitacora`), mientras `SERIAL` cubre el catálogo acotado `corredores`.
- **Tipos enumerados (`ENUM`), fechas y `JSONB`:** los tipos `rol_usuario` (`analista`, `administrador`, `auditor`) y `origen_calif` (`SISTEMA`, `MANUAL`, `ARCHIVO`) restringen dominios cerrados a nivel de catálogo; `DATE` (`fecha_pago`), `SMALLINT` (`ejercicio`, `columna`) y `TIMESTAMPTZ` (marcas horarias con zona) aseguran ordenamiento y auditoría consistentes; y `JSONB` en `bitacora.valor_anterior` y `bitacora.valor_nuevo` (indexado con GIN `jsonb_path_ops`) guarda instantáneas completas y consultables.

### Restricciones `CHECK`, claves foráneas e integridad

Complementando el modelo detallado en la sección 4.1, el script aplica las reglas críticas directamente en el motor para impedir corrupción de datos incluso ante accesos directos a la API: restricciones `CHECK` sobre `factores.factor BETWEEN 0 AND 1`, `columnas_sii.numero BETWEEN 8 AND 37`, `calificaciones.ejercicio BETWEEN 2000 AND 2100`, `rut_valido(rut)` (módulo 11 en `usuarios` y `corredores`), coherencia rol-corredora (`ck_usuarios_corredor`), desactivación con fecha y autor (`ck_usuarios_desactivacion`), ajustes locales (`ck_ajuste_local`) y origen archivo (`ck_origen_archivo`). En integridad referencial se privilegia `ON DELETE RESTRICT` para impedir borrados huérfanos, reservando `ON DELETE CASCADE` para la composición `factores -> calificaciones` y la limpieza de `sesiones_actividad`, y `ON UPDATE CASCADE` en llaves de `mercados` e `instrumentos`. Adicionalmente, la restricción única `uq_calificacion_llave` (`UNIQUE NULLS NOT DISTINCT`), el trigger diferido `ct_validar_suma_factores` (Σ F8–F16 ≤ 1) y los triggers de inalterabilidad de `bitacora` (contra `UPDATE`, `DELETE` y `TRUNCATE`) completan la defensa en profundidad.

### Seguridad a nivel de filas (RLS) y funciones `SECURITY DEFINER`

El script activa `ENABLE ROW LEVEL SECURITY` en las **10 tablas permanentes** de `public`, revoca privilegios al rol `anon` y define **26 políticas en `public`** (más 2 en `storage.objects` para el bucket privado `cargas-csv` y 1 en `realtime.messages` para avisos *Broadcast*), evaluadas sobre las funciones de rol y sesión vigente (`sesion_vigente()`, `mi_rol()`, `mi_corredor()`):

- **Analista:** opera únicamente sobre las calificaciones, factores, cargas y archivos CSV de su propia corredora (`corredor_id = mi_corredor()`), lee las calificaciones oficiales de la Bolsa (`corredor_id IS NULL`) y nunca accede a `bitacora` ni a datos de otras corredoras.
- **Administrador:** requiere además segundo factor TOTP (`auth.jwt() ->> 'aal' = 'aal2'`, verificado por `es_admin()`); gestiona catálogos, cuentas de usuario (mediante funciones controladas, sin `UPDATE` directo), calificaciones oficiales (`corredor_id IS NULL`) y consulta la bitácora.
- **Auditor:** posee acceso global de solo lectura sobre calificaciones, cargas, usuarios, archivos CSV, avisos y `bitacora`, sin permisos de escritura.
- **Tablas internas y vistas:** `sesiones_actividad` revoca todo privilegio directo a `PUBLIC`, `anon` y `authenticated`, y las tres vistas (`v_grilla_calificaciones`, `v_calificaciones_vigentes`, `v_bitacora`) usan `security_invoker = true` con privilegio exclusivo de `SELECT`.

Todas las funciones que requieren `SECURITY DEFINER` (funciones de rol, control de sesión, consentimiento, administración de cuentas, triggers de bitácora/suma/aviso y `privado.vincular_propias`) fijan explícitamente **`SET search_path = ''`** y califican cada objeto con su esquema (`public.*`, `auth.*`). Con ello se previene la sustitución maliciosa de objetos por manipulación del `search_path` (*search_path hijacking*) cuando el código se ejecuta con los privilegios del propietario `postgres`.

### Evidencia de verificación en una base limpia

El script consolidado se ejecutó de forma íntegra sobre un proyecto Supabase gratuito independiente y limpio (tras crear los cuatro usuarios ficticios exigidos por `seed.sql` en *Authentication → Users*), finalizando sin errores (con el retorno esperado de `set_config` correspondiente a la asignación del autor en `seed.sql`). Posteriormente se ejecutó `verificacion.sql`, obteniendo **14 de 14 comprobaciones en estado `OK`**: **10** tablas permanentes en `public`, **3** vistas, **19** claves foráneas, **10** tablas con RLS activa, **26** políticas RLS en `public`, **3** políticas adicionales en Storage/Realtime, **1** mercado, **30** columnas SII, **2** corredoras, **4** instrumentos, **4** usuarios, **4** calificaciones oficiales, **120** factores (`4 × 30`) y **4** registros `INSERT` en `bitacora`.

> *[Insertar Figura 4.2.2 — `capturas/02_verificacion_objetos.png`: resultado de `verificacion.sql` en el proyecto Supabase independiente, con las 14 comprobaciones en `OK`]*

> *[Insertar Figura 4.2.3 — `capturas/03_table_editor.png`: vista del Table Editor en Supabase mostrando las 10 tablas permanentes y las 3 vistas del esquema `public` creadas por el script]*

---

## Dudas para Luis

1. **Migración #28 recién integrada en `main` (`20261208120000_carga_montos_por_lotes.sql`):** esta rama se abrió sobre las 27 migraciones indicadas en NUAM-70; dado que el PR #15 acaba de integrar la migración #28 en `main`, ¿prefieres aprobar y mergear este PR tal cual (27 migraciones) y regenerar luego con `npm run db:script` al cerrar la HU-15, o actualizarlo ahora antes del merge?
2. **Conteo de políticas RLS en el texto:** en `verificacion.sql` se separaron las **26 políticas de `public`** de las **3 políticas adicionales** del proyecto en `storage.objects` (`csv_select`, `csv_insert`) y `realtime.messages` (`calif_aviso_select`), porque esos esquemas pueden traer además políticas propias de Supabase. ¿Te parece clara esa separación para la sección 4.2?
3. **Nivel de detalle de funciones en 4.2:** ¿conviene agregar en 4.2 el conteo total de funciones creadas en `public` y `privado`, o es suficiente con la tabla de verificación actual (tablas, vistas, FK, RLS, políticas y datos iniciales)?
