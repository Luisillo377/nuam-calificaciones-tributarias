# Auditoría · HU-10 Copiar una calificación como base

| Campo | Valor |
|---|---|
| Historia | HU-10 · *Como analista tributario, quiero copiar una calificación existente como base de una nueva, para no ingresar de nuevo los mismos datos.* |
| Jira | **NUAM-30** (subtareas **NUAM-68** T2, la base rechaza la llave de una oficial, y **NUAM-58** T1, botón Copiar con nueva secuencia) |
| Épica / Sprint | E2 · Sprint 3 · 3 pts · Could |
| Requisitos | Plan de pruebas §4, fila HU-10 («formulario con los datos copiados y secuencia nueva») · **RF-04** (secuencia) · **RF-06** (factores) · **RF-09** (lo local manda sobre la Bolsa) · **RF-10** (bitácora), según la numeración del informe U1 |
| Encargo / decisiones | `docs/03_construccion/encargos/HU-10_copiar_calificacion.md` · **D28** (C-1 a C-9) y sus adendas 1 a 4 · D23 M-4 y M-5 · D24 · D25 E-6 y E-7 · Z-13 de D27 |
| Supuesto | **S-10 (para el cliente):** la regla de Copiar (D28 C-1 a C-9 y sus 4 escenarios) la propuso el equipo, porque el cliente no la ha definido (hallazgo 9 del informe EV2). Debe confirmarse en la próxima revisión. |
| Fecha | 3-dic-2026 |
| Estado | **T2 aplicada en Supabase el 3-dic** (migración `20261203120000`, aprobada en la adenda 1 de D28 y aplicada en la adenda 2, con el OK del usuario; `db:test` 173/173). **T1 construida** con break-ui. **C1, C2 y C3 en verde** (C2 con la decisión de Z-4 de la adenda 3: María escribe F8 = 1 antes de grabar la copia de AIG). **M1 a M3 en verde** (3-dic, con el guion de la adenda 4; el usuario solo inició sesión y el programador hizo los clics y las capturas, §3b). Z-1 a Z-6 decididas. La nube quedó con 10 calificaciones y 0 sesiones. Queda la revisión de pares de la E2 y el `git push`. |
| Deuda técnica | **Ninguna.** |

## 1. Alcance

