# Auditoría · HU-06 Ingresar por montos y calcular factores

| Campo | Valor |
|---|---|
| Historia | HU-06 · *Como analista tributario, quiero ingresar los montos de un dividendo y que el sistema calcule los factores, para no tener que calcularlos manualmente.* |
| Jira | **NUAM-26** (subtareas NUAM-50 T1 función SQL, NUAM-51 T2 formulario y NUAM-52 T3 secuencia > 10.000) |
| Épica / Sprint | E2 · Sprint 3 · 8 pts · Must · T11 + T13 |
| Requisitos | **RF-04** Ingresar calificación (instrumento no inscrito, secuencia > 10.000 sin repetirse) · **RF-05** Calcular factores por montos · **RNF-02** · **RNF-09** · escenarios 1 a 3 de la HU-06 · plan de pruebas §4, fila HU-06 |
| Encargo / decisiones | `docs/03_construccion/encargos/HU-06_ingreso_montos.md` · **D23** y su **adenda** (`FACTOR_FUERA_DE_RANGO` y `SOLO_ANALISTA`) · D6, D20 G-2, G-7 y G-10, D22 |
| Diseño de referencia | Prototipo EV2, pantallas 08 a 10 y 12 · `docs/02_diseno/prototipo/11_ingreso_factores_calculados.png` |
| Fecha | 23-nov-2026 |
| Estado | **Construida y aplicada en Supabase el 23-nov** (migración `20261123180000`, con el OK del usuario). Verificada en la base real (`db:test` **148/148**), contra la API real (`test:api` **34/34**) y en la app (`npm test` **214/214**). Advisors 23, sin nuevos. gitleaks sin hallazgos. **M1 a M3 en verde el 23-nov** con el inicio de sesión del usuario (§3b, 6 capturas). Tras la adenda de D23 (`2cf1217`) se corrigieron **Z-7** y **H-5** (`71065a5`) y **M4** quedó en verde entrando por el botón de la grilla (§3c, 2 capturas). **Lista para revisión del Tech Lead.** |
| Deuda técnica | **Ninguna.** |

## 1. Alcance

