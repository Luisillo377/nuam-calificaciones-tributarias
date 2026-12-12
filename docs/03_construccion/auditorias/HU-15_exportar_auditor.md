# Auditoría · HU-15 Consulta de auditoría y exportación de calificaciones

| Campo | Valor |
|---|---|
| Historia | HU-15 · *Como auditor, quiero consultar las calificaciones de todas las corredoras y exportarlas a Excel o CSV, para revisarlas fuera del sistema.* |
| Jira | **NUAM-35** (subtarea **NUAM-67** T1, vista de solo lectura del auditor y exportación con fórmulas neutralizadas) |
| Épica / Sprint | E2 · Could · 3 pts |
| Requisitos | **RF-18** (consulta global de solo lectura) · **RF-19** (exportar calificaciones) · **RNF-02** y **RNF-07** (8 decimales exactos, sin `Number`) · **OWASP A03-c** (inyección CSV, Código 6 del EV2 y amenaza 10 de la Tabla 20) · Plan de pruebas §4, fila HU-15 |
| Preparación / decisiones | `docs/03_construccion/preparacion/HU-15_preparacion.md` (criterios CA-1 a CA-9 y las 8 decisiones del Tech Lead del 9-dic, §9) · D16 y D17 X-1 (la bitácora no se exporta) · D22 C-4 (filtros) · D31 adenda 13, Z-13 (lectura por bloques) · D32 (reparto del trabajo) |
| Autor | **Matías Soto** (`MatiasSsSsSsSsSsS`) · [PR #23](https://github.com/Luisillo377/nuam-calificaciones-tributarias/pull/23), mezclado en `main` el 11-dic-2026 (commit `12bd455`). La preparación, en el PR #18 |
| Fecha | 11-dic-2026 |
| Estado | **Cerrada.** En producción desde el merge del PR #23 (Vercel). Sin migraciones: la RLS vigente ya daba al auditor lectura completa y bloqueaba toda escritura |
| Deuda técnica | **Ninguna.** |

## 1. Alcance

| Tarea | Estado | Dónde |
|---|---|---|
| T1 · `neutralizarFormula` (decisiones #7 y #8) | ✅ | `app/src/lib/csv.ts`, líneas 109 a 117: los 6 caracteres del Código 6 del EV2 (`=`, `+`, `-`, `@`, `\t`, `\r`) sobre `valor[0]`, sin `trimStart()` ni `\n` |
| T1 · armado del CSV (decisiones #1, #4 y #5) | ✅ | `app/src/calificaciones/exportar.ts`: UTF-8 con BOM, separador `;`, saltos `\r\n`, 41 columnas con **Ajuste local** aparte, 8 decimales con coma y sin separador de miles desde el texto exacto |
| T1 · nombre del archivo | ✅ | `nombreArchivoExportacion`: `calificaciones_<MERCADO>_<EJERCICIO>_<ORIGEN>_<AAAA-MM-DD>.csv` |
| T1 · lectura por bloques (decisión #6, Z-13) | ✅ | `consultarTodasParaExportar` en `app/src/calificaciones/consulta.ts`: bloques secuenciales de 500 (`LOTE_EXPORTACION`), tope de 10.000 (`TOPE_EXPORTACION`), orden que termina en `id` y cancelación con `AbortSignal` |
| T1 · lectura consistente | ✅ | Mismo archivo, líneas 316 a 330 (ver §3) |
| T1 · botón del auditor (decisión #2) | ✅ | `app/src/paginas/CalificacionesPage.tsx`: **Exportar CSV** solo para el auditor, con su nota accesible, «Exportando… (N de M)» y el aviso del resultado |
| break-ui | ✅ | En el PR #23, sobre `/_dev/peores-casos?pantalla=auditor` (casos `demo`, `worst` con 10.004 filas y `empty`) a 1280, 375 y 320 px: sin desborde, botón de 44 px de alto, 0 errores de consola |
| Pruebas | ✅ | `exportar.test.tsx` (30), `csv.test.ts` (vectores de A03-c), `exportar.apitest.ts` (3) |
| Documentación | ✅ | Esta auditoría, el fragmento 7 de `seccion_4_3_codigos.md` y el paso 11 de `recorrido_eva3.md`. README sin cambios: no cambió ningún comando |

## 2. Criterios de aceptación

| CA | Qué exige | Prueba | Resultado |
|---|---|---|---|
| **CA-1** · Todas las corredoras y las oficiales (RF-18) | El auditor ve las oficiales («Bolsa») y las de cada corredora, y la oficial no se oculta cuando hay un ajuste | `exportar.apitest.ts` (1): con lote 3, el mismo total que `consultarCalificaciones`, ids únicos y el orden de la grilla · **M1** | ✅ M1: 10 filas, 4 de la Bolsa y 6 de Corredora X; ADP aparece como oficial y como ajuste |
| **CA-2** · Solo lectura en la pantalla y en las rutas (RF-18) | Sin radios ni los 9 botones de escritura; las rutas de escritura no incluyen al auditor | `exportar.test.tsx`: «auditor: ve Exportar CSV y texto de solo lectura; cero botones de modificación ni radios» y «el auditor solo tiene Calificaciones y Bitácora en el menú, y ninguna ruta de escritura lo incluye» · **M1** | ✅ M1: «Vista de solo lectura…», menú con Calificaciones y Bitácora, sin botones de ingreso. La RLS lo respalda en la base |
| **CA-3** · Exporta los filtros aplicados (RF-19, D22 C-4) | Todas las páginas del resultado, no solo las 50 visibles, en el orden de la grilla | `exportar.test.tsx`: lectura de 1 y de 1.250 filas, y el orden que termina en `id` · `exportar.apitest.ts` (1) · **M2** | ✅ M2: «Exporta las 10 calificaciones de los filtros aplicados» y el archivo `calificaciones_AC_2025_todos_2026-12-11.csv` |
| **CA-4** · Columnas y decimales (RF-19, RNF-02, RNF-07) | BOM, `;`, `\r\n`, 41 columnas, 8 decimales con coma desde el texto exacto, sin `Number` ni `parseFloat` | `exportar.test.tsx`: «encabezado exacto de 41 columnas», «usa BOM UTF-8, separador «;» y CRLF; ningún factor pasa por Number ni parseFloat» y «formatea números exactos a 8 decimales» (incluye `9999999999,12345678`) · **M3** | ✅ M3: las 10 filas en columnas, Ajuste local Sí/No y F8 = 0,52277431 (ver la nota de §5) |
| **CA-5** · Fórmulas neutralizadas (OWASP A03-c) | Un texto que empieza con `=`, `+`, `-`, `@`, `\t` o `\r` sale con un apóstrofo delante | `csv.test.ts` y `exportar.test.tsx` (§4) | ✅ |
| **CA-6** · Sin resultados | Con 0 filas el botón queda deshabilitado con su nota, y no se descarga un archivo vacío | `exportar.test.tsx`: estados del botón (sin resultados) y `ejecutarExportacion` (no descarga) · break-ui caso `empty` | ✅ |
| **CA-7** · Protección de la base y tope (Z-13) | Lectura por bloques, «Exportando…» sin doble clic y aviso si el total supera el tope | `exportar.test.tsx`: constantes 500 y 10.000, 10.001 filas se rechazan sin pedir más páginas, estado «exportando con avance» · `exportar.apitest.ts` (2): con tope 2 responde «limite» antes de iterar · break-ui caso `worst` | ✅ |
| **CA-8** · Error de red o del servidor | No se descarga un CSV incompleto, el botón vuelve a quedar disponible y el mensaje no tiene detalles técnicos | `exportar.test.tsx`: «error de red o servidor en la página 2» y «cancelación con AbortSignal» | ✅ |
| **CA-9** · Sin regresiones del analista y la administradora | Conservan sus botones y no ven **Exportar CSV** | `exportar.test.tsx`: analista (6 botones) y administrador (3 botones) · `exportar.apitest.ts` (3): la analista solo trae oficiales o filas de su corredora | ✅ |

## 3. Lectura consistente

La exportación lee varias páginas, una tras otra. Si alguien graba entre dos páginas, un desplazamiento por `offset` podría repetir o saltar una fila y el archivo saldría distinto de la base. `consultarTodasParaExportar` lo evita en tres pasos:

1. **Orden único.** El orden de la grilla termina en `id` (`ejercicio DESC, mercado, instrumento, fecha_pago_orden, secuencia_evento, id`). Así cada página corta siempre en el mismo lugar.
2. **Sin ids repetidos.** Al terminar, si algún `id` aparece dos veces, la exportación falla.
3. **Conteo final.** Vuelve a contar con `count: 'exact', head: true` y lo compara con las filas leídas. Si no coinciden, la exportación falla.

En los dos casos de falla responde «Los datos cambiaron mientras se exportaba. Intenta de nuevo.» y **no descarga nada**. Lo prueban «lectura consistente (a)» y «lectura consistente (b)» en `exportar.test.tsx`.

## 4. Neutralización de fórmulas (OWASP A03-c)

Excel ejecuta como fórmula una celda que empieza con `=`, `+`, `-` o `@`, aunque venga en un CSV. Una descripción como `=HYPERLINK("http://evil.example","clic")` podría abrir un sitio externo en el equipo del auditor (amenaza 10 de la Tabla 20 del EV2).

- `neutralizarFormula` antepone un apóstrofo (`'`) cuando el texto empieza con uno de los 6 caracteres del Código 6. Excel muestra el valor como texto y no lo evalúa.
- `celdaTextoCsv` aplica la neutralización **antes** del escapado RFC 4180. Por eso `=SUM(A1;B1)` sale como `"'=SUM(A1;B1)"`: primero el apóstrofo, después las comillas por el `;`.
- Se aplica a todo texto libre del archivo: corredora, mercado, instrumento y descripción. Los números y las etiquetas fijas (Sí/No, Sistema, Manual, Archivo) no la necesitan.
- Un `-` o un `=` en medio del texto no se toca (`DIVIDENDO A-B = 10` queda igual).
- **Pruebas:**
  - `csv.test.ts` prueba los vectores de la tabla 4.5 de la preparación;
  - `exportar.test.tsx` prueba `celdaTextoCsv` con 10 casos, incluido `=CMD|' /C calc'!A0`, y una fila completa con texto malicioso en `filaACeldasCsv`.

## 5. Evidencia en producción (M1 a M3)

Cuenta ficticia de **Jorge Silva** (auditor), filtros Acciones, Todos y 2025, el 11-dic-2026.

| # | Captura | Qué muestra |
|---|---|---|
| M1 | [HU-15_M1_grilla_auditor.png](evidencias/HU-15_M1_grilla_auditor.png) | La grilla de Jorge en solo lectura: «Vista de solo lectura de todas las calificaciones (oficiales y de cada corredora)», el menú con Calificaciones y Bitácora, las 10 filas (Bolsa y Corredora X, con la etiqueta Ajuste) y **Exportar CSV** con su nota |
| M2 | [HU-15_M2_exportar_csv.png](evidencias/HU-15_M2_exportar_csv.png) | El aviso «Exporta las 10 calificaciones de los filtros aplicados (CSV para Excel).» y el diálogo de guardar con `calificaciones_AC_2025_todos_2026-12-11.csv` |
| M3 | [HU-15_M3_csv_en_excel.png](evidencias/HU-15_M3_csv_en_excel.png) | El archivo abierto en Excel: las 10 filas separadas en columnas (no todo en la columna A), tildes legibles (Descripción), **Ajuste local** Sí/No y F8 = 0,52277431 en la fila del archivo PRUEBAHU11 de ADP |

**Nota sobre los decimales en Excel.** En M3, Excel muestra `0,6`, `0,4` y `0` donde la grilla muestra `0,60000000`, `0,40000000` y `0,00000000`. No es un error del archivo:
- el CSV trae los **8 decimales** (`0,60000000`);
- Excel convierte el texto en número al abrirlo y lo muestra con su formato general, que omite los ceros finales;
- el valor no cambia, y `0,52277431` se ve completo porque no tiene ceros finales.

Lo comprueba `exportar.test.tsx` («formatea números exactos a 8 decimales con coma y sin separador de miles»), que exige `0,52277431`, `0,00000000`, `1,00000000` y `9999999999,12345678` en el texto del archivo. Para ver los 8 decimales en Excel basta con dar a esas columnas el formato numérico de 8 decimales.

**La fórmula en Excel** no se probó en producción: habría que grabar en la nube una descripción maliciosa. CA-5 queda cubierto por las pruebas unitarias (§4).

## 6. Pruebas

| Prueba | Resultado |
|---|---|
| `app/src/calificaciones/exportar.test.tsx` | **30/30** (A03-c, armado del CSV, nombre del archivo, lectura por bloques y consistente, estados del botón, pantalla por rol y rutas) |
| `app/src/api/exportar.apitest.ts` contra la API real | **3/3** (auditor con lote 3, auditor con tope 2, analista aislada) dentro de `npm run test:api` 64 OK y 3 omitidas, el 11-dic |
| `npm test` (`vitest`) | **523/523** en 31 archivos, en `main` después del merge |
| `npm run db:test` | 220/220 (la HU-15 no cambió la base) |
| `tsc`, `oxlint` y `build` | OK |

## 7. Fuera de alcance (no es deuda)

- Exportar la bitácora: lo descartan D16 y D17 X-1 (ningún RF lo pide).
- Archivo `.xlsx` con librerías externas: lo descartó la decisión #1. Se entrega CSV nativo para Excel.
- Exportar para el analista o la administradora: lo descartó la decisión #2.
