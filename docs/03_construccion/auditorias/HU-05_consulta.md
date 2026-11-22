# Auditoría · HU-05 Consultar calificaciones con filtros

| Campo | Valor |
|---|---|
| Historia | HU-05 · *Como analista tributario del corredor, quiero filtrar las calificaciones por mercado, origen y período, para revisar los factores que se aplicarán a mis clientes.* |
| Jira | **NUAM-25** (subtareas NUAM-48 T1 Filtros y NUAM-49 T2 Grilla y paginación) |
| Épica / Sprint | E2 · Sprint 3, con inicio adelantado al 22-nov (D22 C-1) · 5 pts · Must · T12 |
| Requisitos | **RF-03** Consultar calificaciones · **RNF-07** (nombres oficiales y formato chileno) · escenarios 1 a 3 de la HU · plan de pruebas §4, fila HU-05 · prueba de rendimiento **R4** del informe EV2 |
| Encargo / decisiones | `docs/03_construccion/encargos/HU-05_consulta.md` · **D22**, su **adenda del 22-nov (C-7a a C-7d)**, la **adenda del 22-nov (noche), Z-1 a Z-7**, y **Z-8, Z-9 y Z-10 (23-nov)** · D6, D14, D15, D20 G-7, D20 G-10, D21 |
| Diseño de referencia | Prototipo EV2, pantallas 05 a 07 (consulta) y Figura 14 (responsive) · `docs/02_diseno/prototipo/10_pantalla_calificaciones.png` y `14_responsive.png` |
| Fecha | 22-nov-2026 |
| Estado | **Construida, aplicada en Supabase y verificada.** Tres migraciones, cada una con el OK del usuario: `20261122150000` (consulta y aviso, 22-nov), `20261122230000` (pivote por fila, Z-1, 22-nov) y `20261123120000` (solo `SELECT` en las vistas, Z-8, 23-nov). Resultados finales: `db:test` **142/142**, `test:api` **28/28**, `npm test` **183/183**, lint, typecheck y build sin errores, advisors 23 sin nuevos y **R4 en 45–113 ms**. **M1 a M3 en verde**: M2 y M3 los verificó el usuario el 23-nov; el paso 3 de M1 falló (Z-9), se corrigió y el usuario lo volvió a comprobar en escritorio y celular. Las 7 capturas se tomaron con el inicio de sesión del usuario (Z-10, §3.2). Cerrada técnicamente (D15); la revisión de pares de la E2 queda para el cierre de la épica. |
| Deuda técnica | **Ninguna.** |

## 1. Alcance

