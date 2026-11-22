# Auditoría · HU-05 Consultar calificaciones con filtros

| Campo | Valor |
|---|---|
| Historia | HU-05 · *Como analista tributario del corredor, quiero filtrar las calificaciones por mercado, origen y período, para revisar los factores que se aplicarán a mis clientes.* |
| Jira | **NUAM-25** (subtareas NUAM-48 T1 Filtros y NUAM-49 T2 Grilla y paginación) |
| Épica / Sprint | E2 · Sprint 3, con inicio adelantado al 22-nov (D22 C-1) · 5 pts · Must · T12 |
| Requisitos | **RF-03** Consultar calificaciones · **RNF-07** (nombres oficiales y formato chileno) · escenarios 1 a 3 de la HU · plan de pruebas §4, fila HU-05 · prueba de rendimiento **R4** del informe EV2 |
| Encargo / decisiones | `docs/03_construccion/encargos/HU-05_consulta.md` · **D22** y su **adenda del 22-nov (C-7a a C-7d)** · D6, D14, D15, D20 G-10, D21 |
| Diseño de referencia | Prototipo EV2, pantallas 05 a 07 (consulta) y Figura 14 (responsive) · `docs/02_diseno/prototipo/10_pantalla_calificaciones.png` y `14_responsive.png` |
| Fecha | 22-nov-2026 |
| Estado | **Construida y aplicada en Supabase el 22-nov** (migración `20261122150000`, con el OK del usuario). Verificada en la base real (`db:test` **140/140**), contra la API real (`test:api` **28/28**) y en la app (`npm test` **171/171**). **Abierta:** R4 no cumple el criterio (Z-1, la decide el Tech Lead) y faltan **M1 a M3** del usuario (anexo). Revisión de pares de la E2: al cierre de la épica (D15). |
| Deuda técnica | **Ninguna aceptada.** R4 queda **abierta como defecto**, no como riesgo: espera la decisión de Z-1. |

## 1. Alcance

| Tarea | Estado | Dónde |
|---|---|---|
| T0.1 `fecha_pago_orden` | ✅ aplicada | `supabase/migrations/20261122150000_consulta_calificaciones.sql`: `CREATE OR REPLACE VIEW v_calificaciones_vigentes` con `fecha_pago_orden date` **al final**; sigue con `security_invoker = true`. `v_grilla_calificaciones` no cambia |
| T0.2 Aviso de cambios (adenda D22) | ✅ aplicada | Misma migración. **Sin `ALTER PUBLICATION`** (C-7a). Trigger `tr_calificaciones_aviso` (`AFTER INSERT OR UPDATE OR DELETE`, por fila) → `tg_calificaciones_aviso()` (`SECURITY DEFINER`, `search_path = ''`, nombres calificados, `REVOKE` a `PUBLIC`, `anon` y `authenticated`) → `realtime.send({op, id}, 'cambio', tema, private => true)`. Si el envío falla, solo `RAISE WARNING` (C-7b). Política `calif_aviso_select` en `realtime.messages`: solo `SELECT` para `authenticated`, sin `INSERT` y sin política para `anon` (C-7c) |
| T1 Filtros (NUAM-48) | ✅ nuevo | `app/src/calificaciones/consulta.ts` (consulta, validación, `range()`, catálogos, temas y suscripción; recibe el cliente como parámetro) y `app/src/calificaciones/fuente.ts` (lo liga al cliente de la app). Mercado desde `mercados`, Origen Todos/Sistema/Manual/Archivo y Período del año actual a 2000; por defecto **AC, Todos y año actual − 1**. Buscar → página 1; Limpiar → valores por defecto y busca |
| T2 Grilla y paginación (NUAM-49) | ✅ nuevo | `app/src/paginas/CalificacionesPage.tsx` reemplaza el inicio provisorio y conserva el encabezado por rol. `<table>` semántica con `<caption>`, `th scope`, Instrumento como `th scope="row"` **fijo** al desplazar, F8 a F37 con `abbr`/`title` del nombre oficial y Corredora («Bolsa» si es oficial) solo para el auditor. «Filas 1–50 de N» con Anterior y Siguiente, que se deshabilitan en los extremos. Estados de cargando, «No hay registros» y error con «Reintentar». `aria-live="polite"` anuncia «Grilla actualizada». En pantallas angostas, resumen de filtros y hoja inferior (`<dialog>` nativo) |
| Formato (RNF-07) | ✅ nuevo | `app/src/lib/formato.ts`: 8 decimales con coma desde el **texto exacto** (`::text`, RNF-02), truncado y no redondeado, «—» para el nulo, separador de miles en el factor de actualización y señal de factor fuera del rango 0 a 1. La bitácora reutiliza el mismo formateador (`diferencias.ts` lo reexporta) |
| `resumen.ts` borrado | ✅ | `app/src/calificaciones/resumen.ts` y su prueba (3 pruebas) quedaron sin uso. El aislamiento de HU-01 que cubrían lo prueban ahora **G1** (base) y **G5/G6** (API real) |
| break-ui | ✅ | `app/src/dev/calificacionesFixtures.ts` y la pantalla `calificaciones` en `/_dev/peores-casos` (Demo, Worst case como auditor, One, Admin, Empty y Error) |
| Pruebas | ✅ | `supabase/pruebas/pruebas_nube.sql` (G1 a G4), `supabase/pruebas/rendimiento_r4.sql` (R4, `npm run db:r4`), `app/src/api/consulta.apitest.ts` (G5 a G7), `app/src/lib/formato.test.ts` (G8) y `app/src/calificaciones/consulta.test.ts` (G9) |
| Documentación | ✅ | README: `db:test` con 140 pruebas, `db:r4` nuevo y nota sobre la partición de Realtime · `database.types.ts` regenerado (+1 línea: `fecha_pago_orden`) |

