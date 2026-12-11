# 4.4 Pruebas documentadas (borrador)

## Cómo se prueba el sistema

El sistema se prueba en tres niveles:

| Nivel | Qué revisa | Cómo se ejecuta | Resultado al 11-dic-2026 |
|---|---|---|---|
| **Base de datos** | Reglas, permisos y cálculos dentro de PostgreSQL | `npm run db:test` (`supabase/pruebas/pruebas_nube.sql`). Corre contra la base real en la nube dentro de una transacción que al final se revierte, así que no deja datos | **218 de 218** |
| **API real** | Lo mismo que hace la pantalla, con el token de cada usuario ficticio | `npm run test:api` (`app/src/api/*.apitest.ts`) | **61 pasadas** y 3 omitidas a propósito |
| **Aplicación** | Lectura de archivos, formato de números, mensajes y pantallas | `npm test` (vitest, `app/src/**/*.test.ts(x)`) | **480 de 480** |

Además, cada historia tuvo pruebas manuales en producción con los usuarios ficticios. Sus capturas están en `docs/03_construccion/auditorias/evidencias/`.

Todos los datos de prueba son ficticios:
- **Corredora X:** analista María Pérez;
- **Corredora Y:** analista Andrés;
- **Auditor:** Jorge;
- **Administradora:** Paula.

---

## PR-1 · Cálculo de factores con el ejemplo de la HDU (F8 = 0,52277431)

| Campo | Detalle |
|---|---|
| **Historia** | HU-06 (ingreso por montos) y HU-13 (carga de montos) · RF-05 |
| **Objetivo** | Comprobar que el sistema calcula los factores igual que el ejemplo de la historia de usuario, con 8 decimales exactos, y que F8 a F19 suman exactamente 1 |
| **Datos de entrada** | Calificación de mercado AC con los montos del ejemplo de la HDU: M8 = 192.770.580, M9 = 64.161.878 y M11 = 111.812.860 (suma M8–M19 = 368.745.318) |
| **Pasos** | 1. María abre **Ingresar calificación** y escribe los montos. <br>2. El sistema calcula los factores en la base, sin grabar. <br>3. María graba. <br>4. Se repite con el mismo ejemplo en un archivo CSV en **Carga x Monto** |
| **Resultado esperado** | F8 = 0,52277431 · F9 = 0,17400052 · F11 = 0,30322517 · suma = 1,00000000 |
| **Resultado obtenido** | ✅ Igual al esperado, en los tres niveles: <br>• base: pruebas **P1**, **HU06-I1** y **P13-B (1)**; <br>• aplicación: `formato.test.ts`, «el ejemplo del HDU suma exactamente 1,00000000 (en punto flotante daría 0,99999999…)»; <br>• producción: la prueba manual |
| **Evidencia** | • Salida de `db:test`: `OK P1 cálculo: F8=0,52277431 F9=0,17400052 F11=0,30322517` <br>• Captura `evidencias/HU-06_M1_1_maria_factores_hdu.jpg` (ingreso manual) <br>• Captura `evidencias/HU-13_Z13_1_carga_normal_vista_previa.jpg` (carga de 150 filas con F8 = 0,52277431) |

## PR-2 · Aislamiento entre corredoras

| Campo | Detalle |
|---|---|
| **Historia** | HU-02 |
| **Objetivo** | Comprobar que un ajuste de una corredora no altera la calificación oficial de la Bolsa ni la ve otra corredora, aunque esta intente leerlo por la API |
| **Datos de entrada** | La oficial COPEC (F8 = 0,40) y la oficial ADP. María (Corredora X) y Andrés (Corredora Y) |
| **Pasos** | 1. María modifica la oficial: el sistema crea el ajuste de la Corredora X con su propio F8. <br>2. María vuelve a abrir la grilla. <br>3. Andrés abre la grilla. <br>4. Andrés pide el ajuste de X directamente a la API, por su número. <br>5. Andrés intenta modificarlo por la API |
| **Resultado esperado** | • María ve solo su versión, con origen Manual. <br>• Andrés ve la versión de la Bolsa (origen Sistema, F8 = 0,40). <br>• La API le devuelve 0 registros a Andrés y no cambia nada. <br>• La oficial queda intacta |
| **Resultado obtenido** | ✅ Igual al esperado: <br>• base: **H1** a **H13**, **S1** y **S2**; <br>• API real: `aislamiento.apitest.ts`, 4 pruebas («Escenario 1» y «Escenario 2»); <br>• producción: Andrés no ve lo que crea María (pruebas manuales de la HU-06 y la HU-11) |
| **Evidencia** | • Salida de `db:test`: `OK H2 Corredora X ve solo su versión de COPEC (origen Manual, F8 = 0,5)` · `OK H3 Corredora Y sigue viendo la versión de la Bolsa (origen Sistema, F8 = 0,4)` · `OK H8 la oficial COPEC sigue intacta (F8 = 0,4)` <br>• Capturas `evidencias/HU-06_M3_6_andres_no_ve_pruebahu06.jpg`, `evidencias/HU-11_M3_3_andres_no_ve.jpg` y `evidencias/HU-09_M2_andres_oficiales.jpg` |

