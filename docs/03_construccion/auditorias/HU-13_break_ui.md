# HU-13 · Pantalla «Carga x Monto» y break-ui (NUAM-33, NUAM-63, NUAM-64)

Adenda 13 de D31, punto 4: lector de montos, vista previa con los factores y «Carga x Monto». Las firmas de las funciones de la base no cambian y no se tocó la base. Se cargaron las skills `emil-design-eng` y `apple-design`, y se aplicó `mobile-native`. El diseño sigue el marco 23 del Figma («Carga x monto · factores calculados»): cada monto va junto a su factor, los factores calculados van marcados y la fila con error muestra «—». La página sigue el patrón de la HU-11.

## 1. Qué se construyó

| Pieza | Archivo | D31 |
|---|---|---|
| Dos formatos con la misma cabecera. Las 6 columnas de la llave se definen una vez; cada formato agrega sus 30 columnas de valor. Lo de factores (`FORMATO_CSV`, `PARRAFO_ARCHIVO`…) no cambia. | `app/src/lib/formatoCsv.ts` | C-2, C-3 |
| Ejemplo de montos: los del HDU (P1 de la HU-06) y la DESCRIPCION de Z-5 de D30. | `formatoCsv.ts` | C-3 |
| Lector con un núcleo común y dos entradas: `leerCsv` (factores, misma firma) y `leerCsvMontos`. Un archivo de la otra carga da un solo error de archivo que dice qué carga usar. | `app/src/lib/csv.ts` | C-2, C-5 |
| Capa del navegador para montos: formato de cada celda (`MONTO_INVALIDO` o `MONTO_NEGATIVO` en su columna), M8 a M19 en cero (`MONTOS_EN_CERO` en `M8-M19`) y llaves repetidas. Sin `Number` ni `parseFloat`: la coma pasa a punto como texto. Las celdas vacías no viajan; un 0 escrito sí (Z-6). | `csv.ts` | C-5, Z-6 |
| `previsualizarMontos` y `grabarCargaMontos`, más los textos de `MERCADO_SIN_CALCULO`, `MONTO_INVALIDO`, `MONTO_NEGATIVO`, `MONTOS_EN_CERO` y `FACTOR_FUERA_DE_RANGO`. Nunca se envían factores. | `app/src/calificaciones/carga.ts`, `fuenteCarga.ts` | C-5, C-6 |
| Una sola página con el tipo `factores` o `montos`. `CargaFactoresPage.tsx` pasa a `CargaArchivoPage.tsx` con `git mv`. | `app/src/paginas/CargaArchivoPage.tsx` | C-8 |
| Ruta `/calificaciones/carga-montos` con `SoloRoles ['analista']`, y el botón «Carga x Monto» junto a «Carga x Factor» en la grilla. | `App.tsx`, `CalificacionesPage.tsx` | C-1, C-8 |
| «Ver formato» y «Descargar ejemplo» de montos: el mismo diálogo, con el formato como parámetro. | `DialogoFormato.tsx` | C-1, C-3 |
| La lógica de «Ver formato» como funciones puras: lectura de nombres, abrir el modal, Esc y devolución del foco. | `app/src/calificaciones/cargaPantalla.ts` | Z-4 (a) |
| Columnas calculadas (fondo teñido y borde izquierdo azul) y leyenda. | `app/src/index.css` | C-5 |
| Ruta de desarrollo `?pantalla=carga-montos`, con una base falsa que calcula con BigInt. | `app/src/dev/cargaFixtures.ts`, `PeoresCasos.tsx` | break-ui |

**Cómo se muestran los 30 factores (C-5, decisión del programador).** Van en columnas intercaladas `M8 · F8 factor … M37 · F37 factor`, como en el Figma.

- El encabezado del factor lleva el nombre oficial de `columnas_sii` en 2 líneas como máximo; el texto completo queda en el `title`.
- El valor usa el formato de 8 decimales con coma de `lib/formato.ts`.
- Los montos sin error se muestran con puntos de miles (`formatearMonto`, desde el texto). Una celda con error se muestra tal como viene en el archivo.
- Se descartaron dos alternativas:
  - una fila expandible rompe la virtualización de alto fijo (40 px) que sostiene las 10.000 filas;
  - un panel aparte separa el factor de su monto, que es justo lo que el analista compara.