| Tarea | Estado | Dónde |
|---|---|---|
| T1 · `validar_montos` | ✅ aplicada | `supabase/migrations/20261123180000_ingreso_por_montos.sql`. `SECURITY INVOKER`, `search_path = public`. Claves 8 a 37 sin ceros a la izquierda; valores texto decimal (o número JSON, ver Z-4) ≥ 0, con hasta 10 dígitos enteros y 8 decimales. Responde `MONTO_INVALIDO:<columna>` o `MONTO_NEGATIVO` |
| T1 · `calcular_factores` | ✅ aplicada | Misma firma. Llama a `validar_montos`, mantiene `MONTO_NEGATIVO` y `MONTOS_EN_CERO`, y avisa `FACTOR_FUERA_DE_RANGO:<columna>` cuando un crédito daría un factor > 1 (adenda de D23) en vez del `23514` del `CHECK` |
| T1 · `ingresar_por_montos` | ✅ aplicada | Misma firma, `SECURITY INVOKER`. Solo el analista (`42501 SOLO_ANALISTA`, M-1); la corredora sale de `mi_corredor()` y se ignoran `corredor_id`, `creado_por` y `origen` de la cabecera. Cabecera validada campo por campo (`CABECERA_INCOMPLETA:<campo>`); mercado con cálculo (`MERCADO_SIN_CALCULO`); instrumento de otro mercado (`INSTRUMENTO_OTRO_MERCADO`); todo no inscrito, nuevo o ya registrado, recibe `nextval('seq_evento_no_inscrito')` (M-4); llave duplicada `CALIFICACION_DUPLICADA` (antes de insertar y ante carrera). El nombre del instrumento nuevo se recorta a 120 (H-2). Devuelve el `id` |
| T1 · Permisos | ✅ | `REVOKE` a `PUBLIC` y `anon` y `GRANT EXECUTE` a `authenticated` en las tres funciones |
| T2 · Datos | ✅ nuevo | `app/src/calificaciones/ingreso.ts` (`calcular`, `grabar`, `consultarInstrumento`, `cargarCatalogosIngreso`, validación de la cabecera, firma del formulario y traducción de errores) y `fuenteIngreso.ts` (lo liga al cliente de la app) |
| T2 · Montos chilenos | ✅ nuevo | `app/src/lib/formato.ts`: `montoChilenoATexto` («192.770.580» → «192770580», «1.234,5» → «1234.5») solo con texto: sin `Number` ni `parseFloat` |
| T2 · Pantalla | ✅ nuevo | `app/src/paginas/IngresoCalificacionPage.tsx` en `/calificaciones/nueva` con `SoloRoles ['analista']`. Cabecera con validación en vivo y mensaje junto al campo; secuencia «Se asigna al grabar» para no inscritos (consulta a `instrumentos`); montos 8 a 37 agrupados como en la Figura 11, con el nombre oficial en `<Ayuda>`; **Calcular** muestra la tabla de los 30 factores con 8 decimales; **Grabar** habilitado solo con un cálculo vigente; al grabar vuelve a la grilla con «Calificación grabada · secuencia N». Barra de acciones fija abajo, una columna en celular |
| T2 · Z-7 (adenda de D23) | ✅ nuevo | `Ayuda.tsx`: props `enfocable` (por defecto `true`; con `false` el disparador lleva `tabIndex=-1`) e `idTexto`. `app/src/calificaciones/CampoMonto.tsx`: cada monto con `<Ayuda enfocable={false}>` y el `input` con `aria-describedby` = id del nombre oficial y, si hay, el del error. La tabla de factores mantiene `<Ayuda>` enfocable |
| T2 · H-5 | ✅ | `index.css`: `.tabla-factores` pasa de `max-width: 34rem` a `width: 100%` (primera columna al 30 %) |
| T2 · Grilla | ✅ | `CalificacionesPage.tsx`: botón «Ingresar calificación» solo para el analista y el aviso de la grabación (se limpia del historial) |
| break-ui | ✅ | `app/src/dev/ingresoFixtures.ts` y la pantalla `Ingreso` en `/_dev/peores-casos`. Respuestas fijas de la base: no calcula en JavaScript |
| Pruebas | ✅ | `pruebas_nube.sql` (HU06-I1 a HU06-I5), `app/src/api/ingreso.apitest.ts` (I6), `app/src/lib/formato.test.ts` (I7), `app/src/calificaciones/ingreso.test.ts` y `CampoMonto.test.tsx` (I8) y `app/src/componentes/Ayuda.test.tsx` (Z-7) |
| Documentación | ✅ | README: `db:test` con 148 pruebas · `database.types.ts` regenerado (+1 línea: `validar_montos`) |

## 2. Trazabilidad

