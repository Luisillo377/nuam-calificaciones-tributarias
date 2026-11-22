# Encargo · HU-05 Consultar calificaciones con filtros

| Campo | Valor |
|---|---|
| De | Tech Lead |
| Para | Agente programador |
| Fecha | 22-nov-2026 |
| Historia | HU-05 · *Como analista tributario del corredor, quiero filtrar las calificaciones por mercado, origen y período, para revisar los factores que se aplicarán a mis clientes.* |
| Jira | **NUAM-25**, ya en *En progreso*. Subtareas: **NUAM-48** (T1 Filtros) y **NUAM-49** (T2 Grilla y paginación). Pon `NUAM-25` en cada commit. |
| Épica / Sprint | E2 · **Sprint 3**, con inicio adelantado (D22 C-1) · 5 pts · Must · T12 |
| Requisitos | **RF-03** Consultar calificaciones · **RNF-07** (nombres oficiales y formato chileno) · escenarios 1 a 3 de la HU · plan de pruebas §4, fila HU-05 · prueba de rendimiento R4 del informe EV2 |
| Decisiones | **D22** (diseño de esta HU). También D6, D14, D15, D20 G-10 y D21, en `docs/02_decisiones.md`. Léelas antes de empezar. |
| Entrega | Objetivo: **28-nov**. Si el usuario necesita algo para la defensa de la EV2 (27-nov), eso va primero. |

## 0. Reglas que no se negocian

- **Una HU a la vez.** No toques nada de HU-06 en adelante. Eso incluye HU-09: el detalle del origen no es de esta HU (D22 C-8).
- **Supabase solo en la nube** (ref `cyyrrhjvzhzykuvetfqg`). Ensaya la migración **dentro de una transacción revertida** con `pruebas_nube.sql`. Pide el OK del usuario antes de `db push --remote` y antes de `git push`.
- **La matriz RLS no cambia.** Nada de `SECURITY DEFINER` nuevo, nada de `service_role` en el front y nada de atajos de sesión en las pruebas manuales.
- **Las páginas no importan `lib/supabase`** (D20 G-10, regla de oxlint). El acceso a datos va en `app/src/calificaciones/`.
- **Cero deuda técnica.** Un defecto se corrige antes de cerrar; no se rebaja a riesgo.
- **No toques** mis archivos: `docs/02_decisiones.md`, `docs/03_construccion/tablero/`, `docs/03_construccion/encargos/` y el informe EV2 (`docs/02_diseno/Informe_EV2_*`, `docs/02_diseno/diagramas/`).
- **UI:**
  - Antes de escribir UI, carga las skills `emil-design-eng` y `apple-design`, y también `mobile-native`, porque hay versión de celular.
  - Antes de agregar una librería de grilla o crear un componente desde cero, usa `pick-ui-library`. Prefiere no agregar dependencias si una `<table>` semántica cumple los criterios de rendimiento.
  - Al terminar la pantalla, corre `break-ui`.
  - Prototipo en Figma: fileKey `GwU05OWEwryzMuWCfNY0Xv`, pantallas 05 a 07 (consulta) y Figura 14 (responsive). Referencia: `docs/02_diseno/prototipo/10_pantalla_calificaciones.png` y `13_guia_de_estilos.png`. Cada diferencia con el prototipo se anota como desviación.
- Termina con la auditoría en `docs/03_construccion/auditorias/HU-05_consulta.md`, con el mismo formato que la de HU-04.

## 1. Lo que ya existe (verifícalo, no lo rehagas)

