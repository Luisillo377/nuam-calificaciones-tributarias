# Auditoría · HU-03 Registrar los cambios en una bitácora

| Campo | Valor |
|---|---|
| Historia | HU-03 · *Como auditor, quiero ver quién creó, modificó o eliminó cada calificación, con sus valores anteriores y nuevos, para responder ante una fiscalización.* (Informe Diagnóstico §3.2) |
| Épica / Sprint | E1 Acceso seguro y auditoría · Sprint 2 · tarea T08 · 5 pts · Must |
| Requisitos | **RF-17** Consultar bitácora · **RNF-05** Bitácora de solo inserción · RNF-02 (8 decimales, sin pérdida) |
| Encargo / decisiones | `docs/03_construccion/encargos/HU-03_bitacora.md` · D15 (revisión de pares por épica) · D16 (diseño de la consulta) |
| Diseño de referencia | Prototipo EV2, pantallas 26 (auditor) y 28 (administrador) |
| Fecha | 14-nov-2026 |
| Estado | **Construida y verificada en ensayo revertido. Pendiente de aplicar** (requiere OK del usuario para `db push`), y después B4 y B7 |

## 1. Alcance

| Tarea | Estado | Dónde |
|---|---|---|
| T1 Tabla de solo inserción | ✅ ya existía (verificada) | `…_modelo.sql` (`bitacora`), RLS `bitacora_select` |
| T2 Triggers | ✅ ya existían (verificados) | `…_logica.sql` |
| T2b Endurecimiento | ✅ nuevo | `supabase/migrations/20261114024232_bitacora_consulta.sql`: trigger `tr_bitacora_sin_truncate`, vista `v_bitacora` (security_invoker, D16), índice parcial `ix_bitacora_foto` |
| T3a Capa de datos | ✅ nuevo | `app/src/bitacora/consulta.ts` (paginación 50 en el servidor, filtros, días de Chile), `app/src/bitacora/diferencias.ts` (tres formas de JSON, sin pérdida de precisión) |
| T3b Pantalla `/bitacora` | ✅ nuevo | `app/src/paginas/BitacoraPage.tsx`, estilos en `app/src/index.css`, ruta en `app/src/App.tsx` (sigue protegida con `SoloRoles ['administrador','auditor']`) |

**Fuera de alcance (D16):** exportar CSV (HU-15), retención (Anexo A n.° 10), bitácora de cuentas y sesiones (HU-04).

## 2. Trazabilidad

| Requisito / criterio | Implementación | Prueba | Resultado |
|---|---|---|---|
| **Esc. 1** Al modificar el factor 8, la bitácora guarda fecha y hora, usuario, corredor, acción, origen, valor anterior y nuevo | Triggers existentes (`tr_bitacora_factor_update`) | **B1** (BD): María modifica F8 0,45 → 0,42 en una calificación de su corredora | ✅ ensayo |
| **Esc. 2** Editar o eliminar un registro es rechazado | `tr_bitacora_inalterable` + `REVOKE` + nuevo `tr_bitacora_sin_truncate` | **B2** (BD): UPDATE, DELETE y TRUNCATE como analista, auditor y administrador, y TRUNCATE como dueño de la tabla · **B4** (API): PATCH y DELETE con el token del auditor | ✅ ensayo · ⏳ B4 |
| **RF-17** El auditor (y el administrador) consultan la bitácora | `v_bitacora` + RLS `bitacora_select` | **B3** (BD) · **B4** (API) · **B7** (manual) | ✅ ensayo · ⏳ B4, B7 |
| **D16** Instrumento visible aunque la calificación sea de una corredora (administrador) o esté eliminada | `v_bitacora` toma la foto de la propia bitácora (INSERT o DELETE), sin unirse con `calificaciones` | **B3**: auditor y administrador ven TCOPEC (corredora) y TJEEP (eliminada) | ✅ ensayo |
| La analista no ve la bitácora | RLS `bitacora_select` (sin cambios) | **B3** (BD) · **B4** (API) | ✅ ensayo · ⏳ B4 |
| Ver los valores anteriores y nuevos campo por campo | `diferencias.ts` (foto completa, cabecera, factor) | **B5** (12 pruebas) | ✅ |
| **RNF-02** Factores con 8 decimales y coma, sin `parseFloat` | Vista entrega texto JSON; lector que conserva el texto exacto de cada número | **B5** (incluye 12.345.678.901,12345678 sin pérdida) | ✅ |
| Filtros por fecha (hora de Chile), acción, corredora, usuario e ID; paginación en el servidor | `consulta.ts` | **B6** (14 pruebas, incluidos los cambios de horario de abril y septiembre) | ✅ |
| Solo lectura, estados de carga, vacío y error; accesible | `BitacoraPage.tsx`: sin acciones de edición; `th scope`, `aria-expanded`, región desplazable con nombre | break-ui (§3) | ✅ |

## 3. Calidad

| Ámbito | Verificación | Resultado |
|---|---|---|
| Ensayo revertido | Migración + `pruebas_nube.sql` en una transacción revertida | ✅ **87/87** (71 previas + 16 nuevas); base intacta |
| Plan de consulta | `EXPLAIN` de la búsqueda del instrumento | ✅ usa `ix_bitacora_foto` |
| Pruebas frontend | `npm test` | ✅ 82/82 (26 nuevas: B5, B6) |
| Prueba de API | `npm run test:api` | ✅ B4 se omite sin credenciales (no rompe CI) · ⏳ con credenciales tras aplicar |
| Estático / build | lint, typecheck, build | ✅ |
| Seguridad | Vista `security_invoker`; sin `SECURITY DEFINER` nuevo; `SELECT` solo a `authenticated`; matriz RLS sin cambios | ✅ |
| break-ui | Demo, peor caso (nombre de 89 y razón social de 97 caracteres, instrumento de 20, secuencia 2.147.483.647, 30 factores, montos de 18 dígitos, registro sin usuario ni corredora, calificación eliminada, 12.345 registros), un registro, vacío, error · 1440 px, 320 px, zoom 200 %, modo oscuro | ✅ 1 hallazgo corregido (C-1) |

