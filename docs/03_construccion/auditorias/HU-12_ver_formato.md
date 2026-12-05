# Auditoría · HU-12 Ver el formato del archivo de carga

| Campo | Valor |
|---|---|
| Historia | HU-12 · *Como analista tributario, quiero ver el formato esperado del archivo antes de cargarlo, para preparar el CSV sin errores.* |
| Jira | **NUAM-32** (subtarea **NUAM-62** T1: ventana con los campos, tipos, largos y un ejemplo) |
| Épica / Sprint | E2 · Sprint 3 · 2 pts · Should |
| Requisitos | **RF-13** · **D5** (formato y llave) · **D27 A-2** (formato del CSV de factores) · **RNF-02** · Plan de pruebas §4, fila HU-12 (cada campo con posición, tipo, largo, decimales, si es obligatorio y un ejemplo; unitarias · manual) |
| Encargo / decisiones | `docs/03_construccion/encargos/HU-12_ver_formato.md` · **D30** (F-1 a F-7), adenda 1 (Z-1 a Z-5, commit `e5d367d`) y adenda 2 (E-1 a E-3, commit `146e9bb`) · D6 · D27 A-2 |
| Fecha | 5-dic-2026 |
| Estado | **T1 construida** (commit `e05b466`), break-ui (commit `9741b8b`) y E-1 corregido (commit `d395be9`). **M1 en verde** (5-dic, §4). Sin migración. La nube quedó con 10 calificaciones y 0 sesiones. Queda el `git push`, que hace el Tech Lead. |
| Deuda técnica | **Ninguna.** |

## 1. Alcance

| Tarea | Estado | Dónde |
|---|---|---|
| Contrato único (F-2) | ✅ | `app/src/lib/formatoCsv.ts`: las 36 columnas con orden en el ejemplo, nombre, tipo, largo, decimales, obligatoria, ejemplo y regla; los límites (`TAMANO_MAXIMO`, `FILAS_MAXIMAS`), el párrafo de la página, las reglas del archivo, el ejemplo y `blobEjemplo()` |
| El lector usa el contrato (F-2) | ✅ | `app/src/lib/csv.ts` arma `COLUMNAS_CSV`, `ENCABEZADO_EJEMPLO` y sus expresiones regulares con las constantes del contrato (con `[0-9]`). `carga.ts` toma de ahí los textos de cada campo y los límites. Ya no queda una lista ni un límite escrito a mano |
| Diálogo «Formato del archivo» (F-3, F-6) | ✅ | `app/src/calificaciones/DialogoFormato.tsx`: `<dialog>` nativo con `showModal()`, foco inicial en Cerrar, Esc cierra y el foco vuelve a «Ver formato». Tabla con `<caption>`, `<th scope>`, «Orden en el ejemplo» (Z-1) y nombres oficiales de `columnas_sii` (D6); si la lectura falla, solo `F8` y un aviso |
| Nombres oficiales (F-3) | ✅ | `leerNombresColumnas` en `ingreso.ts` (la misma lectura de la HU-07) y `nombresFactores` en `fuenteCarga.ts` |
| Ejemplo descargable (F-4) | ✅ | `app/src/lib/descarga.ts` y el botón «Descargar ejemplo» en `CargaFactoresPage.tsx`: UTF-8 con BOM, generado en el navegador, sin red ni Storage |
| Página «Carga x Factor» (F-1, F-2) | ✅ | `app/src/paginas/CargaFactoresPage.tsx`: botones «Ver formato» y «Descargar ejemplo»; el párrafo, el encabezado y el aviso de tamaño salen del contrato |
| Estilos (F-6, E-1) | ✅ | `app/src/index.css`, sección HU-12: tabla en un marco con desplazamiento en los dos ejes y alto en `dvh` (encabezados y «Campo» fijos) desde 40rem; tarjetas apiladas bajo 40rem |
| Datos de prueba de la ruta de desarrollo | ✅ | `app/src/dev/cargaFixtures.ts` y `ingresoFixtures.ts` (peor caso de break-ui; solo en desarrollo) |
| Base (F-7) | ✅ sin cambios | No hay migración ni cambios en la RLS ni en Storage |
| break-ui | ✅ | [HU-12_break_ui.md](HU-12_break_ui.md): 2 defectos de CSS corregidos, 5 corregidos durante la construcción, E-1 con sus medidas, 13 capturas |
| Documentación | ✅ | Esta auditoría y el informe de break-ui. README sin cambios: no cambió ningún comando |

