# Auditoría · HU-11 Carga masiva de factores por CSV

| Campo | Valor |
|---|---|
| Historia | HU-11 · *Como analista tributario, quiero subir un archivo con muchas calificaciones y revisarlas antes de grabar, para no tener que ingresarlas una por una.* |
| Jira | **NUAM-31** (subtareas NUAM-59 T1 lectura del CSV y vista previa, NUAM-60 T2 validación por fila y columna y NUAM-61 T3 función SQL que graba en una transacción) |
| Épica / Sprint | E2 · Sprint 3 · 8 pts · Must |
| Requisitos | **RF-11** · **D5** (formato y llave) · **D7** (vista previa < 3 s) · **RNF-02** · **RNF-03** · escenarios 1 a 3 de la HU-11 · informe EV2: Figura 5, ruta en Storage, matriz OWASP (CSV), P5 y S1 |
| Encargo / decisiones | `docs/03_construccion/encargos/HU-11_carga_factores_csv.md` · **D27** y sus adendas 1 a 4 (Z-1 a Z-8) · D22 C-7 y Z-7 · D23 M-3 · D24 F-4 · D25 E-4 · D26 O-3 |
| Fecha | 3-dic-2026 |
| Estado | **T3 aplicada en Supabase el 1-dic** (migración `20261201120000`, revisada y aprobada por el Tech Lead en la adenda 3 de D27, con el OK del usuario). **Medición única por la API hecha** (adenda 4: 34,0 s y 24,7 s, umbral 45 s). **T1 y T2 construidas**, con break-ui y **M1 a M3 hechas el 2 y 3-dic** con el inicio de sesión del usuario (§3b). **`test:api` 42/50 por Z-13** (los datos de M3 rompen 6 pruebas previas que buscan por instrumento). Quedan abiertas las decisiones de **Z-13** y **Z-9** (bitácora de una carga sobre una calificación con montos), la revisión de pares de la E2 (D15) y el `git push`. |
| Deuda técnica | **Ninguna.** |

## 1. Alcance

