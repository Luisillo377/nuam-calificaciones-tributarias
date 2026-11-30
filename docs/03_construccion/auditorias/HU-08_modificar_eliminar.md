# Auditoría · HU-08 Modificar y eliminar una calificación

| Campo | Valor |
|---|---|
| Historia | HU-08 · *Como analista tributario, quiero modificar o eliminar una calificación de mi corredora, para corregir errores.* |
| Jira | **NUAM-28** (subtareas NUAM-55 T1 edición con recálculo y fecha de modificación y NUAM-56 T2 eliminación con confirmación) |
| Épica / Sprint | E2 · Sprint 3 · 5 pts · Must · T15 |
| Requisitos | **RF-07** Modificar calificación · **RF-08** Ajustar calificación oficial · **RF-09** Eliminar calificación · **RF-10** Bitácora · criterios 1 y 2 de la HU-08 · informe EV2, Tabla 8 y P6 |
| Encargo / decisiones | `docs/03_construccion/encargos/HU-08_modificar_eliminar.md` · **D25** y sus adendas (revisión `009bb60`: Z-1 a Z-6, H-1 y H-2; aprobación `14c1dad`) · D22, D23 y D24 con sus adendas · D20 G-2, G-7 y G-10 |
| Diseño de referencia | Figma `GwU05OWEwryzMuWCfNY0Xv`, pantallas 13 a 17 y 15b |
| Fecha | 30-nov-2026 |
| Estado | **T1 y T2 aplicadas en Supabase el 30-nov** (migración `20261127120000`, revisada y aprobada por el Tech Lead, con el OK del usuario). **T3 construida.** Verificada en la base real (`db:test` **163/163**), contra la API real (`test:api` **44/44**) y en la app (`npm test` **260/260**). Advisors 22, ninguno nuevo. gitleaks sin hallazgos. **M1 a M3 hechas el 30-nov** con el inicio de sesión del usuario (§3b). Quedan abiertas la decisión de Z-7 y Z-9, la revisión de pares de la E2 (D15) y el `git push`. |
| Deuda técnica | **Ninguna.** |

## 1. Alcance

