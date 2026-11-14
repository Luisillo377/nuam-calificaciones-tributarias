# Auditoría · HU-03 Registrar los cambios en una bitácora

| Campo | Valor |
|---|---|
| Historia | HU-03 · *Como auditor, quiero ver quién creó, modificó o eliminó cada calificación, con sus valores anteriores y nuevos, para responder ante una fiscalización.* (Informe Diagnóstico §3.2) |
| Épica / Sprint | E1 Acceso seguro y auditoría · Sprint 2 · tarea T08 · 5 pts · Must |
| Requisitos | **RF-17** Consultar bitácora · **RNF-05** Bitácora de solo inserción · RNF-02 (8 decimales, sin pérdida) |
| Encargo / decisiones | `docs/03_construccion/encargos/HU-03_bitacora.md` · D15 (revisión de pares por épica) · D16 (diseño de la consulta) · D17 (contradicciones X-1 a X-6 y ajuste del instrumento) |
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
| **D17** Un UPDATE de cabecera que cambia el instrumento muestra el nuevo | `v_bitacora`: instrumento, mercado, ejercicio y secuencia salen primero de la propia fila (`valor_nuevo`, luego `valor_anterior`) y después de la foto | **B3b**: María cambia el instrumento de TCOPEC a TCOPEC2; la fila del UPDATE muestra TCOPEC2 | ✅ ensayo |
| La analista no ve la bitácora | RLS `bitacora_select` (sin cambios) | **B3** (BD) · **B4** (API) | ✅ ensayo · ⏳ B4 |
| Ver los valores anteriores y nuevos campo por campo | `diferencias.ts` (foto completa, cabecera, factor) | **B5** (12 pruebas) | ✅ |
| **RNF-02** Factores con 8 decimales y coma, sin `parseFloat` | Vista entrega texto JSON; lector que conserva el texto exacto de cada número | **B5** (incluye 12.345.678.901,12345678 sin pérdida) | ✅ |
| Filtros por fecha (hora de Chile), acción, corredora, usuario e ID; paginación en el servidor | `consulta.ts` | **B6** (14 pruebas, incluidos los cambios de horario de abril y septiembre) | ✅ |
| Solo lectura, estados de carga, vacío y error; accesible | `BitacoraPage.tsx`: sin acciones de edición; `th scope`, `aria-expanded`, región desplazable con nombre | break-ui (§3) | ✅ |

## 3. Calidad

| Ámbito | Verificación | Resultado |
|---|---|---|
| Ensayo revertido | Migración + `pruebas_nube.sql` en una transacción revertida | ✅ **88/88** (71 previas + 17 de HU-03, incluida B3b); base intacta tras el ensayo |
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
| C-3 | Media (correctitud) | Revisión del Tech Lead: `v_bitacora` tomaba el instrumento solo de la foto del INSERT, así que un UPDATE de cabecera que cambia el instrumento mostraba el instrumento antiguo. | D17: se toma primero de la propia fila y después de la foto (instrumento, mercado, ejercicio y secuencia). Prueba B3b. Corregido en la misma migración, que aún no se había aplicado. |
| C-4 | Baja (proceso) | Dos pruebas propias fallaron al escribirlas: el lector JSON usaba `\u0000` sin escapar y una expectativa ubicaba el día de 25 h en el domingo (es el sábado 4 de abril). | Corregidas; el código no tenía el defecto. |

## 5. Contradicciones reportadas y su resolución

| # | Contradicción | Estado |
|---|---|---|
| X-1 | Prototipo con «Exportar CSV» vs D16 | **Resuelto por D17**: no se incluye (ningún RF exporta la bitácora). Ver §5.1. |
| X-2 | INGRESAR/MODIFICAR/ELIMINAR vs Creó/Modificó/Eliminó | **Resuelto por D17**: Creó / Modificó / Eliminó (lenguaje de la HU). |
| X-3 | Columnas Campo/Anterior/Nuevo vs detalle expandible | **Resuelto por D17**: detalle expandible. |
| X-4 | B7 esperaba «F8 0 → 0,60» | **Resuelto por D17**: se corrigió la prueba, no el diseño; el ajuste de HU-02 es un INSERT (D14). |
| X-5 | Valores como texto JSON | **Resuelto por D17**: se acepta; el lector propio queda como deuda DT-1 (§5.2). |
| X-6 | Subtítulo del prototipo con numeración antigua | **Resuelto por D17**: la app no muestra códigos de requisito. Ver §5.1. |

