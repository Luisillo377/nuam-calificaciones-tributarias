# Auditoría · HU-03 Registrar los cambios en una bitácora

| Campo | Valor |
|---|---|
| Historia | HU-03 · *Como auditor, quiero ver quién creó, modificó o eliminó cada calificación, con sus valores anteriores y nuevos, para responder ante una fiscalización.* (Informe Diagnóstico §3.2) |
| Épica / Sprint | E1 Acceso seguro y auditoría · Sprint 2 · tarea T08 · 5 pts · Must |
| Requisitos | **RF-17** Consultar bitácora · **RNF-05** Bitácora de solo inserción · RNF-02 (8 decimales, sin pérdida) |
| Encargo / decisiones | `docs/03_construccion/encargos/HU-03_bitacora.md` · D15 (revisión de pares por épica) · D16 (diseño de la consulta) · D17 (contradicciones X-1 a X-6) y su revisión del 14-nov (llave vigente, números exactos, cero deuda técnica) |
| Diseño de referencia | Prototipo EV2, pantallas 26 (auditor) y 28 (administrador) |
| Fecha | 14-nov-2026 (B7 y cierre técnico: 15-nov-2026) |
| Estado | **Aplicada en Supabase el 14-nov** (`20261114024232_bitacora_consulta.sql`) y verificada en la base real (95/95). B4 ✅ (API real, 6/6). B7 ✅ (15-nov, captura: [evidencias/HU-03_B7_bitacora_ajuste_ADP.png](evidencias/HU-03_B7_bitacora_ajuste_ADP.png)). Cerrada técnicamente (D15). **Hecho (19-nov-2026)**: revisión de pares de Matías Soto (adenda 2 de D15) y sesión guiada en el equipo del dueño, con `db:test` 121/121, `test:api` 19/19 y pruebas manuales OK. |
| Deuda técnica | **Deuda técnica: ninguna.** |

## 1. Alcance

| Tarea | Estado | Dónde |
|---|---|---|
| T1 Tabla de solo inserción | ✅ ya existía (verificada) | `…_modelo.sql` (`bitacora`), RLS `bitacora_select` |
| T2 Triggers | ✅ ya existían (verificados) | `…_logica.sql` |
| T2b Endurecimiento | ✅ nuevo | `supabase/migrations/20261114024232_bitacora_consulta.sql`: trigger `tr_bitacora_sin_truncate`, funciones `bitacora_llave_vigente` (STABLE, SECURITY INVOKER) y `json_numeros_exactos` (IMMUTABLE, recursiva), vista `v_bitacora` (security_invoker, D16/D17), índice completo `ix_bitacora_calif_id (calificacion_id, id)` que reemplaza a `ix_bitacora_calif` |
| T3a Capa de datos | ✅ nuevo | `app/src/bitacora/consulta.ts` (paginación por cursor de 50 en el servidor, filtros, días de Chile), `app/src/bitacora/diferencias.ts` (tres formas de JSON estándar, formato con `Intl.NumberFormat` desde el texto exacto) |
| T3b Pantalla `/bitacora` | ✅ nuevo | `app/src/paginas/BitacoraPage.tsx`, estilos en `app/src/index.css`, ruta en `app/src/App.tsx` (sigue protegida con `SoloRoles ['administrador','auditor']`) |

**Fuera de alcance (D16):** exportar CSV (HU-15), retención (Anexo A n.° 10), bitácora de cuentas y sesiones (HU-04).

## 2. Trazabilidad

