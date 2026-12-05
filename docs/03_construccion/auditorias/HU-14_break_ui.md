# break-ui · HU-14 Publicar, corregir y retirar calificaciones oficiales

| Campo | Valor |
|---|---|
| Historia | HU-14 · **NUAM-34** |
| Decisiones | D29 y sus adendas 1 a 4 (W-1 a W-3 en la adenda 4) |
| Pantallas | `/calificaciones` como administrador (grilla con Corregir, Retirar y «Publicar calificación») · `/calificaciones/oficial/nueva` (publicar) · `/calificaciones/:id/corregir` (corregir) |
| Ruta de prueba | `/_dev/peores-casos?data=demo\|worst\|one\|admin\|empty\|error&pantalla=oficial\|publicar` (solo en desarrollo; no se incluye en producción) |
| Anchos | escritorio, **375 px** y **320 px** |
| Fecha | 4-dic-2026 |
| Resultado | **3 textos corregidos** (todos por el mismo motivo, §2) y 4 defectos corregidos durante la construcción (§3). Sin desplazamiento horizontal en ningún ancho. Sin errores en consola. Sin deuda técnica. |

## 1. Datos del peor caso

Los datos entran por los mismos fixtures que usa la página (`app/src/dev/calificacionesFixtures.ts`, `mantencionFixtures.ts` e `ingresoFixtures.ts`, con `soloOficiales` para la grilla del administrador). No se tocó el HTML ni el CSS para provocar fallas.

| Campo | Valor del peor caso | Por qué |
|---|---|---|
| Instrumento | `CFIMBIDEUDALATAMCLP2` (20 caracteres, el máximo) | La llave más larga que acepta la base |
| Secuencia | `2147483647` | El máximo de `integer` |
| Nombre del usuario | «Bartholomew Fitzgerald-Montgomery Ugarte» | Nombre largo real en la cabecera |
| Descripción | «Dividendo definitivo con cargo a utilidades del ejercicio 2025, pagado en dos cuotas» | Texto largo y plausible |
| Factores | F8 = 0,7 y F9 = 0,4 (suma 1,1) | Suma de 8 a 16 sobre 1 |
| Retirar | Respuesta `OFICIAL_CON_AJUSTES` | Una corredora ya la ajustó |
| Corregir | Respuesta de versión desactualizada | Otra persona la cambió antes |
| Publicar por factores | `vinculadas = 27` | Muchas corredoras ya la tenían (texto plural) |
| Publicar en `one` | `vinculadas = 1` | Texto singular (W-2) |
| Grilla | `empty` (0 filas) y `error` (sin conexión) | Estados vacío y de error |

## 2. Lo que se rompió y cómo se corrigió

| # | Severidad | Dónde | Qué pasaba | Corrección |
|---|---|---|---|---|
| 1 | Feo | Nota junto al botón, pestaña Montos | Después de W-3 el botón decía «Publicar», pero la nota seguía diciendo «**Grabar** se habilita después de calcular…» | `IngresoCalificacionPage.tsx`: `publicando = oficial && !original` y `verbo`. La nota dice «Publicar se habilita…» y «Listo para publicar.» al publicar, y sigue igual en los demás modos |
| 2 | Feo | Nota junto al botón, pestaña Factores | Los motivos decían «…para **grabar**» (cabecera incompleta, factores con error, suma sobre 1, todos en cero) | `ingreso.ts`: `motivoNoGrabarFactores` recibe `verbo` (por defecto `'grabar'`, así las llamadas y pruebas de HU-07 no cambian). Al publicar: «Completa la cabecera para publicar.», «Listo para publicar los factores.» |
| 3 | Feo | Recuadro de la suma y aviso de la pestaña Factores | «Supera 1: corrige los factores para poder **grabar**.» y «Al grabar por factores… solo se graban los factores.» | Las dos frases usan `verbo`: «…para poder publicar.» y «Al publicar por factores… solo se publican los factores.» |

Las tres fallas tienen la misma causa: W-3 cambió el texto del botón, pero no el de los textos que lo nombran. En Corregir (`oficial` con `original`) todos los textos siguen diciendo «Grabar», como pide W-3 (captura 3).

**Prueba que lo fija:** `app/src/calificaciones/publicacion.test.tsx`, caso «break-ui de W-3: la nota junto al botón usa el mismo verbo que el botón». Revisa las tres frases en el código y los textos exactos de `motivoNoGrabarFactores` con `'publicar'` y sin verbo. Con esa prueba, `npm test` pasa de 331 a **332**.

Otros textos que nombran «grabar» en el formulario y **no** aparecen al publicar: el aviso del analista sobre la oficial (se oculta con `oficial`), «Instrumento no inscrito: se agrega al catálogo al grabar» (al publicar se usa `ayudaInstrumentoOficial`) y «Se asigna al grabar» (al publicar la secuencia se escribe, `autoSecuencia = false`).

## 3. Defectos corregidos durante la construcción

Estos se encontraron al construir T1b con la misma ruta de peores casos. Se corrigieron antes del commit `8e751a0`, y sus pruebas están en P14-U.