El código ya coincidía con D17: solo cambió la vista (C-3).

**Reportes nuevos para el Tech Lead (no resueltos aquí):**
- **Y-1:** D17 dice que el ajuste aplica a «instrumento, mercado y ejercicio»; la instrucción de la revisión agrega «la secuencia». Se aplicó a los cuatro, porque las cuatro columnas salen de la misma foto y se comportan igual. Si D17 debe decir cuatro campos, corresponde corregir su texto.
- **Y-2:** caso residual de C-3. Si un UPDATE cambia el instrumento y otro UPDATE posterior cambia solo la descripción, la fila del segundo muestra el instrumento de la foto original (la del INSERT), no el vigente en ese momento. B3b no cubre este caso. Opciones: aceptarlo (la fila del primer UPDATE sí muestra el cambio) o tomar el último valor conocido de la bitácora anterior a esa fila.

### 5.1 Desviaciones del prototipo (aceptadas)

| Prototipo (pantalla 26) | Implementación | Motivo |
|---|---|---|
| Botón «Exportar CSV» | No existe | D17 / X-1: ningún RF pide exportar la bitácora; RF-19 (HU-15) exporta calificaciones. |
| Subtítulo con «(HU-06, RF-14)» | Sin códigos de requisito | D17 / X-6: misma regla que HU-01; el prototipo se corrige al actualizar Figma. |

### 5.2 Deuda técnica

| ID | Deuda | Por qué existe | Cuándo se paga |
|---|---|---|---|
| DT-1 | `leerJsonExacto` en `app/src/bitacora/diferencias.ts` es un lector JSON hecho a mano para conservar el texto exacto de cada número (RNF-02). | `JSON.parse` estándar convierte los números a punto flotante. Cubierto por B5 (12 pruebas). | Cuando `JSON.parse` con `context.source` esté disponible en todos los navegadores de RNF-10, se reemplaza (D17). |

## 6. Pendientes y riesgos

| ID | Pendiente | Responsable | Bloquea DoD |
|---|---|---|---|
| P-1 | Aplicar la migración (`db push`) con OK del usuario, regenerar tipos y repetir `npm run db:test` en la base real. | Usuario (OK) + programación | Sí |
| P-2 | **B4**: completar `PRUEBA_AUDITOR_CLAVE` en `app/.env.test.local` y ejecutar `npm run test:api` (sin sesiones abiertas de Jorge ni María). | Equipo | Sí |
| P-3 | **B7** (corregido por D17): Jorge abre `/bitacora` y encuentra el ajuste de HU-02 sobre ADP con acción **«Creó»**, origen **Manual**, autora **María Pérez** y, en el detalle, **Factor-08 «— → 0,60000000»**. Se deja la captura en esta auditoría. | Equipo | Sí |
| P-4 | Revisión de pares (D15): Matías Soto, hasta el 25-nov. | Equipo | No (D15) |
| R-1 | La subconsulta del instrumento crece con la bitácora; hoy usa índice. Si se vuelve lenta, guardar el instrumento como columna (D16, «qué la cambiaría»). | — | No |
| R-2 | La paginación usa `count: 'exact'`; con cientos de miles de filas conviene `planned`. | — | No |
| R-3 | Caso residual Y-2 (instrumento en un UPDATE posterior que no lo cambia). | Tech Lead | No |

## 7. Definition of Done

| Criterio | Estado |
|---|---|
| Esc. 1 y Esc. 2 con evidencia en la base, la API y la pantalla | ✅ base (ensayo) · ⏳ API (B4) · ⏳ pantalla (B7) |
| Pruebas B1–B7 en verde, sin regresiones | ✅ B1, B2, B3, B5, B6 · ⏳ B4, B7 |
| RLS sin cambios; vista `security_invoker`; la analista ve 0 filas | ✅ |
| Bitácora inalterable, incluido `TRUNCATE` | ✅ ensayo |
| Documentación: auditoría, README, tipos regenerados | ✅ auditoría · ✅ README (sin comando nuevo; credencial del auditor en la plantilla) · ⏳ tipos tras P-1 |
| Revisión de pares | Abierta según D15 |