| Tarea | Estado | Dónde |
|---|---|---|
| T2 · `privado.preparar_calificacion` rechaza la llave de una oficial (C-6) | ✅ aplicada | `supabase/migrations/20261203120000_ingreso_rechaza_llave_oficial.sql`. `CREATE OR REPLACE` con la misma firma, `SECURITY INVOKER`, `search_path=public` y permisos (`REVOKE` a `PUBLIC` y `anon`, `EXECUTE` a `authenticated`). Después del duplicado propio, que no cambia, busca una fila con la misma llave y `corredor_id IS NULL` y responde `CALIFICACION_OFICIAL_EXISTE` (SQLSTATE `22023`) con el texto de C-6. Tipos sin cambios |
| T2 · quién llama a `preparar_calificacion` | ✅ verificado | `pg_proc` y las migraciones (3-dic): solo `public.ingresar_por_montos` y `public.ingresar_por_factores`, las dos `SECURITY INVOKER`. La carga por CSV y las funciones de modificar no la usan. Queda escrito en la cabecera de la migración |
| T1 · `seleccion.ts` | ✅ | `estadoAcciones` agrega `copiar`: sin selección, deshabilitado con `NOTA_SIN_SELECCION`; con cualquier fila (propia, ajuste, de archivo u oficial), habilitado con «Copiar `<instrumento · fecha>` como base de una calificación nueva.» |
| T1 · botón **Copiar** en `CalificacionesPage.tsx` | ✅ | Entre Modificar y Eliminar, solo para el analista. Lleva a `/calificaciones/:id/copiar`. Su nota se anuncia con `aria-describedby` en un texto `sr-only` propio (§5.1) |
| T1 · ruta `/calificaciones/:id/copiar` | ✅ nueva | `App.tsx`, con `SoloRoles ['analista']`. `CopiarCalificacionPage.tsx` sigue el patrón de `ModificarCalificacionPage`: id inválido → vuelve a la grilla; carga con `cargarCalificacion`; si llega `ajusteId`, abre la copia de ese ajuste; si la fila no existe o no se puede ver, el aviso de siempre y «Volver a la grilla» |
| T1 · modo `copia` en `IngresoCalificacionPage.tsx` | ✅ | Sin duplicar la página: prop `copia`. Los valores iniciales salen de `valoresParaCopia`; la llave se puede editar; el mercado copiado no se reemplaza por el del catálogo; Grabar usa el ingreso normal (`grabar` después de Calcular, o `grabarPorFactores`); «Se asigna al grabar» si el instrumento no está inscrito. Título «Copiar calificación» y bajo él «Copia de `<instrumento · fecha · secuencia>`. Se grabará como una calificación nueva de tu corredora.» |
| T1 · `app/src/calificaciones/copia.ts` | ✅ nuevo | `valoresParaCopia` (cabecera sin secuencia; Montos con los montos si la fila tiene alguno no nulo; si no, Factores con los 30 factores), `tieneMontos`, `textoCopiaDe` e `idDeRuta` |
| T1 · `traducirError` | ✅ | `CALIFICACION_OFICIAL_EXISTE` → error **general** con el texto exacto de C-6 (`MENSAJE_OFICIAL_EXISTE`), igual que `CALIFICACION_DUPLICADA`, que también es general |
| break-ui | ✅ | Pantalla `copiar` en `/_dev/peores-casos` (fila con montos; en el peor caso, la de llave al límite) y la ruta de Copiar en la pantalla `modificar` |
| Pruebas | ✅ C1, C2 y C3 | `pruebas_nube.sql` (HU10-C1 a–e), `app/src/api/copia.apitest.ts` (C2), `app/src/calificaciones/copia.test.ts` (C3) |
| Documentación | ✅ | Esta auditoría. README sin cambios: no cambió ningún comando |

## 2. Trazabilidad

| Requisito / criterio | Implementación | Prueba | Resultado |
|---|---|---|---|
| **Escenario 1 (S-10)** Copiar abre el formulario con los datos copiados y la secuencia vacía, o «Se asigna al grabar» si no está inscrito | `valoresParaCopia` + modo `copia` | **C3** · break-ui (Montos y Factores) · **M1** · **M2** | ✅ C3, break-ui, M1.2 y M2.1 |
| **Escenario 2 (S-10)** Con una secuencia nueva se crea una calificación Manual de la corredora y la original no cambia | Ingreso normal (`ingresar_por_*`) | **HU10-C1e** · **C2 (a)** · **M1** · **M2** | ✅ C1e, C2 (a), M1.3 y M2.3 |
| **Escenario 3 (S-10)** Con la llave de una propia o de una oficial no se graba y se explica por qué | C-6 en `preparar_calificacion` + `traducirError` | **HU10-C1a–c** · **C2 (c)** · **C3** · **M2** | ✅ C1, C2 (c), C3 y M2.2 |
| **Escenario 4 (S-10)** Sin selección, Copiar deshabilitado; auditor y administrador no ven el botón | `estadoAcciones` + `esAnalista` + `SoloRoles` | **C3** · break-ui (auditor) · **M3** | ✅ C3, break-ui, M3.1 y M3.2 |
| C-3 La copia nunca es un ajuste ni cambia la fila copiada | Ingreso normal, sin `calificacion_oficial_id` | **HU10-C1e** (30 factores de la oficial iguales) · **C2 (a)** (la copia sin vínculo, la oficial con sus 30 factores y su versión iguales) | ✅ |
| C-5 Instrumento no inscrito → secuencia nueva, nunca choca | `seq_evento_no_inscrito` (D23 M-4) | **HU10-C1d** · break-ui | ✅ |
| C-6 El ingreso manual (HU-06, HU-07 y HU-10) no graba la llave de una oficial | Migración `20261203120000` | **HU10-C1a/b** (también en minúsculas y con espacios) · **C2 (c)** | ✅ |
| RF-09 La grilla no muestra dos filas con la misma llave | C-6 | **HU10-C1a/b** (sin filas nuevas) | ✅ |
| RF-10 El alta queda como INSERT con origen MANUAL (C-8) | Triggers existentes | **C2 (a)** y **(d)** (1 INSERT y 1 DELETE por ejecución) | ✅ (bitácora +2 por C2, §3a) |
| Aislamiento: Andrés no ve la copia de María | RLS sin cambios | **C2 (b)** | ✅ |
| Accesibilidad: nota con `aria-describedby`, sin desplazamiento horizontal a 375 px, sin paradas de tabulación de más | Botón + texto `sr-only` | **C3** (lee el código) · break-ui (375 px) | ✅ |
| RNF-02 Ningún monto ni factor pasa por `Number` | `montosDesde` / `factoresDesde` / `construirFactores` | **C3** (valores exactos) | ✅ |