| Requisito / criterio | Implementación | Prueba | Resultado |
|---|---|---|---|
| **RF-05 / Esc. 1** El ejemplo del HDU da F8 0,52277431, F9 0,17400052, F11 0,30322517 | `calcular_factores` en la base (RNF-02, RNF-09) | **P1** · **HU06-I1** (30 factores, Manual, Corredora X, creado por María y 1 INSERT en la bitácora) · **I6** (por la API, texto exacto) · **M1** | ✅ · ✅ · ✅ · ✅ M1 |
| **Esc. 2** Montos 8 a 19 en cero: se informa y no se graba | `MONTOS_EN_CERO` en las dos funciones; Grabar sin cálculo vigente | **HU06-I2** (sin filas nuevas) · **I6** · **I8** · break-ui · **M2** | ✅ · ✅ M2 |
| **RF-04 / Esc. 3** No inscrito: secuencia > 10.000 que no se repite | `seq_evento_no_inscrito` para todo no inscrito; se ignora la del cliente | **HU06-I3** (nuevo y ya registrado: distintas, > 10.000, no 5 ni 7) · **I6** · **M3** | ✅ · ✅ M3 |
| D23 M-1 Solo el analista, para su corredora | `es_analista()` y `mi_corredor()`; ruta `SoloRoles ['analista']`; botón solo para el analista | **HU06-I4** (Jorge y Paula `42501`; `corredor_id`, `creado_por` y `origen` falsos se ignoran) · **HU06-I5** (`SOLO_ANALISTA`) | ✅ |
| D23 M-3 Validación con códigos propios; nunca `22P02`, `23502` ni `23505` | Validación previa a cualquier escritura | **HU06-I5**: 30 entradas inválidas, cada una con su código; sin instrumentos creados | ✅ |
| D23 M-2 El cálculo solo en la base | `calcular` y `grabar` por RPC; la página no calcula | Revisión de código e **I8** | ✅ |
| D23 M-6 / RNF-02 Ningún monto pasa por `Number` | `montoChilenoATexto`; factores pedidos con `::text` | **I7** (incluye `9.999.999.999,99999999` exacto y una prueba que lee el código fuente) | ✅ |
| D23 M-5 Grabar solo con un cálculo vigente | `firmaFormulario` y `puedeGrabar` | **I8** · break-ui · **M2** | ✅ · ✅ M2 |
| Escenario 2 del informe EV2: «indica el campo faltante» | `validarCabecera` y `traducirError` con destino de campo | **I8** · break-ui (7 campos marcados) · I6 (fecha inexistente → campo `fechaPago`) | ✅ |
| D20 G-2 Inyección en la descripción se guarda tal cual | Parámetros, sin SQL armado | **I6** · **I1** adaptada (Z-1) | ✅ |
| Aislamiento de HU-02 | RLS sin cambios | **I6**: Andrés no ve la fila de María | ✅ |
| D20 G-10 Las páginas no importan `lib/supabase` | `fuenteIngreso.ts` | Regla de oxlint (lint 0) | ✅ |
| Adenda D23 · Z-7 Tab va de un monto al siguiente y el nombre oficial se anuncia | `<Ayuda enfocable={false}>` + `aria-describedby` en `CampoMonto` | **Ayuda.test.tsx** (3: `tabindex=-1`, `idTexto`, por defecto sigue en 0) · **I8 · CampoMonto.test.tsx** (4: `aria-describedby` sin y con error, sin `tabindex=0`, la tabla de factores sigue enfocable) · **M4.2** | ✅ · ✅ M4 |
| Adenda D23 · H-5 La tabla de factores ocupa el ancho de su tarjeta | `.tabla-factores { width: 100% }` | Ruta de desarrollo (escritorio 706/706 px, 375 px 341/341 px, sin desplazamiento horizontal) · **M4.1** (590/590 px) | ✅ · ✅ M4 |

## 3. Calidad

| Control | Comando | Resultado |
|---|---|---|
| Ensayo revertido | migración + `pruebas_nube.sql` | ✅ **148/148** (142 previas + 6 nuevas) |
| Despliegue (23-nov, con el OK del usuario; revisado por el Tech Lead) | `db push --remote --dry-run` (solo `20261123180000`) → `db push --remote --yes` | ✅ aplicada · las tres funciones: misma firma, `SECURITY INVOKER`, `search_path=public`, `authenticated` sí y `anon`/`PUBLIC` no |
| Advisors | `db advisors --remote --type all --level info` | ✅ **23**, ninguno nuevo |
| Base real | `npm run db:test` | ✅ **148/148** |
| Tipos | `npm run db:types` | ✅ +1 línea (`validar_montos`) |
| Pruebas de la app | `npm test` | ✅ **214/214** (183 previas + 24 de I7 e I8 + 7 de Z-7: Ayuda 3 y CampoMonto 4) · 19 archivos |
| Lint · tipos · build | `npm run lint` · `npm run typecheck` · `npm run build` | ✅ sin advertencias (repetidos tras Z-7 y H-5) |
| Pruebas de API | `npm run test:api` | ✅ **34/34** (28 previas + 6 de I6) · sesiones 0 antes y después · repetidas tras Z-7 y H-5 |
| gitleaks (instalado el 23-nov con el OK del usuario) | `gitleaks detect --no-banner --redact` · `gitleaks dir` en las capturas de M4 | ✅ 100 commits, «no leaks found» · las 2 capturas de M4 sin hallazgos |
| break-ui | `/_dev/peores-casos?pantalla=ingreso` en escritorio y 375 px, tema oscuro | ✅ tras corregir B-1 (§4) · sin errores en consola |

