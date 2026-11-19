# Auditoría · HU-02 Aislar la información de cada corredor

| Campo | Valor |
|---|---|
| Historia | HU-02 · *Como analista tributario del corredor, quiero que los ajustes de mi corredora solo la afecten a ella, para no alterar los datos oficiales de la Bolsa ni los de otras corredoras.* (Informe Diagnóstico, §3.2) |
| Épica / Sprint | E1 Acceso seguro y auditoría · Sprint 2 · tarea T07 del cronograma EV2 · 8 pts · Must |
| Requisitos | **RF-08** Ajustar calificación oficial (traza del informe: RF-08 → HU-02, HU-14) · **RNF-04** RLS en todas las tablas (métrica: «una consulta con el token de la corredora Y a datos de X devuelve cero filas») |
| Diseño de referencia | Diagrama `05_procesos_secuencia_login_rls.drawio`, parte ② · Matriz RLS (Figura 4 del informe EV2) |
| Decisión | D14 en `docs/02_decisiones.md` |
| Fecha | 14-nov-2026 |
| Estado | **Hecho (19-nov-2026)**: revisión de pares de Matías Soto (adenda 2 de D15) y sesión guiada en el equipo del dueño, con `db:test` 121/121, `test:api` 19/19 y pruebas manuales OK. Antes: cerrada técnicamente el 13-nov-2026 por el Tech Lead (D15), con los criterios verificados en la base y en la API real. |

## 1. Alcance

| Tarea del informe (Tabla 17) | Implementación |
|---|---|
| T1 Modelo de datos con corredor y origen | Ya existía (`supabase/migrations/20261113202944_modelo.sql`: `corredor_id`, `origen`, `calificacion_oficial_id`, `ck_ajuste_local`). Verificado sin cambios. |
| T2 Políticas RLS en todas las tablas | Ya existían (`…_seguridad_rls.sql`, `…_endurecimiento_advisors.sql`, D10, D12). 0 tablas sin RLS. |
| T3 Pruebas de acceso entre dos corredoras | `supabase/pruebas/pruebas_nube.sql` H1–H12 (nuevas) + S1/S2 (previas) · `app/src/api/aislamiento.apitest.ts` (API real) |
| Hueco detectado al analizar (RF-08) | No existía forma de crear el ajuste local y la grilla mostraba a la corredora la oficial **y** su ajuste. → `supabase/migrations/20261114020624_ajuste_local_corredora.sql` |

**Fuera de alcance (otras HU):** pantalla para modificar (HU-08), grilla con filtros (HU-05), publicación de oficiales por la Bolsa (HU-14).

## 2. Trazabilidad

| Requisito / criterio | Implementación | Prueba | Resultado |
|---|---|---|---|
| **Esc. 1** La corredora X modifica una oficial y ve su propia versión con origen «Manual» | `ajustar_calificacion_oficial()` crea la versión de X (origen MANUAL, enlazada a la oficial) · `v_calificaciones_vigentes` muestra a X su versión en lugar de la oficial | BD H1, H2 · API «Escenario 1: la Corredora X ajusta…» | ✅ BD · ✅ API |
| **Esc. 1** La corredora Y sigue viendo la versión de la Bolsa | La vista solo oculta la oficial a la corredora que la ajustó; la RLS oculta a Y la versión de X | BD H3 · API «Escenario 1: la Corredora Y sigue viendo…» | ✅ BD · ✅ API |
| **RF-08** El ajuste no altera el dato oficial | La función nunca escribe en la fila oficial; copia sus factores a la versión nueva | BD H8 | ✅ |
| **RF-08** «Prima sobre la oficial solo para ella» | `v_calificaciones_vigentes` (security_invoker) | BD H2, H3, H11 (el auditor ve ambas) | ✅ |
| **Esc. 2** Y consulta por la API un registro de X → ningún registro | RLS `calif_select`, `fact_select` (sin cambios) | BD H4, H5, H6 · S2 · API «Escenario 2: Y consulta…» | ✅ BD · ✅ API |
| **Esc. 2** Y no puede modificar el registro de X | RLS `calif_update`, `fact_update` | BD H7 · S2 · API «Escenario 2: Y intenta modificar…» | ✅ BD · ✅ API |
| Solo un analista ajusta, nunca a nombre de otra corredora | La función exige `es_analista()` y usa `mi_corredor()`; además la RLS de inserción | BD H11 (auditor y administrador rechazados) | ✅ |
| Reglas de cálculo (RF-06, RNF-02) en el ajuste | Factores redondeados a 8 decimales; suma F8–F16 ≤ 1 por el trigger diferido existente | BD H10 (suma 1,2 rechazada) | ✅ |
| Bitácora del ajuste (RF-17) | Trigger existente: un INSERT con la foto completa, usuario, origen y enlace a la oficial | BD H12 | ✅ |
| **RNF-04** Todas las tablas con RLS | — | BD S0 | ✅ |