| Pieza | Dónde |
|---|---|
| `v_calificaciones_vigentes` (`security_invoker`): muestra a cada corredora su ajuste local en lugar de la oficial (D14) | `20261114020624_ajuste_local_corredora.sql` |
| `v_grilla_calificaciones`: F8 a F37 como columnas; `fecha_pago` como **texto** `DD-MM-YYYY` | `20261113202950_logica.sql` |
| RLS `calif_select`: el analista ve las oficiales y las de su corredora; el administrador, solo las oficiales; el auditor, todas | `20261113203003_seguridad_rls.sql` |
| Índice `ix_calif_filtros (corredor_id, mercado, ejercicio)` | `20261113202944_modelo.sql` |
| Catálogos `mercados` (hoy solo `AC`) y `columnas_sii`, legibles por cualquier usuario activo | ídem |
| Enum `origen_calif`: `SISTEMA`, `MANUAL`, `ARCHIVO` | ídem |
| Inicio provisorio de HU-01 con conteos | `app/src/paginas/CalificacionesPage.tsx`, `app/src/calificaciones/resumen.ts` |
| Datos actuales: 6 calificaciones (4 oficiales y 2 ajustes de Corredora X sobre ADP y ADPCL) | nube |

## 2. Tareas

### T0 · Migración `supabase/migrations/<timestamp>_consulta_calificaciones.sql` (D22 C-3 y C-7)
1. Agrega `fecha_pago_orden date` **al final** de `v_calificaciones_vigentes` con `CREATE OR REPLACE VIEW`. La vista debe seguir siendo `security_invoker = true`; verifícalo después de aplicar. No cambies `v_grilla_calificaciones`.
2. ~~Agrega `public.calificaciones` a la publicación `supabase_realtime`.~~ **Reemplazado el 22-nov por la adenda de D22 (C-7a a C-7d):** la RLS no se aplica a los `DELETE` de *Postgres Changes*. `calificaciones` **no** entra a la publicación. En su lugar va un trigger con `realtime.send()` a temas privados por corredora, más la RLS de `SELECT` en `realtime.messages`. Puede ir en la misma migración o en otra; ensáyala de nuevo en una transacción revertida antes de pedir el `db push`.
3. Fuera de lo que indica C-7b y C-7c, no agregues políticas, funciones ni permisos.

**Criterio:**
- `pg_views` muestra la columna nueva y `reloptions` conserva `security_invoker=true`.
- `calificaciones` **no** está en `pg_publication_tables`.
- La función del trigger no es ejecutable por `PUBLIC`, `anon` ni `authenticated`.
- Los advisors de seguridad no muestran hallazgos nuevos.

### T1 · Filtros (NUAM-48) · `app/src/calificaciones/` y la página
- Módulo `app/src/calificaciones/consulta.ts`. Recibe `{ mercado, origen, ejercicio, pagina }` y devuelve `{ filas, total }` o un error tipado.
  - Lee `v_calificaciones_vigentes` con `.eq()` por cada filtro; «Todos» en origen no agrega filtro.
  - Ordena según D22 C-3 y pagina con `range()`, 50 filas por página y `count: 'exact'`.
  - Valida la entrada antes de llamar: mercado con el formato del catálogo, origen dentro del enum y ejercicio entero de 2000 al año actual.
- Opciones de los filtros (D22 C-4):
  - **Mercado:** se leen de `mercados`; por defecto `AC`.
  - **Origen:** Todos, Sistema, Manual o Archivo; por defecto Todos.
  - **Período:** del año actual a 2000; por defecto el año actual − 1.
- **Buscar** aplica los filtros y vuelve a la página 1. **Limpiar** restaura los valores por defecto y busca de nuevo.
- Sin resultados, la grilla muestra **«No hay registros»** (pantallas 05 a 07).

### T2 · Grilla y paginación (NUAM-49)
- Reemplaza el inicio provisorio de `CalificacionesPage` por la consulta. Conserva el texto de encabezado por rol que ya existe.
- **Columnas** (D22 C-6): ejercicio, mercado, instrumento, fecha de pago (`DD-MM-YYYY`), descripción, secuencia, ISFUT (Sí/No), origen (Sistema, Manual o Archivo), factor de actualización y **F8 a F37**.
  - Los factores llevan **8 decimales con coma**, y un nulo se muestra como «—». Usa `app/src/lib/formato.ts`, nuevo y con pruebas.
  - Encabezado: `F8` y, como `title` y `abbr`, el nombre oficial de `columnas_sii`.
  - El **auditor** ve además la columna **Corredora** (razón social, o «Bolsa» si es oficial).