**Lo que dejan las pruebas en la nube (I6):** el instrumento no inscrito `TAPIHU06` queda en el catálogo (se crea en la primera ejecución y se reutiliza después). La calificación de prueba se crea y se borra, así que cada ejecución de `test:api` deja **2 registros de bitácora de María** por I6 (INSERT y DELETE), además de los 4 de G7 (HU-05): en total 6. Verificado el 23-nov: las 6 calificaciones reales quedan iguales.

## 3b. Pruebas manuales M1 a M3 (23-nov)

El usuario inició y cerró las sesiones; el programador solo navegó y capturó (Z-10 de la HU-05). Navegador integrado, `http://localhost:5173`, contra la base en la nube. El formulario se abrió por su URL (`/calificaciones/nueva`); el botón «Ingresar calificación» de la grilla se ve en las capturas 4 a 6.

| Paso | Resultado | Evidencia |
|---|---|---|
| **M1.1** María (Corredora X): cabecera Acciones · 2025 · **PRUEBAHU06** · 02-01-2025; montos 192.770.580 (8), 64.161.878 (9) y 111.812.860 (11); **Calcular** | La secuencia muestra «Se asigna al grabar» (no inscrito). F8 **0,52277431**, F9 **0,17400052**, F11 **0,30322517**, el resto en 0,00000000. «Listo para grabar» y Grabar habilitado | [HU-06_M1_1_maria_factores_hdu.jpg](evidencias/HU-06_M1_1_maria_factores_hdu.jpg) |
| **M2.2** Montos 8 a 19 vacíos; **Calcular** | «Los montos de las columnas 8 a 19 suman cero: no es posible calcular los factores.» Grabar deshabilitado | [HU-06_M2_2_maria_montos_en_cero.jpg](evidencias/HU-06_M2_2_maria_montos_en_cero.jpg) |
| **M2.3** Con el cálculo de M1, la columna 9 pasa a 64.161.879 | «Cambiaste un dato después de calcular: vuelve a pulsar Calcular.» Grabar deshabilitado | [HU-06_M2_3_maria_monto_cambiado.jpg](evidencias/HU-06_M2_3_maria_monto_cambiado.jpg) |
| **M3.4** Vuelve a 64.161.878, **Calcular** y **Grabar** | La grilla muestra «Calificación grabada · secuencia **100000897**» (> 10.000) | [HU-06_M3_4_maria_grabada_secuencia.jpg](evidencias/HU-06_M3_4_maria_grabada_secuencia.jpg) |
| **M3.5** Grilla, Acciones · Todos · 2025 | 5 filas; PRUEBAHU06 con secuencia 100000897 y origen **Manual** | [HU-06_M3_5_maria_fila_manual.jpg](evidencias/HU-06_M3_5_maria_fila_manual.jpg) |
| **M3.6** Andrés (Corredora Y), lo mismo | «Filas 1–4 de 4»: ADP, ADPCL, AGG y AIG con origen Sistema; **no ve PRUEBAHU06** | [HU-06_M3_6_andres_no_ve_pruebahu06.jpg](evidencias/HU-06_M3_6_andres_no_ve_pruebahu06.jpg) |

**Comprobación en la base (SQL de solo lectura):** la calificación `id 70876` quedó con origen `MANUAL`, `corredor_id` = el de María (Corredora X), `creado_por` María Pérez, **30 factores** (no cero solo 8 = 0.52277431, 9 = 0.17400052 y 11 = 0.30322517) y **1 registro** en la bitácora. PRUEBAHU06 quedó en `instrumentos` como no inscrito (mercado AC, nombre = la descripción). La fila queda como dato de demostración de la HU-06 hasta la HU-08.