## 2. Trazabilidad

| Requisito / criterio | Implementación | Prueba | Resultado |
|---|---|---|---|
| **RF-03 / Esc. 1** El analista filtra por mercado, origen y período y ve sus calificaciones con F8 a F37 y el origen | `consultarCalificaciones` sobre `v_calificaciones_vigentes` con `.eq()` por filtro; la página muestra las 30 columnas | **G5** (API real: María ve ADP y ADPCL como ajustes Manual y AGG y AIG como oficiales Sistema, con 30 factores) · **G9** · **M1** | ✅ G5 · ✅ G9 · ⏳ M1 |
| **Esc. 2** Cada analista ve su versión local y no la de otra corredora (D14) | `v_calificaciones_vigentes` + RLS `calif_select` (sin cambios) | **G1** (base: María, Andrés, Jorge y Paula) · **G5** (Andrés: ninguna fila de X en 12 combinaciones de filtros) · **M2** | ✅ G1 · ✅ G5 · ⏳ M2 |
| **Esc. 3** Sin resultados: «No hay registros»; Limpiar vuelve a los valores por defecto y busca | Estado vacío; `limpiar()` usa `filtrosPorDefecto()` | **G2** (Archivo da 0 filas sin error) · **G5** (Archivo por la API) · **G9** (valores por defecto y Limpiar) · break-ui a 375 px · **M3** | ✅ · ⏳ M3 |
| D22 C-3 Orden estable | Ejercicio desc, mercado, instrumento, `fecha_pago_orden`, secuencia e `id` | **G3** (misma fecha: la oficial antes que su ajuste; el orden se mantiene aunque las filas lleguen desordenadas) · **G9** (las 6 llamadas a `order`) | ✅ |
| D22 C-4 Filtros por defecto y validación de la entrada | `filtrosPorDefecto`, `ejerciciosDisponibles`, `validarFiltros` (mercado `^[A-Z]{2}$`, origen del enum y ejercicio entero de 2000 al año actual) | **G9** | ✅ |
| D22 C-5 Paginación en el servidor | `range()` de 50 filas con `count: 'exact'`; si la página ya no existe (`PGRST103`), muestra la última | **G9** (rangos y retroceso a la última página) · break-ui (10.004 filas) | ✅ |
| **R4** Primera página en menos de 1 s con 10.000 filas | — | `npm run db:r4` | ❌ **1.195–1.243 ms** (Z-1) |
| D22 C-6 / RNF-07 Columnas, nombre oficial y formato chileno | Encabezado `F8` con `abbr`/`title` desde `columnas_sii`; `celdaFactor` y `celdaFactorActualizacion` | **G8** · break-ui | ✅ |
| D22 C-6 Corredora solo para el auditor | Columna «Corredora» con la razón social, o «Bolsa» si es oficial | break-ui (Worst case como auditor) · **M2** | ✅ · ⏳ M2 |
| D22 C-6 Instrumento fijo y uso con teclado | `position: sticky` en la columna; región desplazable con `tabIndex=0` y foco visible | break-ui (Instrumento en `left: 0` después de desplazar hasta F37) | ✅ |
| **Adenda D22 C-7a** Sin fuga de DELETE | `calificaciones` fuera de `supabase_realtime` | **G4** (base) · verificación después de aplicar | ✅ |
| **C-7b** Trigger con aviso mínimo al tema de la fila | `tg_calificaciones_aviso` | **G4**: 3 avisos a `oficial` y 1 a `corredor:<X>`, privados, solo `{op, id}`; el DELETE de un ajuste de X avisa solo a `corredor:<X>`; la función no la ejecutan `PUBLIC`, `anon` ni `authenticated` | ✅ |
| **C-7c** Quién lee cada tema | `calif_aviso_select` | **G4**: María lee `oficial` y `<X>` pero no `<Y>`; Jorge lee todos; Paula solo `oficial`; anónimo ninguno; María no puede publicar (sin `INSERT`) | ✅ |
| **C-7d** El cliente usa canales privados con `setAuth()` y vuelve a pedir la página | `temasDeAviso` y `suscribirAvisos` (espera de 500 ms); la página se suscribe desde el módulo y cancela al desmontar | **G9** (temas por rol, `private: true`, una ráfaga da un solo aviso, cancelar descarta el pendiente) · **G7 (a)–(d)** API real | ✅ |
| **G7** Realtime respeta la RLS | — | (a) María recibe el aviso y Andrés ninguno · (b) Andrés no se une a `<X>` · (c) sin sesión no se une a ningún tema · (d) María crea un ajuste y lo elimina: Andrés no recibe nada | ✅ 4/4 |
| A03 / D20 G-2 Entrada maliciosa | Validación en `consulta.ts` + PostgREST parametrizado | **G6**: `consulta.ts` rechaza sin llamar a la base; directo a la API, 5 cargas (`'-`, `AC' OR '1'='1`, `AC),corredor_id.eq.(9`, en origen y en ejercicio) dan 0 filas o 4xx, nunca 500 ni filas de X | ✅ |
| D20 G-10 Las páginas no importan `lib/supabase` | `CalificacionesPage` usa `calificaciones/fuente.ts` | Regla de oxlint (lint 0) | ✅ |
| D22 C-8 Alcance | Sin botones de ingresar, modificar, eliminar, copiar ni carga; sin detalle del origen (HU-09) | Revisión de la pantalla | ✅ |
| D22 C-9 Celular | Hoja inferior de filtros y grilla con Instrumento fijo | break-ui a 375 px · **M3** | ✅ · ⏳ M3 |