- La tabla es semántica (`<table>`, `<th scope>`, `<caption>` con el total). Se desliza en horizontal hasta F37 con la columna **Instrumento fija**. Se maneja con el teclado y el foco visible.
- Paginación: «Anterior», «Siguiente» y el texto «Filas 1–50 de N». Los controles se deshabilitan en los extremos.
- Estados de cargando, vacío y error, con mensajes humanos y sin detalle técnico.
- **Realtime** (D22 C-7):
  - La grilla se suscribe a `postgres_changes` de `calificaciones` desde el módulo de datos, no desde la página.
  - Ante un cambio, vuelve a pedir la página actual (con 500 ms de espera), sin perder los filtros ni la página, y anuncia «Grilla actualizada» en una región `aria-live="polite"`.
  - Cancela la suscripción al salir de la página o al cerrar la sesión.
- **Celular** (D22 C-9): en pantallas angostas, los filtros van en una hoja que sube desde abajo y la grilla mantiene el desplazamiento horizontal con el instrumento fijo.
- Sin botones de ingresar, modificar, eliminar ni copiar (D22 C-8).
- Si `resumen.ts` y su prueba quedan sin uso, **bórralos**. Antes, confirma que el aislamiento de HU-01 queda cubierto por G1 y G6.

## 3. Pruebas obligatorias

| ID | Tipo | Qué prueba | Archivo |
|---|---|---|---|
| G1 | BD | **Escenario 2.** Como María (Corredora X), `v_calificaciones_vigentes` devuelve el ajuste local de ADP y no la oficial. Como Andrés (Corredora Y), ve la oficial de ADP y ningún ajuste de X. Como Jorge (auditor), ve las dos. Como Paula (administradora, aal2), ve solo las oficiales. | `supabase/pruebas/pruebas_nube.sql` |
| G2 | BD | Filtros combinados de mercado, origen y ejercicio sobre la vista dan el conteo esperado. Origen `ARCHIVO` sin datos da 0 filas, sin error. | ídem |
| G3 | BD | `fecha_pago_orden` es `date`, coincide con `calificaciones.fecha_pago` y el orden de D22 C-3 es estable con datos de igual fecha. | ídem |
| G4 | BD | La vista conserva `security_invoker=true`. `calificaciones` **no** está en `supabase_realtime`. El trigger envía al tema correcto: oficial o corredora. La política de `realtime.messages` deja leer a María `calificaciones:oficial` y `calificaciones:corredor:<X>`, pero no `…:<Y>`; deja leer a Jorge todos los temas y a Paula solo `oficial`. Nadie tiene `INSERT`. (Adenda de D22.) | ídem |
| R4 | BD (rendimiento) | Dentro de una **transacción revertida**, inserta 10.000 calificaciones con sus factores (puedes reutilizar `docs/02_diseno/sql/08_pruebas_rendimiento.sql`) y mide como analista la consulta de la primera página con `count` exacto. Criterio: **menos de 1 s**. Deja el `EXPLAIN ANALYZE` en la auditoría. | ídem o script aparte en `supabase/pruebas/` |
| G5 | API real | La consulta que usa la app (`consulta.ts`), con el token de Andrés, no devuelve filas de X con ningún filtro. Con el de María, devuelve su ajuste en lugar de la oficial. Sin credenciales, la prueba se omite y no rompe la CI. | `app/src/api/consulta.apitest.ts` |
| G6 | API real | Una entrada maliciosa **dentro del largo permitido** en un filtro (p. ej. `AC' OR '1'='1`) da 0 filas o un error 4xx controlado, nunca un 500 ni filas de otra corredora (A03, D20 G-2). | ídem |
| G7 | API real | **Realtime privado** (adenda de D22).<br>(a) María cambia la **descripción de su propio ajuste** y la restaura. María recibe los mensajes y Andrés **no recibe ninguno**.<br>(b) Andrés intenta unirse a `calificaciones:corredor:<X>` y queda rechazado o no recibe nada.<br>(c) Un cliente **sin sesión** (solo la clave publicable) no puede unirse a ningún tema privado.<br>(d) María crea un ajuste con `ajustar_calificacion_oficial` y lo **elimina**; Andrés no recibe el `DELETE`.<br>Anota en la auditoría los registros de bitácora que deja cada ejecución. | ídem |
| G8 | Unitaria | `formato.ts`: 8 decimales con coma, cero, nulo, valores con 9 decimales (se muestran con 8, sin recalcular) y negativos rechazados o señalados según el rango de la base. | `app/src/lib/formato.test.ts` |
| G9 | Unitaria | `consulta.ts`: los filtros por defecto (año actual − 1), Limpiar, la validación de la entrada, el cálculo de `range()` por página y el mapeo de origen a etiqueta. | `app/src/calificaciones/consulta.test.ts` |
| M1 | Manual (usuario) | **Escenario 1.** María busca Acciones, Todos y 2025: ve ADP y ADPCL (sus ajustes), AGG y AIG (oficiales), con F8 a F37 y el origen. Desliza hasta F37. | evidencia en la auditoría |
| M2 | Manual (usuario) | **Escenario 2.** Andrés busca lo mismo y ve las 4 oficiales, sin los ajustes de X. Jorge ve las 6 filas con la columna Corredora. | ídem |
| M3 | Manual (usuario) | **Escenario 3.** María busca origen Archivo y ve «No hay registros». Pulsa Limpiar y vuelven Acciones, Todos y 2025 con la búsqueda inicial. Lo repite en el celular (o con la emulación de 375 px) con la hoja de filtros. | ídem |