**Al cerrar:** `auth.sessions` = 0 y `sesiones_actividad` = 0. gitleaks 8.30.1: «no leaks found» en cada una de las 6 capturas (`gitleaks dir`) y en el repositorio (`gitleaks detect`).

## 3c. Prueba manual M4 (23-nov, noche · adenda de D23)

El usuario inició y cerró la sesión de María; el programador solo navegó y capturó. Esta vez el formulario se abrió **con el botón «Ingresar calificación» de la grilla** (M1 a M3 lo habían abierto por la URL). Se pulsó **Calcular** y **no se grabó**.

| Paso | Resultado | Evidencia |
|---|---|---|
| **M4.1** Grilla → **Ingresar calificación** → `/calificaciones/nueva`. Cabecera Acciones · 2025 · **PRUEBAHU06B** · 02-01-2025; montos 192.770.580 (8), 64.161.878 (9) y 111.812.860 (11); **Calcular** | F8 **0,52277431**, F9 **0,17400052**, F11 **0,30322517**, el resto en 0,00000000. «Listo para grabar». **H-5:** la tabla «Factores calculados» mide lo mismo que su contenedor (590 px de 590), sin franja vacía a la derecha | [HU-06_M4_1_maria_tabla_ancho_completo.jpg](evidencias/HU-06_M4_1_maria_tabla_ancho_completo.jpg) |
| **M4.2** Foco en la columna 8, tecla **Tab** | El foco pasa directo al `input` de la columna 9, sin detenerse en la `<Ayuda>`. El campo anuncia por `aria-describedby` «Con crédito por IDPC acumulados hasta el 31.12.2016» | [HU-06_M4_2_maria_tab_entre_montos.jpg](evidencias/HU-06_M4_2_maria_tab_entre_montos.jpg) |

**Comprobación en la base (SQL de solo lectura) al cerrar:** `auth.sessions` = 0, `sesiones_actividad` = 0, `calificaciones` = 7 con `max(id)` = 70876 (igual que antes de M4: **no se creó ninguna calificación**), PRUEBAHU06B **no** quedó en `instrumentos` (Calcular no escribe) y la bitácora sigue en 31 registros. gitleaks 8.30.1: «no leaks found» en las 2 capturas (`gitleaks dir`; los jpg no tienen texto escaneable) y en el repositorio (`gitleaks detect`, 100 commits).

## 4. Hallazgos

| # | Severidad | Hallazgo | Resolución |
|---|---|---|---|
| H-1 | **Alta** (D23, verificado) | `ingresar_por_montos` no validaba la entrada: errores técnicos `22P02`, `23502` y `23505`; usaba la secuencia del cliente para un no inscrito ya registrado; no exigía analista ni mercado con cálculo. | T1, según D23 M-1, M-3 y M-4. HU06-I1 a I5. |
| H-2 | Media (revisión propia) | El instrumento nuevo tomaba la descripción (hasta 200) como `nombre` (`varchar(120)`): una descripción larga daba `22001`. | `left(descripcion, 120)`. |
| H-3 | Media (revisión propia) | Un crédito (columnas 20 a 37) mayor que la suma de 8 a 19 da un factor > 1 y la tabla lo rechazaba con `23514`. | `FACTOR_FUERA_DE_RANGO:<columna>` en `calcular_factores`; **aceptado en la adenda de D23**. HU06-I5 e I8. |
| H-4 | Baja (pruebas) | La prueba de inyección I1 (D20 G-2) mandaba un instrumento con inyección, que ahora D23 rechaza. | Ver Z-1. |
| H-5 | Baja (Tech Lead, captura M1) | La tabla «Factores calculados» tenía `max-width: 34rem` y dejaba una franja vacía a la derecha de su tarjeta. | `width: 100%` (`71065a5`). Verificado en escritorio, a 375 px y en **M4.1**. |
| B-1 | Baja (break-ui) | Con «1,5,5» en el factor de actualización, el mensaje hablaba del «monto». | Mensaje propio del factor de actualización. |
| B-2 | — (break-ui, dev) | En `/_dev/peores-casos`, el selector de casos fijo tapa la barra de acciones fija. | Solo existe en la ruta de desarrollo; en la app no hay selector. |