| Tarea | Estado | Dónde |
|---|---|---|
| T0.1 `fecha_pago_orden` | ✅ aplicada | `supabase/migrations/20261122150000_consulta_calificaciones.sql`: `CREATE OR REPLACE VIEW v_calificaciones_vigentes` con `fecha_pago_orden date` **al final**; sigue con `security_invoker = true`. `v_grilla_calificaciones` no cambia |
| Z-1 · Pivote por fila | ✅ aplicada | `supabase/migrations/20261122230000_grilla_pivote_por_fila.sql`: `CREATE OR REPLACE VIEW v_grilla_calificaciones` con `LEFT JOIN LATERAL` sobre `factores` en vez de `GROUP BY c.id`. Mismas columnas, orden y tipos, y `security_invoker = true`. `v_calificaciones_vigentes` no se toca y hereda la mejora. Permisos y opciones de las dos vistas, idénticos antes y después |
| Z-8 · Solo `SELECT` en las vistas | ✅ aplicada | `supabase/migrations/20261123120000_vistas_solo_select.sql`: `REVOKE ALL` a `PUBLIC`, `anon` y `authenticated`, y `GRANT SELECT` a `authenticated`, en `v_calificaciones_vigentes` (HU-02) y `v_bitacora` (HU-03). Prueba **V1** en `pruebas_nube.sql` para **todas** las vistas de `public` |
| T0.2 Aviso de cambios (adenda D22) | ✅ aplicada | Misma migración. **Sin `ALTER PUBLICATION`** (C-7a). Trigger `tr_calificaciones_aviso` (`AFTER INSERT OR UPDATE OR DELETE`, por fila) → `tg_calificaciones_aviso()` (`SECURITY DEFINER`, `search_path = ''`, nombres calificados, `REVOKE` a `PUBLIC`, `anon` y `authenticated`) → `realtime.send({op, id}, 'cambio', tema, private => true)`. Si el envío falla, solo `RAISE WARNING` (C-7b). Política `calif_aviso_select` en `realtime.messages`: solo `SELECT` para `authenticated`, sin `INSERT` y sin política para `anon` (C-7c) |
| T1 Filtros (NUAM-48) | ✅ nuevo | `app/src/calificaciones/consulta.ts` (consulta, validación, `range()`, catálogos, temas y suscripción; recibe el cliente como parámetro) y `app/src/calificaciones/fuente.ts` (lo liga al cliente de la app). Mercado desde `mercados`, Origen Todos/Sistema/Manual/Archivo y Período del año actual a 2000; por defecto **AC, Todos y año actual − 1**. Si `AC` no está en el catálogo, el mercado por defecto es el primero del catálogo (`mercadoPorDefecto`, Z-4). Buscar → página 1; Limpiar → valores por defecto y busca |
| T2 Grilla y paginación (NUAM-49) | ✅ nuevo | `app/src/paginas/CalificacionesPage.tsx` reemplaza el inicio provisorio y conserva el encabezado por rol. `<table>` semántica con `<caption>`, `th scope`, Instrumento como `th scope="row"` **fijo** al desplazar, F8 a F37 con el nombre oficial en la ayuda emergente `<Ayuda>` (Z-9) y Corredora («Bolsa» si es oficial) solo para el auditor. «Filas 1–50 de N» con Anterior y Siguiente, que se deshabilitan en los extremos. Estados de cargando, «No hay registros» y error con «Reintentar». `aria-live="polite"` anuncia «Grilla actualizada». En pantallas angostas, resumen de filtros y hoja inferior (`<dialog>` nativo) |
| Z-9 · Ayuda emergente | ✅ nuevo | `app/src/componentes/Ayuda.tsx` y `ayudaEstado.ts`, sin dependencias nuevas. Se abre con el puntero, con el foco del teclado (o Enter/Espacio) y con un toque; se cierra con Esc, al salir, al tocar fuera o al desplazar. Usa `role="tooltip"` y `aria-describedby`, se dibuja en `body` con posición fija y dentro de la pantalla, y se puede abrir cuantas veces se quiera. Va en F8 a F37, en la descripción y la corredora **cuando de verdad están recortadas**, y en los factores fuera de rango. La grilla ya no tiene ningún `title` |
| Formato (RNF-07) | ✅ nuevo | `app/src/lib/formato.ts`: 8 decimales con coma desde el **texto exacto** (`::text`, RNF-02), **redondeado** (`halfExpand`, Z-3), «—» para el nulo, separador de miles en el factor de actualización y señal de factor fuera del rango 0 a 1. La bitácora reutiliza el mismo formateador (`diferencias.ts` lo reexporta) |
| `resumen.ts` borrado | ✅ | `app/src/calificaciones/resumen.ts` y su prueba (3 pruebas) quedaron sin uso. El aislamiento de HU-01 que cubrían lo prueban ahora **G1** (base) y **G5/G6** (API real) |
| break-ui | ✅ | `app/src/dev/calificacionesFixtures.ts` y la pantalla `calificaciones` en `/_dev/peores-casos` (Demo, Worst case como auditor, One, Admin, Empty y Error) |
| Pruebas | ✅ | `supabase/pruebas/pruebas_nube.sql` (G1 a G4), `supabase/pruebas/rendimiento_r4.sql` (R4, `npm run db:r4`), `app/src/api/consulta.apitest.ts` (G5 a G7), `app/src/lib/formato.test.ts` (G8) y `app/src/calificaciones/consulta.test.ts` (G9) |
| Documentación | ✅ | README: `db:test` con 142 pruebas, `db:r4` nuevo y nota sobre la partición de Realtime · `database.types.ts` regenerado (+1 línea: `fecha_pago_orden`) |

## 2. Trazabilidad