## 2. «Carga x Factor» sigue igual (P13-U g)

- **HTML idéntico.** Se renderizó la página de `HEAD` (`CargaFactoresPage.tsx`) y la nueva con `tipo="factores"`, con la misma fuente. Se quitaron los separadores `<!-- -->` de React y los ids de `useId`. Las dos dan **el mismo HTML** (prueba temporal, borrada después).
- **Mismo comportamiento.** Las ramas de factores llaman a las mismas funciones que antes: `leerArchivo`, `fuente.validar` y `fuente.grabar`.
- **Pruebas.** Las de la HU-11 y la HU-12 siguen en verde. Las únicas que cambian son las de Z-4 (a), en la tabla de abajo.

### Z-4 (a): antes, después y por qué no quedan más débiles (`formato.test.tsx`)

| Prueba | Antes (leía el código fuente) | Después | Por qué no es más débil |
|---|---|---|---|
| P12-U (e) la lectura lanza | 2 regex sobre `.catch(() => setEstadoNombres('error'))` | `leerNombres` se ejecuta con una lectura que lanza, con una que devuelve `{}` y con una que trae nombres | Prueba el resultado en los 3 casos, no la forma del texto; antes no cubría el caso de `{}` como resultado |
| P12-U (f) showModal y foco inicial | regex sobre el diálogo | `abrirModal` con un `<dialog>` y un botón falsos: llama a `showModal` y luego a `focus`, y no reabre uno abierto. El botón Cerrar aparece en el HTML renderizado | Comprueba el orden y la condición, no solo que el texto esté |
| P12-U (f) Esc | regex sobre `onCancel` y `cerrarFormato` | `alCancelar` con un evento falso: llama a `preventDefault` y a `alCerrar` | Mismo motivo |
| P12-U (f) el foco vuelve | regex sobre el `useEffect` de la página | `crearRetornoFoco`: no enfoca al montar ni mientras el diálogo está abierto, y enfoca **una sola vez** ya cerrado | Antes no se comprobaba que fuera una sola vez |
| P12-U (f) «Ver formato» | regex `ref={botonFormato} … onClick={abrirFormato}` | Página renderizada de **los dos tipos**: botón con `aria-haspopup="dialog"` | Cubre también montos |
| P12-U (f) marco con foco | regex sobre el JSX del diálogo | HTML renderizado: `tabindex="0"`, `role="region"` y `aria-labelledby` apuntando al `caption` real | Comprueba que la referencia exista |
| P12-U textos del contrato | busca `PARRAFO_ARCHIVO`, `ENCABEZADO_EJEMPLO`, `blobEjemplo(), NOMBRE_EJEMPLO` en el fuente | Página renderizada de factores: muestra el párrafo y el encabezado, sin límites a mano fuera del párrafo. El ejemplo descargado es byte a byte el de la HU-12, con su nombre. La página de montos muestra los suyos y no los de factores | Prueba lo que ve el usuario y el archivo que descarga |

Queda una sola lectura de código fuente: Q7 y P13-U (e) revisan que `csv.ts` no use `Number(` ni `parseFloat`. Es una regla sobre el código, no sobre el comportamiento, y es la misma prueba de la HU-11. Mientras se escribía, atrapó la palabra `parseFloat` en un comentario, que se reescribió.

## 3. Pruebas

| Grupo | Resultado |
|---|---|
| `npm test` | **451 pasando**, 29 archivos: 53 nuevas en `csvMontos.test.ts`; `formato.test.tsx` pasa de 12 a 18 pruebas |
| P13-U (a) a (g) | (a) el ejemplo pasa sin errores, con los montos del HDU exactos; (b) las 36 columnas, con valores que rompen su regla y el límite que pasa; (c) el diálogo de montos arma el encabezado del lector; (d) factores en montos y al revés; (e) sin `Number`/`parseFloat` y montos de 19 caracteres exactos; (f) unión de capas sin pares repetidos, RPC con fuente falsa, factores por fila y grabado sin factores; (g) §2 |
| lint, tipos y build | OK |
| `db:test` | **197 de 197 OK**, todo revertido (la base no cambió) |