Lo que break-ui no rompió: instrumento de 20 caracteres, descripción de 200, el máximo `9.999.999.999,99999999`, 29-02-2024, mercado por defecto `AC` aunque el catálogo traiga otro primero, error de red y montos en cero; 375 px sin desborde, con botones de 44 px.

## 5. Contradicciones reportadas

| # | Contradicción | Qué hice | Decisión del Tech Lead (adenda de D23, `2cf1217`) |
|---|---|---|---|
| Z-1 | D20 G-2 pedía que la inyección en el **instrumento** se guardara tal cual; D23 M-3 exige `^[A-Z0-9]{1,20}$` y la rechaza. | La prueba I1 usa un instrumento válido y sigue guardando la descripción con inyección tal cual. El instrumento inyectado está en HU06-I5 y da `CABECERA_INCOMPLETA:instrumento` sin crear nada. | **Aceptada.** Rechazar es más seguro; G-2 se sigue probando en la descripción. |
| Z-2 | El encargo nombra las pruebas I1 a I5, pero `pruebas_nube.sql` ya tiene I1 a I3 (inyección). | Las nuevas van como **HU06-I1** a **HU06-I5**. | Informativa. |
| Z-3 | D23 lista `CABECERA_INCOMPLETA:<campo>` para un campo faltante; no dice qué código lleva un campo **inválido** (año 1999, fecha 31-02-2025, instrumento con guion). | Uso el mismo código con el campo; la app muestra el mensaje del campo. | **Aceptada.** `CABECERA_INCOMPLETA:<campo>` significa «falta o no es válido»; no se crea `CABECERA_INVALIDA`. |
| Z-4 | D23 dice «montos como texto decimal». | `validar_montos` acepta texto o número JSON (jsonb guarda los números exactos; P1 y S1 ya mandaban números). La app siempre manda texto. | **Aceptada.** La pérdida de precisión está en JavaScript, no en `jsonb`. |
| Z-5 | D23 M-5: «cualquier cambio vuelve a deshabilitar Grabar». | Si el usuario vuelve exactamente a los valores calculados, Grabar se habilita de nuevo, porque el cálculo coincide con el formulario. | **Aceptada.** La firma del formulario cumple la intención de M-5. |
| Z-6 | La skill `pick-ui-library` no existe en el entorno (igual que en HU-05). | Componentes nativos (`<select>`, `<input>`, `<fieldset>`, `<table>`), sin dependencias. | Informativa. |
| Z-7 | Cada monto lleva su nombre oficial en `<Ayuda>`, que se enfoca con el teclado: 30 paradas de tabulación extra en la sección de montos. | Lo dejé así porque el encargo pide `<Ayuda>` en cada columna. | **Se corrige antes del cierre.** Hecho en `71065a5`: `<Ayuda enfocable={false}>` en los montos y `aria-describedby` en el `input`; la tabla de factores sigue enfocable. Pruebas en `Ayuda.test.tsx` y `CampoMonto.test.tsx` (I8); verificado en **M4.2**. |

### 5.1 Desviaciones del prototipo

| Pantalla | Desviación | Motivo |
|---|---|---|
| 08 a 10, Fig. 11 | Una página `/calificaciones/nueva` en vez de un diálogo de dos pasos (Cabecera → Montos o factores). | D23 M-5. |
| Fig. 11 | Sin la casilla «Ingreso por montos» ni los campos de factores editables: los factores se muestran en una tabla de solo lectura. | El ingreso directo de factores es HU-07 (D23, fuera de alcance). |
| Fig. 11 | Sin el mensaje «Suma de factores 8 a 16 = 1,00000000». | La suma la valida la base (`ct_validar_suma_factores`); se puede agregar si el Tech Lead lo pide. |
| Fig. 11 | El botón «Volver a montos» no existe: la cabecera y los montos siguen a la vista. | Una sola página. |

