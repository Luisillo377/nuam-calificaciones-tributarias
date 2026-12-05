# Encargo · HU-12 Ver el formato del archivo de carga

| | |
|---|---|
| Jira | NUAM-32 (HU-12) · subtarea NUAM-62 (T1) |
| Requisitos | **RF-13** · **D5** · **D27 A-2** (formato del CSV de factores) · **D30** (diseño) |
| Rama | `main`, con commits locales; el `git push` lo hace el Tech Lead con el OK del usuario |
| Auditoría | `docs/03_construccion/auditorias/HU-12_ver_formato.md` |

## 1. Reglas de trabajo

- **Responde y reporta siempre en español.**
- **Una HU a la vez.** No toques la HU-13 (montos) ni la HU-15 (exportar).
- **Cero deuda técnica.** Si encuentras un defecto, lo corriges o lo reportas antes de cerrar.
- **No hay migración.** Si crees que hace falta tocar la base, detente y repórtalo como Z.
- No toques mis archivos (`docs/02_decisiones.md`, `docs/03_construccion/tablero/`, `docs/03_construccion/encargos/`), el informe EV2 ni los PDF de `docs/02_diseno/`.
- Agrega los archivos uno por uno, nunca con `git add -A`. Corre gitleaks antes de commitear evidencias.
- No hagas `git push`.
- En la prueba manual, el usuario inicia la sesión. Tú solo navegas y capturas, y no pides ni ves contraseñas ni códigos.

## 2. Revisión antes de programar (repórtala primero)

Lee `lib/csv.ts`, `calificaciones/carga.ts` y `paginas/CargaFactoresPage.tsx`, y arma la tabla de F-3 **con lo que hace el código**: posición, tipo, largo, decimales, si es obligatoria, ejemplo y regla de cada columna, más las reglas del archivo.

- Compárala con D27 A-2.
- Si algo no coincide (por ejemplo, el largo de SEC_EVE, el rango de EJERCICIO o el mercado), **repórtalo como Z con tu propuesta y no elijas tú**.
- Si todo coincide, dilo y sigue.

## 3. Qué construir (D30)

| T | Qué |
|---|---|
| T1a | `lib/formatoCsv.ts`: el contrato de las 36 columnas y las reglas del archivo (F-2, F-3). `leerCsv`, `COLUMNAS_CSV`, `ENCABEZADO_EJEMPLO`, los límites y el párrafo de `CargaFactoresPage` se derivan de él. Elimina las listas repetidas. |
| T1b | Diálogo «Formato del archivo» con el botón «Ver formato» en «Carga x Factor» (F-3, F-6). Los nombres de los factores se leen de `columnas_sii`, con la misma lectura que ya usa la HU-07. Si la lectura falla, se muestra `F8`. |
| T1c | Botón «Descargar ejemplo» (F-4): un `.csv` generado en el navegador, en UTF-8 con BOM y con separador `;`. |

Antes de escribir la interfaz, carga las skills `emil-design-eng` y `apple-design`, y aplica `mobile-native`. Al terminar, corre `break-ui` sobre el diálogo.

## 4. Pruebas

| ID | Tipo | Qué demuestra | Dónde |
|---|---|---|---|
| P12-U | Unitarias | Lo que pide F-5: <br>(a) el ejemplo pasa `leerCsv` sin errores; <br>(b) por cada columna, un valor que rompe su regla da error en esa misma columna; <br>(c) el encabezado del diálogo es el que exige `leerCsv`. <br>Además, de la interfaz: <br>(d) el diálogo muestra las 36 filas, con los 7 datos de F-3 en cada una; <br>(e) si `columnas_sii` falla, muestra `F8` sin romperse; <br>(f) Esc cierra y el foco vuelve al botón; <br>(g) el archivo descargado es igual al ejemplo de (a). | `app/src/lib/formatoCsv.test.ts` y una prueba de la página |
| Previas | Todas | `npm test`, `db:test` (182/182) y `test:api` (57 + 2 omitidas) siguen en verde, y lint, tipos y build pasan. Si cambia una prueba previa, muestra en la auditoría el antes, el después y por qué no queda más débil. | — |
| break-ui | Manual | El diálogo a 375 y 320 px sin desplazamiento de la página, con nombres de factor largos, con la lectura fallida y con teclado. | `HU-12_break_ui.md` y capturas |
| M1 | Manual (usuario) | **Antes de empezar, avísame y espera mi OK.** <br>1. María (el usuario inicia la sesión) abre «Carga x Factor», luego «Ver formato», recorre la tabla y cierra con Esc. <br>2. Descarga el ejemplo y lo elige en la misma pantalla. La vista previa muestra 0 errores. <br>3. **No graba.** La nube queda con 10 calificaciones y 0 sesiones. <br>Toma capturas de cada paso. | evidencia |

## 5. Cierre

Escribe la auditoría `HU-12_ver_formato.md` con:
- la trazabilidad de F-1 a F-7;
- la tabla de §2;
- las pruebas con sus números;
- el informe de break-ui y las capturas de M1;
- el estado de la nube, revisado con SQL de solo lectura.

Haz un commit local por paso, con `NUAM-32`.