| Tarea | Estado | Dónde |
|---|---|---|
| T3 · `validar_carga_factores(p_filas jsonb)` | ✅ aplicada | `supabase/migrations/20261201120000_carga_factores_csv.sql`. Devuelve `{fila, columna, codigo}` sin escribir. Validadores por campo en `privado` (D27 Z-4), evaluados por conjuntos sin bloques `EXCEPTION`; NEMO y mercado existentes. `SET statement_timeout = '60s'` (Z-6) |
| T3 · `grabar_carga_factores(p_nombre_archivo, p_ruta, p_filas)` | ✅ aplicada | `SECURITY INVOKER`, `search_path=public`, `statement_timeout 60s`. Ruta en la carpeta de la corredora, `.csv`, sin `..` y existente según la RLS (`ARCHIVO_NO_ENCONTRADO`). Revalida todo (`CARGA_CON_ERRORES`, nada se graba). Upsert por llave: propia o ajuste → UPDATE; oficial sin ajuste → `privado.crear_ajustes` (Z-3); nueva → INSERT con `ARCHIVO` y `carga_id`. Todo en una transacción |
| T3 · `privado.crear_ajustes` | ✅ aplicada | Única definición de qué se copia de la oficial; `obtener_ajuste` la usa con un id (Z-3) |
| T3 · `privado.error_factores` en una consulta | ✅ aplicada | Mismos códigos, textos y orden; columnas de la suma como parámetro opcional (Z-6 y hallazgo de la adenda 3) |
| T3 · Realtime por sentencia | ✅ aplicada | 6 triggers `FOR EACH STATEMENT` con tablas de transición en `calificaciones` y `factores`, todos con `tg_calificaciones_aviso` (Z-2). Sin marca de deduplicación (Z-5). Ningún `SECURITY DEFINER` nuevo |
| T1 · `app/src/lib/csv.ts` | ✅ nuevo | PapaParse **5.7.1** exacta (sin `^`), `;`, UTF-8 con o sin BOM, todo como texto. Encabezado, cada celda con los códigos de D27, suma F8–F16 con `BigInt`, todo en cero, llaves repetidas y numeración de Excel (el encabezado es la fila 1) |
| T2 · `app/src/calificaciones/carga.ts` y `fuenteCarga.ts` | ✅ nuevos | `validarEnBase`, `subirArchivo` (ruta `{corredor}/{AAAA-MM-DD}_{uuid8}_{nombre}`, sin sobrescribir), `grabarCarga`, unión de las dos capas sin repetir (fila, columna) y traducción de cada código. Las páginas no importan `lib/supabase` (D20 G-10) |
| T1 y T2 · `CargaFactoresPage.tsx` en `/calificaciones/carga` | ✅ nuevo | Solo el analista (`App.tsx`). Elegir archivo (rechaza lo que no es `.csv`, vacío, encabezado incompleto o > 10 MB), vista previa **virtualizada** con todas las filas, errores marcados en su celda, resumen «N filas · M con errores», lista de errores, «Ir al primer error», Grabar solo con cero errores de las dos capas, región de estado siempre montada y barra fija Cancelar / Grabar |
| Grilla | ✅ | Botón **«Carga x Factor»** junto a «Ingresar calificación» (solo el analista). Al volver muestra «Carga grabada · N nuevas · M actualizadas» |
| break-ui | ✅ | `dev/cargaFixtures.ts` y la pantalla `carga` de `/_dev/peores-casos`; fila «Archivo + Ajuste» en el peor caso de la grilla |
| Datos de prueba | ✅ | `app/src/dev/csv/PRUEBAHU11_valido.csv` y `PRUEBAHU11_fila15.csv`, ficticios |
| Pruebas | ✅ | `pruebas_nube.sql` (HU11-Q1 a Q5, G4 reescrita por Z-2), `app/src/api/carga.apitest.ts` (Q6), `rendimiento_hu11.apitest.ts` (medición única), `csv.test.ts` (Q7), `carga.test.ts` (Q8), `origen.test.tsx` (Archivo + Ajuste) |
| Documentación | ✅ | `database.types.ts` regenerado (+33 / −9). README sin cambios: no cambió ningún comando |

## 2. Trazabilidad

| Requisito / criterio | Implementación | Prueba | Resultado |
|---|---|---|---|
| **Escenario 1 / RF-11** Archivo con el formato oficial → vista previa con todas las filas y Grabar habilitado | `leerCsv` + `validar_carga_factores` + `CargaFactoresPage` | **Q7** · **Q8** · **M1** | ✅ |
| **Escenario 2** 31-02-2025 en la fila 15 se marca en la fila 15, FEC_PAGO, y no se puede grabar | Numeración de Excel (A-3) en las dos capas | **HU11-Q2** · **Q7** · **Q8** (Grabar) · **M2** | ✅ |
| **Escenario 3** Una llave existente se actualiza con origen «Archivo» y fecha de modificación | Upsert por llave + triggers de `modificado_en` y bitácora | **HU11-Q1** · **Q6** · **M3** (PRUEBAHU06 Manual → Archivo; `modificado_en` en la base) | ✅ |
| **P5** Recargar el mismo archivo no duplica | Llave de negocio, también para no inscritos (Z-8) | **HU11-Q1** · medición (b) por la API | ✅ |
| **S1** Un archivo que no es CSV se rechaza | Pantalla, política `csv_insert` y `ARCHIVO_NO_ENCONTRADO` | **Q6** (`.txt` y ruta ajena) · break-ui (`.txt`) | ✅ |
| RF-08 Una llave oficial crea el ajuste; la oficial no cambia | `crear_ajustes` | **HU11-Q1** (con paridad contra `modificar_por_montos`, Z-3) | ✅ |
| RF-10 Bitácora de cada cambio | Triggers existentes | **HU11-Q1** · M3 (+33, ver Z-9) | ✅ (Z-9 abierta) |
| Matriz OWASP: `.csv`, bucket privado, 10 MB, 10.000 filas, fórmulas como texto | Pantalla + bucket `cargas-csv` + `csv.ts` | **Q6** · **Q7** (`=`, `+`, `-`, `@`; > 10.000 filas) · break-ui (> 10 MB) | ✅ |
| Solo el analista, para su corredora; la otra no ve nada | RLS sin cambios + `SOLO_ANALISTA` + ruta solo para analista | **HU11-Q3** · **Q6** · **M3** (Andrés) | ✅ |
| D7 Vista previa de 10.000 filas en menos de 3 s | `csv.ts` + tabla virtualizada | **Q7** (282 ms) · break-ui (402 ms en el navegador) | ✅ |
| D22 Z-7 Grabado de 10.000 filas en menos de 60 s | `statement_timeout 60s` por PostgREST (Z-1) | **HU11-Q5** (31,7 s y 30,1 s en la base) · medición por la API (34,0 s y 24,7 s) | ✅ |
| D22 Z-7 Un aviso por sentencia y tema | Triggers por sentencia | **HU11-Q4** (2 avisos al tema de la corredora con 3 y con 100 filas; nada a la oficial ni a la otra) · G4 | ✅ |
| **RNF-02** Ningún factor pasa por `Number` | Texto y `BigInt` | **Q7** (lee el código fuente) | ✅ |
| D26 O-3 Un ajuste cargado muestra «Archivo» + «Ajuste» | `etiquetasOrigen` | `origen.test.tsx` · break-ui | ✅ |