## 3. Calidad

| Control | Comando | Resultado |
|---|---|---|
| Ensayo revertido | migración + `pruebas_nube.sql` | ✅ **173/173** (168 previas + 5 de HU10-C1). Sin la migración, 171/173: la llave de la oficial se grababa (adenda 1) |
| Despliegue (3-dic; aprobado en la adenda 1, con el OK del usuario) | `db push --remote --dry-run` (solo `20261203120000`) → `db push --remote --yes` | ✅ aplicada (adenda 2) |
| Base real | `npm run db:test` | ✅ **173/173** (adenda 2) |
| Advisors | `get_advisors` security y performance | ✅ **19** (12 de seguridad y 7 de rendimiento), los mismos de antes; ninguno nuevo |
| Pruebas de la app | `npm test` | ✅ **303/303** (289 previas + 14 de C3) |
| Lint · tipos · build | `npm run lint` · `npm run typecheck` · `npm run build` | ✅ sin advertencias |
| Pruebas de API | `npm run test:api` | ✅ **52 pasan y 2 omitidas** (3-dic, adenda 3): las 48 previas y las 4 de C2; las 2 omitidas son las de medición, como siempre. Antes de la adenda 3 daba 49 pasan y 3 fallan (Z-4). C2 (a) compara los 30 factores que trae el formulario con los de la fila 44 en la base (no con un valor fijo), escribe F8 = 1 y la secuencia 900010 y graba con `grabarPorFactores`. Sesiones 0 antes y después |
| gitleaks | `gitleaks dir` en cada archivo nuevo o cambiado | ✅ «no leaks found» |
| break-ui | `/_dev/peores-casos?pantalla=copiar` y `?pantalla=modificar`, en escritorio y 375 px | ✅ sin hallazgos que corregir (§4) · sin errores en consola |

### 3a. Lo que queda en la nube

- Estado al 3-dic, después del `test:api` de la adenda 3 (SQL de solo lectura): **10 calificaciones**, `auth.sessions` = **0**, `sesiones_actividad` = **0**, ninguna fila con la secuencia 900010 y bitácora en **60.484** (+53 desde 60.431: 51 de las pruebas previas y 2 de C2).
- Estado al 3-dic, después de M1 a M3 (SQL de solo lectura): **10 calificaciones**, ninguna fila de M1 o M2 (ids 133073, 133074 y 133075; secuencias 100001465, 100001466 y 900010), `auth.sessions` = **0**, `sesiones_actividad` = **0**, la oficial 44 sin modificar y bitácora en **60.490** (+6: los 3 INSERT y los 3 DELETE de María).
- Cada ejecución de C2 deja **1 INSERT y 1 DELETE** de María en la bitácora (la copia se crea y se borra) y la oficial AIG (44) sin cambios.
- HU10-C1 corre dentro de la transacción revertida de `db:test` y no deja nada.

## 3b. Pruebas manuales M1 a M3 (las hace el usuario)