| Requisito / criterio | Implementación | Prueba | Resultado |
|---|---|---|---|
| **RF-03 / Esc. 1** El analista filtra por mercado, origen y período y ve sus calificaciones con F8 a F37 y el origen | `consultarCalificaciones` sobre `v_calificaciones_vigentes` con `.eq()` por filtro; la página muestra las 30 columnas | **G5** (API real: María ve ADP y ADPCL como ajustes Manual y AGG y AIG como oficiales Sistema, con 30 factores) · **G9** · **M1** | ✅ G5 · ✅ G9 · ✅ M1 |
| **Esc. 2** Cada analista ve su versión local y no la de otra corredora (D14) | `v_calificaciones_vigentes` + RLS `calif_select` (sin cambios) | **G1** (base: María, Andrés, Jorge y Paula) · **G5** (Andrés: ninguna fila de X en 12 combinaciones de filtros) · **M2** | ✅ G1 · ✅ G5 · ✅ M2 |
| **Esc. 3** Sin resultados: «No hay registros»; Limpiar vuelve a los valores por defecto y busca | Estado vacío; `limpiar()` usa `filtrosPorDefecto()` | **G2** (Archivo da 0 filas sin error) · **G5** (Archivo por la API) · **G9** (valores por defecto y Limpiar) · break-ui a 375 px · **M3** | ✅ · ✅ M3 |
| D22 C-3 Orden estable | Ejercicio desc, mercado, instrumento, `fecha_pago_orden`, secuencia e `id` | **G3** (misma fecha: la oficial antes que su ajuste; el orden se mantiene aunque las filas lleguen desordenadas) · **G9** (las 6 llamadas a `order`) | ✅ |
| D22 C-4 Filtros por defecto y validación de la entrada | `filtrosPorDefecto`, `mercadoPorDefecto` (Z-4), `ejerciciosDisponibles`, `validarFiltros` (mercado `^[A-Z]{2}$`, origen del enum y ejercicio entero de 2000 al año actual) | **G9**, también con un catálogo sin `AC` | ✅ |
| D22 C-5 Paginación en el servidor | `range()` de 50 filas con `count: 'exact'`; si la página ya no existe (`PGRST103`), muestra la última | **G9** (rangos y retroceso a la última página) · break-ui (10.004 filas) | ✅ |
| **R4** Primera página en menos de 1 s con 10.000 filas | `v_grilla_calificaciones` con pivote por fila (Z-1) | `npm run db:r4` · **G3b** (mismas filas y factores que el `GROUP BY` anterior) | ✅ **45,0–113,4 ms** (antes 1.195–1.243 ms) |
| D22 C-6 / RNF-07 Columnas, nombre oficial y formato chileno | Encabezado `F8` con el nombre de `columnas_sii` en `<Ayuda>` (Z-9); `celdaFactor` y `celdaFactorActualizacion` | **G8** · **Ayuda.test.tsx** · break-ui · **M1 paso 3** (usuario, escritorio y celular) | ✅ |
| Z-8 / A01 Mínimo privilegio en las vistas | `REVOKE ALL` + `GRANT SELECT` | **V1**: todas las vistas de `public`; sin la migración falla en `v_bitacora` y `v_calificaciones_vigentes` | ✅ |
| Z-3 La bitácora (HU-03) se ve igual que antes de HU-05 | `diferencias.ts` reexporta el formateador de `lib/formato.ts`, que redondea como antes | **G8**: el formateador nuevo y una copia literal del de `b81de11` dan el mismo texto para 20 valores (factores y montos) · ruta de desarrollo de la bitácora: «0,60000000», «0,40000000», «0,00000000» | ✅ |
| D22 C-6 Corredora solo para el auditor | Columna «Corredora» con la razón social, o «Bolsa» si es oficial | break-ui (Worst case como auditor) · **M2** | ✅ · ✅ M2 |
| D22 C-6 Instrumento fijo y uso con teclado | `position: sticky` en la columna; región desplazable con `tabIndex=0` y foco visible | break-ui (Instrumento en `left: 0` después de desplazar hasta F37) | ✅ |
| **Adenda D22 C-7a** Sin fuga de DELETE | `calificaciones` fuera de `supabase_realtime` | **G4** (base) · verificación después de aplicar | ✅ |
| **C-7b** Trigger con aviso mínimo al tema de la fila | `tg_calificaciones_aviso` | **G4**: 3 avisos a `oficial` y 1 a `corredor:<X>`, privados, solo `{op, id}`; el DELETE de un ajuste de X avisa solo a `corredor:<X>`; la función no la ejecutan `PUBLIC`, `anon` ni `authenticated` | ✅ |
| **C-7c** Quién lee cada tema | `calif_aviso_select` | **G4**: María lee `oficial` y `<X>` pero no `<Y>`; Jorge lee todos; Paula solo `oficial`; anónimo ninguno; María no puede publicar (sin `INSERT`) | ✅ |
| **C-7d** El cliente usa canales privados con `setAuth()` y vuelve a pedir la página | `temasDeAviso` y `suscribirAvisos` (espera de 500 ms); la página se suscribe desde el módulo y cancela al desmontar | **G9** (temas por rol, `private: true`, una ráfaga da un solo aviso, cancelar descarta el pendiente) · **G7 (a)–(d)** API real | ✅ |
| **G7** Realtime respeta la RLS | — | (a) María recibe el aviso y Andrés ninguno · (b) Andrés no se une a `<X>` · (c) sin sesión no se une a ningún tema · (d) María crea un ajuste y lo elimina: Andrés no recibe nada | ✅ 4/4 |
| A03 / D20 G-2 Entrada maliciosa | Validación en `consulta.ts` + PostgREST parametrizado | **G6**: `consulta.ts` rechaza sin llamar a la base; directo a la API, 5 cargas (`'-`, `AC' OR '1'='1`, `AC),corredor_id.eq.(9`, en origen y en ejercicio) dan 0 filas o 4xx, nunca 500 ni filas de X | ✅ |
| D20 G-10 Las páginas no importan `lib/supabase` | `CalificacionesPage` usa `calificaciones/fuente.ts` | Regla de oxlint (lint 0) | ✅ |
| D22 C-8 Alcance | Sin botones de ingresar, modificar, eliminar, copiar ni carga; sin detalle del origen (HU-09) | Revisión de la pantalla | ✅ |
| D22 C-9 Celular | Hoja inferior de filtros y grilla con Instrumento fijo | break-ui a 375 px · **M3** | ✅ · ✅ M3 |