## 3. Calidad

| Control | Comando | Resultado |
|---|---|---|
| Ensayo revertido de la migración (versión corregida por la adenda) | migración + `pruebas_nube.sql` en una consulta que termina en `RAISE EXCEPTION` | ✅ **140/140** (121 previas + 19 nuevas: G1 a G4) |
| Despliegue (22-nov, con el OK del usuario) | `db push --remote --dry-run` (solo `20261122150000`) → `db push --remote --yes` | ✅ aplicada |
| Verificación después de aplicar | consulta de solo lectura | ✅ `security_invoker=true` · última columna `fecha_pago_orden:date` · `calificaciones` fuera de `supabase_realtime` (0) · `tg_calificaciones_aviso`: `SECURITY DEFINER`, `search_path=""`, sin `EXECUTE` para `PUBLIC`, `anon` ni `authenticated` · `tr_calificaciones_aviso` activo · `calif_aviso_select`: `SELECT`, `{authenticated}`, única política de `realtime.messages` |
| Advisors (antes y después) | `db advisors --remote --type all --level info` | ✅ **23 antes y 23 después, ninguno nuevo ni resuelto** (los conocidos: el INFO de `sesiones_actividad`, el 0029 de las funciones `SECURITY DEFINER` ya aceptadas, la protección de contraseñas filtradas y los INFO de rendimiento de índices) |
| Base real | `npm run db:test` | ✅ **140/140** |
| Tipos | `npm run db:types` | ✅ +1 línea (`fecha_pago_orden: string \| null`) |
| Pruebas de la app | `npm test` | ✅ **171/171** (140 previas − 3 de `resumen.ts` + 34 nuevas: G8 11 y G9 23) |
| Lint · tipos · build | `npm run lint` · `npm run typecheck` · `npm run build` | ✅ sin advertencias |
| Pruebas de API | `npm run test:api` | ✅ **28/28** (19 previas + 9 nuevas: G5 3, G6 2 y G7 4) · sesiones 0 antes y después |
| Rendimiento R4 | `npm run db:r4` | ❌ **FALLA** (§3.1) |
| break-ui | `/_dev/peores-casos?pantalla=calificaciones` a 375 px y en escritorio, tema oscuro | ✅ tras corregir B-1 a B-3 (§4) · sin errores en consola |