| Tarea | Estado | Dónde |
|---|---|---|
| T1 · `privado.obtener_ajuste` | ✅ aplicada | `supabase/migrations/20261127120000_modificar_eliminar.sql`. Obtiene o crea el ajuste de la corredora con la cabecera, los montos y los factores de la oficial (E-4). Si dos personas lo crean a la vez reutiliza el existente; si la llave la ocupa una calificación propia que no es ajuste, `CALIFICACION_DUPLICADA` (H-2) |
| T1 · `ajustar_calificacion_oficial` | ✅ aplicada | Misma firma, mismos códigos y mismo resultado; usa `obtener_ajuste`. La primera vez deja el INSERT y además un UPDATE por cada valor que cambia (Z-2, aceptado) |
| T1 · `privado.validar_campos_editables` | ✅ aplicada | Descripción, ISFUT y factor de actualización (D23 M-3), compartida por `preparar_calificacion` y la modificación. `preparar_calificacion` mantiene sus códigos y el orden de validación (T1.3 del encargo). HU06-I1 a I5 y HU07-J1 a J4 pasan sin cambios |
| T1 · `modificar_por_montos` y `modificar_por_factores` | ✅ aplicadas | `SECURITY INVOKER`, `search_path=public`. `CAMPO_NO_EDITABLE`, `CALIFICACION_NO_ENCONTRADA` y `CALIFICACION_DESACTUALIZADA` con el control de `version` (comparada como instante, Z-3). Validan antes de escribir y escriben **solo con UPDATE** de las filas que cambian. Si la corredora ya tiene el ajuste de la oficial, `CALIFICACION_DESACTUALIZADA` (H-1); `privado.exigir_ajuste_nuevo` cubre la carrera |
| T1 · auxiliares en `privado` | ✅ aplicadas | `preparar_modificacion`, `leer_version`, `leer_fila`, `actualizar_cabecera` y `exigir_ajuste_nuevo`, para no repetir lógica entre las RPC |
| T2 · `eliminar_calificacion` | ✅ aplicada | `CALIFICACION_NO_ENCONTRADA`, `OFICIAL_NO_SE_ELIMINA` y `CALIFICACION_DESACTUALIZADA`; `DELETE` físico (cascada de factores y foto en la bitácora, P6) |
| T1 y T2 · Permisos | ✅ | `REVOKE` a `PUBLIC` y `anon` y `GRANT EXECUTE` a `authenticated` en las 12 funciones nuevas o redefinidas |
| T3 · `calificaciones/mantencion.ts` | ✅ nuevo | `cargarCalificacion` (cabecera, montos y factores como texto exacto, `version` y `modificado_en`; si es una oficial con ajuste, devuelve el ajuste), `modificarPorMontos`, `modificarPorFactores`, `eliminar` y `traducirErrorMantencion`. Reutiliza `traducirError`, `montoChilenoATexto`, `formatearMonto` y `formatearFactor` |
| T3 · `fuenteMantencion.ts` | ✅ nuevo | Liga las funciones al cliente de la app (D20 G-10) |
| T3 · Grilla (`CalificacionesPage.tsx`, `seleccion.ts`) | ✅ | E-6: columna de selección (grupo de radios: clic en la fila o flechas del teclado), **Modificar** y **Eliminar** junto a «Ingresar calificación», con sus estados y una nota que los explica. Si la fila seleccionada desaparece, la selección se limpia. El auditor y el administrador no ven la columna ni los botones |
| T3 · `/calificaciones/:id/modificar` | ✅ | `ModificarCalificacionPage.tsx` carga la fila y usa **el mismo formulario** de la HU-06 y la HU-07 (`IngresoCalificacionPage`, prop `edicion`): llave en modo lectura, «Última modificación: DD-MM-AAAA HH:MM» o «Sin modificaciones», aviso de ajuste si es oficial, pestañas con lo guardado y Grabar solo con un cambio válido. Con `CALIFICACION_DESACTUALIZADA` ofrece «Recargar la calificación». No se duplicó la página (Z-9) |
| T3 · `DialogoEliminar.tsx` | ✅ nuevo | E-8: `<dialog>` nativo con instrumento, fecha de pago y secuencia, «no se puede deshacer y queda registrada en la bitácora», el aviso de que vuelve la oficial si es un ajuste y el foco inicial en Cancelar |
| break-ui | ✅ | `dev/mantencionFixtures.ts` y la pantalla `modificar` de `/_dev/peores-casos` (grilla del analista, diálogo y modificación) |
| Pruebas | ✅ | `pruebas_nube.sql` (HU08-K1 a K5, H13 nueva y HU07-J5 según Z-1), `app/src/api/mantencion.apitest.ts` (K6), `mantencion.test.ts` (K7) y `seleccion.test.ts` (K8) |
| Documentación | ✅ | `database.types.ts` regenerado (+12 líneas: las tres RPC; `privado` no aparece). README sin cambios: no cambió ningún comando |

## 2. Trazabilidad

