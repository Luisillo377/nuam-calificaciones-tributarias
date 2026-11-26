# Auditoría · HU-07 Ingresar o corregir factores directamente

| Campo | Valor |
|---|---|
| Historia | HU-07 · *Como analista tributario, quiero editar los factores calculados o ingresarlos directamente, para reflejar una calificación que ya tengo validada.* |
| Jira | **NUAM-27** (subtareas NUAM-53 T1 validación de la suma en la base y NUAM-54 T2 pestaña de factores con redondeo a 8 decimales) |
| Épica / Sprint | E2 · Sprint 3 · 5 pts · Must · T14 |
| Requisitos | **RF-06** Ingresar factores (la suma de 8 al 16 no supera uno) · **D1** · **RNF-02** · escenarios 1 a 3 de la HU-07 · plan de pruebas §4, fila HU-07 |
| Encargo / decisiones | `docs/03_construccion/encargos/HU-07_ingreso_factores.md` · **D24** y su **adenda** (Z-1 a Z-6, commit `990e06d`) · D1, D23 y sus adendas (Z-4, Z-7), D22 Z-3, D20 G-2, G-7 y G-10 |
| Diseño de referencia | Figura 11 (`docs/02_diseno/prototipo/11_ingreso_factores_calculados.png`) y Figma `GwU05OWEwryzMuWCfNY0Xv` |
| Fecha | 26-nov-2026 |
| Estado | **T1 aplicada en Supabase el 26-nov** (migración `20261125120000`, revisada por el Tech Lead y con el OK del usuario). **T2 construida.** Verificada en la base real (`db:test` **155/155**), contra la API real (`test:api` **39/39**) y en la app (`npm test` **236/236**). Advisors 23, sin nuevos. gitleaks sin hallazgos. **M1 a M3 hechas el 26-nov** con el inicio de sesión del usuario (el Tech Lead adelantó la fecha de D24 F-7). Z-7 aceptada en la adenda de D24. Queda abierta solo la revisión de pares de la E2 (D15) y el `git push`. |
| Deuda técnica | **Ninguna.** |

## 1. Alcance

| Tarea | Estado | Dónde |
|---|---|---|
| T1 · Esquema `privado` | ✅ aplicada | `supabase/migrations/20261125120000_ingreso_por_factores.sql`. `USAGE` solo para `authenticated`; revocado a `PUBLIC` y `anon`. No se agrega a los esquemas expuestos (siguen `public` y `graphql_public`) |
| T1 · `privado.preparar_calificacion` | ✅ aplicada | La lógica de cabecera de D23 sale de `ingresar_por_montos`: analista (`42501 SOLO_ANALISTA`), corredora de la sesión, cada campo (`CABECERA_INCOMPLETA:<campo>`), mercado (con cálculo solo si `p_exige_calculo`), instrumento no inscrito, secuencia (D23 M-4), `INSTRUMENTO_OTRO_MERCADO` y `CALIFICACION_DUPLICADA`. **Devuelve parámetros OUT** con los tipos de la tabla: el `INSERT` los usa sin volver a leer `jsonb` y sin un tipo compuesto aparte que habría que mantener |
| T1 · `ingresar_por_montos` | ✅ aplicada | Misma firma, mismos códigos y mensajes; usa `preparar_calificacion(…, true)`. HU06-I1 a I5 pasan sin cambiar ninguna línea |
| T1 · `validar_factores` | ✅ aplicada | `STABLE` (Z-2 de la adenda). `FACTOR_INVALIDO:<columna>`, `FACTORES_EN_CERO` y `SUMA_FACTORES_EXCEDE:<suma>`; la suma usa `columnas_sii.en_suma_validacion`. La base no redondea |
| T1 · `ingresar_por_factores` | ✅ aplicada | `SECURITY INVOKER`, `search_path=public`. Origen `MANUAL`, 30 filas con `monto` null, `unique_violation` → `CALIFICACION_DUPLICADA`. El mercado no necesita cálculo automático |
| T1 · Permisos | ✅ | `REVOKE` a `PUBLIC` y `anon` y `GRANT EXECUTE` a `authenticated` en las cuatro funciones |
| T2 · `lib/formato.ts` | ✅ nuevo | `factorChilenoATexto` («0,123456789» → «0.12345679», `halfExpand`, solo texto y `BigInt`; el tope 1 se mira después de redondear), `sumarFactores`, `textoAEscalado` y `escaladoATexto` (× 10⁸ con `BigInt`) |
| T2 · `ingreso.ts` | ✅ | `construirFactores`, `factorAlSalir`, `puedeGrabarFactores`, `motivoNoGrabarFactores`, `puedeGrabarEnPestana`, `factoresParaCorregir`, `grabarPorFactores` y la traducción de los tres códigos nuevos. El código se separa en el **primer «: »** (Z-6 de la adenda). Todos los mercados en el catálogo, con su marca de cálculo |
| T2 · Pantalla | ✅ | `IngresoCalificacionPage.tsx`: pestañas Montos y Factores (`tablist`, `tab`, `tabpanel`; flechas, Inicio y Fin), 30 campos F8 a F37 con el patrón Z-7 (`CampoFactor`), redondeo al salir, «Suma de factores 8 a 16 = X» en vivo (en error si X > 1), «Corregir factores» después de un Calcular vigente, aviso de que los montos no se guardan, Grabar según la pestaña activa y el selector con todos los mercados (Montos explica si el mercado no calcula y deshabilita Calcular) |
| T2 · `CampoMonto.tsx` | ✅ | Generalizado con `prefijo`, `etiqueta` y `placeholder`; `CampoFactor` lo usa con ids `f8` a `f37` |
| break-ui | ✅ | `dev/ingresoFixtures.ts`: `grabarPorFactores` falso y, en el peor caso, un mercado sin cálculo primero en la lista |
| Pruebas | ✅ | `pruebas_nube.sql` (HU07-J1 a J5), `app/src/api/ingresoFactores.apitest.ts` (J6), `formato.test.ts` (J7) e `ingreso.test.ts` (J8) |
| Documentación | ✅ | `database.types.ts` regenerado (+5 líneas: `ingresar_por_factores` y `validar_factores`; `privado` no aparece). README sin cambios: no cambió ningún comando |

