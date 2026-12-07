# 4.1 Modelo de datos

El sistema **Mantenedor de Calificaciones Tributarias nuam** utiliza una base de datos relacional PostgreSQL administrada en Supabase. Tras las 27 migraciones acumuladas del proyecto, el esquema físico se compone de **10 tablas permanentes** en `public`, vinculadas a **2 tablas externas** gestionadas por Supabase Auth (`auth.users` y `auth.sessions`), **19 claves foráneas**, **2 tipos enumerados** (`rol_usuario` y `origen_calif`) y **3 vistas** de solo lectura con `security_invoker = true` (`v_grilla_calificaciones`, `v_calificaciones_vigentes` y `v_bitacora`). Todas las tablas de `public` mantienen habilitada la seguridad a nivel de filas (*Row Level Security*, RLS).

> *[Insertar Figura: `modelo_datos_nuam.png` — Modelo de datos — nuam (7-dic-2026)]*

### Organización por grupos funcionales

Las tablas se estructuran en cinco dominios temáticos:

1. **Catálogos (`corredores`, `mercados`, `instrumentos`, `columnas_sii`):** almacenan los datos maestros. `corredores` registra las corredoras autorizadas; `mercados` define el código de mercado, su declaración jurada y si posee cálculo automático (`AC`); `instrumentos` agrupa los nemotécnicos inscritos y no inscritos; y `columnas_sii` cataloga las 30 columnas tributarias del SII (números 8 a 37), su tipo (`FACTOR` o `CREDITO`) y el indicador `en_suma_validacion` (`true` para las columnas 8 a 16).
2. **Usuarios y seguridad (`usuarios`, `sesiones_actividad`):** complementan la autenticación de Supabase. `usuarios` persiste RUT, nombre, correo, rol (`analista`, `administrador` o `auditor`), corredora opcional, fecha de consentimiento de bitácora (Ley 19.628) y trazabilidad de creación y desactivación lógica. `sesiones_actividad` implementa la política de sesión única por usuario y expiración tras 30 minutos de inactividad, con acceso restringido exclusivamente a funciones `SECURITY DEFINER`.
3. **Cargas CSV (`cargas_masivas`):** guarda los metadatos de cada carga masiva por factores o montos (`tipo`, totales de filas, `estado` y `ruta_storage`), enlazando cada proceso con el CSV original almacenado en el bucket privado `cargas-csv` de Supabase Storage.
4. **Calificaciones y factores (`calificaciones`, `factores`):** conforman el núcleo del negocio. `calificaciones` registra tanto las publicaciones oficiales de la Bolsa (`corredor_id IS NULL`) como los registros propios y ajustes locales de cada corredora; `factores` almacena el detalle `NUMERIC(18,8)` de montos (opcionales) y factores para las columnas 8 a 37.
5. **Bitácora (`bitacora`):** registro inalterable de solo inserción (`append-only`), escrito únicamente por triggers `SECURITY DEFINER` ante operaciones `INSERT`, `UPDATE` y `DELETE` sobre calificaciones y `UPDATE` sobre factores.

### Llaves, relaciones y cardinalidad

Cada tabla posee clave primaria explícita (`BIGINT IDENTITY`, `SERIAL`, `UUID`, clave natural en catálogos o clave compuesta `(calificacion_id, columna)` en `factores`). Las relaciones principales en notación pata de gallo son:

- **Autenticación y trazabilidad de cuentas:** `auth.users` se vincula `1:1` con `usuarios` (`usuarios.id`) y `1:0..N` con `sesiones_actividad` (`usuario_id`), mientras que `auth.sessions` se asocia `1:0..1` con `sesiones_actividad` (`session_id`). `usuarios` mantiene dos autorreferencias `0..1:0..N` (`creado_por` y `desactivado_por`) para auditar altas y bajas.
- **Aislamiento por corredora y ajustes locales:** `corredores` se relaciona `0..1:0..N` con `usuarios`, `cargas_masivas`, `calificaciones` y `bitacora`; el valor `NULL` identifica roles sin corredora o registros oficiales de la Bolsa. `calificaciones` posee una autorreferencia `0..1:0..N` (`calificacion_oficial_id`) para vincular un ajuste local con su calificación oficial sin modificar esta última.
- **Composición y catálogos:** `calificaciones` se compone `1:1..N` de `factores` (30 filas por calificación, referenciando `1:0..N` a `columnas_sii`), referencia obligatoriamente (`1:0..N`) a `mercados`, `instrumentos` y `usuarios` (`creado_por`), y opcionalmente (`0..1:0..N`) a `cargas_masivas` (`carga_id`).