## 3. Calidad

| Control | Comando | Resultado |
|---|---|---|
| Ensayo revertido de la migración (versión corregida por la adenda) | migración + `pruebas_nube.sql` en una consulta que termina en `RAISE EXCEPTION` | ✅ **140/140** (121 previas + 19 nuevas: G1 a G4) |
| Ensayo revertido de Z-1 | `20261122230000` + `pruebas_nube.sql` · `20261122230000` + `rendimiento_r4.sql` | ✅ **141/141** (con G3b) · R4 44,7–60,2 ms |
| Despliegue de Z-1 (22-nov, con el OK del usuario) | `db push --remote --dry-run` (solo `20261122230000`) → `db push --remote --yes` | ✅ aplicada · `reloptions` y `relacl` de las dos vistas idénticos antes y después |
| Despliegue (22-nov, con el OK del usuario) | `db push --remote --dry-run` (solo `20261122150000`) → `db push --remote --yes` | ✅ aplicada |
| Verificación después de aplicar | consulta de solo lectura | ✅ `security_invoker=true` · última columna `fecha_pago_orden:date` · `calificaciones` fuera de `supabase_realtime` (0) · `tg_calificaciones_aviso`: `SECURITY DEFINER`, `search_path=""`, sin `EXECUTE` para `PUBLIC`, `anon` ni `authenticated` · `tr_calificaciones_aviso` activo · `calif_aviso_select`: `SELECT`, `{authenticated}`, única política de `realtime.messages` |
| Ensayo revertido de Z-8 | `20261123120000` + `pruebas_nube.sql` · y sin la migración | ✅ **142/142** · sin la migración, V1 falla y nombra `v_bitacora` y `v_calificaciones_vigentes` (la prueba detecta el problema) |
| Despliegue de Z-8 (23-nov, con el OK del usuario) | `db push --remote --dry-run` (solo `20261123120000`) → `db push --remote --yes` | ✅ aplicada · `v_bitacora`, `v_calificaciones_vigentes` y `v_grilla_calificaciones`: `authenticated=r` y sin `anon` |
| Advisors (antes y después de cada migración) | `db advisors --remote --type all --level info` | ✅ **23 antes, y 23 tras cada una de las tres migraciones; ninguno nuevo ni resuelto** (los conocidos: el INFO de `sesiones_actividad`, el 0029 de las funciones `SECURITY DEFINER` ya aceptadas, la protección de contraseñas filtradas y los INFO de rendimiento de índices) |
| Base real | `npm run db:test` | ✅ **142/142** (tras las tres migraciones) |
| Tipos | `npm run db:types` | ✅ +1 línea (`fecha_pago_orden: string \| null`) |
| Pruebas de la app | `npm test` | ✅ **183/183** (140 previas − 3 de `resumen.ts` + 46 nuevas: G8 13, incluidas 2 de regresión de la bitácora, G9 24 y `<Ayuda>` 9) |
| Lint · tipos · build | `npm run lint` · `npm run typecheck` · `npm run build` | ✅ sin advertencias |
| Pruebas de API | `npm run test:api` (repetido tras Z-1 y, el 23-nov, tras Z-8 y las capturas) | ✅ **28/28** (19 previas + 9 nuevas: G5 3, G6 2 y G7 4) · sesiones 0 antes y después · en la bitácora, los 4 registros de Z-5 |
| Rendimiento R4 | `npm run db:r4` | ✅ **45,0–113,4 ms** tras Z-1 (§3.1; antes 1,2 s) |
| break-ui | `/_dev/peores-casos?pantalla=calificaciones` a 375 px y en escritorio, tema oscuro | ✅ tras corregir B-1 a B-3 (§4) · sin errores en consola |
| break-ui de `<Ayuda>` (23-nov) | Navegador integrado, peor caso como auditor | ✅ mouse sobre F8: se abre 3 de 3 veces y se cierra al salir · teclado: Tab y Shift+Tab abren, Esc cierra y Enter vuelve a abrir · toque simulado (`pointerType: 'touch'`): abre, cierra, vuelve a abrir y un toque fuera la cierra · a 375 px, F37 queda a 12 px del borde y la descripción de 200 caracteres cabe completa · solo la descripción recortada (1 de 50) tiene ayuda |

### 3.1 R4 · medición y `EXPLAIN ANALYZE`

`supabase/pruebas/rendimiento_r4.sql` (`npm run db:r4`) corre todo entre `BEGIN` y `ROLLBACK`. Crea una corredora y una analista de prueba con sesión vigente y carga 10.000 calificaciones con sus 300.000 factores: un tercio por archivo, 50 instrumentos y 300 fechas. Después mide **como la analista** (rol `authenticated`, RLS activa) la sentencia que arma PostgREST para la primera página: `select=*`, `count=exact`, `mercado=eq.AC`, `ejercicio=eq.2025`, el orden de C-3 y `range(0, 49)`. Son 5 ejecuciones.