| Requisito / criterio | Implementación | Prueba | Resultado |
|---|---|---|---|
| **Esc. 1** Al modificar el factor 8, la bitácora guarda fecha y hora, usuario, corredor, acción, origen, valor anterior y nuevo | Triggers existentes (`tr_bitacora_factor_update`) | **B1** (BD): María modifica F8 0,45 → 0,42 en una calificación de su corredora | ✅ ensayo |
| **Esc. 2** Editar o eliminar un registro es rechazado | `tr_bitacora_inalterable` + `REVOKE` + nuevo `tr_bitacora_sin_truncate` | **B2** (BD): UPDATE, DELETE y TRUNCATE como analista, auditor y administrador, y TRUNCATE como dueño de la tabla · **B4** (API): PATCH y DELETE con el token del auditor | ✅ ensayo · ✅ B4 |
| **RF-17** El auditor (y el administrador) consultan la bitácora | `v_bitacora` + RLS `bitacora_select` | **B3** (BD) · **B4** (API) · **B7** (manual) | ✅ ensayo · ✅ B4 · ✅ B7 ([evidencias/HU-03_B7_bitacora_ajuste_ADP.png](evidencias/HU-03_B7_bitacora_ajuste_ADP.png)) |
| **D16** Instrumento visible aunque la calificación sea de una corredora (administrador) o esté eliminada | `v_bitacora` toma la foto de la propia bitácora (INSERT o DELETE), sin unirse con `calificaciones` | **B3**: auditor y administrador ven TCOPEC (corredora) y TJEEP (eliminada) | ✅ ensayo |
| **D17** Cada fila muestra la llave **vigente** en el momento del cambio (instrumento, mercado, ejercicio, secuencia) | `bitacora_llave_vigente`: `valor_nuevo` de la fila → `valor_anterior` de la fila → `valor_nuevo` del registro anterior más reciente (`id < b.id`) de la misma calificación que contenga el campo | **B3b**: el UPDATE que cambia TCOPEC → TCOPEC2 muestra TCOPEC2 · **B3c**: un UPDATE posterior que solo cambia la descripción muestra TCOPEC2 · **B3e**: un UPDATE de factor muestra la llave vigente completa (TCOPEC2, AC, 2025, 136200) · **B3d**: el DELETE posterior muestra TCOPEC2 | ✅ ensayo |
| La foto del INSERT es la que queda al confirmar (la que ve Jorge en B7) | `ct_bitacora_insert` diferido (sin cambios) | **B3g**: ajuste con F8 0,6 confirmado: Creó, Manual, María, TB3G, `factores.8 = "0.60000000"` · **H12**: foto del ajuste con F8 y F11 | ✅ ensayo |
| La analista no ve la bitácora | RLS `bitacora_select` (sin cambios) | **B3** (BD) · **B4** (API) | ✅ ensayo · ✅ B4 |
| Ver los valores anteriores y nuevos campo por campo | `diferencias.ts` (foto completa, cabecera, factor) | **B5** (11 pruebas) | ✅ |
| **RNF-02** Factores con 8 decimales y coma, sin `parseFloat` ni `Number()` | `json_numeros_exactos` en la vista (cada número JSON → string exacto); la app usa el JSON estándar de supabase-js y formatea con `Intl.NumberFormat`, que acepta decimales en texto sin punto flotante | **B3f** (BD): `0.60000000` → `"0.60000000"` en objetos y arreglos anidados; la vista entrega factor `"0.40000000"`, monto `"9999999999.99999999"` y `factores.8` anidado como strings · **B5**: `9.999.999.999,99999999` (un `double` daría 10.000.000.000) | ✅ |
| Filtros por fecha (hora de Chile), acción, corredora, usuario e ID; paginación en el servidor | `consulta.ts`: paginación por cursor (`fecha_hora`, `id`) en lugar de OFFSET (hallazgo C-6) | **B6** (16 pruebas, incluidos los cambios de horario de abril y septiembre y el cursor con microsegundos) · **B4** (API): la página siguiente por cursor no repite ni salta filas | ✅ · ✅ B4 |
| Solo lectura, estados de carga, vacío y error; accesible | `BitacoraPage.tsx`: sin acciones de edición; `th scope`, `aria-expanded`, región desplazable con nombre | break-ui (§3) | ✅ |

## 3. Calidad