### 3.1 R4 · medición y `EXPLAIN ANALYZE`

`supabase/pruebas/rendimiento_r4.sql` (`npm run db:r4`) corre todo entre `BEGIN` y `ROLLBACK`. Crea una corredora y una analista de prueba con sesión vigente, carga 10.000 calificaciones (un tercio por archivo, 50 instrumentos y 300 fechas) con sus 300.000 factores, y mide **como la analista** (rol `authenticated`, RLS activa) la sentencia que arma PostgREST para la primera página: `select=*`, `count=exact`, `mercado=eq.AC`, `ejercicio=eq.2025`, el orden de C-3 y `range(0, 49)`. Son 5 ejecuciones.

| Medición (22-nov, base real con la migración aplicada) | Resultado |
|---|---|
| Filas visibles para la analista | 10.004 (sus 10.000 más las 4 oficiales reales) |
| Tiempos de las 5 ejecuciones | 1.243,0 / 1.199,0 / 1.195,2 / 1.199,9 / 1.200,5 ms |
| `EXPLAIN ANALYZE` | Execution Time **1.343,1 ms**; planificación 2,1 ms |
| Criterio | < 1.000 ms → **FALLA** |
| Dato para HU-11 (pedido por el Tech Lead) | Insertar las 10.000 calificaciones y 300.000 factores **con el trigger de aviso activo** (más la bitácora) tomó **28.333,6 ms** y dejó **10.000 avisos** en `calificaciones:corredor:<X>`, uno por fila |

**Dónde se va el tiempo** (plan completo en [HU-05_R4_explain_vista_actual.txt](evidencias/HU-05_R4_explain_vista_actual.txt)):

```
Aggregate (actual time=1342.063..1342.088)
  InitPlan 31  -- el count exacto
    -> Aggregate (actual time=606.169..606.181)
       -> GroupAggregate (actual time=1.837..592.858 rows=10004)        ← pivota los 30 factores de las 10.004 filas
          -> Index Only Scan using factores_pkey (rows=30 loops=10004)
             -> Index Scan using calificaciones_pkey (loops=300120)       ← RLS de factores (EXISTS) por cada factor
  -> Limit (actual time=735.065..735.086 rows=50)  -- la página
     -> Sort (actual time=735.063..735.077 rows=50)
        -> GroupAggregate (actual time=1.841..710.416 rows=10004)        ← vuelve a pivotar las 10.004 para quedarse con 50
           -> Index Scan using factores_pkey (rows=30 loops=10004)
              -> Index Scan using calificaciones_pkey (loops=300120)
Planning Time: 2.089 ms
Execution Time: 1343.079 ms
```

`v_calificaciones_vigentes` se apoya en `v_grilla_calificaciones`, que pivota con `GROUP BY c.id` sobre `factores`. Postgres arma la fila completa de las 10.004 calificaciones antes de filtrar, ordenar y cortar, y lo hace **dos veces**: una para el conteo, que no necesita factores, y otra para la página, que usa 50. Cada uno de los 300.120 factores pasa además por la política `fact_select`, que consulta `calificaciones`.