| Medición (22-nov, base real) | Antes de Z-1 (`GROUP BY`) | Después de Z-1 (pivote por fila) |
|---|---|---|
| Filas visibles para la analista | 10.004 | 10.004 |
| Tiempos de las 5 ejecuciones | 1.243,0 / 1.199,0 / 1.195,2 / 1.199,9 / 1.200,5 ms | **113,4 / 45,0 / 49,9 / 56,6 / 51,3 ms** (la primera, en frío) |
| `EXPLAIN ANALYZE` (Execution Time) | 1.343,1 ms | **52,0 ms** |
| Conteo exacto | 606 ms: pivotaba las 10.004 filas | **22,8 ms**: no toca `factores`, porque el `LATERAL` sin columnas usadas se descarta |
| Página de 50 | 735 ms: pivotaba y ordenaba las 10.004 filas | **28,0 ms**: `Incremental Sort` sobre `uq_calificacion_llave` y pivote de solo **205** filas |
| Criterio < 1.000 ms | ❌ | ✅ |

Dato para HU-11, pedido por el Tech Lead: insertar las 10.000 calificaciones y los 300.000 factores con el trigger de aviso activo, más la bitácora, tomó **28.333,6 ms** en la primera medición y **27.996,5 ms** en la última. Dejó **10.000 avisos** en `calificaciones:corredor:<X>`, uno por fila. Z-7 lo lleva al encargo de HU-11.

**Plan nuevo** (completo en [HU-05_R4_explain_grilla_por_fila.txt](evidencias/HU-05_R4_explain_grilla_por_fila.txt)):

```
Aggregate (actual time=51.675..51.695)
  InitPlan  -- el count exacto
    -> Aggregate (actual time=22.789..22.796)
       -> Nested Loop (rows=10004)                              ← solo calificaciones, sin factores
          -> Seq Scan on calificaciones (rows=10004)
          -> Index Scan using calificaciones_pkey (loops=10004)
  -> Limit (actual time=15.804..28.005 rows=50)   -- la página
     -> Incremental Sort (actual time=15.802..27.992 rows=50)
        -> Nested Loop Left Join (rows=205)
           -> … Index Scan using uq_calificacion_llave (ejercicio, mercado)
           -> Aggregate (loops=205)                              ← pivota solo lo que se muestra
              -> Index Scan using factores_pkey on factores (rows=30 loops=205)
Execution Time: 52.020 ms
```

Antes de Z-1 (plan en [HU-05_R4_explain_vista_actual.txt](evidencias/HU-05_R4_explain_vista_actual.txt)), `v_grilla_calificaciones` pivotaba con `GROUP BY c.id`. Postgres armaba la fila completa de las 10.004 calificaciones antes de filtrar, ordenar y cortar, y lo hacía dos veces (para el conteo y para la página). Además, cada uno de los 300.120 factores pasaba por la política `fact_select`.

La alternativa que redefinía solo `v_calificaciones_vigentes` ([HU-05_R4_explain_alternativa_lateral.txt](evidencias/HU-05_R4_explain_alternativa_lateral.txt), 21 ms) **no hizo falta**: bastó corregir `v_grilla_calificaciones` en su origen, como pidió el Tech Lead.

### 3.2 M1 a M3 con inicio de sesión real (22 y 23-nov)

**Quién hizo qué (Z-10).**
- **Verificación:** el usuario hizo M1 a M3 el 23-nov, sin capturas. M2 y M3 pasaron. En M1, el paso 3 falló: el nombre oficial de F8 se vio una vez y no volvió (Z-9).
- **Corrección:** con Z-9 corregido y Z-8 aplicado, el usuario volvió a comprobar el paso 3 de M1 en escritorio y en la emulación de celular, y **funciona**.
- **Capturas:** las tomó el programador, a pedido del usuario. El usuario inició sesión en el navegador integrado con cada cuenta, una a la vez, y cerró sesión al terminar. El programador solo navegó, aplicó los filtros y capturó; no leyó ni manejó credenciales.
- **Contenido:** las capturas no muestran correos, contraseñas ni tokens; solo los nombres de las personas de prueba.