Hechas el 3-dic con el guion de la adenda 4 de D28. El usuario solo inició las sesiones de María y Jorge en la pantalla de inicio; el programador hizo los clics, los cierres de sesión y las capturas, sin leer `.env.test.local`, sin escribir contraseñas y sin tokens. Navegador integrado, `http://localhost:5173` contra la nube. Antes de empezar: 10 calificaciones, 0 sesiones y ninguna fila con la secuencia 900010 (C2 ya había borrado su copia). Las capturas están en `evidencias/` y ninguna muestra una contraseña ni un código.

| Paso | Qué se hizo | Resultado | Evidencia |
|---|---|---|---|
| **M1.1** ✅ | María (Corredora X) pulsó «Ingresar calificación», pestaña Montos: PRUEBAHU06, fecha 02-02-2025, descripción «PRUEBA HU10 M1», montos 8 = 1.000.000 y 11 = 500.000. Calcular (F8 0,66666667 y F11 0,33333333) y Grabar | «Calificación grabada · secuencia 100001465» (id 133073; la asignó la base porque PRUEBAHU06 no está inscrito) | `HU-10_M1_1_maria_ingreso_montos.jpg` |
| **M1.2** ✅ | La seleccionó en la grilla y pulsó **Copiar** | «Copiar calificación», «Copia de PRUEBAHU06 · 02-02-2025 · 100001465. Se grabará como una calificación nueva de tu corredora.», pestaña **Montos** con 1.000.000 y 500.000 copiados y la secuencia en «Se asigna al grabar» | `HU-10_M1_2_maria_copia_montos.jpg` |
| **M1.3** ✅ | Calcular y Grabar | «Calificación grabada · secuencia 100001466» (id 133074); en la grilla, las dos PRUEBAHU06 como «Manual» con secuencias distintas | `HU-10_M1_3_maria_grilla_copia.jpg` |
| **M2.1** ✅ | María seleccionó la oficial AIG (31-03-2025, 134636) y pulsó **Copiar** | «Copia de AIG · 31-03-2025 · 134636…», pestaña **Factores** con los 30 factores de la oficial (en cero, Z-4b), «Instrumento inscrito.» y la secuencia vacía | `HU-10_M2_1_maria_copia_aig.jpg` |
| **M2.2** ✅ | Escribió **F8 = 1,00000000** y la secuencia **134636**, y pulsó Grabar | El mensaje de C-6 bajo el formulario: «Ya existe una calificación oficial de la Bolsa con ese ejercicio, instrumento, fecha de pago y secuencia. Para ajustarla, selecciónala en la grilla y usa Modificar.» No se grabó nada (SQL: 12 calificaciones, las 10 más las 2 de M1, y una sola AIG del 31-03-2025) | `HU-10_M2_2_maria_mensaje_c6.jpg` |
| **M2.3** ✅ | Cambió la secuencia a **900010** y grabó | «Calificación grabada · secuencia 900010»; en la grilla, la copia de AIG como «Manual» y la oficial 134636 como «Sistema». SQL: la copia (id 133075) es MANUAL, de Corredora X, sin `calificacion_oficial_id` y con F8 = 1.00000000; la oficial 44 sigue con sus 30 factores en cero y `modificado_en` nulo | `HU-10_M2_3_maria_graba_copia.jpg` |
| **M3.1** ✅ | Sin selección | Modificar, Copiar y Eliminar deshabilitados; «Selecciona una calificación de la grilla.» | `HU-10_M3_1_sin_seleccion.jpg` |
| **M3.2** ✅ | María salió; entró **Jorge** (auditor) | Vista de solo lectura, sin Copiar ni ningún otro botón de acción | `HU-10_M3_2_jorge_sin_copiar.jpg` |
| **M3.3** ✅ | Jorge salió; volvió **María** y **eliminó con Eliminar** las 3 filas: 100001466, 100001465 y 900010 | El diálogo pide confirmar y dice que no se puede deshacer; «Calificación eliminada · secuencia …» en cada una; la grilla AC 2025 de María vuelve a 7 filas | `HU-10_M3_3_maria_elimina.jpg` · `HU-10_M3_3_maria_grilla_final.jpg` |
| Cierre ✅ | María salió | SQL de solo lectura: 10 calificaciones, ninguna fila de M1 o M2, `auth.sessions` = 0 y `sesiones_actividad` = 0 (§3a) | — |