## 6. Pendientes

| ID | Pendiente | Responsable | Bloquea DoD |
|---|---|---|---|
| P-1 | ~~M1 a M3 con el inicio de sesión del usuario.~~ **Cerrado el 23-nov** (§3b). | Usuario + programador | — |
| P-2 | ~~Decidir Z-1, Z-3, Z-4, Z-5 y Z-7.~~ **Cerrado** (adenda de D23, `2cf1217`); Z-7 y H-5 corregidos en `71065a5` y M4 en verde (§3c). | Tech Lead | — |
| P-3 | Revisión de pares de la E2 (D15). | Equipo | Al cierre de E2 |
| P-4 | `git push`, al cerrar la HU. | Tech Lead, con el OK del usuario | — |

## 7. Definition of Done

| Criterio | Estado |
|---|---|
| Escenarios 1 a 3 con evidencia en la base, la API y la pantalla | ✅ base · ✅ API · ✅ pantalla (M1 a M3, §3b; M4 por el botón, §3c) |
| I1 a I8 y M1 a M4 en verde, sin regresiones | ✅ HU06-I1 a I5, I6, I7, I8 · ✅ M1 a M4 · db:test 148/148, test 214/214, test:api 34/34 |
| Correcciones de la adenda de D23 (Z-7 y H-5) | ✅ `71065a5` |
| El cálculo solo en la base; ningún monto pasa por `Number` | ✅ |
| La matriz RLS no cambia y la corredora no se puede falsear | ✅ (HU06-I4) |
| Documentación: auditoría, tipos regenerados y README | ✅ |
| Revisión de pares de la E2 | Abierta según D15 |

## Anexo · Pasos de M1 a M3 (inicia sesión el usuario; el programador navega y captura)

Antes: el servidor de desarrollo corre en `http://localhost:5173`. El usuario inicia sesión como **María** en el navegador integrado. La fila de M1 y M3 queda en la nube como dato de demostración de la HU-06 hasta la HU-08.

**M1 · Escenario 1**
1. En *Calificaciones*, pulsar **Ingresar calificación**.
2. Cabecera: mercado Acciones, ejercicio 2025, instrumento **PRUEBAHU06** (no inscrito: la secuencia dice «Se asigna al grabar»), fecha de pago **02-01-2025** y una descripción.
3. Montos: **192.770.580** en la columna 8, **64.161.878** en la 9 y **111.812.860** en la 11.
4. Pulsar **Calcular**: F8 **0,52277431**, F9 **0,17400052** y F11 **0,30322517**. Grabar se habilita. **Captura 1.**

**M2 · Escenario 2**
1. En un formulario nuevo, dejar en cero (o vacíos) los montos 8 a 19 y pulsar **Calcular**: «Los montos de las columnas 8 a 19 suman cero: no es posible calcular los factores.» Grabar sigue deshabilitado. **Captura 2.**
2. Con el ejemplo de M1 calculado, cambiar un monto: Grabar se deshabilita y aparece «Cambiaste un dato después de calcular». **Captura 3.**

**M3 · Escenario 3**
1. Volver a calcular el ejemplo de M1 y pulsar **Grabar**: la grilla muestra «Calificación grabada · secuencia N», con N > 10.000. **Captura 4.**
2. En la grilla, la fila PRUEBAHU06 aparece con origen **Manual**. **Captura 5.**
3. María cierra sesión. Andrés inicia sesión y busca Acciones, Todos y 2025: **no ve PRUEBAHU06**. **Captura 6.** Andrés cierra sesión.
4. Al terminar, el programador verifica con SQL que `auth.sessions` y `sesiones_actividad` quedaron vacías y corre gitleaks antes del commit de las capturas.