**Alternativa medida, sin aplicar** (Z-1; plan en [HU-05_R4_explain_alternativa_lateral.txt](evidencias/HU-05_R4_explain_alternativa_lateral.txt)): una vista con las mismas columnas en el mismo orden, `security_invoker` y la misma RLS, pero que pivota los factores **por fila con `LEFT JOIN LATERAL`** en vez de `GROUP BY`. Con los mismos datos y la misma consulta tardó **39,8 / 21,1 / 20,9 / 20,7 / 20,9 ms** (Execution Time 24,3 ms): el filtro, el orden y el corte se aplican a `calificaciones` y solo se pivotan las 50 filas de la página, y el conteo ya no toca `factores`.

## 4. Hallazgos

| # | Severidad | Hallazgo | Resolución |
|---|---|---|---|
| H-1 | **Alta** (seguridad, **encontrado por el Tech Lead** antes del `db push`) | Con `calificaciones` en `supabase_realtime`, los `DELETE` de *Postgres Changes* llegan sin RLS (con el `id`) a cualquier suscriptor, incluso sin sesión. | **Adenda de D22 (C-7a a C-7d)**: trigger con `realtime.send()` a temas privados por corredora y RLS de `SELECT` en `realtime.messages`. G4 y G7 lo prueban. La primera versión de la migración nunca se aplicó. |
| H-2 | Media (pruebas, revisión propia) | `realtime.messages` no tenía particiones: Realtime las crea solo mientras el servicio del proyecto está activo. Sin la partición del día, `realtime.send()` no guarda nada (el trigger solo advierte) y el primer ensayo abortó en G4. | Bastó una conexión a un canal **público** de diagnóstico, sin datos del negocio, para que Realtime creara las particiones del 21 al 25-nov. G4 revisa primero la partición del día y, si falta, dice «abre la app (activa Realtime) y repite» en vez de abortar. README actualizado. No afecta a los usuarios: sin nadie conectado no hay a quién avisar. |
| H-3 | Media (RNF-02, revisión propia) | La API entrega los `numeric` como número JSON, y `Number()` o `parseFloat` sobre un factor contradice RNF-02 (lo que ya evitaba la bitácora, D17). | La consulta pide cada factor y el factor de actualización con `::text` y `lib/formato.ts` formatea desde el texto exacto con `Intl.NumberFormat`. |
| H-4 | Baja (diseño, revisión propia) | El formateador de 8 decimales existía solo en `bitacora/diferencias.ts`. | Pasa a `lib/formato.ts`, como pide el encargo, y la bitácora lo reutiliza: no hay dos formatos. Sus pruebas (`diferencias.test.ts`) siguen pasando sin cambios. |
| B-1 | Media (break-ui) | Una descripción de 200 caracteres o una razón social de 120 hacían que una fila ocupara 5 líneas (unos 120 px). | Se recortan a 2 líneas (`line-clamp`) y el texto completo queda en `title`. Las filas bajan a 47–67 px. |
| B-2 | Media (break-ui, accesibilidad) | Al cerrar la hoja de filtros (Esc, X o Buscar), el foco quedaba en `body`. | El foco vuelve al botón «Filtros». Verificado con Esc a 375 px. |
| B-3 | Baja (break-ui, RNF-07) | El factor de actualización (`NUMERIC(18,8)` sin rango) se mostraba sin separador de miles: «1234567890,12345678». | `celdaFactorActualizacion` usa punto de miles: «1.234.567.890,12345678». Prueba G8. |
| B-4 | — (break-ui, se mantiene) | Factores fuera de 0 a 1 (−0,25 y 1,25 en los datos de prueba; la base no los admite): se muestran en rojo, con `title` y texto para lector de pantalla «fuera del rango permitido». | Comportamiento pedido por G8 («señalados»). |

Lo que break-ui no rompió: nulos («—» en todas las columnas), secuencia máxima de `integer` (2.147.483.647), instrumento de 20 caracteres, 10.004 filas con paginación (Anterior se deshabilita en la página 1 y «Filas 51–100 de 10.004» en la siguiente), «No hay registros», error de red con «Reintentar», tema oscuro y 375 px sin desborde horizontal de la página.

## 5. Contradicciones reportadas (las decide el Tech Lead)