## 2. Trazabilidad

### 2.1 Decisiones F-1 a F-7 (D30)

| # | Decisión | Dónde se cumple | Prueba | Resultado |
|---|---|---|---|---|
| F-1 | Botón «Ver formato» en «Carga x Factor»; solo el formato de factores (montos es de la HU-13) | `CargaFactoresPage.tsx` | P12-U (f) · M1.2 | ✅ |
| F-2 | Una sola fuente: `leerCsv`, el diálogo, el párrafo y el ejemplo salen de `formatoCsv.ts` | `formatoCsv.ts`, `csv.ts`, `carga.ts`, la página | P12-U (c) «csv.ts usa las columnas del contrato» · P12-U «la página toma sus textos del contrato» (sin `10.000` ni `10 MB` escritos a mano) | ✅ |
| F-3 | 36 filas con los 7 datos, nombres de `columnas_sii`, reglas del archivo debajo; si la lectura falla, `F8` | `DialogoFormato.tsx` | P12-U (d) (36 filas, cada una igual al contrato, nombres D6, reglas) · P12-U (e) (lectura fallida y aviso) · M1.2 (30 nombres reales, sin aviso) | ✅ |
| F-4 | «Descargar ejemplo»: UTF-8 con BOM, sin red, pasa `leerCsv` sin errores | `blobEjemplo()` + `descarga.ts` | P12-U (a) · P12-U (g) (bytes con BOM iguales al texto de (a); el Blob, el nombre y la URL liberada) · **M1.5** (descargado, elegido y 0 errores) | ✅ |
| F-5 | Pruebas de contrato que fallan si el contrato y el lector se separan | `formatoCsv.test.ts` | P12-U (a), (b) (una prueba por cada una de las 36 columnas) y (c) | ✅ |
| F-6 | `<dialog>` con `showModal()`, foco en Cerrar, Esc y foco de vuelta; `<caption>` y `<th scope>`; sin desplazamiento horizontal de la página a 375 y 320 px | `DialogoFormato.tsx` · `index.css` | P12-U (f) · break-ui (§6 del informe) · M1.2 a M1.4 | ✅ |
| F-7 | Sin migración; `db:test` y `test:api` en verde sin tocarlos | — | §3: `db:test` 182/182 y `test:api` 57 + 2 omitidas, sin cambios | ✅ |

**Elección de F-6 (la deja al programador):** desde 40rem, tabla dentro de un marco con desplazamiento propio (`tabIndex=0`, `role="region"` y nombre por `aria-labelledby` del `<caption>`); bajo 40rem, la misma tabla se apila en tarjetas con CSS. Justificación (break-ui): a 375 px el marco mostraba solo columna y media y la regla quedaba fuera de la vista. Los roles ARIA explícitos mantienen la semántica de tabla cuando el CSS cambia el `display`.

### 2.2 Adenda 1: Z-1 a Z-5

| # | Decisión | Dónde | Prueba |
|---|---|---|---|
| Z-1 (a) | «Orden en el ejemplo» en vez de «Posición»; regla «las columnas se reconocen por su nombre y pueden ir en otro orden»; el código no cambia | `ENCABEZADOS` del diálogo · `REGLAS_ARCHIVO` | P12-U (d) (encabezados exactos, sin «Posición») · P12-U (c) «Z-1: … pueden ir en otro orden» |
| Z-2 (a) | SEC_EVE largo 9, ceros a la izquierda aceptados | Contrato | P12-U (b) «Z-2» |
| Z-3 (a) | MERCADO: «2 letras en mayúsculas; hoy solo existe AC» | Contrato | P12-U (b) «Z-3» (`ac` no pasa) |
| Z-4 (a) | El código mide 10 MiB; el texto dice «10 MB», derivado del código | `mensajeDemasiadoGrande`, párrafo | P12-U (c) «Z-4» |
| Z-5 (a) | Ejemplo AC · AIG · 2025 · 30-09-2025 · 900030, factores que suman 1 o menos, DESCRIPCION «EJEMPLO, reemplazar por la descripción real» | `FILA_EJEMPLO` | P12-U (a) «Z-5» · M1.5 (0 errores con el instrumento real de la nube) |