## 2. Trazabilidad

| Requisito / criterio | Implementación | Prueba | Resultado |
|---|---|---|---|
| **RF-06 / Esc. 1** Factores 8 a 16 que suman 1,00000000 se graban con origen Manual | `ingresar_por_factores` | **HU07-J1** (Manual, Corredora X, María, 30 filas con monto null, 1 INSERT en la bitácora) · **J6** (por la API) · **J8** · **M1** | ✅ · ✅ · ✅ · ✅ |
| **D1 / RF-06 / Esc. 2** Suma 1,05000000: error y no se graba | `validar_factores` antes de insertar; el trigger `ct_validar_suma_factores` queda como última barrera; en pantalla la línea de suma y Grabar deshabilitado | **HU07-J2** (`SUMA_FACTORES_EXCEDE:1.05000000`, sin filas ni instrumento; 0,90 sí se graba) · **J6** · **J8** · break-ui · **M2** | ✅ |
| **Esc. 3** Nueve decimales se redondean a ocho al salir | `factorChilenoATexto` + `factorAlSalir` en `onBlur` | **J7** (incluye 0,000000005 → 0,00000001 y 1,000000001) · **J8** · break-ui con teclado real (0,123456789 → 0,12345679) · **M3** | ✅ |
| D24 F-4 Cada entrada inválida con su código; nunca `22P02`, `23502`, `23505` ni `23514` | `validar_factores` | **HU07-J3** (21 entradas y 6 llamadas a la RPC, sin crear instrumentos) | ✅ |
| D24 F-3 / D23 M-1 Solo el analista; la corredora sale de la sesión | `preparar_calificacion` | **HU07-J4** (Jorge y Paula `42501`; corredora, autor y origen falsos se ignoran) | ✅ |
| D24 F-3 / F-5 El mercado sin cálculo admite factores y no montos | `p_exige_calculo` | **HU07-J4** (mercado creado en la transacción) · break-ui (Calcular deshabilitado y aviso) | ✅ |
| D24 F-2 `privado` no se expone | Esquema sin exponer; INVOKER con `search_path=public` | **HU07-J5** (permisos en la base) · **J6** (`/rpc/preparar_calificacion` → 404 `PGRST202`; `Accept-Profile: privado` → 406 `PGRST106`, «Only the following schemas are exposed: public, graphql_public») | ✅ |
| D24 F-2 `ingresar_por_montos` sin cambios de comportamiento | Misma firma y códigos | **HU06-I1 a I5** sin cambiar una línea · I6 (`test:api`) | ✅ |
| **RNF-02** Ningún factor pasa por `Number` | Texto y `BigInt` | **J7** (lee el código fuente) · **J8** (lee la página) · I7 | ✅ |
| D24 F-5 Pestañas con teclado; patrón Z-7 en los factores | `tablist` con flechas, Inicio y Fin; `CampoFactor` | break-ui (flecha derecha abre Factores; Tab va de F21 a F22 sin pararse en la ayuda; el campo anuncia su nombre) · I8 de `CampoMonto` | ✅ |
| D24 F-5 «Corregir factores» copia los 30 calculados | `factoresParaCorregir` | **J8** · break-ui (copia los 30 y abre Factores con el foco en la pestaña) · **M3** | ✅ |
| D24 F-5 Grabar sigue a la pestaña activa | `puedeGrabarEnPestana` | **J8** · break-ui | ✅ |
| D20 G-10 Las páginas no importan `lib/supabase` | `fuenteIngreso.ts` | Regla de oxlint (lint 0) | ✅ |
| Aislamiento de HU-02 | RLS sin cambios | **J6**: Andrés no ve la fila de María | ✅ |