| # | Contradicción | Qué hice | Qué se necesita |
|---|---|---|---|
| **Z-1** | **R4 no cumple** (1,2 s contra < 1 s). D22 C-5 dice que se reporte con la medición y que no se cambie el conteo. T0 dice «no cambies `v_grilla_calificaciones`», y la causa está en el `GROUP BY` que `v_calificaciones_vigentes` hereda de esa vista. | Medí y reporto. No cambié el conteo ni la vista. Medí una alternativa dentro de una transacción revertida (§3.1). | Decidir entre (a) **redefinir `v_calificaciones_vigentes`** (sin tocar `v_grilla_calificaciones`) con el pivote `LATERAL`, que da las mismas columnas en el mismo orden, `security_invoker` y la misma RLS, a unos 21 ms; requiere una migración nueva y una prueba que compare las filas de las dos definiciones; (b) aceptar R4 fuera del criterio; (c) otra. **Mi recomendación es (a).** Mientras tanto, R4 queda abierto como defecto y la HU no se cierra. |
| Z-2 | El encargo y el CLAUDE.md piden usar la skill `pick-ui-library` antes de crear un componente; **esa skill no existe** en este entorno. | Seguí lo que D22 y el encargo ya deciden: `<table>` semántica y `<dialog>` nativo para la hoja, **sin dependencias nuevas**. | Confirmar o indicar dónde está la skill. |
| Z-3 | G8 pide que «9 decimales se muestren con 8, sin recalcular»; no dice si se trunca o se redondea. | **Trunco** (`roundingMode: 'trunc'`): redondear cambia el último dígito, y eso es recalcular. La base guarda 8 decimales, así que no se ve en datos reales. | Confirmar. |
| Z-4 | C-4 pide «sin códigos escritos en el código» y también «por defecto `AC`». | Las opciones salen de `mercados`. El único código escrito es la constante `MERCADO_POR_DEFECTO = 'AC'`. | Informativa. |
| Z-5 | El encargo original de G7 decía «2 registros en la bitácora por ejecución»; la versión de la adenda agrega (d). | Cada ejecución de `test:api` deja **4 registros de María**: 2 UPDATE del ajuste de ADP (id 170: cambia la descripción y la restaura) y 1 INSERT y 1 DELETE de un ajuste temporal de AIG. Verificado el 22-nov: exactamente esos 4, y las 6 calificaciones reales quedan iguales. | Informativa. |
| Z-6 | C-7d: el auditor se suscribe a `oficial` y a cada corredora **del catálogo al abrir la pantalla**. | Si se crea una corredora con la pantalla abierta, sus avisos llegan al recargar. | Informativa. |
| Z-7 | Con la carga masiva (HU-11), el trigger avisa **una vez por fila**: 10.000 mensajes en `realtime.messages` por cada carga de 10.000 (§3.1). La grilla los agrupa (500 ms), pero ocupan la tabla. | Dato pedido para HU-11; no cambié el diseño. | Decidir en HU-11 si conviene un aviso por sentencia. |

### 5.1 Desviaciones del prototipo

| Pantalla | Desviación | Motivo |
|---|---|---|
| 05–07 | Se agrega la columna **Mercado** y, para el auditor, **Corredora**. | D22 C-6. |
| 05–07 | Encabezado **«F8»** con el nombre oficial en `abbr`/`title`, en vez de «Factor-08». | Encargo T2 y D6. |
| 05–07 | ISFUT dice **«Sí»/«No»**, en vez de «N». | Encargo T2. |
| 05–07 | El factor de actualización se muestra con 8 decimales («0,00000000»), en vez de «0». | RNF-07: también es un factor. |
| 05–07 | **50 filas** por página con **Anterior / Siguiente** y «Filas 1–50 de N», en vez de 200 filas, páginas numeradas y «Elementos mostrados 1 - 200 de 763». | D22 C-5 y encargo T2. |
| 05–07 | Sin la fila de filtros por columna. | No está en RF-03, la HU ni D22. |
| 05–07 | Sin selección de fila ni los botones Ingresar, Modificar, Eliminar, Copiar, Carga x factor y Carga x monto. | D22 C-8: son HU-06 a HU-11, y no se muestran botones deshabilitados. |
| Fig. 14 | En celular, la **grilla con desplazamiento horizontal**, no la lista de tarjetas, y sin la vista de detalle por fila. | D22 C-9: el detalle es de HU-08. |
| Fig. 14 | Los filtros aplicados se muestran como etiquetas que pasan a una segunda línea si no caben; el prototipo las muestra en una sola línea. | Sin desplazamiento horizontal escondido en celular. |