### 2.3 Adenda 2: E-1 a E-3

| # | Decisión | Dónde se cumplió | Evidencia |
|---|---|---|---|
| E-1 | Encabezados fijos: marco con `overflow: auto` en los dos ejes y alto en `dvh`; `thead th` con `position: sticky; top: 0`; «Campo» fijo a la izquierda con fondo; el marco conserva `tabIndex=0` y su nombre | `index.css` (commit `d395be9`): `max-height: max(16rem, calc(100dvh - 13rem))`, esquina «Campo» con `z-index: 3` | Informe de break-ui §6 (911×949, 700×560, 375, 320 y teclado) · **M1.3**: con la sesión de María, 1899 px hacia abajo y 165 a la derecha, los títulos a 1 px del borde de arriba y «Campo» a 1 px del izquierdo |
| E-2 | Los 2 arreglos de CSS sin prueba unitaria (Vitest no lee `.css`) | — | Medidas y capturas de antes y después en el informe de break-ui (§2, capturas 3a y 3b) |
| E-3 | «Descargar ejemplo» se prueba en M1, eligiendo el archivo en la misma pantalla | — | **M1.5** |

**Lectura de E-1 que queda marcada para el Tech Lead (no resuelta por mí):** E-1 pide «Campo» fijo «para no perder la fila al desplazarse a lo ancho en el celular». Bajo 40rem el diálogo muestra tarjetas, que no se desplazan a lo ancho y llevan la etiqueta en cada dato, así que E-1 se aplicó solo en el modo tabla (desde 640 px). Si se quiere la tabla también en el celular, hay que quitar las tarjetas, y a 375 px vuelve a verse solo columna y media. Detalle en el §6 del informe de break-ui.

### 2.4 Requisitos

| Requisito | Dónde | Prueba | Resultado |
|---|---|---|---|
| RF-13 Ver el formato esperado antes de cargar | Diálogo + ejemplo | P12-U (a) a (g) · M1 | ✅ |
| Plan de pruebas: cada campo con posición, tipo, largo, decimales, obligatorio y ejemplo | `FORMATO_CSV` | P12-U (b) «cada columna tiene los 8 datos de F-2» · P12-U (d) | ✅ |
| D5 / D27 A-2 Formato y llave del CSV | Contrato = lector | P12-U (a) a (c) · revisión del §2 del encargo (adenda 1) | ✅ |
| RNF-02 Ningún factor pasa por `Number` ni `parseFloat` | El contrato describe con texto y expresiones regulares; el ejemplo se arma como texto | P12-U (a) (el ejemplo se lee con `leerCsv`, que ya lo cumple desde la HU-11) | ✅ |
| Accesibilidad | `<dialog>` modal, foco, `<caption>`, `<th scope>`, marco con foco y nombre | P12-U (f) · break-ui con teclado · M1.2 a M1.4 | ✅ |

## 3. Calidad