## 4. Hallazgos

Sin hallazgos que corregir en break-ui. Lo que se probó y resistió:
- **Peor caso** (llave al límite CFIMBIDEUDALATAMCLP2 · 2147483647, descripción de 200 caracteres, ISFUT, factor de actualización 1.234.567.890,12345678, monto 9.999.999.999,99999999 y 0,00000001, y un catálogo cuyo primer mercado no es el de la fila): todo se copia exacto, el mercado sigue siendo el de la fila y el subtítulo largo se ajusta a 375 px sin desplazamiento horizontal. Grabar muestra el error general de duplicada bajo los campos.
- **Montos:** abre en Montos con los 3 montos y «Se asigna al grabar»; Grabar se habilita solo después de Calcular; al grabar vuelve a la grilla con «Calificación grabada · secuencia …».
- **Oficial sin montos:** abre en Factores, y con todos los factores en cero Grabar queda deshabilitado con «Ingresa al menos un factor para grabar.» (es la regla de la HU-07; ver Z-4 y Z-6).
- **Empty** (no existe o no se puede ver) y **Error** (red): título «Copiar calificación», el aviso de siempre y «Volver a la grilla».
- **Grilla a 375 px:** Modificar, Copiar y Eliminar en una línea; Copiar anuncia «Copiar `<instrumento · fecha>` como base de una calificación nueva.»; el auditor no ve el botón.
- Sin errores en consola.

## 5. Contradicciones reportadas

| # | Contradicción | Qué hice | Qué se necesita |
|---|---|---|---|
| Z-1 a Z-3 | Las de la migración (orden de K3 y H13, el caso inverso y la María ficticia de C1). | — | ✅ **Decididas en la adenda 1 de D28.** |
| **Z-4** | **C2 (a) y M2 piden grabar la copia de la oficial AIG, pero AIG (y las otras 3 oficiales de la nube: ADP, ADPCL y AGG) tiene sus 30 factores en 0** (SQL de solo lectura del 3-dic). Copiarla tal cual no se puede grabar: la base responde `FACTORES_EN_CERO` (regla de la HU-07, D24) y la pantalla deja Grabar deshabilitado con «Ingresa al menos un factor para grabar.». Por eso fallan C2 (a), y en cascada (b) y (d), y M2 no se puede seguir como está escrito. C2 (c) sí pasa: C-6 se revisa antes que los factores. HU10-C1e pasó porque la prueba escribe sus propios factores (0,6 y 0,4). | Nada: lo reporto. C2 quedó escrito tal como lo pide el encargo, y no cambié datos de la nube ni la prueba. | Decidir: **(a)** en C2 (a) y en M2, María escribe un factor antes de grabar (por ejemplo F8 = 1,00000000), como haría un analista; se sigue copiando una oficial, y la copia sin vínculo y la oficial igual se comprueban igual; **(b)** C2 (a) y M2 copian una fila con factores, como el ajuste ADP 170 (F8 0,6 y F11 0,4), y la oficial AIG se usa solo para el mensaje de C-6; o **(c)** otra regla. Recomiendo **(a)**: mantiene el caso «copiar una oficial» que pide C-2 y no depende de los datos de demostración. | ✅ **Decidida en la adenda 3 de D28: (a).** C2 (a) compara los factores del formulario con los de la base, escribe F8 = 1 y graba con 900010; M2 se reescribió (§3b). C2 en verde. |
| Z-4b | Que las 4 oficiales de demostración tengan los 30 factores en cero. | — | Informativa (adenda 3): son datos de demostración y su corrección es de la HU-14. |
| Z-5 | K8 (`seleccion.test.ts`, HU-08) pasó de `toEqual` a `toMatchObject` al agregar `copiar` (§5.1). | — | ✅ **Aceptada en la adenda 3 de D28.** |
| **Z-6** | **Nueva (adenda 3).** El guion de M2 pide que María intente grabar con la secuencia 134636 y vea el mensaje de C-6 **antes** de escribir F8 = 1. En la pantalla no se puede: con los 30 factores en cero Grabar queda deshabilitado con «Ingresa al menos un factor para grabar.» (HU-07), y el mensaje de C-6 solo llega al grabar. C2 (c) sí lo comprueba sin factores, porque llama a la API directo y la base revisa C-6 antes que los factores. | Nada: escribí M2 en el orden pedido y lo marqué en M2.2. | Decidir el orden de M2: **(a)** María escribe F8 = 1,00000000 primero, intenta con 134636 (ve C-6) y después cambia a 900010 y graba; o **(b)** otro. Recomiendo **(a)**: es el mismo recorrido con un paso antes y muestra los dos resultados en pantalla. | ✅ **Decidida en la adenda 4 de D28: (a).** M2 se hizo en ese orden (§3b). |