## 3. Calidad

| Control | Comando | Resultado |
|---|---|---|
| Ensayo revertido (25-nov) | migración + `pruebas_nube.sql` | ✅ **155/155** (148 previas + 7 nuevas) |
| Despliegue (26-nov; revisado por el Tech Lead en `990e06d`, con el OK del usuario) | `db push --remote --dry-run` (solo `20261125120000`) → `db push --remote` | ✅ aplicada · las cuatro funciones: `SECURITY INVOKER`, `search_path=public`, `EXECUTE` para `authenticated` y no para `anon` ni `PUBLIC`; `privado` con `USAGE` solo para `authenticated` |
| Advisors | `db advisors --remote --type all --level info` | ✅ **23**, ninguno nuevo |
| Base real | `npm run db:test` | ✅ **155/155** |
| Tipos | `npm run db:types` | ✅ +5 líneas |
| Pruebas de la app | `npm test` | ✅ **236/236** (214 previas + J7 8 + J8 14) · 19 archivos |
| Lint · tipos · build | `npm run lint` · `npm run typecheck` · `npm run build` | ✅ sin advertencias |
| Pruebas de API | `npm run test:api` | ✅ **39/39** (34 previas + 5 de J6) · sesiones 0 antes y después |
| gitleaks | `gitleaks dir` en cada archivo nuevo o cambiado | ✅ «no leaks found» |
| break-ui | `/_dev/peores-casos?pantalla=ingreso` en escritorio y 375 px, tema oscuro | ✅ sin errores en consola · 375 px sin desplazamiento horizontal, pestañas de 44 px |

**Lo que dejan las pruebas en la nube (J6):** el instrumento no inscrito `TAPIHU07` queda en el catálogo (se crea la primera vez y después se reutiliza). La calificación de prueba se crea y se borra, así que cada ejecución de `test:api` deja **2 registros de bitácora de María** por J6 (INSERT y DELETE), además de los 6 anteriores: en total **8 por ejecución**. Verificado el 26-nov: después de dos ejecuciones, las 7 calificaciones siguen iguales (`max(id)` 70876) y la bitácora pasó de 31 a 47.

## 3b. Pruebas manuales M1 a M3 (26-nov)

El usuario pidió hacerlas antes de la defensa y el Tech Lead lo autorizó: reemplaza D24 F-7 solo en la fecha. El usuario inició y cerró la sesión de María; el programador solo navegó y capturó, sin escribir credenciales. Navegador integrado, `http://localhost:5173`, contra la base en la nube. **El formulario se abrió siempre con el botón «Ingresar calificación» de la grilla.** Los campos se llenaron con clics y teclado reales. Antes de empezar: `auth.sessions` = 0, `sesiones_actividad` = 0, 7 calificaciones (`max(id)` 70876), bitácora 47.