## 3. Calidad

| Control | Comando | Resultado |
|---|---|---|
| Ensayo revertido | migración + `pruebas_nube.sql` | ✅ **168/168** (adendas 2 y 3) |
| Despliegue (1-dic; aprobado en la adenda 3, con el OK del usuario) | `db push --remote --dry-run` (solo `20261201120000`) → `db push --remote` | ✅ aplicada · las dos funciones con `statement_timeout=60s` · 6 triggers de aviso |
| Advisors | `db advisors --remote --type all --level info` | ✅ **19** (antes 22), ninguno nuevo |
| Base real | `npm run db:test` | ✅ **168/168** |
| Tipos | `npm run db:types` | ✅ +33 / −9 |
| Pruebas de la app | `npm test` | ✅ **289/289** (269 previas + Q7, Q8 y Archivo + Ajuste) |
| Lint · tipos · build | `npm run lint` · `npm run typecheck` · `npm run build` | ✅ sin advertencias |
| Pruebas de API | `npm run test:api` | ❌ **42/50**, 6 fallan y 2 omitidas (la medición única, que exige `NUAM_RENDIMIENTO_HU11=1`). Q6 pasa. Las 6 fallas son de pruebas de las HU-02, HU-05 y HU-08 que buscan la calificación de María **por instrumento** y esperan una sola: M3 dejó AIG 132080 y ADP 132081 en su corredora (**Z-13**). Sesiones 0 antes y después |
| `npm audit` | `npm audit` | ✅ 0 vulnerabilidades (PapaParse 5.7.1 y `@types/papaparse` 5.5.2 exactas) |
| gitleaks | `gitleaks dir` en cada archivo nuevo o cambiado, los CSV y las capturas | ✅ «no leaks found». gitleaks no analiza el contenido de los JPG: las 5 capturas se revisaron a ojo (solo nombres de personas de prueba y corredoras; sin correos, tokens ni claves) |
| break-ui | `/_dev/peores-casos?pantalla=carga` en escritorio y 375 px, tema oscuro | ✅ tras corregir B-1 a B-3 (§4) · sin errores en consola |

### 3a. Rendimiento y lo que queda en la nube por diseño

**Medición única por la API (adenda 4 de D27, la corrió el usuario el 1-dic):**

| Caso | Subir | Validar | Grabar | Total | Umbral de grabar |
|---|---|---|---|---|---|
| (a) 10.000 nuevas, 1,38 MB | 1,5 s | 3,7 s | **34,0 s** | 39,2 s | 45 s ✓ |
| (b) recarga con otros factores | 0,9 s | 2,7 s | **24,7 s** | 28,3 s | 45 s ✓ |