### 5.1 Notas y desviaciones

| Nota | Motivo |
|---|---|
| K8 (`seleccion.test.ts`, HU-08) comparaba el objeto completo de `estadoAcciones(null)` con `toEqual`; al agregar `copiar` fallaba. Ahora usa `toMatchObject`, con los mismos valores de Modificar y Eliminar. | Lo que prueba no cambia; `copiar` se prueba en `copia.test.ts`. Es el mismo criterio que B-4 de D27 y Z-1 de la adenda 1 de D28. Aceptado como Z-5 en la adenda 3. |
| La skill `pick-ui-library` no existe en el entorno (igual que en las HU-05 a HU-11). | Sin componentes nuevos de terceros: un `<button>` y la página que reutiliza el formulario. Antes figuraba como Z-5; se movió aquí para usar la numeración de la adenda 3. |
| Con montos, la copia abre Montos y deja la pestaña Factores vacía; sin montos, abre Factores y deja Montos vacía. | C-4 al pie de la letra. Desde Montos, «Corregir factores» llena Factores después de Calcular, como en la HU-06. |
| La nota de Copiar se anuncia en un texto `sr-only` propio y no en la nota visible compartida. | La nota visible ya dice qué fila está seleccionada; repetir ahí la nota de Copiar la alargaba en cada selección. El lector de pantalla la anuncia al enfocar el botón, como pide el encargo. |
| `CALIFICACION_OFICIAL_EXISTE` es un error general y no del campo secuencia. | El encargo lo pide así si `CALIFICACION_DUPLICADA` es general, y lo es. |
| En la ruta de desarrollo se agregó la pantalla `copiar` y, en `modificar`, las rutas de Copiar y de Ingresar. | Solo para break-ui; no se incluye en producción. |

## 6. Pendientes

| ID | Pendiente | Responsable | Bloquea DoD |
|---|---|---|---|
| P-1 | ~~Decidir el orden de M2 (Z-6).~~ Decidido en la adenda 4. | Tech Lead | ✅ |
| P-2 | ~~M1 a M3 (§3b) y limpieza de la nube.~~ Hechos el 3-dic: 10 calificaciones y 0 sesiones. | Usuario + programador | ✅ |
| P-3 | Revisión de pares de la E2 (D15). | Equipo | Al cierre de E2 |
| P-4 | `git push`, al cerrar la HU. | Tech Lead, con el OK del usuario | — |

## 7. Definition of Done

| Criterio | Estado |
|---|---|
| Los 4 escenarios de D28 demostrados en la base, la API y la pantalla | ✅ base (C1) · ✅ API (C2) · ✅ pantalla (M1 a M3) |
| El ingreso manual (HU-06, HU-07 y HU-10) ya no graba la llave de una oficial, y las pruebas previas siguen en verde | ✅ db:test 173/173 · test 303/303 · test:api 52 + 2 omitidas |
| La copia nunca es un ajuste y nunca cambia la fila copiada | ✅ C1e, C2 (a) y M2.3 |
| La nube queda sin restos: 10 calificaciones y 0 sesiones | ✅ al 3-dic, después de M1 a M3 |
| Documentación: esta auditoría, con S-10 anotado | ✅ |
| Revisión de pares de la E2 | Abierta según D15 |