| # | Qué pasaba | Corrección |
|---|---|---|
| 4 | Con 1 corredora vinculada el aviso decía «1 corredoras ya la tenían» | `textoPublicada(n)`: forma singular para 1 (W-2) y `es-CL` para N |
| 5 | La primera versión del control «solo oficiales» de `ModificarCalificacionPage` también bloqueaba al analista cuando modificaba sus propias filas | Se reescribió con `noEsOficial`, que solo actúa con `oficial`: en la ruta de Corregir, una fila que no es oficial o un `ajusteId` muestran `MENSAJE_SOLO_CORREGIR_OFICIAL`; Modificar del analista no cambia |
| 6 | Lint `react(purity)`: `new Date()` en el render | Se pasa `undefined` y `validarCabecera` usa su valor por defecto |
| 7 | El botón decía «Grabar» al publicar | W-3: `textoBotonGrabar(publicando, enCurso)` |

## 4. Capturas

| # | Ancho | Qué muestra | Archivo |
|---|---|---|---|
| 1 | 375 | Grilla del administrador, peor caso: Corregir, Retirar y «Publicar calificación», llave al límite | [HU-14_BU_1_grilla_admin_375.jpg](evidencias/HU-14_BU_1_grilla_admin_375.jpg) |
| 2 | 375 | Retirar una oficial que una corredora ajustó: «No se puede retirar: hay corredoras que la ajustaron.» | [HU-14_BU_2_retirar_con_ajustes_375.jpg](evidencias/HU-14_BU_2_retirar_con_ajustes_375.jpg) |
| 3 | 375 | Corregir con versión desactualizada: aviso con «Recargar la calificación»; el botón dice «Grabar» y la nota «Listo para grabar los factores.» | [HU-14_BU_3_corregir_desactualizada_375.jpg](evidencias/HU-14_BU_3_corregir_desactualizada_375.jpg) |
| 4 | 375 | Publicar con un instrumento que no está inscrito: «Solo se publican calificaciones de instrumentos inscritos.»; botón «Publicar» y nota «Publicar se habilita…» (corrección 1) | [HU-14_BU_4_publicar_no_inscrito_375.jpg](evidencias/HU-14_BU_4_publicar_no_inscrito_375.jpg) |
| 5 | 375 | Después de publicar: «Publicada. 27 corredoras ya la tenían y la conservan como su ajuste.» | [HU-14_BU_5_publicada_27_vinculadas_375.jpg](evidencias/HU-14_BU_5_publicada_27_vinculadas_375.jpg) |
| 6 | 375 | Grilla vacía: Corregir y Retirar deshabilitados; «Publicar calificación» sigue disponible | [HU-14_BU_6_grilla_admin_vacia_375.jpg](evidencias/HU-14_BU_6_grilla_admin_vacia_375.jpg) |
| 7 | 375 | Grilla sin conexión: mensaje y «Reintentar» | [HU-14_BU_7_grilla_admin_error_375.jpg](evidencias/HU-14_BU_7_grilla_admin_error_375.jpg) |
| 8 | 320 | Grilla con una fila seleccionada: «Seleccionada: CFIMBIDEUDALATAMCLP2 · 01-04-2025 · secuencia 2147483647.» Los tres botones caben | [HU-14_BU_8_grilla_admin_seleccion_320.jpg](evidencias/HU-14_BU_8_grilla_admin_seleccion_320.jpg) |
| 9 | 320 | Publicar por factores con suma 1,1: el recuadro y la nota dicen «publicar» (correcciones 2 y 3) | [HU-14_BU_9_publicar_suma_excede_320.jpg](evidencias/HU-14_BU_9_publicar_suma_excede_320.jpg) |

Ninguna captura muestra contraseñas, códigos ni datos reales: todo sale de los fixtures de desarrollo. La barra de la ruta de prueba se ocultó para tomar las capturas, porque en el celular tapa los botones. Es parte de la herramienta de prueba, no de la aplicación.

## 5. Lo que resistió

- **Sin desplazamiento horizontal:** `scrollWidth` igual al ancho de la ventana en la grilla y el formulario, a 375 y 320 px. La tabla se desplaza dentro de su propio contenedor (`overflow-x: auto`), como desde la HU-05.
- **Llave al límite** (`CFIMBIDEUDALATAMCLP2` · `2147483647`): cabe en la nota de selección y en las notas `sr-only` de Corregir y Retirar.
- **Errores:** `OFICIAL_CON_AJUSTES` (captura 2), la versión desactualizada (captura 3) y el instrumento que no está inscrito (captura 4) muestran su texto exacto en el lugar que corresponde. `SOLO_ADMIN`, `INSTRUMENTO_NO_INSCRITO` de la base y `DUPLICADA` se prueban en P14-U con `traducirError`.
- **Singular y plural** del aviso al publicar: 27 en la captura 5; 0, 1 y N en P14-U (W-2).
- **Botón por modo** (W-3): «Publicar»/«Publicando…» al publicar y «Grabar»/«Grabando…» al corregir.
- **Estados vacío y de error:** sin botones habilitados que no sirvan, y con salida («Publicar calificación» y «Reintentar»).

**Ya existían y no son de esta HU** (no se cambian aquí):
- En el diálogo, el nombre largo del instrumento se corta dentro de la palabra. Viene de la HU-08 y se aceptó allí.
- Retirar queda habilitado después del error. Volver a intentarlo repite el mismo mensaje, igual que Eliminar en la HU-08.
- La leyenda del origen muestra Manual, Ajuste y Archivo también al administrador. Es el `LeyendaOrigen` de la HU-09.

## 6. Verificación

| Comando | Resultado |
|---|---|
| `npm test` | 26 archivos, **332** pruebas en verde |
| `npm run lint` | 0 avisos |
| `npm run typecheck` | ✅ |
| `npm run build` | ✅ |

No se tocó la base de datos ni la nube en este paso.