| Requisito / criterio | Implementación | Prueba | Resultado |
|---|---|---|---|
| **RF-07 / Criterio 1** Cambiar los montos y grabar recalcula los factores y guarda la fecha de modificación | `modificar_por_montos` (recalcula en la base) + `tr_calificacion_update` y `tr_bitacora_factor_update` | **HU08-K1** · **K6** (por la API, con `modificado_en` y versión nueva) · **K7** · **M1** | ✅ |
| RF-07 Modificar por factores; los montos quedan en null | `modificar_por_factores` | **HU08-K2** (y la suma 1,05 no cambia nada) · **K6** | ✅ |
| **RF-08 / Tabla 8** Modificar una oficial crea el ajuste de la corredora; la oficial no cambia | `obtener_ajuste` | **HU08-K3** (oficial intacta, Andrés la sigue viendo, mismo ajuste en la segunda vez) · **K6** · **M2** (Andrés sigue viendo la oficial) | ✅ |
| Adenda de D25, H-1: no se pisa un ajuste existente | `preparar_modificacion` + `exigir_ajuste_nuevo` | **HU08-K3 (H-1)** · **K6** (dos grabados a la vez sobre AIG: uno gana y el otro recibe `CALIFICACION_DESACTUALIZADA`) | ✅ |
| Adenda de D25, H-2: una llave ocupada no es un éxito vacío | `obtener_ajuste` | **HU08-K3 (H-2)** · **H13** | ✅ |
| **RF-09 / Criterio 2 / P6** Eliminar una a la vez, con confirmación y registro en la bitácora | `eliminar_calificacion` + `tr_bitacora_delete` + `DialogoEliminar` | **HU08-K5** (solo esa fila y sus 30 factores; DELETE con la foto) · **K6** · **K8** (foco en Cancelar) · **M3** | ✅ |
| Tabla 8: las oficiales no se eliminan | `OFICIAL_NO_SE_ELIMINA` + Eliminar deshabilitado | **HU08-K5** · **K6** · **K8** · **M2** | ✅ |
| **RF-10** Cada valor anterior y nuevo en la bitácora | Solo `UPDATE` de las filas que cambian (los triggers registran) | **HU08-K1** (3 UPDATE con anterior y nuevo; los factores sin cambio no registran) · **K6** | ✅ |
| D25 E-2 La llave no se edita | `CAMPO_NO_EDITABLE` + llave en modo lectura | **HU08-K4** (instrumento, corredora, origen y fecha) · break-ui | ✅ |
| D25 E-3 Control de concurrencia | `version` exacta (Z-3) | **HU08-K4** · **K6** (versión vieja) · **K7** (la versión viaja sin pasar por `Date`) | ✅ |
| D25 E-1 Solo el analista; otra corredora no ve ni toca | RLS sin cambios + `SOLO_ANALISTA` | **HU08-K4** (Jorge y Paula `42501`; Andrés `CALIFICACION_NO_ENCONTRADA`) · **K6** | ✅ |
| D25 E-6 Selección y estados de los botones | `seleccion.ts` | **K8** · break-ui (teclado, oficial, 375 px) | ✅ |
| D25 E-7 Grabar solo con un cambio válido; recargar si está desactualizada | `cambiosCabecera`, `montosCambiaron`, `factoresCambiaron` | **K7** · break-ui | ✅ |
| D25 E-8 Diálogo con datos y foco en Cancelar | `DialogoEliminar.tsx` | **K8** · break-ui | ✅ |
| **RNF-02** Ningún monto ni factor pasa por `Number` | Texto en todo el camino | **K7** (lee el código fuente) · I7 · J7 | ✅ |
| D20 G-10 Las páginas no importan `lib/supabase` | `fuenteMantencion.ts` | Regla de oxlint (lint 0) | ✅ |
| El ingreso no cambia (M1 a M3 de las HU-06 y HU-07 siguen válidas) | Modo `edicion` opcional | `npm test` (I8, J8 sin cambios) · break-ui de `pantalla=ingreso` | ✅ |

## 3. Calidad

