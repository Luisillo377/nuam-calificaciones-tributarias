# HU-13 · Auditoría de cierre (NUAM-33, NUAM-63, NUAM-64)

*Como analista tributario, quiero cargar un archivo con montos de la DJ 1948, para que el sistema calcule los factores de muchos eventos a la vez.*

| | |
|---|---|
| Fecha | 10-dic-2026 |
| Rama | `luis/hu13-optimizacion` (PR #22) |
| Diseño | D31 de `docs/02_decisiones.md` y sus adendas 1 a 17 |
| Auditorías anteriores | `HU-13_break_ui.md` (pantalla), `HU-13_Z13_diagnostico.md`, `HU-13_plan_post_push.md`, `HU-13_Z13_plan_post_push.md`, `HU-13_riesgo_colas_z8.md` |
| Estado | Construida, aplicada en la nube y medida. **Cero deuda técnica en el código.** Quedaban **dos puntos abiertos** para el Tech Lead (§7). **A-1 cerrado completo el 11-dic:** el Tech Lead dio el visto bueno a M1–M3, y la captura de `MERCADO_SIN_CALCULO` en producción se tomó en el paso 7 del recorrido de la EVA 3 (`evidencias/HU-13_mercado_sin_calculo_produccion.png`). Sigue abierto solo A-2, la actualización de documentos ajenos a la HU, que depende del PR #28 de Soto. |

Esta auditoría reúne lo que estaba repartido en las auditorías parciales. El encargo pedía `HU-13_carga_montos.md`; ese archivo nunca se escribió con ese nombre, y este cierre lo reemplaza.

## 1. Trazabilidad RF ↔ HU-13 ↔ criterios ↔ pruebas

### 1.1 Requisitos

| Requisito | Qué exige a la HU-13 | Dónde se cumple |
|---|---|---|
| **RF-12** Carga masiva de montos | Cargar un CSV con montos de la DJ 1948 y obtener los factores de muchas calificaciones | «Carga x Monto» (`app/src/paginas/CargaArchivoPage.tsx`, `tipo="montos"`), RPC `preparar_lote_montos`, `revisar_carga_preparada`, `pagina_carga_montos` y `grabar_carga_preparada` |
| **RF-05** Cálculo de factores | Cada factor es monto ÷ Σ M8..M19, a 8 decimales (redondeo por mayor resto desde la adenda de D1) | Una sola definición en la base: `privado.calculo_montos_lote`. Ni la app ni la carga calculan por su cuenta |
| **RNF-02 / RNF-09** | El cálculo lo hace la base, y los montos nunca pasan por `Number` | `csv.ts` lee los montos como texto. `grabar_carga_preparada` vuelve a calcular y nunca recibe factores del cliente |
| D1, D5, D23, D27, D30 | Redondeo, 8 decimales, grabado de la HU-11 y contrato del CSV | §1.3 |

### 1.2 Criterios de aceptación (plan de pruebas, tabla HU-13) y sus pruebas

| Criterio | Prueba (archivo · nombre) | Resultado |
|---|---|---|
| **CA-1** Los factores de la vista previa coinciden con RF-05 | `supabase/pruebas/pruebas_nube.sql` · **P13-B (1)**: la vista previa del ejemplo del HDU da los 30 factores de RF-05 (F8 0,52277431) | ✅ |
| | `pruebas_nube.sql` · **P13-B (11)**: montos 8 a 13 iguales a 1 dan 0,16666667 en `calcular_factores`, en la vista previa y en el grabado | ✅ |
| | `pruebas_nube.sql` · **P13-B (12)**: con 1.000 filas al azar, F8 a F19 suman siempre 1,00000000 | ✅ |
| | `app/src/api/cargaMontos.apitest.ts` · **P13-API** «María revisa, ve los factores de la base (RF-05), sube y graba»: por la API real, F8 = `0.52277431` en la página y en `factores` | ✅ (nueva) |
| | `app/src/lib/csvMontos.test.ts` · **P13-U (a)**: el ejemplo de montos pasa el lector sin errores, con los montos del HDU como texto exacto | ✅ |
| **CA-2** Las filas con los montos 8 a 19 en cero quedan marcadas | `pruebas_nube.sql` · **P13-B (2)**: `MONTOS_EN_CERO` en M8-M19, sin factores | ✅ |
| | `csvMontos.test.ts` · **P13-U (b)**: «M8 a M19 en cero (escritos o vacíos) marcan la fila con MONTOS_EN_CERO en M8-M19» | ✅ |
| | break-ui de cierre, caso «todas las filas con error» (fila 4, «fila completa») | ✅ captura 6 y 10 |

### 1.3 Decisiones de D31 (C-1 a C-10) y sus pruebas

| D31 | Qué | Prueba (archivo · nombre) |
|---|---|---|
| C-1 Alcance | Solo el analista, su corredora y el botón «Carga x Monto». Un mercado sin cálculo da `MERCADO_SIN_CALCULO` | `pruebas_nube.sql` · **P13-B (3)** y **P13-B (9)** (auditor y administradora: `42501 SOLO_ANALISTA`) |
| C-2 Formato | `M8` a `M37`, archivo de la otra carga rechazado, sin redondeo. **Límite de 3.000 filas** (adenda 17, §5) | `csvMontos.test.ts` · **P13-U (b)**, **P13-U (d)** y **P13-U · adenda 17** (4 pruebas); `pruebas_nube.sql` · **P13-C (7)** y **P13-C (7b)** |
| C-3 Un contrato | Dos formatos con la misma cabecera, el ejemplo del HDU y «Ver formato» | `csvMontos.test.ts` · **P13-U (a)**; `formato.test.tsx` · **P13-U (c)** y «HU-13 · «Carga x Monto» muestra su título, su párrafo y su encabezado» |
| C-4 Cálculo | Una sola fórmula en la base y el borde de D1 | `pruebas_nube.sql` · **P13-B (1)**, **(11)** y **(12)**; `csvMontos.test.ts` · **P13-U (e)** (sin `Number` ni `parseFloat`) |
| C-5 Vista previa | Dos capas, errores en su celda y Grabar solo con cero errores. Desde la adenda 15 va por lotes y se pagina | `pruebas_nube.sql` · **P13-B (3)**, **(4)** y **P13-C (1)** a **(6)**; `csvMontos.test.ts` · **P13-U (f)** (10 pruebas); `carga.test.ts` · **Q8** (dos capas y estado de Grabar) |
| C-6 Grabado | Vuelve a validar y a calcular, tipo `MONTO`, upsert por llave, ajuste de la oficial y `CARGA_CON_ERRORES` | `pruebas_nube.sql` · **P13-B (5)** a **(8)**, **P13-C (3)**, **(4)** y **(8)**; **P13-API** (2 nuevas, recarga con 0 nuevas, `cargas_masivas.tipo = MONTO`) |
| C-7 Permisos | RPC solo para `authenticated`, con `SOLO_ANALISTA`, sin `SECURITY DEFINER` nuevo ni cambios de RLS | `pruebas_nube.sql` · **P13-B (9)**, **P13-C (1)**; **P13-API** «Andrés no ve las filas, la carga ni el archivo de María»; advisors (§2.2) |
| C-8 Pantalla | Una sola página generalizada, y «Carga x Factor» sigue igual | `formato.test.tsx` (página renderizada de los dos tipos), pruebas HU-11 y HU-12 en verde; `HU-13_break_ui.md` §2 (mismo HTML) |
| C-9 Rendimiento | Metas de la HU-11 | §4 y §5 |
| C-10 Migración | Revisión, dry-run y OK en cada push; advisors, tipos y `db:test` después | §2 |

Pruebas transversales que tocan la HU-13:
- `pruebas_nube.sql` · **B9**: la bitácora en bloque de la adenda 16 es idéntica al camino anterior, por montos y por factores, con un control.
- `pruebas_nube.sql` · **SU1**: ningún DELETE ni UPDATE sin WHERE, por safeupdate de la API.
- `pruebas_nube.sql` · **P11 factores (adenda 17)**: la carga de factores sigue aceptando 10.000 filas y rechaza 10.001.

### 1.4 Resultados de las suites (10-dic)

| Suite | Resultado |
|---|---|
| `npm test` (vitest) | **472 de 472** en 29 archivos |
| `npm run db:test` | **218 de 218** (todo revertido) |
| `npm run test:api` | **60 pasan y 3 se omiten** en 13 archivos. Antes eran 57 + 3; las 3 nuevas son P13-API. Las omitidas son las mediciones, que piden su variable |
| `tsc -b` · oxlint | sin errores · exit 0 |
| CI del PR #22 (`app`, `secretos`) | en verde (commit `806d4d3`) |

## 2. Migraciones de la HU y su estado en la nube

Leído con SQL de solo lectura el 10-dic (`supabase_migrations.schema_migrations`):

| Migración | Qué hace | Adenda | En la nube |
|---|---|---|---|
| `20261205120000_carga_montos_csv` | T0: `error_montos`, `factores_de_montos`, grabación interna y las RPC de montos | 2 y 3 | ✅ registrada |
| `20261206120000_calculo_montos_lote` | Z-7: una sola definición del cálculo por lote | 4 y 5 | ✅ |
| `20261206130000_suma_bitacora_por_conjunto` | Z-8: suma F8–F16 y bitácora de INSERT por conjunto | 6 | ✅ |
| `20261206140000_vista_previa_montos` | Z-9: vista previa por conjuntos | 7 | ✅ |
| `20261206150000_carga_filas_una_lectura` | Z-11: una sola lectura de las filas | 8 y 9 | ✅ |
| `20261207120000_safeupdate_colas` | Z-12: colas compatibles con safeupdate | 11 y 12 | ✅ |
| `20261208120000_carga_montos_por_lotes` | Z-13: tabla `carga_preparacion` con RLS, lotes, página y grabado preparado. Elimina las RPC de 10 MB | 15 | ✅ |
| `20261210120000_carga_bitacora_en_bloque` | Optimizaciones de la adenda 16 y **eliminación de `ix_bitacora_jsonb`** | 16 | ✅ |
| `20261210140000_limite_carga_montos` | Límite de 3.000 filas para montos (CHECK, `preparar_lote_montos` y `grabar_carga_preparada`) | 17 | ✅ |

Entre ellas está registrada `20261209120000_bitacora_conteo_sin_fila`, que es de la HU-03 y no de esta HU.

### 2.1 Estado de la nube (solo lectura, 10-dic, después de `test:api`)

| Dato | Valor |
|---|---|
| Tamaño | 364 MB, sin ajuste de solo lectura en la base. El `default_transaction_read_only=on` que aparece es del rol `supabase_read_only_user` del CLI |
| Calificaciones | 10, las de siempre. 3 de ellas son `PRUEBAHU11 M1 …`, del 23-nov y del 2-dic |
| `carga_preparacion` | 0 filas |
| CHECK `carga_preparacion_posicion_check` | `posicion >= 1 AND posicion <= 3000` |
| `previsualizar_carga_montos` / `grabar_carga_montos` | 0: eliminadas (adenda 15 d) |
| `ix_bitacora_jsonb` | no existe (adenda 16) |
| `cargas_masivas` tipo `MONTO` | 16. Quedan por diseño (D27 A-7), igual que sus objetos en Storage y la bitácora |

### 2.2 Advisors (10-dic)

**18 hallazgos, contra 19 antes de la HU.** El único cambio es que salió `ix_bitacora_jsonb` de «unused_index».

| Tipo | Hallazgos |
|---|---|
| Seguridad | `rls_enabled_no_policy` 1, `authenticated_security_definer_function_executable` 10 y `auth_leaked_password_protection` 1 |
| Rendimiento | `unindexed_foreign_keys` 5 y `unused_index` 1 (`ix_usuarios_corredor`) |

Ninguno es de una función ni de una tabla de la HU-13: `carga_preparacion` tiene sus 4 políticas.

## 3. break-ui de cierre (límite nuevo, local, datos de demostración)

Se probó en `/_dev/peores-casos?pantalla=carga-montos`, con la fuente falsa (`data=demo` y `data=worst`), sin iniciar sesión en ningún sitio. Los archivos entraron por el mismo `<input type=file>`, armados con `FORMATO_CARGA_MONTOS` desde el navegador.

| # | Caso | Resultado | Captura (`auditorias/evidencias/`) |
|---|---|---|---|
| 1 | 3.000 filas (demo), escritorio 1280 px | «3.000 filas · 0 con errores», Grabar habilitado y 26 filas en el DOM. Grabar dio «Carga grabada · 2.999 nuevas · 1 actualizada» | `HU-13_cierre_1_3000_filas_escritorio.jpg` |
| 2 | 3.001 filas, escritorio | «El archivo tiene 3.001 filas; el máximo es 3.000. Corrige el archivo y vuelve a elegirlo.» y Grabar deshabilitado | `HU-13_cierre_2_3001_filas_escritorio.jpg` |
| 3 | «Ver formato» de montos | Regla «Hasta 10 MB y 3.000 filas de datos.» y ningún «10.000» en el diálogo | `HU-13_cierre_3_formato_montos_3000.jpg` |
| 4 | «Ver formato» de factores | Regla «Hasta 10 MB y 10.000 filas de datos.» y párrafo «… y 10.000 filas.» | `HU-13_cierre_4_formato_factores_10000.jpg` |
| 5 | Nombres e instrumentos largos (worst) | Funcionan bien todos estos valores largos o extremos: <br>• archivo de 87 caracteres; <br>• NEMO de 20 caracteres; <br>• descripción de 200 caracteres con emoji; <br>• los 30 montos al máximo («9.999.999.999,99999999»); <br>• un solo peso en M19; <br>• nombres oficiales de 85 caracteres en el encabezado (2 líneas y `title`). <br>La base falsa marca la fila 3 (`INSTRUMENTO_NO_EXISTE`) y la 4 (`MERCADO_SIN_CALCULO`) | `HU-13_cierre_5a_nombres_largos_filas.jpg`, `HU-13_cierre_5b_nombres_largos_factores.jpg` |
| 6 | Todas las filas con error (0 válidas) | Cada fila tiene un error distinto: monto negativo, puntos de miles, M8-M19 en cero, fecha inexistente, y ejercicio 1999 con NEMO inválido. Da «5 filas · 5 con errores», 6 errores en la lista, Grabar deshabilitado y «Corrige las filas marcadas…» | `HU-13_cierre_6_todas_con_error.jpg` |
| 7 | Archivo sin filas de datos | «El archivo no tiene filas de datos. Corrige el archivo y vuelve a elegirlo.» y Grabar deshabilitado | `HU-13_cierre_7_sin_filas.jpg` |
| 8 | 3.001 filas, celular 375 px | El aviso cabe (343 px) y la página no se desplaza a lo ancho | `HU-13_cierre_8_3001_filas_375.jpg` |
| 9 | 3.000 filas con nombres largos, 375 px | Nombre del archivo truncado con `title`, lista de errores y aviso «Desliza la tabla…» | `HU-13_cierre_9_3000_nombres_largos_375.jpg` |
| 10 | Todas con error, 375 px | La lista de errores se desplaza dentro de su caja y la tabla se desliza a lo ancho | `HU-13_cierre_10_todas_con_error_375.jpg` |
| 11 | «Ver formato» de montos, 375 px | El diálogo cabe (359 px) y las reglas dicen 3.000 | `HU-13_cierre_11_formato_montos_375.jpg` |

Además, a **320 px** se probaron 3.001 filas, nombres largos y el archivo vacío: ningún elemento sale de la pantalla, salvo los que están dentro de la tabla desplazable. La consola no tuvo errores.

**Qué se rompió y cómo quedó**

| # | Severidad | Dónde | Qué pasaba | Arreglo |
|---|---|---|---|---|
| 1 | Feo | Leyenda «Las columnas F son los factores…» | La tarjeta de la vista previa no tiene relleno y la leyenda no tenía margen. Quedaba pegada a los dos bordes: a 375 px el texto tocaba el borde derecho (358 de 359 px) y en escritorio la muestra tocaba el izquierdo | `app/src/index.css`, `.carga-leyenda-calculo`: `margin: 0 1rem 0.5rem`, el mismo margen lateral del encabezado y de la lista de errores. Queda a 17 px de cada borde. Las capturas 1, 5a, 5b y 9 son posteriores al arreglo |

**Lo que aguantó sin cambios**
- **Columna Estado.** Con un error de fila completa se ensancha a 22rem y muestra el mensaje con puntos suspensivos y `title`. El mensaje completo está en la lista de arriba. Es lo de la HU-11 y no se tocó.
- **Nombre del archivo.** Se trunca al final con `title`. Es lo de la HU-11.

**Para el teléfono real:** el tacto y el desplazamiento horizontal de la tabla. La emulación del panel no los reproduce.

## 4. Mediciones (adendas 15 a 17 de D31)

**Adenda 15** (7-dic, antes de los lotes). Diagnóstico Z-13 con 1.000 filas por la API, envío de 0,92 MB y 3 corridas:
- mediana en el servidor: vista previa 680 ms y grabado 3.455 ms;
- la RLS no explica la diferencia: factor 1,00 en la vista previa y 1,19 en el grabado;
- el reinicio del 7-dic fue de la instancia completa.

**Después del push de la Z-13** (8-dic). 10.000 filas con la pantalla por lotes (`HU-13_Z13_plan_post_push.md`):

| Corrida | Vista previa | Grabar (cliente) | Resultado |
|---|---|---|---|
| 1 | 14,7 s | 42,2 s | ✓ grabado ≤ 45 s |
| 2 | 28,9 s | 69,7 s | ✗ |

El envío más grande bajó a 0,92 MB (un lote), contra ~10 MB antes.

**Adenda 16** (10-dic, optimizar y medir; migración `20261210120000`). En la base, como analista y revertido:
- Antes de optimizar, `grabar_carga_preparada` tardaba 45,9 s. Se repartía así:
  - revisar más llenar `carga_filas`: 29,5–32,3 s, por un Nested Loop de 99,99 millones de filas descartadas;
  - INSERT de la bitácora: 11,5–13,9 s con `ix_bitacora_jsonb` y 3,4 s sin él.
- Se aplicaron 4 cambios:
  - bitácora de la carga en bloque, con fotos por conjunto (equivalencia probada en B9);
  - búsqueda por llave primaria con `LATERAL … OFFSET 0`;
  - usuario y corredora calculados una vez por lote;
  - eliminación del índice (§6).
- Lotes a la vez, por la API con 10.000 filas:

  | Lotes a la vez | Tiempo |
  |---|---|
  | 1 | 13,9 s |
  | **2** | **8,4 s** |
  | 3 | 14,5 s |
  | 4 | 9,5 s |
  | 6 | 20,5 s |

  Desde 3 la base se satura, así que quedó `LOTES_A_LA_VEZ = 2` (`carga.ts`).
- Resultado por la API con 10.000 filas:
  - **grabado: mediana 26,7 s** (meta 45 s) ✓;
  - **vista previa: mediana 10,0 s** (meta 5 s) ✗, que llevó a la adenda 17.

**Adenda 17** (10-dic). Solo la vista previa por la API: preparar en lotes de 1.000 de a 2, revisar y primera página, con descarte sin grabar. 3 corridas por tamaño:

| Filas | Corridas | Mediana | ≤ 5 s |
|---|---|---|---|
| 4.000 | 7,2 · 4,1 · 5,8 s | 5,8 s | no |
| 3.500 | 6,8 · 4,9 · 17,9 s | 6,8 s | no |
| **3.000** | 4,3 · 3,4 · 2,9 s | **3,4 s** | **sí** |

Después de cada corrida se hizo `VACUUM (ANALYZE)` de `carga_preparacion`. Siempre quedó en 0 filas. La bitácora y las calificaciones no cambiaron (227.682 y 10) y el tamaño se mantuvo en 364 MB.

**Navegador:** 10.000 filas se leían en 317 ms (`HU-13_break_ui.md`, meta D7 < 3 s); con 3.000 es menos.

## 5. Estado de C-9 con el límite nuevo

| Meta de C-9 | Resultado |
|---|---|
| Vista previa en el navegador < 3 s | ✅ |
| Vista previa en la base ≤ 5 s | ✅ con 3.000 filas (mediana 3,4 s por la API) |
| Grabado ≤ 35 s en la base y ≤ 45 s por la API | ✅ (26,7 s por la API con 10.000 filas, así que con 3.000 sobra margen) |

## 6. Desviaciones respecto del diseño

| # | Desviación | Por qué | Quién lo decidió |
|---|---|---|---|
| DV-1 | **Se eliminó `ix_bitacora_jsonb`** (índice GIN sobre `bitacora.valor_nuevo`, del modelo de la EV2) | Pesaba 38 MB y tenía 0 usos: la app filtra la bitácora por fecha, acción, usuario, corredora y calificación, nunca por el contenido de la foto. Cada carga lo mantenía dentro de la transacción del usuario: el INSERT de la bitácora tardaba 11,5–13,9 s con él y 3,4 s sin él. Advisors: deja de aparecer en «unused_index» | Tech Lead, adenda 16 (opción A) |
| DV-2 | **La carga de montos admite 3.000 filas, no 10.000** (D31 C-2) | Con 10.000 la vista previa no cumple 5 s en la instancia Nano: mediana 10,0 s. La de factores (HU-11) sigue en 10.000 | Tech Lead, adenda 17 |

**Nota para el Tech Lead:** en `docs/02_decisiones.md`, C-2 todavía dice «10.000 filas» y el archivo termina en la adenda 15. Las adendas 16 y 17 llegaron como bloques del Tech Lead y no están escritas en el archivo, que es solo del Tech Lead.

## 7. Deuda técnica y puntos abiertos

**Deuda técnica en el código y en la base de la HU-13: 0.** Lo que apareció en esta auditoría se resolvió así:

| # | Hallazgo | Estado |
|---|---|---|
| DT-1 | **P13-API no existía.** El encargo pedía una carga chica de punta a punta como María: vista previa, subida, grabado, recarga sin duplicados y limpieza con Eliminar. Solo existía la medición `rendimiento_hu13`, que se omite por defecto | ✅ **Corregido.** `app/src/api/cargaMontos.apitest.ts` tiene 3 pruebas que pasan contra la API real. La limpieza se hace con `eliminar_calificacion`; `carga_preparacion` queda en 0 y la nube vuelve a 10 calificaciones. Cada ejecución deja por diseño 2 objetos en Storage, 2 `cargas_masivas` (tipo MONTO) y la bitácora de María |
| DT-2 | Leyenda pegada al borde de la tarjeta (break-ui) | ✅ Corregido (§3) |
| DT-3 | **Etiqueta de fila engañosa** (prueba manual del usuario en producción, 10-dic): una fila que la base todavía no revisó decía «Calculada» o «Lista» | ✅ **Corregido** en la rama `luis/hu13-etiqueta` (§9) |

**Abiertos, para que decida el Tech Lead** (no son código de la HU, pero impiden decir «100 %» sin su visto bueno):

| # | Punto | Detalle | Propuesta |
|---|---|---|---|
| A-1 | **M1 a M3 del encargo, como prueba manual del usuario** | La prueba manual en producción del 8-dic (`HU-13_Z13_plan_post_push.md`) cubrió varias cosas: <br>• carga de 150 filas con F8 = 0,52277431 y grabado; <br>• errores en su celda con Grabar deshabilitado (NEMO inexistente); <br>• `CARGA_NO_ENCONTRADA` con dos pestañas; <br>• eliminación de todo. <br>**No cubrió:** <br>• «Ver formato» y «Descargar ejemplo» en producción (M1); <br>• la fila en cero, el mercado sin cálculo y el monto mal escrito en la misma carga (M2); <br>• la recarga con «0 nuevas» en pantalla (M3). <br>Hoy esos casos están cubiertos por P13-API, P13-B y el break-ui, pero no como prueba manual con la sesión del usuario | Correr M1 a M3 completos con el límite de 3.000, con la sesión que inicia el usuario y con tu OK previo (lo exige el encargo). Son unos 15 minutos <br>**✅ Cerrado el 11-dic:** el Tech Lead dio el visto bueno a M1–M3. La captura de `MERCADO_SIN_CALCULO` en producción se tomó en el paso 7 de `docs/04_entrega_final/recorrido_eva3.md` (`evidencias/HU-13_mercado_sin_calculo_produccion.png`): la fila RF queda «Con error» con el mensaje de la base, sin factores («—») y con Grabar deshabilitado |
| A-2 | **`docs/04_entrega_final/modelo_datos/inventario_esquema.md` desactualizado** (NUAM-69, de Matías Soto, fotografía al 7-dic con 27 migraciones) | Todavía lista `ix_bitacora_jsonb`. No incluye la tabla `carga_preparacion` ni las 4 migraciones posteriores: 08, 09 (HU-03), 10-12h y 10-14h | Actualizarlo antes de la entrega de la EVA 4. No lo toqué porque no es de esta HU ni de mi autoría |
| A-3 | `docs/02_decisiones.md` | C-2 dice 10.000 filas y faltan las adendas 16 y 17 | Lo escribe el Tech Lead |

## 8. Archivos de este cierre

- `app/src/index.css`: margen de la leyenda (DT-2).
- `app/src/api/cargaMontos.apitest.ts`: P13-API (DT-1).
- `docs/03_construccion/auditorias/HU-13_cierre.md`: esta auditoría.
- `docs/03_construccion/auditorias/evidencias/HU-13_cierre_*.jpg`: 12 capturas. Van en la carpeta de evidencias que ya usan las auditorías, no en `docs/03_construccion/evidencias/`, que no existe.

## 9. Defecto encontrado en la prueba manual y corregido (DT-3)

**Qué pasó.** En la prueba manual en producción (10-dic), `PRUEBAHU13_M_errores.csv` mostró la fila 3 (mercado RF) como «Calculada», con los factores en «—». Las filas 2 y 4 tenían errores de formato, así que la pantalla no mandó el archivo a la base (`CargaArchivoPage.tsx`, en `elegir`) y nadie revisó `MERCADO_SIN_CALCULO`. Revisar en dos etapas es correcto; lo que estaba mal era la etiqueta. El break-ui mostró además que la etiqueta salía mientras la base calculaba: durante «Calculando los factores en la base…» la fila ya decía «Calculada».

**Corrección** (rama `luis/hu13-etiqueta`, desde `main`):

| Pieza | Cambio |
|---|---|
| `app/src/calificaciones/carga.ts` | `estadoFilaCarga(conError, revisadaEnBase)`: `con-error`, `por-revisar` o `revisada`. Textos `TEXTO_POR_REVISAR` («Por revisar») y `AVISO_POR_REVISAR` |
| `app/src/paginas/CargaArchivoPage.tsx` | Una fila sin errores dice «Por revisar» hasta que la base revisó el archivo; solo entonces dice «Calculada» (montos) o «Lista» (factores). Bajo el resumen, con errores de formato: «La base revisa las demás filas cuando corrijas estas.». `VistaPrevia` toma sus textos de su formato y se exporta para la prueba |
| `app/src/index.css` | `.etiqueta-por-revisar` (contorno, sin relleno: no se confunde con «Lista»/«Calculada») y `.carga-aviso-revision` (mismo margen que la leyenda) |
| `app/src/calificaciones/estadoFila.test.tsx` | **P13-U (g)**, 7 pruebas: la regla; montos con errores de formato (la fila RF dice «Por revisar», no «Calculada», con aviso); montos con todas las filas con error (sin aviso); montos revisados («Calculada»); montos mientras la base revisa («Por revisar», sin aviso); factores con un error de formato («Por revisar», no «Lista», con aviso); factores revisados («Lista») |
| `app/src/dev/csv/` | `PRUEBAHU13_M_errores.csv` queda solo con las dos filas con error de formato (montos en cero y puntos de miles; ahora son las líneas 2 y 3 del archivo). `PRUEBAHU13_M_mercado.csv` (nuevo) trae solo la fila RF, para que la base marque `MERCADO_SIN_CALCULO` |

**Decisión propia en el break-ui (para tu visto bueno).** Con `PRUEBAHU13_M_errores.csv` ya separado, todas las filas tienen error y el aviso «La base revisa las demás filas…» no tenía «demás filas». El aviso sale solo si hay errores de formato **y** quedan filas «Por revisar».

**break-ui** (local, `/_dev/peores-casos`, sin iniciar sesión en producción):

| Caso | Resultado | Captura |
|---|---|---|
| Montos: 2 filas con error de formato y la fila RF (1280 px) | Fila 3 «Por revisar» con contorno; aviso bajo el resumen; Grabar deshabilitado | `HU-13_etiqueta_1_por_revisar_escritorio.jpg` |
| El mismo archivo a 375 px | Sin desborde (ancho del documento = 375); aviso a 17 px de cada borde, como la leyenda | `HU-13_etiqueta_2_por_revisar_375.jpg` |
| `PRUEBAHU13_M_errores.csv` (todas con error) | Dos «Con error», sin aviso | `HU-13_etiqueta_3_todas_con_error_sin_aviso.jpg` |
| `PRUEBAHU13_M_valido.csv` | «Por revisar» mientras la base calcula; «Calculada» al terminar; «Listo para grabar» | `HU-13_etiqueta_4_valida_calculada.jpg` |
| Factores, peor caso: fecha inválida, descripción de 164 caracteres con emoji, archivo de 80 caracteres | «Con error» y dos «Por revisar», con aviso; sin desborde | `HU-13_etiqueta_5_factores_por_revisar.jpg` |
| Factores válido, demo | «Lista» y «Listo para grabar» | `HU-13_etiqueta_6_factores_lista.jpg` |
| Factores con error a 320 px | Sin desborde; aviso dentro de la tarjeta | — |

Consola sin errores. Suites: vitest **479 de 479** (30 archivos), `tsc -b` y oxlint sin errores. `MERCADO_SIN_CALCULO` con `PRUEBAHU13_M_mercado.csv` lo marca la base; eso queda para la prueba manual del usuario (no se escribió en la nube).