## 4. Hallazgos

| # | Severidad | Hallazgo | Resolución |
|---|---|---|---|
| C-1 | **Alta** (usabilidad, break-ui) | A 320 px la tabla aplastaba sus columnas y partía los nombres letra por letra («Sistem / a»). | Ancho mínimo de la tabla con desplazamiento horizontal dentro de la tarjeta, cortes solo entre palabras e indicación «Desliza la tabla…» en pantallas angostas. Verificado. |
| C-2 | Media (RNF-02) | Si `v_bitacora` entregara `jsonb`, supabase-js convertiría los factores en números de JavaScript (0,45000000 → 0.45) y los montos de 18 dígitos perderían precisión. | La vista entrega `valor_anterior` y `valor_nuevo` como **texto JSON** y la app los lee conservando el texto exacto de cada número. Ver contradicción X-5. |
| C-3 | Baja (proceso) | Dos pruebas propias fallaron al escribirlas: el lector JSON usaba `\u0000` sin escapar y una expectativa ubicaba el día de 25 h en el domingo (es el sábado 4 de abril). | Corregidas; el código no tenía el defecto. |

## 5. Contradicciones para el Tech Lead (no resueltas en silencio)

| # | Fuentes | Contradicción | Qué hice (provisorio) |
|---|---|---|---|
| X-1 | Prototipo 26 vs D16 | El prototipo tiene el botón **«Exportar CSV»**; D16 lo deja fuera (HU-15). | No lo incluí. |
| X-2 | Prototipo 26 vs encargo | El prototipo rotula las acciones **INGRESAR / MODIFICAR / ELIMINAR**; el encargo pide **Creó / Modificó / Eliminó**. | Seguí el encargo. |
| X-3 | Prototipo 26 vs encargo | El prototipo muestra **Campo / Valor anterior / Valor nuevo como columnas** de la tabla principal; el encargo pide un **detalle expandible**. | Seguí el encargo (un registro puede tener hasta 40 campos). |
| X-4 | Encargo B7 vs datos | B7 espera ver el ajuste de ADP como **«F8 0 → 0,60»**. El ajuste de HU-02 es un **INSERT** (una versión nueva enlazada a la oficial), así que la bitácora muestra **«Factor-08: — → 0,60000000»** y «Ajuste de la calificación oficial: 41». El «0» es el valor de la oficial, que vive en otro registro. | Se muestra como INSERT. Si se quiere ver «0 → 0,60», habría que comparar contra la oficial: decisión de diseño. |
| X-5 | Encargo T2b vs encargo T3a | T2b define `valor_anterior` / `valor_nuevo` sin tipo (en la tabla son `jsonb`); T3a exige formatear «el string que viene de la base» sin `parseFloat`. Con `jsonb` eso no es posible (C-2). | La vista los entrega como texto JSON. |
| X-6 | Prototipo 26 | El subtítulo del prototipo cita «HU-06, RF-14» (numeración anterior al informe). | La pantalla no muestra códigos de requisito. |

## 6. Pendientes y riesgos

| ID | Pendiente | Responsable | Bloquea DoD |
|---|---|---|---|
| P-1 | Aplicar la migración (`db push`) con OK del usuario, regenerar tipos y repetir `npm run db:test` en la base real. | Usuario (OK) + programación | Sí |
| P-2 | **B4**: completar `PRUEBA_AUDITOR_CLAVE` en `app/.env.test.local` y ejecutar `npm run test:api` (sin sesiones abiertas de Jorge ni María). | Equipo | Sí |
| P-3 | **B7**: Jorge abre `/bitacora`, encuentra el ajuste de ADP con María como autora y se deja la captura en esta auditoría. | Equipo | Sí |
| P-4 | Revisión de pares (D15): Matías Soto, hasta el 25-nov. | Equipo | No (D15) |
| R-1 | La subconsulta del instrumento crece con la bitácora; hoy usa índice. Si se vuelve lenta, guardar el instrumento como columna (D16, «qué la cambiaría»). | — | No |
| R-2 | La paginación usa `count: 'exact'`; con cientos de miles de filas conviene `planned`. | — | No |

## 7. Definition of Done

| Criterio | Estado |
|---|---|
| Esc. 1 y Esc. 2 con evidencia en la base, la API y la pantalla | ✅ base (ensayo) · ⏳ API (B4) · ⏳ pantalla (B7) |
| Pruebas B1–B7 en verde, sin regresiones | ✅ B1, B2, B3, B5, B6 · ⏳ B4, B7 |
| RLS sin cambios; vista `security_invoker`; la analista ve 0 filas | ✅ |
| Bitácora inalterable, incluido `TRUNCATE` | ✅ ensayo |
| Documentación: auditoría, README, tipos regenerados | ✅ auditoría · ✅ README (sin comando nuevo; credencial del auditor en la plantilla) · ⏳ tipos tras P-1 |
| Revisión de pares | Abierta según D15 |