| Control | Comando | Resultado |
|---|---|---|
| Ensayo revertido (27-nov) | migración + `pruebas_nube.sql` | 159/160 (solo HU07-J5, Z-1) → tras H-1, H-2 y Z-1: ✅ **163/163** |
| Despliegue (30-nov; aprobado por el Tech Lead en `14c1dad`, con el OK del usuario) | `db push --remote --dry-run` (solo `20261127120000`) → `db push --remote` | ✅ aplicada · las 12 funciones: `SECURITY INVOKER`, `search_path=public`, `EXECUTE` para `authenticated` y no para `anon` ni `PUBLIC` |
| Advisors | `db advisors --remote --type all --level info` | ✅ **22**, ninguno nuevo (dejó de salir `unused_index` de `ix_calif_creado_por`: el índice ahora se usa) |
| Base real | `npm run db:test` | ✅ **163/163** |
| Tipos | `npm run db:types` | ✅ +12 líneas |
| Pruebas de la app | `npm test` | ✅ **260/260** (236 previas + K7 y K8) · 21 archivos |
| Lint · tipos · build | `npm run lint` · `npm run typecheck` · `npm run build` | ✅ sin advertencias |
| Pruebas de API | `npm run test:api` | ✅ **44/44** (39 previas + 5 de K6) · sesiones 0 antes y después |
| gitleaks | `gitleaks dir` en cada archivo nuevo o cambiado | ✅ «no leaks found» |
| break-ui | `/_dev/peores-casos?pantalla=modificar` en escritorio y 375 px, tema oscuro | ✅ tras corregir B-1 y B-2 (§4) · sin errores en consola · 375 px sin desplazamiento horizontal, botones de 44 px |

**Lo que deja `test:api` en la nube (verificado el 30-nov):** el instrumento no inscrito `TAPIHU08` queda en el catálogo. K6 deja **38 registros de bitácora** por ejecución: TAPIHU08 (1 INSERT, 3 UPDATE por montos, 30 UPDATE por factores porque cada monto pasa a null, y 1 DELETE) y el ajuste de AIG de la carrera de H-1 (1 INSERT, 1 UPDATE y 1 DELETE). Las suites anteriores dejan **9** (antes 8: por Z-2, el ajuste de prueba de la HU-02 registra además el UPDATE de su descripción). Total: **47 por ejecución**. Las 8 calificaciones siguen iguales (`max(id)` 70951) y la oficial AIG no cambia.

## 3b. Pruebas manuales M1 a M3 (30-nov)

El usuario inició y cerró las sesiones de María y Andrés; el programador solo navegó y capturó, sin escribir credenciales. Navegador integrado, `http://localhost:5173`, contra la base en la nube. Se entró siempre desde la grilla, con clics y teclado reales. Antes de empezar: 8 calificaciones y la bitácora en 95 registros. **Cambio de orden respecto del Anexo:** M3 se hizo con María antes de pasar a Andrés (M2.3), para no pedir un inicio de sesión más.

