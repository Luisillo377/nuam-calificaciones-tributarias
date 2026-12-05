# break-ui · HU-12 Ver formato

| Campo | Valor |
|---|---|
| Historia | HU-12 · **NUAM-32** (subtarea NUAM-62) |
| Decisiones | D30 y su adenda 1 (Z-1 a Z-5, opción (a)) |
| Pantalla | `/calificaciones/carga` («Carga x Factor»): botones «Ver formato» y «Descargar ejemplo», y el diálogo «Formato del archivo» |
| Ruta de prueba | `/_dev/peores-casos?data=demo\|worst\|one\|admin\|empty\|error&pantalla=carga` (solo en desarrollo; no se incluye en producción) |
| Anchos | escritorio (911 px), **375 px** y **320 px** |
| Fecha | 5-dic-2026 |
| Resultado | **2 defectos corregidos** en este paso (§2) y 5 durante la construcción (§3). Sin desplazamiento horizontal de la página en ningún ancho. Sin errores en consola. Sin deuda técnica. |

## 1. Datos del peor caso

Los datos entran por el mismo fixture que usa la página (`app/src/dev/cargaFixtures.ts`, función `nombresFactores` de `FuenteCarga`). No se tocó el HTML ni el CSS para provocar fallas.

| Campo | Valor del peor caso | Por qué |
|---|---|---|
| Nombre oficial de cada factor | 85 caracteres para los 30 factores («Rentas afectas · no sujetos a restitución desde 01.01.2020 · con derecho a devolución») | Es el largo del nombre más largo que hay hoy en `columnas_sii` (F20 a F23, leído con SQL de solo lectura) |
| Lectura de `columnas_sii` | `data=error`: la lectura lanza | El diálogo tiene que seguir sirviendo sin nombres (F-3) |
| Ejemplo más largo | DESCRIPCION: «EJEMPLO, reemplazar por la descripción real» (Z-5) | El texto más largo de la columna «Ejemplo» |
| Factor de ejemplo | `0,52277431` (10 caracteres, el largo máximo de un factor) | Un número no se puede cortar |
| Etiqueta más larga en tarjetas | «Orden en el ejemplo» (Z-1) | Es la que fija el ancho de la columna de etiquetas |
| Regla más larga | NEMO (161 caracteres) | El texto más largo de la tabla |

## 2. Lo que se rompió y cómo se corrigió

| # | Severidad | Dónde | Qué pasaba | Corrección |
|---|---|---|---|---|
| 1 | Feo | Columna «Ejemplo» en tarjetas (375 y 320 px) | El ejemplo se cortaba dentro de la palabra: «0,5227743 / 1», «reemplaza / r», «descripci / ón» (captura 3a). Había dos causas: la regla de escritorio `.formato-tabla td.formato-ejemplo` (`max-width: 14rem`) tiene más especificidad que `.formato-tabla td` de las tarjetas y dejaba la celda en 224 px, y el código del ejemplo usaba `overflow-wrap: anywhere` | `index.css`, bloque `@media (max-width: 40rem)`: `.formato-tabla td.formato-ejemplo { min-width: 0; max-width: none; }` y se quita `overflow-wrap: anywhere`. Queda `break-word` de escritorio, que solo corta si una palabra no cabe. Medido a 320 px: la columna del valor pasa de 76 a 120 px; todos los ejemplos caben en una línea, salvo DESCRIPCION, que se ajusta por palabras (capturas 3b y 6) |
| 2 | Feo | Diálogo a 320 px | El diálogo medía 282 px de 320 y no los 304 que pide la regla de tarjetas. El `max-width` del navegador para `<dialog>` (`100% − 2em − 6px`) ganaba al `width` | `index.css`, mismo bloque: `max-width: calc(100vw - 1rem)` junto al `width`. Medido: 304 px, 8 px por lado |

Las dos son de CSS y no tienen prueba unitaria: Vitest no lee el contenido de un `.css` con `?raw` (devuelve una cadena vacía), y para lograrlo habría que cambiar la configuración de Vitest, lo que no corresponde a esta HU. Lo que las respalda son las medidas del navegador (arriba) y las capturas de antes y después (3a y 3b).

## 3. Defectos corregidos durante la construcción

Se encontraron al construir T1b con la misma ruta de peores casos y se corrigieron antes de este informe.

| # | Qué pasaba | Corrección |
|---|---|---|
| 3 | A 375 px la tabla dentro de su marco mostraba columna y media; la regla quedaba fuera de la vista y cada fila era muy alta | Bajo 40rem la misma tabla se apila en tarjetas con CSS (una por columna del archivo, con su etiqueta en cada dato). Los roles ARIA explícitos (`table`, `rowgroup`, `row`, `columnheader`, `rowheader`, `cell`) mantienen la semántica de tabla cuando cambia el `display` |
| 4 | En tarjetas, el `caption` quedaba angosto y el nombre del campo aparecía después del orden | `caption { display: block }` y `order: -1` en el campo, que encabeza la tarjeta (solo en la vista; en el DOM sigue en su lugar) |
| 5 | En escritorio, la columna «Ejemplo» era tan angosta que los valores se cortaban | `td.formato-ejemplo` con `min-width: 10rem` y «Obligatorio» con `white-space: nowrap` |
| 6 | Al cerrar con Esc el foco quedaba en `body` y no en «Ver formato»: el `focus()` corría mientras el modal aún dejaba la página inerte | Ref `devolverFoco` y un `useEffect` que enfoca el botón después de que el diálogo se desmonta. Probado con teclado real a 375 y 320 px: Enter abre con el foco en Cerrar, y Esc cierra con el foco en «Ver formato». Se prueba también en P12-U (f) |
| 7 | La tarjeta «Archivo» no tenía relleno: el texto tocaba el borde. Es un defecto de la HU-11, visible desde que se agregaron los botones | `.carga-elegir { padding: 1.25rem }` |