### 5.2 Deuda técnica

**Ninguna aceptada.** H-1 a H-4 y B-1 a B-3 están corregidos. **R4 (Z-1) queda abierta como defecto** hasta la decisión del Tech Lead; no se rebaja a riesgo.

## 6. Pendientes

| ID | Pendiente | Responsable | Bloquea DoD |
|---|---|---|---|
| P-1 | Decidir **Z-1** (R4) y, si es (a), aplicar la migración nueva con el OK del usuario y repetir R4. | Tech Lead → programador | **Sí** |
| P-2 | **M1 a M3** con inicio de sesión real (anexo). | Usuario | **Sí** |
| P-3 | Confirmar Z-2 y Z-3. | Tech Lead | No |
| P-4 | Revisión de pares de la E2, al cierre de la épica (D15). | Equipo (revisor que asigne el Tech Lead) | Al cierre de E2 |

## 7. Definition of Done

| Criterio | Estado |
|---|---|
| Escenarios 1 a 3 con evidencia en la base, la API y la pantalla | ✅ base (G1–G3) · ✅ API (G5) · ⏳ pantalla (M1–M3) |
| G1 a G9, R4 y M1 a M3 en verde, sin regresiones | ✅ G1–G9 · ❌ R4 (Z-1) · ⏳ M1–M3 · db:test 140/140, test 171/171, test:api 28/28 |
| La matriz RLS no cambia y Realtime respeta la RLS | ✅ las tablas del negocio no cambian; política nueva solo en `realtime.messages` (C-7c) · ✅ G4 y G7 |
| Rendimiento: primera página < 1 s con 10.000 filas | ❌ 1,2 s (Z-1) |
| Accesibilidad con teclado y break-ui sin hallazgos abiertos | ✅ |
| Documentación: auditoría, tipos regenerados y README | ✅ |
| Revisión de pares de la E2 | Abierta según D15 (al cierre de la épica) |

## Anexo · Pasos de M1 a M3 (los hace el usuario, con inicio de sesión real)

Antes: el servidor de desarrollo corre en `http://localhost:5173` en el navegador integrado. Cada persona entra **en su turno** y cierra sesión al terminar (sesión única, D12). Los datos de la nube son los de hoy: oficiales ADP, ADPCL, AGG y AIG, y los ajustes de la Corredora X sobre ADP y ADPCL.

**M1 · Escenario 1 (María, Corredora X)**
1. María inicia sesión. *Calificaciones* abre con **Acciones, Todos y 2025** ya elegidos. Pulsar **Buscar**.
2. Se ven 4 filas: **ADP** y **ADPCL** con origen **Manual** (sus ajustes) y **AGG** y **AIG** con origen **Sistema** (oficiales). Pie: «Filas 1–4 de 4». **Captura 1.**
3. Deslizar la grilla hacia la derecha hasta **F37**: la columna Instrumento queda fija. Poner el cursor sobre «F8» y ver su nombre oficial. **Captura 2.**

**M2 · Escenario 2 (Andrés y Jorge)**
1. María cierra sesión. Andrés inicia sesión y busca lo mismo: ve las **4 oficiales** (las 4 con origen Sistema) y ningún ajuste de la Corredora X. **Captura 3.**
2. Andrés cierra sesión. Jorge inicia sesión y busca lo mismo: ve **6 filas** con la columna **Corredora**: 4 dicen «Bolsa» y 2 «Corredora X» (ADP y ADPCL Manual). **Captura 4.**

**M3 · Escenario 3 (María, escritorio y celular)**
1. Jorge cierra sesión. María inicia sesión, elige origen **Archivo** y pulsa **Buscar**: la grilla dice **«No hay registros»**. **Captura 5.**
2. Pulsar **Limpiar**: vuelven **Acciones, Todos y 2025** y las 4 filas. **Captura 6.**
3. Repetirlo en celular, o con la emulación de 375 px (Viewport → Mobile en el panel del navegador): pulsar **Filtros**, y en la hoja que sube desde abajo, elegir Archivo → **Buscar** → «No hay registros»; abrir **Filtros** → **Limpiar** → vuelven las 4 filas. **Captura 7.**
4. María cierra sesión. Al terminar, el programador verifica con SQL que `auth.sessions` y `sesiones_actividad` quedaron sin filas.