| Ámbito | Verificación | Resultado |
|---|---|---|
| Ensayo revertido | Migración + `pruebas_nube.sql` en una transacción revertida | ✅ **95/95** (88 previas + 7 nuevas: B3c, B3d, B3e, tres de B3f y B3g; H12 reforzada); base intacta tras el ensayo (sin vista, funciones, trigger ni índice nuevos; 5 calificaciones y 5 registros de bitácora, como antes) |
| Plan de consulta | `EXPLAIN` con 50.000 registros sintéticos (revertidos) | ✅ la búsqueda de la llave vigente usa `Index Scan Backward using ix_bitacora_calif_id` |
| Rendimiento | 50.000 registros sintéticos (500 calificaciones, fotos con 30 factores), revertidos | ✅ página 1: 12 ms · página 501 por cursor: 47 ms · conteo: 20 ms · `json_numeros_exactos` sobre 50.000 fotos: 1,3 s (antes 6,8 s) |
| Base real tras aplicar (14-nov) | `db push --remote` (antes `--dry-run`: solo esta migración) · `npm run db:test` | ✅ **95/95** en la base real |
| Tipos regenerados | `npm run db:types` | ✅ la fila de `v_bitacora` es idéntica a la escrita a mano (`valor_anterior`/`valor_nuevo` como `Json`). **Diferencias respecto del commit (reportadas):** el generador agrega las firmas de `bitacora_llave_vigente` y `json_numeros_exactos` y las relaciones de `v_bitacora` con `corredores` y `usuarios` (PostgREST las infiere ahora que la vista ya no usa un `LATERAL`). Solo agregan tipos; typecheck, 83/83 y build en verde |
| Advisors (14-nov, tras aplicar) | Seguridad y rendimiento | ✅ sin hallazgos nuevos: seguridad muestra lo mismo que en HU-01 (R-1 y R-3 aceptados en esa auditoría, e INFO intencional de `sesiones_actividad`); rendimiento solo trae INFO anteriores (FK sin índice en tablas de catálogo e índices sin uso todavía). Ninguno menciona la vista, las funciones ni el índice nuevos |
| Pruebas frontend | `npm test` | ✅ 83/83 (B5: 11, B6: 16) |
| Prueba de API | `npm run test:api` (14-nov, tras aplicar) | ✅ **10/10**: B4 6/6 (lectura del auditor con el ajuste de ADP de María en Corredora X y `factores.8 = "0.60000000"`; cursor sin repetir ni saltar; PATCH y DELETE rechazados; registro intacto; analista con 0 filas) y HU-02 4/4. Sin sesiones de prueba abiertas al terminar. Sin credenciales se omite (no rompe CI) |
| Estático / build | lint, typecheck, build | ✅ |
| Seguridad | Vista `security_invoker`; funciones nuevas `SECURITY INVOKER` con `search_path` vacío y `EXECUTE` solo para `authenticated` (revocado a `PUBLIC` y `anon`); sin `SECURITY DEFINER` nuevo; matriz RLS sin cambios | ✅ |
| break-ui | Demo, peor caso (nombre de 89 y razón social de 97 caracteres, instrumento de 20, secuencia 2.147.483.647, 30 factores, montos de 18 dígitos, registro sin usuario ni corredora, calificación eliminada, 12.345 registros), un registro, vacío, error · 1440 px, 320 px, zoom 200 %, modo oscuro · **repetido el 14-nov** con el nuevo formato (JSON con números como string): los seis detalles del peor caso, 320 px sin desbordar la página, Siguiente/Anterior por cursor, consola sin errores | ✅ 1 hallazgo corregido (C-1); sin hallazgos nuevos en la repetición |

## 4. Hallazgos