## 3. Lista de verificación de calidad

| Ámbito | Verificación | Resultado |
|---|---|---|
| Ensayo revertido antes de aplicar | Migración + `pruebas_nube.sql` en una transacción revertida | ✅ 71/71 (base intacta tras el ensayo) |
| Base real tras aplicar (14-nov) | `npm run db:test` · tipos regenerados · advisors de seguridad | ✅ 71/71 · ✅ tipos incluyen función y vista · ✅ sin hallazgos nuevos |
| Pruebas frontend | `npm test` | ✅ 56/56 (sin cambios de UI en esta HU) |
| Prueba de API | `npm run test:api` | ✅ sin credenciales se omite (no rompe CI) · ✅ **4/4 con credenciales** (14-nov, 02:18 UTC, ejecutada por el equipo). En la base quedó el ajuste de Corredora X sobre ADP (F8 0,60; la oficial sigue en 0), un solo INSERT en la bitácora por María Pérez y ninguna sesión abierta |
| Estático / build | lint, typecheck (incluye la prueba de API bajo el tsconfig de Node), build | ✅ |
| Seguridad | Función `SECURITY INVOKER` (la RLS decide), sin `SECURITY DEFINER` nuevo; vista `security_invoker`; EXECUTE/SELECT solo a `authenticated` | ✅ |
| Validación de entrada | Objeto JSON; columnas 8–37 sin ceros a la izquierda; factores numéricos; rango 0–1 por CHECK | ✅ (H10) |
| Rendimiento | `mi_corredor()` dentro de `(SELECT …)`; índice `ix_calif_oficial` sobre `calificacion_oficial_id` | ✅ |
| Secretos | Credenciales de prueba solo en `app/.env.test.local` (ignorado por git); plantilla sin contraseñas | ✅ |

## 4. Hallazgos y resolución

| # | Severidad | Hallazgo | Resolución |
|---|---|---|---|
| B-1 | **Alta** (funcional) | RF-08 no estaba implementado: no había forma de crear el ajuste local, y la grilla le mostraría a la corredora la oficial y su ajuste a la vez. | D14: función + vista vigente, con pruebas H1–H12. |
| B-2 | Baja | La validación aceptaba la columna «08», que después no se aplicaba. | Solo se aceptan «8» a «37» (H10). |
| B-4 | Media (configuración) | Al ejecutar la prueba de API: (a) la contraseña con `#` se cortaba porque en los `.env` el `#` inicia un comentario y la plantilla decía «sin comillas»; (b) la plantilla `.env.test.example` nunca entró a git por la regla `.env.*`. | Plantilla con comillas e instrucción explícita; excepción `!.env.test.example` en `.gitignore` (los `.local` siguen ignorados). |
| B-3 | Baja (proceso) | El primer ensayo falló por un comentario mal ubicado en la migración (error de sintaxis, nada se ejecutó). | Corregido; segundo ensayo 71/71. |

## 5. Pendientes y riesgos

| ID | Pendiente / riesgo | Responsable | Bloquea DoD |
|---|---|---|---|
| ~~P-1~~ | ~~Prueba por la API real~~ → **hecha**: 4/4. | Equipo | — |
| ~~P-2~~ | ~~Revisión por otro integrante~~ → **hecha el 19-nov**: Matías Soto (adenda 2 de D15), con sesión guiada. | Equipo | — |
| R-1 | Si una corredora ya tiene una calificación propia **no enlazada** con la misma llave de negocio (p. ej. cargada por CSV), el ajuste falla por llave duplicada. Revisar al construir la carga masiva (HU-11). | HU-11 | No |
| R-2 | La prueba de API deja a propósito un ajuste de Corredora X sobre ADP (dato de demostración) y su registro en la bitácora, que es inalterable. | — | No |

## 6. Definition of Done

| Criterio | Estado |
|---|---|
| Cumple sus criterios de aceptación | ✅ en la base y por la API real |
| Pasa sus pruebas | ✅ 71/71 base real · ✅ 56 frontend · ✅ 4/4 API |
| Respeta las políticas RLS | ✅ (sin cambios en la matriz; la función y la vista las respetan) |
| Revisada por otro integrante | ✅ P-2: Matías Soto, 19-nov (adenda 2 de D15) |
| Documentación actualizada | ✅ este documento · D14 · README (`npm run test:api`) |