| Paso | Resultado | Evidencia |
|---|---|---|
| **M1.1** Ingresar calificación → pestaña **Factores**. Cabecera Acciones · 2025 · **PRUEBAHU07** · 02-01-2025 · «Prueba manual HU-07 (M1)». F8 **0,52277431**, F9 **0,17400052**, F11 **0,30322517** | «Suma de factores 8 a 16 = **1,00000000**» (neutra). La barra dice «Listo para grabar los factores.» y Grabar está habilitado | [HU-07_M1_1_maria_suma_uno.jpg](evidencias/HU-07_M1_1_maria_suma_uno.jpg) |
| **M1.2** **Grabar** | La grilla muestra «Calificación grabada · secuencia **100000951**» (> 10.000) y la fila PRUEBAHU07 con origen **Manual**, 6 filas en Acciones · Todos · 2025 | [HU-07_M1_2_maria_grabada_manual.jpg](evidencias/HU-07_M1_2_maria_grabada_manual.jpg) |
| **M2.1** Formulario nuevo, pestaña Factores: **0,6** en F8, **0,2** en F9 y **0,25** en F11; cabecera completa (PRUEBAHU07 · 03-01-2025) para que lo único que impida grabar sea la suma | Cada campo se redondea al salir (0,60000000, 0,20000000, 0,25000000). La línea dice «Suma de factores 8 a 16 = **1,05000000**» en error, con «Supera 1: corrige los factores para poder grabar.» Grabar **deshabilitado** (`disabled`). **Sin grabar** | [HU-07_M2_1_maria_suma_excede.jpg](evidencias/HU-07_M2_1_maria_suma_excede.jpg) |
| **M3.1** En el mismo formulario, **0,123456789** en F20 y salir con **Tab** | El campo muestra **0,12345679** y el foco pasa a F21 | [HU-07_M3_1_maria_redondeo_ocho.jpg](evidencias/HU-07_M3_1_maria_redondeo_ocho.jpg) |
| **M3.2** Pestaña **Montos**: 192.770.580 (8), 64.161.878 (9) y 111.812.860 (11) · **Calcular** · **Corregir factores** | Se abre Factores con el foco en la pestaña, el aviso «Al grabar por factores, los montos de la pestaña Montos no se guardan: solo se graban los factores.», los **30** campos copiados (no cero solo F8, F9 y F11; F20 volvió a 0,00000000) y la suma en 1,00000000. Se salió con **Cancelar**, **sin grabar** | [HU-07_M3_2_maria_corregir_factores.jpg](evidencias/HU-07_M3_2_maria_corregir_factores.jpg) |

Consola del navegador sin errores durante M1 a M3.

**Comprobación en la base (SQL de solo lectura) al cerrar:** `auth.sessions` = 0 y `sesiones_actividad` = 0. Hay **8 calificaciones**; la nueva es `id 70951`: PRUEBAHU07, origen `MANUAL`, Corredora X, `creado_por` María Pérez, secuencia 100000951, **30 factores con `monto` null** (no cero solo 8 = 0.52277431, 9 = 0.17400052 y 11 = 0.30322517) y **1 registro** en la bitácora (INSERT, origen MANUAL). No se creó ninguna otra fila: la bitácora pasó de 47 a 48, los factores de 210 a 240 y los instrumentos de 7 a 8; el único instrumento nuevo es PRUEBAHU07 (no inscrito, mercado AC, nombre = la descripción), que crea el propio M1. M2 y M3 no escribieron nada. La fila queda como dato de demostración de la HU-07 hasta la HU-08.

**gitleaks 8.30.1:** «no leaks found» en cada una de las 5 capturas (`gitleaks dir`) y en el repositorio (`gitleaks detect`, 104 commits).

## 4. Hallazgos

| # | Severidad | Hallazgo | Resolución |
|---|---|---|---|
| H-1 | Media (revisión propia, J8) | `traducirError` leía la columna con `parseInt`, así que `FACTOR_INVALIDO:08` (y `MONTO_INVALIDO:08`) apuntaba al campo 8, aunque la base rechaza «08» porque esa columna no existe. | `columnaDe` exige 8 a 37 sin ceros a la izquierda; el error queda general. J8. |
| H-2 | Baja (I7) | La prueba I7 lee `formato.ts` desde `montoChilenoATexto` hasta el final y falló por la palabra «parseFloat» en el comentario de la función nueva. | Se reescribió el comentario («sin pasar por punto flotante»); I7 no cambió. |
| H-3 | Baja (J6) | PostgREST pone la lista de esquemas expuestos en `hint`, no en `message`. | J6 compara `message` = «Invalid schema: privado» y `hint` = «Only the following schemas are exposed: public, graphql_public». |
| B-1 | — (break-ui, herramienta) | Con `focus()`/`blur()` por script, sin el foco de la ventana, React no recibe el evento y el campo no se redondea. | No es un defecto: con clic y teclado reales el campo se redondea y muestra su error. |

Lo que break-ui no rompió: descripción de 200 caracteres, mercado sin cálculo primero en el catálogo, F12 = 1,00000001 y F13 = −0,1 (error junto a cada campo), suma 1,05 (línea en error y Grabar deshabilitado), error de la base en F20 (marcado en su campo), «Corregir factores» con los 30 valores, y 375 px sin desborde.

## 5. Contradicciones reportadas

Las de T1 (Z-1 a Z-6) están decididas en la adenda de D24 (`990e06d`): todas aceptadas.

| # | Contradicción | Qué hice | Qué se necesita |
|---|---|---|---|
| Z-7 | D24 F-5 no dice qué hace Enter en la pestaña Factores. En Montos, Enter calcula (HU-06). | En Factores, Enter **no graba**: solo marca los errores. Grabar exige pulsar el botón. | **Aceptada** en la adenda de D24 del 26-nov. |
| Z-8 | La skill `pick-ui-library` no existe en el entorno (igual que en HU-05 y HU-06). | Componentes nativos (`<button role="tab">`, `<input>`, `<fieldset>`), sin dependencias. | Informativa. |