| Control | Comando | Resultado |
|---|---|---|
| Pruebas de la app (5-dic, después de M1) | `npm test` | ✅ **392/392** en 28 archivos (332 previas + **60 de P12-U**) |
| P12-U | `src/lib/formatoCsv.test.ts` (48) y `src/calificaciones/formato.test.tsx` (12) | ✅ **60**: (a) ejemplo sin errores · (b) una por cada una de las 36 columnas más Z-2, Z-3, rangos y los 8 datos · (c) encabezado, Z-1 y Z-4 · (d) 36 filas, nombres D6 y reglas · (e) lectura fallida · (f) diálogo, Esc y foco · (g) archivo descargado · textos de la página desde el contrato |
| Lint · tipos · build (5-dic) | `npm run lint` · `npm run typecheck` · `npm run build` | ✅ salida 0 en los tres |
| Base | `npm run db:test` | ✅ **182/182**, sin cambios (F-7) |
| Pruebas de API | `npm run test:api` | ✅ **57 pasan y 2 omitidas** (las de medición, como siempre), sin cambios (F-7) |
| Pruebas anteriores | — | **Ninguna prueba anterior cambió.** `formato.test.tsx` quedó con sus 12 pruebas de `e05b466`: la prueba de CSS que se agregó durante E-1 se quitó, porque Vitest devuelve vacío para `.css?raw` (E-2) |
| gitleaks | `gitleaks dir` sobre cada archivo nuevo o cambiado | ✅ «no leaks found» antes de cada commit, también el de esta auditoría y las 5 capturas de M1 |
| break-ui | `/_dev/peores-casos?pantalla=carga`, escritorio, 700×560, 375 y 320 px, teclado | ✅ [HU-12_break_ui.md](HU-12_break_ui.md) · sin errores en consola |
| Advisors | — | No se consultaron de nuevo: la HU no toca la base (F-7) |

### 3a. Lo que queda en la nube

SQL de solo lectura por MCP, 5-dic, después de M1 y de que María cerró la sesión:

| Consulta | Resultado |
|---|---|
| `count(*)` de `auth.sessions` | **0** (antes de cerrar la sesión de María era 1) |
| `count(*)` de `public.calificaciones` | **10** (igual que antes de M1) |
| Calificaciones con descripción `EJEMPLO%` | **0**: el ejemplo no se grabó |

## 4. M1 (manual, 5-dic)

El usuario inició la sesión de María en el panel del navegador (911×949) y eligió el archivo en el selector de Windows. Yo solo navegué y capturé; no escribí ni vi contraseñas ni códigos. No se pulsó Grabar.

| # | Paso | Resultado | Captura |
|---|---|---|---|
| M1.1 | María entra a «Carga x Factor» | Botones «Ver formato», «Descargar ejemplo» y «Elegir archivo»; párrafo y encabezado del contrato | `evidencias/HU-12_M1_1_carga_maria.jpg` |
| M1.2 | Abre «Ver formato» con un clic | Diálogo abierto, foco en Cerrar, 36 filas, 30 nombres oficiales de `columnas_sii`, sin aviso de error | `evidencias/HU-12_M1_2_ver_formato_abierto.jpg` |
| M1.3 | Recorre la tabla con el teclado (Tab al marco, PageDown y →) | El marco (741 px de alto) se desplazó 1899 px hacia abajo y 165 a la derecha; los títulos quedaron a 1 px del borde de arriba y «Campo» a 1 px del izquierdo; el diálogo no se desplazó | `evidencias/HU-12_M1_3_tabla_desplazada_encabezados_fijos.jpg` |
| M1.4 | Cierra con Esc | El diálogo se cerró y el foco volvió al botón «Ver formato» | `evidencias/HU-12_M1_4_esc_foco_ver_formato.jpg` |
| M1.5 | Descarga el ejemplo y lo elige en la misma pantalla | `ejemplo_carga_factores.csv` (337 bytes, empieza con `EF BB BF`, 2 líneas de 36 campos). Vista previa: «1 fila · 0 con errores», estado «Lista», «Listo para grabar: no se encontraron errores.» No se grabó | `evidencias/HU-12_M1_5_ejemplo_vista_previa_0_errores.jpg` |
| M1.6 | María cierra la sesión | Vuelve a la pantalla de inicio de sesión; la nube queda como en §3a | — |

Nota de la herramienta: la primera vez envié la tecla con el nombre `Page_Down`, que el panel no reconoce, y la tabla no bajó. Con `PageDown` bajó. No es un defecto de la app.

## 5. Fuera de alcance (no es deuda)

Según D30: el formato de montos y su carga (HU-13), exportar (HU-15) y la carga de oficiales por CSV (no está en el backlog).