| # | Severidad | Hallazgo | Resolución |
|---|---|---|---|
| C-1 | **Alta** (usabilidad, break-ui) | A 320 px la tabla aplastaba sus columnas y partía los nombres letra por letra («Sistem / a»). | Ancho mínimo de la tabla con desplazamiento horizontal dentro de la tarjeta, cortes solo entre palabras e indicación «Desliza la tabla…» en pantallas angostas. Verificado. |
| C-2 | Media (RNF-02) | Si `v_bitacora` entregara `jsonb`, supabase-js convertiría los factores en números de JavaScript (0,45000000 → 0.45) y los montos de 18 dígitos perderían precisión. | Primero se resolvió con texto JSON y un lector propio (antigua DT-1). **Reemplazado por D17 (revisión del 14-nov)**: la vista entrega `jsonb` con cada número como string exacto (`json_numeros_exactos`) y la app usa JSON estándar. Se eliminaron `leerJsonExacto` y el tipo `Numero`. Pruebas B3f y B5. |
| C-3 | Media (correctitud) | Revisión del Tech Lead: `v_bitacora` tomaba el instrumento solo de la foto del INSERT, así que un UPDATE de cabecera que cambia el instrumento mostraba el instrumento antiguo. | D17: se toma primero de la propia fila y después de la foto (instrumento, mercado, ejercicio y secuencia). Prueba B3b. Corregido en la misma migración, que aún no se había aplicado. |
| C-4 | Baja (proceso) | Dos pruebas propias fallaron al escribirlas: el lector JSON usaba `\u0000` sin escapar y una expectativa ubicaba el día de 25 h en el domingo (es el sábado 4 de abril). | Corregidas; el código no tenía el defecto. |
| C-5 | Media (correctitud) | Y-1 e Y-2: la llave se tomaba de la fila o de la foto del INSERT, así que un UPDATE posterior que no cambiaba el instrumento mostraba el instrumento original, no el vigente. | **Resuelto por D17 (revisión del 14-nov)**: `bitacora_llave_vigente` aplica la regla a los cuatro campos de la llave. Pruebas B3c, B3d y B3e. |
| C-6 | **Alta** (rendimiento, revisión propia) | Con la vista que calcula la llave y los números por fila, la paginación por OFFSET hacía que Postgres evaluara esas funciones también para cada fila saltada: con 50.000 registros, la página 501 tardaba 11,5 s. Además, la primera versión de `json_numeros_exactos` se llamaba a sí misma por cada número (6,8 s por 50.000 fotos). | Paginación por cursor (`fecha_hora`, `id`) en `consulta.ts` y `BitacoraPage.tsx`: cada página calcula solo sus 50 filas (47 ms). La función convierte los escalares en la misma pasada y solo se llama a sí misma para objetos y arreglos (1,3 s por 50.000 fotos). La pantalla no cambia: ya tenía solo Anterior/Siguiente. Pruebas B6 y B4. |
| C-7 | Baja (revisión propia: solución estándar) | `formatearFactor` y `formatearMonto` armaban el formato chileno partiendo el texto a mano. | Reemplazados por `Intl.NumberFormat('es-CL')`, que formatea decimales en texto sin pasar por punto flotante (Chrome y Edge 106+, Firefox 116+; RNF-10). |
| C-8 | Baja (revisión propia) | El índice `ix_bitacora_calif (calificacion_id)` quedaba cubierto por el nuevo índice completo `(calificacion_id, id)`. | Se elimina en la misma migración, para no mantener un índice redundante. |
| C-9 | Media (**defecto de las pruebas**) | El bloque de pruebas ejecuta `SET CONSTRAINTS ALL IMMEDIATE` al inicio y `t_debe_fallar` lo repite, así que la foto del INSERT (`ct_bitacora_insert`, diferido) se tomaba antes de grabar los factores (`factores: {}`). El ensayo nunca probaba la foto como queda en producción, que es la que ve Jorge en B7. H12 daba por buena esa foto incompleta porque no revisaba los factores. | **Corregido con B3g** (revisión del Tech Lead al commit 14af5b6): `SET CONSTRAINTS ct_bitacora_insert DEFERRED`, María ajusta una oficial con F8 0,6 y `IMMEDIATE` dispara el trigger como el COMMIT; Jorge ve en `v_bitacora` Creó, Manual, María, el instrumento de la oficial y `factores.8 = "0.60000000"`. H1 crea su ajuste igual y H12 ahora exige la foto con F8 y F11. B1 (UPDATE de factor) y B3f (foto del DELETE, que es un trigger BEFORE) no dependían de la foto diferida. Solo cambió `pruebas_nube.sql`; la migración no. |
| C-10 | Baja (defecto de las pruebas) | La primera corrida de B4 falló al iniciar sesión como María con `otra_sesion`: Vitest ejecutaba en paralelo los dos archivos de API y ambos inician sesión con María, así que la sesión única (D12) rechazaba la segunda. No quedaron sesiones abiertas: `signOut` las cierra en el servidor. | `fileParallelism: false` en `app/vitest.api.config.ts`: un archivo a la vez. Repetido: 10/10. |