María eliminó sus 10.000 filas con `eliminar_calificacion` (242,7 s). **Quedan por diseño** (`cargas_masivas` y Storage no tienen UPDATE ni DELETE para el analista, y la bitácora es inmutable, RNF-05):
- **Medición:** las cargas **44 y 45** (GRABADA), **2 archivos** en `cargas-csv` y **60.000 registros de bitácora** (de 195 a 60.195), con la descripción `PRUEBAHU11_RENDIMIENTO`.
- **Q6, por cada ejecución de `test:api`:** 1 carga, 1 archivo y 4 registros de bitácora (la carga 46 es la primera ejecución).
- **M3:** la carga **47**, 1 archivo (`9/2026-12-02_3bc13b6f_PRUEBAHU11_valido.csv`), 33 registros de bitácora, 2 calificaciones nuevas (AIG 800001 y ADP 800002, ids 132080 y 132081) y PRUEBAHU06 actualizada.
- **Realtime:** una carga envía **2 avisos** al tema de la corredora (INSERT o UPDATE de calificaciones y de factores), con 3 o con 10.000 filas.

## 3b. Pruebas manuales M1 a M3 (2 y 3-dic)

El usuario inició y cerró las sesiones de María y Andrés; el programador solo navegó y capturó, sin escribir credenciales. Navegador integrado, `http://localhost:5173`, contra la base en la nube. Para ver las llamadas a Supabase (el panel no registra pedidos a otro origen) se espió `window.fetch` en la página. Antes de empezar: 3 cargas, 3 archivos, bitácora en 60.199 y 8 calificaciones.

| Paso | Resultado | Evidencia |
|---|---|---|
| **M1** María (Corredora X) pulsa «Carga x Factor» y elige `PRUEBAHU11_valido.csv` (AIG 800001, ADP 800002 y PRUEBAHU06 100000897) | «3 filas · 0 con errores», todas «Lista»; `validar_carga_factores` 200 en 381 ms; Grabar habilitado | [HU-11_M1_maria_vista_previa_valido.jpg](evidencias/HU-11_M1_maria_vista_previa_valido.jpg) |
| **M2** Elige `PRUEBAHU11_fila15.csv` y pulsa «Ir al primer error» | «15 filas · 1 con errores»; «Fila 15 · FEC_PAGO: La fecha de pago debe existir y escribirse como DD-MM-AAAA.»; la celda 31-02-2025 marcada y centrada (B-3); Grabar deshabilitado. Con errores en el navegador **no se llama** a la base | [HU-11_M2_maria_fila15_fec_pago.jpg](evidencias/HU-11_M2_maria_fila15_fec_pago.jpg) |
| **M3.1** Vuelve al archivo válido y pulsa Grabar | `mi_corredor` 200 → subida a `cargas-csv/9/2026-12-02_3bc13b6f_PRUEBAHU11_valido.csv` 200 → `grabar_carga_factores` 200 en 373 ms. Vuelve a la grilla con «Carga grabada · 2 nuevas · 1 actualizada» | [HU-11_M3_1_maria_carga_grabada.jpg](evidencias/HU-11_M3_1_maria_carga_grabada.jpg) |
| **M3.2** Grilla (Acciones · Todos · 2025) | AIG 800001 y ADP 800002 con origen **Archivo**; PRUEBAHU06 pasa de Manual a **Archivo** | [HU-11_M3_2_maria_origen_archivo.jpg](evidencias/HU-11_M3_2_maria_origen_archivo.jpg) |
| **M3.3** María sale; entra **Andrés** (Corredora Y) | «Filas 1–4 de 4»: ADP, ADPCL, AGG y AIG con origen **Sistema**. No ve ninguna fila de la carga 47 ni PRUEBAHU06 | [HU-11_M3_3_andres_no_ve.jpg](evidencias/HU-11_M3_3_andres_no_ve.jpg) |

**Comprobación en la base (SQL de solo lectura):** carga **47** de la corredora 9 con estado GRABADA; PRUEBAHU06 (id 70876) con `modificado_en` 02-12-2026 17:34:35 UTC; ids nuevos 132080 y 132081. Totales: 4 cargas, 4 archivos, 10 calificaciones y bitácora en **60.232** (+33: 2 INSERT y 31 UPDATE de PRUEBAHU06, ver Z-9). La «nueva fecha de modificación» del escenario 3 se verificó en la base, porque la grilla no tiene esa columna (Z-12). Sesiones al cerrar (3-dic): `auth.sessions` = 0 y `sesiones_actividad` = 0.