| Paso | Resultado | Evidencia |
|---|---|---|
| **M1.1** María (Corredora X) selecciona **PRUEBAHU06** → Modificar. Abre la pestaña Montos con los montos guardados. Columna 9 → **64.161.879**, descripción → «Prueba manual HU-08 (M1 modificada)», **Calcular** y **Grabar** | F9 queda en 0,17400052 y F11 pasa a **0,30322516**. La grilla muestra «Calificación modificada · secuencia **100000897**» | [HU-08_M1_1_maria_modificada.jpg](evidencias/HU-08_M1_1_maria_modificada.jpg) |
| **M1.2** Vuelve a seleccionarla → Modificar | «**Última modificación: 30-11-2026 15:08**»; la descripción nueva; Grabar deshabilitado con «No hay cambios que grabar». Se sale con Cancelar | [HU-08_M1_2_maria_ultima_modificacion.jpg](evidencias/HU-08_M1_2_maria_ultima_modificacion.jpg) |
| **M2.1** Selecciona la oficial **AGG** | Eliminar deshabilitado; la nota dice «Es oficial de la Bolsa: al grabar se creará un ajuste de tu corredora. Las calificaciones oficiales de la Bolsa no se eliminan.» | [HU-08_M2_1_maria_oficial_seleccionada.jpg](evidencias/HU-08_M2_1_maria_oficial_seleccionada.jpg) |
| **M2.2** Modificar → aviso de ajuste; abre Factores (la oficial no tiene montos). F8 → **0,5** (suma 0,50000000) → **Grabar** | «Calificación modificada · secuencia 135010». La fila AGG de María queda con origen **Manual** | [HU-08_M2_2_maria_agg_manual.jpg](evidencias/HU-08_M2_2_maria_agg_manual.jpg) |
| **M3.1** Selecciona **PRUEBAHU07** → Eliminar | El diálogo muestra PRUEBAHU07 · 02-01-2025 · 100000951, «no se puede deshacer y queda registrada en la bitácora» y el **foco en Cancelar** | [HU-08_M3_1_maria_dialogo_eliminar.jpg](evidencias/HU-08_M3_1_maria_dialogo_eliminar.jpg) |
| **M3.2** Confirma | La fila desaparece (5 filas) con «Calificación eliminada · secuencia **100000951**»; sin selección, Modificar y Eliminar deshabilitados | [HU-08_M3_2_maria_eliminada.jpg](evidencias/HU-08_M3_2_maria_eliminada.jpg) |
| **M2.3** María sale; entra **Andrés** (Corredora Y) | «Filas 1–4 de 4»: ADP, ADPCL, AGG y AIG con origen **Sistema**; AGG con F8 **0,00000000**: la oficial no cambió. No ve PRUEBAHU06 | [HU-08_M2_3_andres_ve_oficial_agg.jpg](evidencias/HU-08_M2_3_andres_ve_oficial_agg.jpg) |

**Comprobación en la base (SQL de solo lectura) al cerrar:** `auth.sessions` = 0 y `sesiones_actividad` = 0. Hay **8 calificaciones** (PRUEBAHU07 eliminada y el ajuste nuevo de AGG, `id 71156`). La bitácora pasó de 95 a **101**, todos los registros de María:
- **M1** (70876): UPDATE de la descripción (anterior «Prueba manual HU-06 (M1 a M3)» → nueva), UPDATE de la columna 9 (monto 64161878 → 64161879) y UPDATE de la columna 11 (factor 0.30322517 → 0.30322516). Los factores que no cambiaron no dejaron registro. `modificado_en` = 30-11-2026 18:08:43 UTC.
- **M2** (ajuste 71156): UPDATE de la columna 8 (0 → 0.5) e INSERT del ajuste (origen MANUAL, `calificacion_oficial_id` 43, foto con F8 = 0.5, tomada al confirmar). La oficial 43 sigue con todos los factores en 0 y `modificado_en` null.
- **M3** (70951): DELETE con la **foto completa** (cabecera, factores 8, 9 y 11, descripción, instrumento y secuencia).

PRUEBAHU06 (modificada) y el ajuste de AGG quedan como datos de demostración (D25 E-9). gitleaks 8.30.1: «no leaks found» en las 7 capturas (`gitleaks dir`) y en el repositorio (`gitleaks detect`, 113 commits).

## 4. Hallazgos

| # | Severidad | Hallazgo | Resolución |
|---|---|---|---|
| H-1 | Alta (Tech Lead, revisión de la migración) | Modificar una oficial con el ajuste ya creado pisaba el ajuste sin comparar su versión. | `CALIFICACION_DESACTUALIZADA` sin escribir; `exigir_ajuste_nuevo` para la carrera. HU08-K3 y K6. |
| H-2 | Alta (Tech Lead, revisión de la migración) | Con la llave ocupada por una calificación propia que no es ajuste, `obtener_ajuste` devolvía null y la RPC respondía éxito sin escribir. | `CALIFICACION_DUPLICADA`. HU08-K3 y H13. |
| H-3 | Media (revisión propia, K7) | `traducirError` toma cualquier `42501` como `SOLO_ANALISTA`, y `OFICIAL_NO_SE_ELIMINA` usa `42501`. | `traducirErrorMantencion` lee el código del mensaje antes de delegar. K7. |
| B-1 | Media (break-ui) | Un error general al grabar («otra persona la cambió», con Recargar) quedaba bajo los 30 factores, fuera de la vista, y la nota junto a Grabar seguía diciendo «Listo para grabar». Afectaba también al ingreso. | El aviso recibe la vista y el foco después de pintarse (efecto en `IngresoCalificacionPage`). Verificado a 375 px. |
| B-2 | Media (break-ui) | Una descripción guardada de 200 caracteres que termina en espacio contaba como «cambiada» y habilitaba Grabar sin cambios. | Se comparan las dos recortadas. K7. |
| B-3 | — (break-ui, herramienta) | El selector fijo de `/_dev/peores-casos` tapa la barra de acciones a 375 px (igual que B-2 de la HU-06). | Solo existe en la ruta de desarrollo. |