También cambió un texto como efecto de Z-2: el mensaje de la secuencia ahora dice «…mayor que 0, hasta 9 dígitos». Sale de `MENSAJE_CAMPO` en `formatoCsv.ts`, como los demás.

## 4. Capturas

| # | Ancho | Qué muestra | Archivo |
|---|---|---|---|
| 1 | 375 | Tarjeta «Archivo» con el párrafo del contrato y los botones «Ver formato», «Descargar ejemplo» y «Elegir archivo» | [HU-12_BU_1_carga_botones_375.jpg](evidencias/HU-12_BU_1_carga_botones_375.jpg) |
| 2 | 375 | Diálogo en tarjetas, desde el principio: título y Cerrar fijos arriba, EJERCICIO y MERCADO | [HU-12_BU_2_dialogo_tarjetas_375.jpg](evidencias/HU-12_BU_2_dialogo_tarjetas_375.jpg) |
| 3a | 375 | **Antes** de la corrección 1: el ejemplo se corta dentro de la palabra | [HU-12_BU_3a_antes_ejemplo_cortado_375.jpg](evidencias/HU-12_BU_3a_antes_ejemplo_cortado_375.jpg) |
| 3b | 375 | **Después**: DESCRIPCION se ajusta por palabras, `0,52277431` en una línea y el nombre de 85 caracteres bajo F8 | [HU-12_BU_3b_dialogo_nombres_largos_375.jpg](evidencias/HU-12_BU_3b_dialogo_nombres_largos_375.jpg) |
| 4 | 375 | Lectura de `columnas_sii` fallida: aviso «No se pudieron leer los nombres oficiales…» y factores solo con su columna | [HU-12_BU_4_dialogo_sin_nombres_375.jpg](evidencias/HU-12_BU_4_dialogo_sin_nombres_375.jpg) |
| 5 | 320 | Tarjeta «Archivo»: los tres botones caben, de 44 px de alto | [HU-12_BU_5_carga_botones_320.jpg](evidencias/HU-12_BU_5_carga_botones_320.jpg) |
| 6 | 320 | Diálogo a 304 px (corrección 2), DESCRIPCION y F8 con nombre largo | [HU-12_BU_6_dialogo_320.jpg](evidencias/HU-12_BU_6_dialogo_320.jpg) |
| 7 | escritorio | Tabla con las 8 columnas; Campo con el nombre oficial debajo | [HU-12_BU_7_dialogo_escritorio.jpg](evidencias/HU-12_BU_7_dialogo_escritorio.jpg) |
| 8 | escritorio | La tabla desplazada a la derecha dentro de su marco: Campo queda fijo a la izquierda y se lee la regla completa | [HU-12_BU_8_dialogo_escritorio_desplazado.jpg](evidencias/HU-12_BU_8_dialogo_escritorio_desplazado.jpg) |

Ninguna captura muestra contraseñas, códigos ni datos reales: todo sale de los fixtures de desarrollo. La barra de la ruta de prueba se ocultó para tomar las capturas, porque en el celular tapa los botones. Es parte de la herramienta de prueba, no de la aplicación.

## 5. Lo que resistió

- **Sin desplazamiento horizontal de la página:** `scrollWidth` igual al ancho de la ventana a 375 y 320 px, con el diálogo cerrado y abierto. Dentro del diálogo, `scrollWidth` es igual a `clientWidth` (302 px a 320).
- **Nombres oficiales de 85 caracteres** en los 30 factores: se ajustan bajo el campo, sin empujar nada.
- **Lectura fallida o vacía:** aviso con `role="status"` y los factores muestran solo «F8»… «F37» (captura 4). Mientras carga, no aparece el aviso y los nombres llegan después sin mover el foco.
- **Teclado:** el foco inicial va en Cerrar, `showModal()` atrapa el foco y Esc cierra y devuelve el foco a «Ver formato» (probado a 375 y 320 px).
- **Escritorio:** el marco de la tabla tiene foco (`tabIndex=0`) y nombre («Columnas del archivo de factores»), y se desplaza solo, con Campo fijo (captura 8). Es lo que pide F-6.
- **Números:** ningún ejemplo numérico ni fecha se corta en ningún ancho, después de la corrección 1.

## 6. Decisión para el TL (no la tomo yo)

- **Encabezados de la tabla en escritorio:** al bajar por las 36 filas, la fila de encabezados sale de la vista; Campo lleva el nombre en cada fila, pero «Largo» y «Decimales» se leen sin su título. Fijarla (`sticky`) no funciona dentro del marco con `overflow-x: auto`, porque ese marco no se desplaza en vertical. Propuesta: dejarlo así; la tabla es corta por columna y en celulares cada dato ya lleva su etiqueta. La alternativa es que el marco tenga alto propio con desplazamiento vertical, lo que pone dos barras de desplazamiento dentro de un modal.

## 7. Verificación

| Comando | Resultado |
|---|---|
| `npm test` | 28 archivos, **392** pruebas en verde (332 anteriores sin cambios + 60 de P12-U) |
| `npm run lint` | 0 avisos |
| `npm run typecheck` | ✅ |
| `npm run build` | ✅ |

No se tocó la base de datos ni la nube en este paso.