**Después del `test:api` del 3-dic** (con las fallas de Z-13): 5 cargas (la 48 es de Q6), 5 archivos, bitácora en **60.278** (+46) y las mismas 10 calificaciones; las pruebas que fallaron no dejaron filas sueltas.

## 4. Hallazgos

| # | Severidad | Hallazgo | Resolución |
|---|---|---|---|
| B-1 | Baja (break-ui) | Un archivo de 10,04 MB decía «pesa 10 MB; el máximo es 10 MB» por el redondeo. | Se redondea hacia arriba con un decimal: «pesa 10,1 MB y el máximo es 10 MB». |
| B-2 | Media (break-ui, accesibilidad) | La región `role="status"` se montaba ya con su texto, y un lector de pantalla podía no anunciar «Leyendo / Validando / Grabando». | La región queda siempre montada y solo cambia su contenido. |
| B-4 | Media (`test:api`, prueba de la HU-03) | B4 (paginación por cursor de la bitácora) comparaba dos consultas sin límite: con más de 1.000 registros, el máximo de PostgREST las cortaba en lugares distintos (1.000 contra 999) y fallaba sin que el cursor estuviera mal. La medición de la HU-11 dejó 60.000. | Las dos consultas piden una página explícita (200 y 199). Lo que prueba no cambia. Commit 6ac4751. |
| B-3 | Media (M2 en la app real) | «Ir al primer error» enfocaba la celda de la fila 15 pero la dejaba bajo la barra fija Cancelar / Grabar (`block: 'nearest'`). | `scrollIntoView({ block: 'center', inline: 'center' })` y foco sin desplazar. Verificado en pantalla (commit 802ef9a). |

Lo que break-ui no rompió: 10.000 filas con descripciones de 200 caracteres (2,8 MB) listas en 402 ms con 26 `tr` en el DOM y desplazamiento hasta la fila 10.001; descripciones largas truncadas con `title`; `INSTRUMENTO_NO_EXISTE` marcado en NEMO; rechazos claros de `.txt`, archivo vacío, encabezado incompleto y > 10 MB; 375 px en tema oscuro sin desplazamiento horizontal de la página (solo dentro de la tabla); orden de teclado y anillo de foco visibles; grabado de demostración «2 nuevas · 1 actualizada» y la fila «Archivo + Ajuste» en la grilla. Sin errores en consola.

## 5. Contradicciones reportadas

Las de la migración (Z-1 a Z-8) están decididas en las adendas 1 a 3 de D27.