| Paso | Resultado | Evidencia |
|---|---|---|
| **M1.1** María (Corredora X), Acciones · Todos · 2025 | 4 filas: **ADP** y **ADPCL** con origen **Manual** (sus ajustes), **AGG** y **AIG** con origen **Sistema**. «Filas 1–4 de 4» | [HU-05_M1_1_maria_busqueda.jpg](evidencias/HU-05_M1_1_maria_busqueda.jpg) |
| **M1.2** Deslizar hasta F37 | Instrumento queda fijo; la ayuda de F37 muestra «Devolución de capital Art. 17 N°7 LIR» | [HU-05_M1_2_maria_f37_instrumento_fijo.jpg](evidencias/HU-05_M1_2_maria_f37_instrumento_fijo.jpg) |
| **M1.3** Nombre oficial de F8 | ❌ el 23-nov (Z-9) → ✅ tras la corrección: el usuario confirmó que se abre todas las veces, en escritorio y en celular | Confirmación del usuario |
| **M2.3** Andrés (Corredora Y), lo mismo | Las 4 oficiales, todas con origen **Sistema**; ningún ajuste de X | [HU-05_M2_3_andres_solo_oficiales.jpg](evidencias/HU-05_M2_3_andres_solo_oficiales.jpg) |
| **M2.4** Jorge (auditor), lo mismo | **6 filas** con la columna **Corredora**: 4 «Bolsa» y 2 «Corredora X» (ADP y ADPCL Manual). «Filas 1–6 de 6» | [HU-05_M2_4_jorge_con_corredora.jpg](evidencias/HU-05_M2_4_jorge_con_corredora.jpg) |
| **M3.5** María, origen Archivo | «No hay registros» | [HU-05_M3_5_maria_archivo_sin_registros.jpg](evidencias/HU-05_M3_5_maria_archivo_sin_registros.jpg) |
| **M3.6** Limpiar | Vuelven Acciones, Todos y 2025, con las 4 filas | [HU-05_M3_6_maria_limpiar.jpg](evidencias/HU-05_M3_6_maria_limpiar.jpg) |
| **M3.7** Celular (375 px), hoja de filtros | Hoja inferior con Archivo elegido → Buscar → «No hay registros»; Limpiar → las 4 filas | [HU-05_M3_7_maria_celular_hoja_filtros.png](evidencias/HU-05_M3_7_maria_celular_hoja_filtros.png) |
| Cierre | Cada cuenta cerró sesión. SQL: `auth.sessions` **0** y `sesiones_actividad` **0**. Después, `test:api` 28/28 y otra vez 0 sesiones | — |

## 4. Hallazgos

| # | Severidad | Hallazgo | Resolución |
|---|---|---|---|
| H-1 | **Alta** (seguridad, **encontrado por el Tech Lead** antes del `db push`) | Con `calificaciones` en `supabase_realtime`, los `DELETE` de *Postgres Changes* llegan sin RLS (con el `id`) a cualquier suscriptor, incluso sin sesión. | **Adenda de D22 (C-7a a C-7d)**: trigger con `realtime.send()` a temas privados por corredora y RLS de `SELECT` en `realtime.messages`. G4 y G7 lo prueban. La primera versión de la migración nunca se aplicó. |
| H-2 | Media (pruebas, revisión propia) | `realtime.messages` no tenía particiones: Realtime las crea solo mientras el servicio del proyecto está activo. Sin la partición del día, `realtime.send()` no guarda nada (el trigger solo advierte) y el primer ensayo abortó en G4. | Bastó una conexión a un canal **público** de diagnóstico, sin datos del negocio, para que Realtime creara las particiones del 21 al 25-nov. G4 revisa primero la partición del día y, si falta, dice «abre la app (activa Realtime) y repite» en vez de abortar. README actualizado. No afecta a los usuarios: sin nadie conectado no hay a quién avisar. |
| H-3 | Media (RNF-02, revisión propia) | La API entrega los `numeric` como número JSON, y `Number()` o `parseFloat` sobre un factor contradice RNF-02 (lo que ya evitaba la bitácora, D17). | La consulta pide cada factor y el factor de actualización con `::text` y `lib/formato.ts` formatea desde el texto exacto con `Intl.NumberFormat`. |
| H-4 | Baja (diseño, revisión propia) | El formateador de 8 decimales existía solo en `bitacora/diferencias.ts`. | Pasa a `lib/formato.ts`, como pide el encargo, y la bitácora lo reutiliza: no hay dos formatos. Sus pruebas (`diferencias.test.ts`) siguen pasando sin cambios. |
| H-5 | **Alta** (rendimiento, R4) | La grilla tardaba 1,2 s con 10.000 filas (§3.1). | **Z-1**: pivote por fila en `v_grilla_calificaciones`, migración `20261122230000`. **G3b** prueba que da las mismas filas y factores que el `GROUP BY` anterior. R4 baja a 45–113 ms. |
| H-6 | Baja (pruebas, revisión propia) | En G3b, las variables `f8` a `f11` del bloque de pruebas chocaban con la columna `f10` de la vista («column reference is ambiguous»). | Las columnas de la vista se califican con un alias (`g.f10`). |
| H-7 | **Alta** (accesibilidad, RNF-07, **encontrado por el usuario en M1**) | El nombre oficial de F8 se vio una vez y no volvió a aparecer. Dependía solo del `title` nativo (duplicado en el `<th>` y el `<abbr>`), que el navegador muestra cuando quiere y no funciona con teclado ni toque. | **Z-9**: componente `<Ayuda>`; sin `title` en la grilla. Prueba unitaria y break-ui. El usuario volvió a comprobar el paso 3 de M1 en escritorio y celular el 23-nov: funciona. |
| H-8 | Media (seguridad, A01) | `v_calificaciones_vigentes` (HU-02) y `v_bitacora` (HU-03) daban a `authenticated` todos los privilegios por los valores por defecto del esquema `public`. El programador reportó la primera; el Tech Lead encontró la segunda. | **Z-8**: migración `20261123120000` y prueba V1 para todas las vistas. |
| B-1 | Media (break-ui) | Una descripción de 200 caracteres o una razón social de 120 hacían que una fila ocupara 5 líneas (unos 120 px). | Se recortan a 2 líneas (`line-clamp`) y el texto completo queda en la ayuda emergente (`title` hasta Z-9). Las filas bajan a 47–67 px. |
| B-2 | Media (break-ui, accesibilidad) | Al cerrar la hoja de filtros (Esc, X o Buscar), el foco quedaba en `body`. | El foco vuelve al botón «Filtros». Verificado con Esc a 375 px. |
| B-3 | Baja (break-ui, RNF-07) | El factor de actualización (`NUMERIC(18,8)` sin rango) se mostraba sin separador de miles: «1234567890,12345678». | `celdaFactorActualizacion` usa punto de miles: «1.234.567.890,12345678». Prueba G8. |
| B-4 | — (break-ui, se mantiene) | Factores fuera de 0 a 1 (−0,25 y 1,25 en los datos de prueba; la base no los admite): se muestran en rojo, con la ayuda «Fuera del rango permitido (0 a 1)» (antes de Z-9, `title` y texto para lector de pantalla). | Comportamiento pedido por G8 («señalados»). |