## 4. break-ui (`/_dev/peores-casos?pantalla=carga-montos`)

**Campos y límites.**

| Campo | Límite |
|---|---|
| NEMO | 20, A–Z y 0–9 |
| SEC_EVE | 9 dígitos |
| DESCRIPCION | 200 caracteres (no unidades UTF-16) |
| Montos | 10 enteros y 8 decimales (19 caracteres) |
| Filas | 10.000 |
| Archivo | 10 MB |
| Nombre oficial de columna | sin límite en `columnas_sii` (el peor caso del fixture tiene 85 caracteres) |

**Datos de peor caso** (inyectados por el mismo `<input type=file>`, sin tocar el componente):

- el ejemplo del HDU;
- un NEMO de 20 caracteres que no existe, con SEC_EVE de 9 dígitos;
- una fila que la base falsa marca `MERCADO_SIN_CALCULO`;
- los 30 montos al máximo, de 19 caracteres;
- una descripción de exactamente 200 caracteres con un emoji;
- una fila con un solo peso en M19 (`0,00000001`);
- un nombre de archivo de 77 caracteres;
- 10.000 filas con 30 montos de 19 caracteres y un negativo en la fila 5002;
- un archivo de factores elegido en «Carga x Monto»;
- los casos Demo, Error y escritorio claro/oscuro, a 375 y 320 px.

### Qué se rompió y cómo quedó

| # | Severidad | Dónde | Qué pasaba | Arreglo |
|---|---|---|---|---|
| 1 | Feo | Columnas calculadas, modo oscuro | El tinte `--info-fondo` casi no se distinguía del fondo de la tabla | Borde izquierdo de 2 px con `--info`, la señal de «calculado» del Figma (`index.css`, `.carga-col-calculada`) |
| 2 | Feo | Leyenda a 375 px | La muestra cuadrada, centrada contra 3 líneas, parecía una casilla de verificación | Barra con el mismo borde que la columna, alineada arriba (`.carga-leyenda-muestra`) |
| 3 | Frágil | Montos | Se mostraban crudos («9999999999,99999999»); el Figma los muestra con puntos de miles | `formatearMonto` desde el texto en las celdas sin error; con error, el texto del archivo |

### Lo que aguantó

- **10.000 filas.** Se leen en **317 ms** en el navegador (meta D7: < 3 s), con 25 filas en el DOM.
  - «Ir al primer error» lleva a la fila 5002, columna M8, con foco y al centro, a 320 px.
- **Descripción de 201 caracteres.** Se marca en DESCRIPCION, contando caracteres y no unidades UTF-16. La de 200 con emoji pasa.
- **Valores al límite.** El NEMO de 20 caracteres se trunca solo visualmente en su celda. Los montos de 19 caracteres se ven completos («9.999.999.999,99999999»): los números no se truncan.
- **Factores calculados.** La fila con error muestra «—». La de un solo peso en M19 da F8 = 0,00000000 sin romperse.
- **Nombres oficiales de 85 caracteres.** En el encabezado quedan en 2 líneas, con el texto completo en el `title`.
- **Archivo equivocado.** Un archivo de factores en «Carga x Monto» da un solo aviso: «El archivo trae factores (columnas F8 a F37), no montos. Para cargar factores ya calculados, usa «Carga x Factor».»
- **«Ver formato».** A 320 px el diálogo apila las 36 columnas en tarjetas (lo de la HU-12). Esc cierra y el foco vuelve a «Ver formato».
- **Demo.** Elegir, calcular, Grabar y «Carga grabada · 1 nueva · 1 actualizada», de vuelta en la grilla.
- **Consola.** Sin errores.

### Qué queda para el teléfono real

- El tap y el desplazamiento horizontal de la tabla en hardware: se probó con la emulación del panel, que no reproduce el tacto.
- Las capturas de M1 a M3 son de la prueba manual del usuario, que no se ha corrido.