## 5. Contradicciones reportadas y su resolución

| # | Contradicción | Estado |
|---|---|---|
| X-1 | Prototipo con «Exportar CSV» vs D16 | **Resuelto por D17**: no se incluye (ningún RF exporta la bitácora). Ver §5.1. |
| X-2 | INGRESAR/MODIFICAR/ELIMINAR vs Creó/Modificó/Eliminó | **Resuelto por D17**: Creó / Modificó / Eliminó (lenguaje de la HU). |
| X-3 | Columnas Campo/Anterior/Nuevo vs detalle expandible | **Resuelto por D17**: detalle expandible. |
| X-4 | B7 esperaba «F8 0 → 0,60» | **Resuelto por D17**: se corrigió la prueba, no el diseño; el ajuste de HU-02 es un INSERT (D14). |
| X-5 | Valores como texto JSON | **Resuelto por D17 (revisión del 14-nov)**: la base convierte cada número a string exacto y la app usa JSON estándar; se eliminó el lector propio (C-2). |
| X-6 | Subtítulo del prototipo con numeración antigua | **Resuelto por D17**: la app no muestra códigos de requisito. Ver §5.1. |

X-1 a X-4 y X-6: el código ya coincidía con D17.

**Reportes de la construcción:**

| # | Reporte | Estado |
|---|---|---|
| Y-1 | D17 nombraba tres campos de la llave; la revisión agregaba la secuencia. | **Resuelto por D17 (revisión del 14-nov)**: son los cuatro campos (`instrumento`, `mercado`, `ejercicio`, `secuencia_evento`). |
| Y-2 | Un UPDATE posterior que no cambia el instrumento mostraba el de la foto original. | **Resuelto por D17 (revisión del 14-nov)**: llave vigente (C-5), pruebas B3c, B3d y B3e. |

### 5.1 Desviaciones del prototipo (aceptadas)

| Prototipo (pantalla 26) | Implementación | Motivo |
|---|---|---|
| Botón «Exportar CSV» | No existe | D17 / X-1: ningún RF pide exportar la bitácora; RF-19 (HU-15) exporta calificaciones. |
| Subtítulo con «(HU-06, RF-14)» | Sin códigos de requisito | D17 / X-6: misma regla que HU-01; el prototipo se corrige al actualizar Figma. |

### 5.2 Deuda técnica

**Deuda técnica: ninguna.** La antigua DT-1 (`leerJsonExacto`) se eliminó con D17 (revisión del 14-nov) y quedó registrada como hallazgo resuelto (C-2).

Revisión propia de atajos y código hecho a mano (pedida en la revisión del 14-nov):