Lo que break-ui no rompió: nulos («—» en todas las columnas), secuencia máxima de `integer` (2.147.483.647), instrumento de 20 caracteres, 10.004 filas con paginación (Anterior se deshabilita en la página 1 y «Filas 51–100 de 10.004» en la siguiente), «No hay registros», error de red con «Reintentar», tema oscuro y 375 px sin desborde horizontal de la página.

## 5. Contradicciones reportadas y su resolución

| # | Contradicción | Decisión del Tech Lead (adenda del 22-nov, noche, de D22) | Cómo quedó |
|---|---|---|---|
| Z-1 | R4 no cumplía (1,2 s) y la causa era el `GROUP BY` de `v_grilla_calificaciones`. | **Migración nueva con pivote por fila.** Primero se redefine `v_grilla_calificaciones` con las mismas columnas, orden, tipos y `security_invoker`. Solo si R4 no baja de 1 s, se redefine `v_calificaciones_vigentes`. | `20261122230000_grilla_pivote_por_fila.sql`, aplicada con el OK del usuario. R4 da **45–113 ms** en la nube; no hizo falta la alternativa. G3b prueba la equivalencia y G1 a G4 siguen en verde (141/141). Advisors: 23, ninguno nuevo. |
| Z-2 | La skill `pick-ui-library` no existe en el entorno. | **Se acepta**: tabla semántica y `<dialog>` nativo, sin dependencias nuevas. | Sin cambios. |
| Z-3 | Con 9 decimales, ¿truncar o redondear? | **Redondear** (`halfExpand`). Así lo hacía la bitácora antes de HU-05 y así lo dicen D1 y el plan de pruebas. | `lib/formato.ts` usa `halfExpand`. G8 ajustada (`0,123456785` → `0,12345679` y `0,999999995` → `1,00000000`). Una prueba de regresión confirma que la bitácora formatea igual que en `b81de11`. |
| Z-4 | «Sin códigos escritos en el código» frente a «por defecto `AC`». | **`AC` por defecto**; si `AC` no está en el catálogo, el primer mercado. | `mercadoPorDefecto`: la página corrige el filtro inicial cuando llega el catálogo, y Limpiar usa el catálogo. Prueba G9. |
| Z-5 | G7 deja 4 registros de bitácora por ejecución, no 2. | **Se acepta** y se documenta. | 2 UPDATE del ajuste de ADP (id 170), más el INSERT y el DELETE de un ajuste temporal de AIG. Verificado en cada ejecución del 22-nov. |
| Z-6 | El auditor se suscribe a las corredoras que existen al abrir la pantalla. | **Se acepta** como limitación conocida del manual. | Sin cambios. |
| Z-7 | La carga masiva genera un aviso por fila (10.000 en 28,3 s). | **Entra obligatoriamente al encargo de HU-11**: un aviso por sentencia y tema (`FOR EACH STATEMENT` con tablas de transición). No es deuda de HU-05. | Dato medido en §3.1. |
| Partición de `realtime.messages` | G4 dependía de la partición del día. | **Se acepta** que G4 avise en claro y la nota del README. | Sin cambios. |