Lo que break-ui no rompió: llave de 20 caracteres y secuencia 2.147.483.647 en modo lectura, descripción de 200, factor de actualización 1.234.567.890,12345678, montos de 10 dígitos con 8 decimales, «Última modificación» en hora de Chile, oficial con Eliminar deshabilitado y su explicación, ajuste con el aviso de que vuelve la oficial, selección con flechas, 375 px sin desborde y el formulario de ingreso sin cambios.

## 5. Contradicciones reportadas

Las de la migración (Z-1 a Z-6) están decididas en la adenda de D25 (`009bb60`): todas aceptadas.

| # | Contradicción | Qué hice | Qué se necesita |
|---|---|---|---|
| Z-7 | Una calificación con **todos los factores en cero** (hoy las oficiales 41 a 44 y el ajuste 432 de ADPCL) no se puede grabar si solo cambia la descripción: por factores, `validar_factores` responde `FACTORES_EN_CERO` (D24); por montos, `MONTOS_EN_CERO` (D23). D25 E-2 dice que la descripción se edita. | La pantalla lo muestra («Ingresa al menos un factor para grabar») y no graba. No toqué las reglas de la HU-06 ni de la HU-07. M2 cambia un factor, así que no le afecta. | Decidir si se acepta o si la modificación debe admitir factores en cero cuando ya estaban en cero. |
| Z-8 | La skill `pick-ui-library` no existe en el entorno (igual que en las HU-05 a HU-07). | Componentes nativos (`<input type="radio">`, `<dialog>`, `<dl>`), sin dependencias. | Informativa. |
| Z-9 | El encargo pide extraer lo común en componentes. | No dupliqué la página: el mismo componente `IngresoCalificacionPage` recibe `edicion` y `ModificarCalificacionPage` solo carga la fila. No partí el formulario en más componentes para no tocar el flujo del ingreso, que debía quedar igual. | Confirmar. |
| Z-10 | Al modificar por factores una fila que tenía montos, la bitácora registra un UPDATE por cada una de las 30 columnas (cada monto pasa a null). | Es lo que pide E-3 (solo UPDATE y los triggers registran cada valor anterior y nuevo). Lo anoté en K6. | Informativa. |

### 5.1 Desviaciones del prototipo (pantallas 13, 15, 16 y 15b)

| Desviación | Motivo |
|---|---|
| Modificar es una página (`/calificaciones/:id/modificar`), no un diálogo sobre la grilla. | D25 E-7. |
| Los botones Modificar y Eliminar van arriba, junto a «Ingresar calificación»; no están Copiar ni las cargas. | D25 E-6; Copiar es la HU-10 y las cargas, la HU-11. |
| La llave se muestra en campos de solo lectura, no en una franja resumen. | Reutiliza el formulario de la HU-06 y la HU-07. |
| El aviso de ajuste de una oficial es informativo (azul), no de advertencia (naranja). | `Aviso` tiene los tonos error e informativo. |
| El diálogo de eliminación tiene título genérico, sin ícono, y muestra instrumento, fecha y secuencia en una lista. | D25 E-8 (datos y texto pedidos). |
| El botón dice «Grabar», no «Guardar». | Igual que el ingreso (HU-06 y HU-07). |