| Código | Resultado |
|---|---|
| `leerJsonExacto` y el tipo `Numero` | Eliminados (C-2). |
| `formatearFactor` / `formatearMonto` | Reemplazados por `Intl.NumberFormat` (C-7). |
| Paginación por OFFSET | Reemplazada por cursor (C-6). |
| Orden de las columnas de factores con `Number()` | Reemplazado por `localeCompare` con `numeric: true`. |
| `inicioDiaChile` (busca la medianoche de Chile en pasos de 30 min) | **Se mantiene.** La alternativa estándar, `Temporal.ZonedDateTime.startOfDay()`, todavía no está en todos los navegadores de RNF-10. Usa `Intl.DateTimeFormat` con la zona IANA y está cubierta por B6 (cambios de horario de abril y septiembre). |
| Fecha de pago «AAAA-MM-DD» → «DD-MM-AAAA» con una expresión regular | **Se mantiene.** Es una fecha sin hora: pasarla por `Date` la movería de día según la zona horaria. |

## 6. Pendientes y riesgos

| ID | Pendiente | Responsable | Bloquea DoD |
|---|---|---|---|
| P-3 | **B7** (corregido por D17): Jorge abre `/bitacora` y encuentra el ajuste de HU-02 sobre ADP con acción **«Creó»**, origen **Manual**, autora **María Pérez** y, en el detalle, **Factor-08 «— → 0,60000000»**. **✅ Hecho el 15-nov.** El usuario inició sesión como Jorge en la app (`npm run dev` en `app/`, <http://localhost:5173/login>); la sesión no se creó con tokens, `t_como` ni `service_role`. En `/bitacora` (filtro por omisión, 09-11 a 15-11) la fila «13-11-2026 23:18:45 · María Pérez · Corredora X · Creó · Manual · ADP · sec. 133947» muestra en el detalle Factor-08 «— → 0,60000000» (y Factor-11 «— → 0,40000000», ajuste de la oficial 41). Todo coincide con lo esperado. Captura: [evidencias/HU-03_B7_bitacora_ajuste_ADP.png](evidencias/HU-03_B7_bitacora_ajuste_ADP.png) (no muestra correos: la barra lateral solo dice «Jorge Silva · Auditoría · Cumplimiento»). Después se cerró la sesión de Jorge desde la app y se verificó en la base: `auth.sessions` y `sesiones_actividad` sin filas. | Equipo | — (cerrado) |
| ~~P-4~~ | ~~Revisión de pares (D15)~~ → **hecha el 19-nov**: Matías Soto (adenda 2 de D15), con sesión guiada. | Equipo | — |

Riesgos: ninguno abierto. Los anteriores R-1 (crecimiento de la subconsulta) y R-2 (`count: 'exact'`) quedaron medidos con 50.000 registros (§3, rendimiento: búsqueda por índice y conteo de 20 ms). R-3 se resolvió con C-5.

**Evidencia de B7** (15-nov, Jorge Silva, auditor):

![B7: el ajuste de ADP de María Pérez en la bitácora, con Factor-08 «— → 0,60000000»](evidencias/HU-03_B7_bitacora_ajuste_ADP.png)

## 7. Definition of Done

| Criterio | Estado |
|---|---|
| Esc. 1 y Esc. 2 con evidencia en la base, la API y la pantalla | ✅ base (ensayo y base real) · ✅ API (B4) · ✅ pantalla (B7, [evidencias/HU-03_B7_bitacora_ajuste_ADP.png](evidencias/HU-03_B7_bitacora_ajuste_ADP.png)) |
| Pruebas B1–B7 en verde, sin regresiones | ✅ B1, B2, B3 (incl. B3b–B3g), B4, B5, B6, B7 |
| RLS sin cambios; vista `security_invoker`; la analista ve 0 filas | ✅ |
| Bitácora inalterable, incluido `TRUNCATE` | ✅ ensayo |
| Documentación: auditoría, README, tipos regenerados | ✅ auditoría · ✅ README (sin comando nuevo; credencial del auditor en la plantilla) · ✅ tipos regenerados tras aplicar |
| Deuda técnica | ✅ ninguna |
| Revisión de pares | ✅ Matías Soto, 19-nov (adenda 2 de D15) |