| # | Contradicción | Qué hice | Qué se necesita |
|---|---|---|---|
| **Z-9** | En M3, la carga dejó **31 UPDATE** en la bitácora para PRUEBAHU06: uno de su descripción y **30 de montos** que pasan de `0.00000000` a null con el factor sin cambio. La migración (líneas 634 a 641) pone `monto = NULL` en toda línea con monto no nulo, y PRUEBAHU06 se había ingresado por montos (HU-06/HU-08). Una modificación manual de la HU-08 dejó 3. Es el mismo patrón que Z-10 de la HU-08 (aceptado como informativo). | Nada: lo reporto. | Decidir: **(a)** aceptarlo (una carga por factores descarta los montos y cada uno queda auditado) o **(b)** limpiar solo las líneas cuyo factor cambia o cuyo monto no es 0, con una migración nueva, revisión y OK del usuario para el `db push`. |
| Z-10 | La skill `pick-ui-library` no existe en el entorno (igual que en las HU-05 a HU-09). | Sin componentes de terceros: `<input type="file">`, `<table>` virtualizada propia y `role="status"`. La única dependencia nueva es PapaParse, que pide D27. | Informativa. |
| Z-11 | La vista previa no dice si cada fila será **nueva** o **actualizará** una existente; solo «Lista» o el error. `validar_carga_factores` no lo devuelve. | El resultado «N nuevas · M actualizadas» lo da el grabado (A-7, paso 6). | Confirmar, o pedir que la validación lo informe (cambio de base). |
| **Z-13** | El encargo pide `test:api` en verde con las pruebas previas, y M3 pide grabar un archivo con filas nuevas que quedan en la nube. Las filas nuevas de M3 son AIG 800001 (132080) y ADP 800002 (132081) de la Corredora X, y **6 pruebas previas** buscan la calificación de María por instrumento y esperan una sola: HU-02 Escenario 1, HU-05 G5 Escenario 1 y 3, G7 (a) (`.single()` → PGRST116) y G7 (d) (probable cascada de G7 (a), que no cerró sus canales) y HU-08 K6. La medición no las afectó porque María borró sus filas. | Nada: lo reporto. No borré datos ni cambié pruebas de HU cerradas. | Decidir: **(a)** María elimina 132080 y 132081 con `eliminar_calificacion` (camino de la HU-08; deja 2 DELETE en la bitácora) y las pruebas vuelven a verde sin cambios, o **(b)** las 6 pruebas buscan por la llave completa (instrumento y secuencia, o `calificacion_oficial_id`) y los datos de M3 quedan como demostración. Recomiendo **(b)**: es el mismo defecto que B-4, una prueba que depende de que nadie más tenga datos. |
| Z-12 | El escenario 3 pide ver la «nueva fecha de modificación»; la grilla no tiene esa columna. | Se verificó en la base (`modificado_en`); también se ve en «Modificar» («Última modificación»). | Informativa. |

### 5.1 Notas y desviaciones del prototipo

| Nota | Motivo |
|---|---|
| «Carga x Factor» es una página (`/calificaciones/carga`), no un diálogo. | A-7 admite las dos; una vista previa de 10.000 filas necesita la pantalla completa. |
| No está el modal «Ver formato»; la pantalla trae solo el encabezado de ejemplo. | A-1: es la HU-12. |
| Los CSV de prueba se guardan con fin de línea LF en el repositorio (git normaliza el CRLF). | PapaParse lee los dos; Q7 cubre ambos. |
| En desarrollo, `StrictMode` (`main.tsx`) pide dos veces los catálogos de la grilla. | Comportamiento de React en desarrollo; no ocurre en el build ni es de esta HU. |
| `npm run db:types` cambió el formato de algunas líneas del archivo generado. | Lo produce el generador de la CLI; sin cambios a mano. |

## 6. Pendientes

| ID | Pendiente | Responsable | Bloquea DoD |
|---|---|---|---|
| P-1 | ~~M1 a M3 con el inicio de sesión del usuario.~~ **Cerrado el 3-dic** (§3b). | Usuario + programador | — |
| P-2 | Decidir Z-9, Z-11 y **Z-13**. | Tech Lead | **Z-13 sí** (test:api en rojo); Z-9 sí, si se elige (b) |
| P-3 | Revisión de pares de la E2 (D15). | Equipo | Al cierre de E2 |
| P-4 | `git push`, al cerrar la HU. | Tech Lead, con el OK del usuario | — |

## 7. Definition of Done

| Criterio | Estado |
|---|---|
| Escenarios 1 a 3, P5 y S1 con evidencia en la base, la API y la pantalla | ✅ base · ✅ API · ✅ pantalla (M1 a M3) |
| HU11-Q1 a Q5, Q6 a Q8 y M1 a M3 en verde, sin regresiones | ✅ db:test 168/168 · test 289/289 · M1 a M3 · ❌ test:api 42/50 (Z-13, por los datos de M3) |
| Vista previa de 10.000 filas < 3 s y grabado de 10.000 filas < 60 s | ✅ 282 ms (Q7) y 402 ms (navegador) · 34,0 s y 24,7 s por la API |
| Un aviso de Realtime por sentencia y tema; el aislamiento entre corredoras no cambia | ✅ (Q4, G4, Q3 y M3.3) |
| Documentación: auditoría, tipos regenerados y README | ✅ |
| Revisión de pares de la E2 | Abierta según D15 |