## PR-3 · Bitácora inalterable

| Campo | Detalle |
|---|---|
| **Historia** | HU-03 · RNF-05 |
| **Objetivo** | Comprobar que nadie puede modificar, borrar ni vaciar la bitácora, ni siquiera con permisos de administración, y que el auditor ve quién cambió qué |
| **Datos de entrada** | La bitácora real, con un registro existente. Las cuentas de la analista, el auditor y la administradora (con segundo factor) |
| **Pasos** | 1. Con cada perfil, se intenta `UPDATE`, `DELETE` y `TRUNCATE` sobre la tabla de la bitácora. <br>2. Se intenta vaciarla (`TRUNCATE`) como dueño de la tabla. <br>3. Con cada perfil, se intenta escribir en la vista `v_bitacora`. <br>4. Jorge (auditor) envía PATCH y DELETE por la API. <br>5. Se revisa que el registro siga igual. <br>6. Jorge abre **Bitácora** en la aplicación |
| **Resultado esperado** | • Todos los intentos se rechazan con «sin permiso» (`42501`) o con el error `BITACORA_INALTERABLE`. <br>• El registro sigue intacto. <br>• El auditor ve el ajuste con su autora, la acción, el origen y el valor anterior y el nuevo |
| **Resultado obtenido** | ✅ Igual al esperado: <br>• base: **B2** (10 intentos) y **B8** (3 perfiles, más un control que comprueba que la prueba detectaría un permiso mal dado); <br>• API real: `bitacora.apitest.ts` («PATCH sobre /bitacora con el token del auditor es rechazado», «DELETE … es rechazado» y «el registro sigue intacto después de los intentos») |
| **Evidencia** | • Salida de `db:test`: `OK B8 el auditor no puede insertar, modificar ni eliminar por v_bitacora (42501 en la vista)` <br>• Captura `evidencias/HU-03_B7_bitacora_ajuste_ADP.png` (vista del auditor) <br>• Captura `evidencias/HU-04_M2_7_bitacora_camila.png` |

## PR-4 · Límite de 3.000 filas en la carga de archivos

| Campo | Detalle |
|---|---|
| **Historia** | HU-11 (factores) y HU-13 (montos) · adenda 17 de D31 y adenda 6 de D27 |
| **Objetivo** | Comprobar el límite en las dos cargas, en el navegador y en la base: 3.000 filas se aceptan y 3.001 se rechazan con un mensaje claro |
| **Datos de entrada** | Archivos generados con 3.000 y 3.001 filas de datos válidos, de montos y de factores |
| **Pasos** | 1. Se lee cada archivo en la aplicación. <br>2. Se envía cada archivo a la base: <br>&nbsp;&nbsp;• `validar_carga_factores` para factores; <br>&nbsp;&nbsp;• los lotes de `preparar_lote_montos` y `grabar_carga_preparada` para montos. <br>3. En producción, María sube los dos archivos de montos |
| **Resultado esperado** | • 3.000 filas pasan a la vista previa. <br>• 3.001 filas dan «El archivo tiene 3.001 filas; el máximo es 3.000.» en el navegador y `CARGA_DEMASIADO_GRANDE` «hasta 3.000 filas» en la base |
| **Resultado obtenido** | ✅ Igual al esperado: <br>• base: **P11** (factores) y **P13-C (7b)** (montos, incluido el CHECK de la tabla de preparación); <br>• aplicación: `csvMontos.test.ts`, «borde en montos: 3.000 filas se leen; 3.001 son un error de archivo» y «borde en factores: …» |
| **Evidencia** | • Salida de `db:test`: `OK P11 factores (adenda 6 de D27): validar_carga_factores acepta 3.000 filas y rechaza 3.001 con CARGA_DEMASIADO_GRANDE «hasta 3.000 filas», como montos` <br>• Capturas `evidencias/HU-13_cierre_1_3000_filas_escritorio.jpg` y `evidencias/HU-13_cierre_2_3001_filas_escritorio.jpg` |

## PR-5 · Error de mercado sin cálculo