## 6. Pendientes

| ID | Pendiente | Responsable | Bloquea DoD |
|---|---|---|---|
| P-1 | ~~M1 a M3 con el inicio de sesión del usuario.~~ **Cerrado el 30-nov** (§3b). | Usuario + programador | — |
| P-2 | Decidir Z-7 y Z-9. | Tech Lead | No |
| P-3 | Revisión de pares de la E2 (D15). | Equipo | Al cierre de E2 |
| P-4 | `git push`, al cerrar la HU. | Tech Lead, con el OK del usuario | — |

## 7. Definition of Done

| Criterio | Estado |
|---|---|
| Criterios 1 y 2, la regla de la oficial (Tabla 8) y P6, con evidencia en la base, la API y la pantalla | ✅ base · ✅ API · ✅ pantalla (M1 a M3) |
| HU08-K1 a K5, K6 a K8 y M1 a M3 en verde, sin regresiones; las pruebas de `ajustar_calificacion_oficial` y de las HU-06 y HU-07 sin cambios | ✅ K1 a K8 · ✅ M1 a M3 · db:test 163/163 (solo HU07-J5 cambió, Z-1), test 260/260, test:api 44/44 |
| La bitácora registra cada valor anterior y nuevo (RF-10) y la eliminación guarda la foto | ✅ (HU08-K1, K5 y K6) |
| La matriz RLS no cambia y la oficial nunca se modifica ni se elimina desde la corredora | ✅ (HU08-K3, K5 y K6) |
| Documentación: auditoría, tipos regenerados y README | ✅ |
| Revisión de pares de la E2 | Abierta según D15 |

## Anexo · Pasos de M1 a M3 (inicia sesión el usuario, el programador navega y captura; hechos el 30-nov, §3b)

Antes: el servidor de desarrollo corre en `http://localhost:5173` y `auth.sessions` está en 0. El usuario inicia sesión como **María** en el navegador integrado. Se entra siempre desde la grilla.

**M1 · Criterio 1**
1. En la grilla (Acciones · Todos · 2025), seleccionar **PRUEBAHU06** y pulsar **Modificar**.
2. En la pestaña Montos, cambiar la columna 9 a **64.161.879** y la descripción; pulsar **Calcular** y **Grabar**. La grilla muestra «Calificación modificada · secuencia 100000897». **Captura 1.**
3. Volver a seleccionarla y pulsar Modificar: se ve la nueva «Última modificación». **Captura 2.** Salir con Cancelar.

**M2 · Oficial**
1. Seleccionar la oficial **AGG**: Eliminar está deshabilitado y la nota lo explica; Modificar avisa que se creará un ajuste. **Captura 3.**
2. Pulsar Modificar, cambiar un factor (suma ≤ 1) en la pestaña Factores y Grabar. La fila AGG de María queda con origen Manual. **Captura 4.**
3. María cierra sesión y el usuario inicia la de **Andrés**: en la grilla, AGG sigue con origen Sistema y sus factores sin cambios. Andrés cierra sesión y vuelve a entrar María para M3. **Captura 4b.**

**M3 · Criterio 2**
1. Seleccionar **PRUEBAHU07** y pulsar **Eliminar**: el diálogo muestra sus datos con el foco en Cancelar. **Captura 5.**
2. Confirmar: la fila desaparece con «Calificación eliminada · secuencia 100000951» y, sin selección, Modificar y Eliminar quedan deshabilitados. **Captura 6.**
3. María cierra sesión. El programador verifica con SQL de solo lectura: los UPDATE de M1 y M2 con valores anteriores y nuevos, el DELETE de M3 con la foto completa, y `auth.sessions` y `sesiones_actividad` en 0. Corre gitleaks antes del commit de las capturas.