| Z-8 | `v_calificaciones_vigentes` y `v_bitacora` daban a `authenticated` todos los privilegios. | **Se corrige en HU-05** (A01, cero deuda): `REVOKE ALL` a `PUBLIC`, `anon` y `authenticated` y `GRANT SELECT` a `authenticated` en las dos vistas, más una prueba de **todas** las vistas de `public`. No se cambian los privilegios por defecto del esquema (los administra Supabase); la prueba es la barrera. | Migración `20261123120000`, aplicada el 23-nov con el OK del usuario. V1 en verde (142/142); sin la migración, V1 falla en las dos vistas. Advisors: 23. |
| Z-9 | El nombre oficial de F8 aparecía una vez y no volvía (defecto del usuario en M1). | **Se corrige en HU-05**: componente propio `<Ayuda>` sin dependencias, con puntero, teclado y toque, `role="tooltip"` y `aria-describedby`, que se puede abrir cuantas veces se quiera; también en los textos recortados; sin `title` duplicados. | `Ayuda.tsx` (9 pruebas unitarias) y break-ui. **No hay entorno DOM en Vitest** y agregar uno sería una dependencia nueva: la lógica de abrir y cerrar es una función pura que se prueba evento por evento, y el comportamiento real se verificó en el navegador. El usuario volvió a comprobar el paso 3 de M1. |
| Z-10 | El usuario hizo M1 a M3 sin capturas y pidió que el programador iniciara sesión y las tomara. | **Se acepta con condiciones** (compatibles con D20 G-7): credenciales solo desde `app/.env.test.local`, login real, una cuenta a la vez, capturas después de Z-8 y Z-9, y verificación final de sesiones. | **Cambio respecto de lo decidido:** el programador no escribe contraseñas en un formulario que las envía a un servicio de identidad en la nube (Supabase Auth), ni aunque vengan del archivo de prueba, porque es una regla de seguridad del asistente. Por eso **el usuario inició sesión en el navegador integrado** con cada cuenta, una a la vez, y el programador solo navegó, aplicó los filtros y tomó las capturas. El programador no leyó ni manejó credenciales. Las 7 capturas están en §3.2 y al final quedaron 0 sesiones. |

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

**Ninguna.** H-1 a H-6 y B-1 a B-3 están corregidos, y Z-1 a Z-7 están decididas y aplicadas. Z-8 es anterior a esta HU y queda reportada para que la decida el Tech Lead.

## 6. Pendientes

| ID | Pendiente | Responsable | Bloquea DoD |
|---|---|---|---|
| ~~P-1~~ | ~~Decidir Z-1 (R4)~~ → **hecho**: migración `20261122230000` y R4 en 45–113 ms. | — | — |
| ~~P-2~~ | ~~M1 a M3~~ → **hecho** el 23-nov (§3.2). | — | — |
| ~~P-3~~ | ~~Confirmar Z-2 y Z-3~~ → **decididas** en la adenda del 22-nov (noche). | — | — |
| ~~P-4~~ | ~~Decidir Z-8~~ → **hecho**: migración `20261123120000`. | — | — |
| P-5 | Revisión de pares de la E2, al cierre de la épica (D15). | Equipo (el revisor lo asigna el Tech Lead) | Al cierre de E2 |
| P-6 | `git push` de todos los commits de HU-05. | Tech Lead, con el OK del usuario | — |

## 7. Definition of Done

| Criterio | Estado |
|---|---|
| Escenarios 1 a 3 con evidencia en la base, la API y la pantalla | ✅ base (G1–G3) · ✅ API (G5) · ✅ pantalla (M1–M3, §3.2) |
| G1 a G9, R4 y M1 a M3 en verde, sin regresiones | ✅ G1–G9 (más G3b y V1) · ✅ R4 · ✅ M1–M3 · db:test 142/142, test 183/183, test:api 28/28 |
| La matriz RLS no cambia y Realtime respeta la RLS | ✅ las tablas del negocio no cambian; política nueva solo en `realtime.messages` (C-7c) · ✅ G4 y G7 · las vistas quedan con solo `SELECT` (Z-8) |
| Rendimiento: primera página < 1 s con 10.000 filas | ✅ 45–113 ms (Z-1) |
| Accesibilidad con teclado y break-ui sin hallazgos abiertos | ✅ (incluido Z-9: ayuda con puntero, teclado y toque) |
| Documentación: auditoría, tipos regenerados y README | ✅ |
| Revisión de pares de la E2 | Abierta según D15 (al cierre de la épica) |

## Anexo · Pasos de M1 a M3 (con inicio de sesión real del usuario; resultados en §3.2)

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