| Campo | Detalle |
|---|---|
| **Historia** | HU-13 · D31 C-1 |
| **Objetivo** | Comprobar que una fila de un mercado que no calcula factores desde montos (hoy solo AC calcula) queda marcada como error en su celda, sin factores, y que el archivo no se puede grabar |
| **Datos de entrada** | Un archivo con varias filas: <br>• una fila de mercado RF con montos válidos; <br>• una con un instrumento que no existe; <br>• una con 9 decimales en M8; <br>• una con un monto negativo; <br>• una fila correcta. <br>En producción se usa `app/src/dev/csv/PRUEBAHU13_M_mercado.csv` (una fila RF) |
| **Pasos** | 1. María sube el archivo en **Carga x Monto**. <br>2. La base revisa las filas. <br>3. María intenta grabar |
| **Resultado esperado** | • La fila RF muestra «Este mercado no calcula factores desde montos (hoy, solo AC).» y no trae factores. <br>• Cada error queda en su fila y su columna. <br>• Solo las filas correctas traen factores. <br>• Grabar queda deshabilitado. <br>• Un archivo con una fila buena y una con error responde `CARGA_CON_ERRORES` y no graba nada |
| **Resultado obtenido** | ✅ Igual al esperado: <br>• base: **P13-B (3)** y **P13-B (5)**; <br>• aplicación: `estadoFila.test.tsx` (P13-U (g)), donde la fila RF dice «Por revisar» mientras la base no la revisa, y nunca «Calculada» |
| **Evidencia** | • Salida de `db:test`: `OK P13-B (3) cada error en su fila y columna: MERCADO_SIN_CALCULO, INSTRUMENTO_NO_EXISTE, 9 decimales en M8, negativo en M9 y crédito mayor que la suma en M25 (…); solo las filas sin error traen factores` <br>• Captura `evidencias/HU-13_etiqueta_1_por_revisar_escritorio.jpg` <br>• Captura en producción con el mensaje de la base, `evidencias/HU-13_mercado_sin_calculo_produccion.png` (paso 7 de `recorrido_eva3.md`, 11-dic): la fila RF queda «Con error», sin factores y con Grabar deshabilitado |

## PR-6 · Rendimiento de las cargas

| Campo | Detalle |
|---|---|
| **Historia** | HU-11 y HU-13 · metas: vista previa ≤ 5 s y grabado ≤ 45 s |
| **Objetivo** | Medir por la API real, en la instancia gratuita de Supabase (Nano), cuánto tardan la vista previa y el grabado. Fijar el límite de filas con el mayor valor que cumple las metas |
| **Datos de entrada** | Archivos ficticios generados con 10.000, 4.000, 3.500 y 3.000 filas. Para factores se usó el peor caso: 30 factores con 8 decimales, una descripción de 200 caracteres y un NEMO de 20 caracteres |
| **Pasos** | 1. Se ejecutan 3 corridas por tamaño, como María. Se toma la mediana. <br>2. Después de cada corrida se limpian los datos y se ejecuta VACUUM, vigilando que la base no pase de 380 MB. <br>3. Si la mediana no cumple, se baja el límite |
| **Resultado esperado** | Vista previa ≤ 5 s y grabado ≤ 45 s con el límite elegido |
| **Resultado obtenido** | ✅ con el límite de 3.000 filas. Las mediciones están en las tres tablas siguientes |
| **Evidencia** | • Adendas 16 y 17 de D31 y adenda 6 de D27 en `docs/02_decisiones.md` <br>• Scripts `app/src/api/rendimiento_hu13.apitest.ts` y `rendimiento_hu11.apitest.ts` <br>• Comentario de la medición en el PR #26 del repositorio |

**Montos con 10.000 filas** (adenda 17 de D31, después de optimizar la bitácora en bloque, adenda 16):

| Corrida | Vista previa | Grabado |
|---|---|---|
| 1 | 14,9 s | 28,4 s |
| 2 | 9,8 s | 26,7 s |
| 3 | 10,0 s | 26,4 s |
| **Mediana** | **10,0 s ✗** | **26,7 s ✓** |

**Montos con menos filas.** Solo se midió la vista previa, porque el grabado ya cumplía con 10.000 filas:

| Filas | Corrida 1 | Corrida 2 | Corrida 3 | Mediana | ¿Cumple? |
|---|---|---|---|---|---|
| 4.000 | 7,2 s | 4,1 s | 5,8 s | 5,8 s | no |
| 3.500 | 6,8 s | 4,9 s | 17,9 s | 6,8 s | no |
| 3.000 | 4,3 s | 3,4 s | 2,9 s | **3,4 s** | **sí** |

**Factores, peor caso con 3.000 filas** (adenda 6 de D27; validar como María, sin grabar):

| Corrida | Total en el navegador | En el servidor | Tamaño del envío |
|---|---|---|---|
| 1 | 3,76 s | 2,25 s | 2,53 MB |
| 2 | 3,38 s | 2,49 s | 2,53 MB |
| 3 | 4,11 s | 2,33 s | 2,53 MB |

Con 10.000 filas, ese mismo peor caso daba una mediana de 10,3 s en el servidor y no cumplía. El grabado de factores, medido en una transacción revertida, tardó 24,2 s y sí cumple.

**Conclusión.** El límite de **3.000 filas por archivo**, igual para las dos cargas, es una restricción del plan gratuito de Supabase y no del diseño. La instancia Nano varía mucho entre corridas iguales: con 3.500 filas, una corrida tardó 17,9 s. Con un plan de pago, el límite podría volver a 10.000 filas cambiando solo el tope en la base y la constante `FILAS_MAXIMAS` de la aplicación, previa medición.