### Normalización (3FN) y desnormalizaciones justificadas

El modelo cumple la **Tercera Forma Normal (3FN)**: los atributos son atómicos (1FN), `factores` carece de dependencias parciales respecto de su clave compuesta (2FN) y los atributos descriptivos de corredoras, mercados, instrumentos y columnas SII se separan en catálogos independientes para evitar dependencias transitivas y anomalías de actualización (3FN).

Se aplicaron tres desnormalizaciones acotadas y deliberadas:

- **Fotografías en `bitacora` (`valor_anterior`/`valor_nuevo` en `JSONB`) y `calificacion_id` sin FK:** garantizan que la auditoría sea autosuficiente y sobreviva a la eliminación física de una calificación.
- **`corredor_id` en `bitacora` y `cargas_masivas`:** evita depender de un `JOIN` con `usuarios` en políticas RLS y preserva la corredora histórica de cada evento.
- **`mercado` en `calificaciones` junto a `instrumento`:** forma parte de la llave de negocio `uq_calificacion_llave` y del índice `ix_calif_filtros (corredor_id, mercado, ejercicio)` utilizado por la grilla.

### Integridad referencial y reglas de dominio

La base aplica las restricciones críticas directamente en PostgreSQL:

- **Claves foráneas:** `ON DELETE RESTRICT` impide borrados huérfanos en catálogos, usuarios, cargas y oficiales con ajustes; `ON DELETE CASCADE` opera en la composición `factores -> calificaciones` y en `sesiones_actividad`; y `ON UPDATE CASCADE` propaga cambios de clave en `mercados` e `instrumentos`.
- **Unicidad:** `uq_calificacion_llave` (`UNIQUE NULLS NOT DISTINCT` sobre `ejercicio`, `mercado`, `instrumento`, `fecha_pago`, `secuencia_evento` y `corredor_id`) impide duplicados incluso con `corredor_id IS NULL` y permite cargas masivas idempotentes; `rut` es único en `usuarios` y `corredores`.
- **`CHECK` y triggers:** validan el RUT chileno mediante `rut_valido()` (`ck_usuarios_rut`, `ck_corredores_rut`), la coherencia rol-corredora (`ck_usuarios_corredor`), la desactivación con fecha y autor (`ck_usuarios_desactivacion`), la regla de ajuste local (`ck_ajuste_local`), la carga obligatoria en origen archivo (`ck_origen_archivo`), `ejercicio` (`2000..2100`), `secuencia_evento > 0`, `columnas_sii.numero` (`8..37`) y `factores.factor` (`0..1`). El trigger diferido `ct_validar_suma_factores` exige que la suma de factores 8 a 16 sea `<= 1`, y los triggers `tr_bitacora_inalterable` y `tr_bitacora_sin_truncate` bloquean `UPDATE`, `DELETE` y `TRUNCATE` sobre `bitacora`.

---

## Dudas para Luis

1. **`mercados.declaracion` (`DJ1949` vs. `DJ1948`):** en `20261113202944_modelo.sql` y `20261113202957_catalogos.sql` el `CHECK` y el registro `AC` usan `'DJ1949'`, mientras la pauta menciona DJ 1948/1922. ¿Se mantiene `DJ1949` tal como figura en las migraciones o conviene agregar una nota explicativa?
2. **Justificación de `calificaciones.mercado` en 3FN:** dado que `instrumentos` ya referencia a `mercados`, se justificó `calificaciones.mercado` como redundancia controlada para `uq_calificacion_llave` e `ix_calif_filtros`. ¿Confirmas esa explicación para la versión final de 4.1?
3. **Valores de `cargas_masivas.estado`:** el `CHECK` admite `'VALIDADA'`, `'GRABADA'` y `'RECHAZADA'`, aunque `grabar_filas_carga` inserta directamente `'GRABADA'` (la vista previa no escribe). ¿Conviene aclararlo en 4.1 o basta con listar los estados del esquema?
4. **Migración #27 (`20261207120000_safeupdate_colas.sql`):** al crear esta rama desde `main`, `main` contenía 26 migraciones (la #27 está abierta en el PR #10). Se incluyó igualmente en el inventario verificando que no altera tablas, columnas, restricciones ni vistas. ¿Confirmas mantener la referencia a «27 migraciones» una vez mergeado el PR #10?