### 5.1 Desviaciones del prototipo (Figura 11)

| Desviación | Motivo |
|---|---|
| Pestañas Montos y Factores en vez de la casilla «Ingreso por montos» y el diálogo de dos pasos. | D24 F-5 (y D23 M-5: una sola página). |
| La etiqueta dice «Factor 8» y el nombre oficial va en la ayuda (y en `aria-describedby`), no escrito sobre el campo. | Patrón Z-7 de D23, que D24 F-5 pide para los factores. |
| Sin bordes azules para los factores copiados desde los montos. | «Corregir factores» los copia y desde ese momento son datos escritos por la persona. |
| La línea de suma es neutra si no supera 1 y roja si lo supera; no es un aviso verde. | La Figura 11 muestra el caso calculado; aquí la línea cambia en vivo y solo marca el error. |
| «Volver a montos» es la pestaña Montos. | Una sola página. |
| Los números van alineados a la derecha. | Igual que los montos de la HU-06 y la tabla de factores. |

## 6. Pendientes

| ID | Pendiente | Responsable | Bloquea DoD |
|---|---|---|---|
| P-1 | ~~M1 a M3 con el inicio de sesión del usuario.~~ **Cerrado el 26-nov** (§3b). | Usuario + programador | — |
| P-2 | ~~Decidir Z-7.~~ **Cerrado:** aceptada en la adenda de D24 del 26-nov. | Tech Lead | — |
| P-3 | Revisión de pares de la E2 (D15). | Equipo | Al cierre de E2 |
| P-4 | `git push`, al cerrar la HU. | Tech Lead, con el OK del usuario | — |

## 7. Definition of Done

| Criterio | Estado |
|---|---|
| Escenarios 1 a 3 con evidencia en la base, la API y la pantalla | ✅ base · ✅ API · ✅ pantalla (M1 a M3) |
| HU07-J1 a J5, J6 a J8 y M1 a M3 en verde, sin regresiones; HU06-I1 a I5 sin cambios | ✅ J1 a J8 · ✅ M1 a M3 · db:test 155/155, test 236/236, test:api 39/39 |
| Ningún factor pasa por `Number`; la base no redondea y la pantalla sí | ✅ |
| La matriz RLS no cambia, la corredora no se puede falsear y `privado` no se expone | ✅ (HU07-J4, J5 y J6) |
| Documentación: auditoría, tipos regenerados y README | ✅ |
| Revisión de pares de la E2 | Abierta según D15 |

## Anexo · Pasos de M1 a M3 (inicia sesión el usuario, el programador navega y captura; hechos el 26-nov, §3b)

Antes: el servidor de desarrollo corre en `http://localhost:5173` y `auth.sessions` está en 0. El usuario inicia sesión como **María** en el navegador integrado. La fila de M1 queda en la nube como dato de demostración de la HU-07 hasta la HU-08.

**M1 · Escenario 1**
1. En *Calificaciones*, pulsar **Ingresar calificación** y abrir la pestaña **Factores**.
2. Cabecera: Acciones, 2025, instrumento **PRUEBAHU07**, fecha de pago 02-01-2025 y una descripción.
3. Factores: **0,52277431** en F8, **0,17400052** en F9 y **0,30322517** en F11. La línea dice «Suma de factores 8 a 16 = 1,00000000». **Captura 1.**
4. Pulsar **Grabar**: la grilla muestra «Calificación grabada · secuencia N» y la fila PRUEBAHU07 con origen **Manual**. **Captura 2.**

**M2 · Escenario 2**
1. En un formulario nuevo, pestaña Factores: **0,6** en F8, **0,2** en F9 y **0,25** en F11. La línea dice «1,05000000» en error y Grabar está deshabilitado. **Captura 3.** Sin grabar.

**M3 · Escenario 3**
1. En la pestaña Factores, escribir **0,123456789** en un campo y salir con Tab: el campo muestra **0,12345679**. **Captura 4.**
2. En la pestaña Montos, calcular el ejemplo del HDU (192.770.580, 64.161.878 y 111.812.860) y pulsar **Corregir factores**: se abre Factores con los 30 factores copiados y el aviso de que los montos no se guardan. **Captura 5.** Sin grabar.
3. María cierra sesión. El programador verifica con SQL que `auth.sessions` y `sesiones_actividad` quedaron vacías y corre gitleaks antes del commit de las capturas.