Las pruebas M1 a M3 las hace el **usuario** con inicio de sesión real. Tú preparas el ambiente y le das los pasos exactos. Las credenciales siguen solo en su `app/.env.test.local` (D20 G-7).

Además, deben pasar todos estos controles, sin hallazgos nuevos:
- `npm run db:test`, todo en verde, incluidas las 121 previas;
- `npm run test:api`, incluidas las 19 previas;
- `npm test`, incluidas las previas que sigan vigentes, explicando cualquier prueba borrada junto con `resumen.ts`;
- lint;
- typecheck;
- build;
- los advisors de seguridad.

## 4. Definition of Done (informe)

- [ ] Escenarios 1 a 3 con evidencia en la base, la API y la pantalla.
- [ ] G1 a G9, R4 y M1 a M3 en verde, sin regresiones.
- [ ] La matriz RLS no cambia y Realtime respeta la RLS (G7).
- [ ] Rendimiento: la primera página en menos de 1 s con 10.000 filas (R4).
- [ ] Accesibilidad con teclado y `break-ui` sin hallazgos abiertos.
- [ ] Documentación al día: auditoría HU-05, tipos regenerados (`database.types.ts`) y README si cambia algún comando.
- [ ] Revisión de pares de la E2: **abierta según D15**. Se hace al cierre de la épica; el revisor lo asigno yo.

## 5. Qué me entregas

1. Un resumen de la auditoría: trazabilidad RF-03 / RNF-07 / escenarios 1 a 3, hallazgos con severidad y pendientes.
2. Los comandos exactos que el usuario debe aprobar: `db push --remote` y `git push`.
3. La medición de R4 con su `EXPLAIN ANALYZE`.
4. Cualquier contradicción que encuentres entre el informe, D22, el código o el prototipo. **No la resuelvas en silencio: la decido yo.**
