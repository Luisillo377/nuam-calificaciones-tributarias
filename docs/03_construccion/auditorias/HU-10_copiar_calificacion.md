# Auditoría · HU-10 Copiar una calificación como base

| Campo | Valor |
|---|---|
| Historia | HU-10 · *Como analista tributario, quiero copiar una calificación existente como base de una nueva, para no ingresar de nuevo los mismos datos.* |
| Jira | **NUAM-30** (subtareas **NUAM-68** T2, la base rechaza la llave de una oficial, y **NUAM-58** T1, botón Copiar con nueva secuencia) |
| Épica / Sprint | E2 · Sprint 3 · 3 pts · Could |
| Requisitos | Plan de pruebas §4, fila HU-10 («formulario con los datos copiados y secuencia nueva») · **RF-04** (secuencia) · **RF-06** (factores) · **RF-09** (lo local manda sobre la Bolsa) · **RF-10** (bitácora), según la numeración del informe U1 |
| Encargo / decisiones | `docs/03_construccion/encargos/HU-10_copiar_calificacion.md` · **D28** (C-1 a C-9) y sus adendas 1 y 2 · D23 M-4 y M-5 · D24 · D25 E-6 y E-7 · Z-13 de D27 |
| Supuesto | **S-10 (para el cliente):** la regla de Copiar (D28 C-1 a C-9 y sus 4 escenarios) la propuso el equipo, porque el cliente no la ha definido (hallazgo 9 del informe EV2). Debe confirmarse en la próxima revisión. |
| Fecha | 3-dic-2026 |
| Estado | **T2 aplicada en Supabase el 3-dic** (migración `20261203120000`, aprobada en la adenda 1 de D28 y aplicada en la adenda 2, con el OK del usuario; `db:test` 173/173). **T1 construida** con break-ui. **C1 y C3 en verde.** **C2 (a), (b) y (d) fallan, y M2 no se puede hacer tal como está escrito,** por la contradicción **Z-4** (§5): las 4 oficiales de la nube tienen sus 30 factores en cero. Espero la decisión del Tech Lead. M1 a M3 los hace el usuario (§3b). |
| Deuda técnica | **Ninguna** fuera de lo que espera la decisión de Z-4. |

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
| Pruebas | ✅ C1 y C3 · ⏳ C2 | `pruebas_nube.sql` (HU10-C1 a–e), `app/src/api/copia.apitest.ts` (C2), `app/src/calificaciones/copia.test.ts` (C3) |
| Documentación | ✅ | Esta auditoría. README sin cambios: no cambió ningún comando |

## 2. Trazabilidad

| Requisito / criterio | Implementación | Prueba | Resultado |
|---|---|---|---|
| **Escenario 1 (S-10)** Copiar abre el formulario con los datos copiados y la secuencia vacía, o «Se asigna al grabar» si no está inscrito | `valoresParaCopia` + modo `copia` | **C3** · break-ui (Montos y Factores) · **M1** · **M2** | ✅ C3 y break-ui · ⏳ M1 y M2 |
| **Escenario 2 (S-10)** Con una secuencia nueva se crea una calificación Manual de la corredora y la original no cambia | Ingreso normal (`ingresar_por_*`) | **HU10-C1e** · **C2 (a)** · **M1** · **M2** | ✅ C1e · ❌ C2 (a) por Z-4 · ⏳ M1 · ⏳ M2 (Z-4) |
| **Escenario 3 (S-10)** Con la llave de una propia o de una oficial no se graba y se explica por qué | C-6 en `preparar_calificacion` + `traducirError` | **HU10-C1a–c** · **C2 (c)** · **C3** · **M2** | ✅ C1, C2 (c) y C3 · ⏳ M2 (Z-4) |
| **Escenario 4 (S-10)** Sin selección, Copiar deshabilitado; auditor y administrador no ven el botón | `estadoAcciones` + `esAnalista` + `SoloRoles` | **C3** · break-ui (auditor) · **M3** | ✅ C3 y break-ui · ⏳ M3 |
| C-3 La copia nunca es un ajuste ni cambia la fila copiada | Ingreso normal, sin `calificacion_oficial_id` | **HU10-C1e** (30 factores de la oficial iguales) · **C2 (a)** | ✅ C1e · ❌ C2 (a) por Z-4 |
| C-5 Instrumento no inscrito → secuencia nueva, nunca choca | `seq_evento_no_inscrito` (D23 M-4) | **HU10-C1d** · break-ui | ✅ |
| C-6 El ingreso manual (HU-06, HU-07 y HU-10) no graba la llave de una oficial | Migración `20261203120000` | **HU10-C1a/b** (también en minúsculas y con espacios) · **C2 (c)** | ✅ |
| RF-09 La grilla no muestra dos filas con la misma llave | C-6 | **HU10-C1a/b** (sin filas nuevas) | ✅ |
| RF-10 El alta queda como INSERT con origen MANUAL (C-8) | Triggers existentes | **C2 (a)** y **(d)** (1 INSERT y 1 DELETE por ejecución) | ⏳ (Z-4) |
| Aislamiento: Andrés no ve la copia de María | RLS sin cambios | **C2 (b)** | ⏳ (Z-4) |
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
| Pruebas de API | `npm run test:api` | ❌ **49 pasan, 3 fallan y 2 omitidas** (3-dic). Las 48 previas pasan, y de C2 pasa (c). (a), (b) y (d) fallan por **Z-4**: `FACTORES_EN_CERO` al grabar la copia de AIG. Sesiones 0 antes y después |
| gitleaks | `gitleaks dir` en cada archivo nuevo o cambiado | ✅ «no leaks found» |
| break-ui | `/_dev/peores-casos?pantalla=copiar` y `?pantalla=modificar`, en escritorio y 375 px | ✅ sin hallazgos que corregir (§4) · sin errores en consola |

### 3a. Lo que queda en la nube

- Estado al 3-dic, después de `test:api`: **10 calificaciones**, `auth.sessions` = **0**, `sesiones_actividad` = **0**, ninguna fila con la secuencia 900010 y bitácora en **60.431** (+51 por la ejecución de `test:api`, de las pruebas previas; C2 no grabó nada porque falló antes).
- Cuando C2 (a) pase, cada ejecución de C2 dejará **1 INSERT y 1 DELETE** de María en la bitácora (la copia se crea y se borra) y la oficial AIG (44) sin cambios.
- HU10-C1 corre dentro de la transacción revertida de `db:test` y no deja nada.

## 3b. Pruebas manuales M1 a M3 (las hace el usuario)

El usuario inicia y cierra las sesiones de María, Andrés y Jorge; el programador solo navega y captura, sin escribir credenciales. Navegador integrado, `http://localhost:5173` contra la nube. Antes de empezar: 10 calificaciones y 0 sesiones.

| Paso | Qué hacer | Qué se espera | Evidencia |
|---|---|---|---|
| **M1.1** | María (Corredora X) pulsa «Ingresar calificación», pestaña Montos: PRUEBAHU06, fecha **02-02-2025**, descripción «PRUEBA HU10 M1», montos ficticios (por ejemplo 8 = 1.000.000 y 11 = 500.000). Calcular y Grabar | «Calificación grabada · secuencia N» (la asigna la base: PRUEBAHU06 no está inscrito) | `HU-10_M1_1_maria_ingreso_montos.jpg` |
| **M1.2** | La selecciona en la grilla y pulsa **Copiar** | «Copiar calificación», «Copia de PRUEBAHU06 · 02-02-2025 · N…», pestaña **Montos** con los montos copiados y la secuencia en «Se asigna al grabar» | `HU-10_M1_2_maria_copia_montos.jpg` |
| **M1.3** | Calcular y Grabar | La copia aparece en la grilla como «Manual», con otra secuencia | `HU-10_M1_3_maria_grilla_copia.jpg` |
| **M2** ⏳ | María selecciona la oficial AIG (31-03-2025, 134636) y pulsa Copiar | Abre en **Factores**. **Como está escrito no se puede seguir:** los 30 factores llegan en 0 y Grabar queda deshabilitado con «Ingresa al menos un factor para grabar.» (Z-4). El resto del paso (secuencia 134636 → mensaje de C-6; 900010 → fila nueva y la oficial igual) depende de la decisión de Z-4 | `HU-10_M2_*.jpg` |
| **M3.1** | Sin selección | Copiar deshabilitado | `HU-10_M3_1_sin_seleccion.jpg` |
| **M3.2** | María sale; entra **Jorge** (auditor) | No ve el botón Copiar | `HU-10_M3_2_jorge_sin_copiar.jpg` |
| **M3.3** | Vuelve **María** y **elimina con Eliminar** las filas que dejaron M1 y M2: la PRUEBAHU06 nueva, su copia y la copia de AIG | La nube vuelve a **10 calificaciones**; se capturan las eliminaciones | `HU-10_M3_3_maria_elimina.jpg` |
| Cierre | María sale | `auth.sessions` = 0 y `sesiones_actividad` = 0 (SQL de solo lectura) | — |

## 4. Hallazgos

Sin hallazgos que corregir en break-ui. Lo que se probó y resistió:
- **Peor caso** (llave al límite CFIMBIDEUDALATAMCLP2 · 2147483647, descripción de 200 caracteres, ISFUT, factor de actualización 1.234.567.890,12345678, monto 9.999.999.999,99999999 y 0,00000001, y un catálogo cuyo primer mercado no es el de la fila): todo se copia exacto, el mercado sigue siendo el de la fila y el subtítulo largo se ajusta a 375 px sin desplazamiento horizontal. Grabar muestra el error general de duplicada bajo los campos.
- **Montos:** abre en Montos con los 3 montos y «Se asigna al grabar»; Grabar se habilita solo después de Calcular; al grabar vuelve a la grilla con «Calificación grabada · secuencia …».
- **Oficial sin montos:** abre en Factores, y con todos los factores en cero Grabar queda deshabilitado con «Ingresa al menos un factor para grabar.» (es la regla de la HU-07; ver Z-4).
- **Empty** (no existe o no se puede ver) y **Error** (red): título «Copiar calificación», el aviso de siempre y «Volver a la grilla».
- **Grilla a 375 px:** Modificar, Copiar y Eliminar en una línea; Copiar anuncia «Copiar `<instrumento · fecha>` como base de una calificación nueva.»; el auditor no ve el botón.
- Sin errores en consola.

## 5. Contradicciones reportadas

| # | Contradicción | Qué hice | Qué se necesita |
|---|---|---|---|
| Z-1 a Z-3 | Las de la migración (orden de K3 y H13, el caso inverso y la María ficticia de C1). | — | ✅ **Decididas en la adenda 1 de D28.** |
| **Z-4** | **C2 (a) y M2 piden grabar la copia de la oficial AIG, pero AIG (y las otras 3 oficiales de la nube: ADP, ADPCL y AGG) tiene sus 30 factores en 0** (SQL de solo lectura del 3-dic). Copiarla tal cual no se puede grabar: la base responde `FACTORES_EN_CERO` (regla de la HU-07, D24) y la pantalla deja Grabar deshabilitado con «Ingresa al menos un factor para grabar.». Por eso fallan C2 (a), y en cascada (b) y (d), y M2 no se puede seguir como está escrito. C2 (c) sí pasa: C-6 se revisa antes que los factores. HU10-C1e pasó porque la prueba escribe sus propios factores (0,6 y 0,4). | Nada: lo reporto. C2 quedó escrito tal como lo pide el encargo, y no cambié datos de la nube ni la prueba. | Decidir: **(a)** en C2 (a) y en M2, María escribe un factor antes de grabar (por ejemplo F8 = 1,00000000), como haría un analista; se sigue copiando una oficial, y la copia sin vínculo y la oficial igual se comprueban igual; **(b)** C2 (a) y M2 copian una fila con factores, como el ajuste ADP 170 (F8 0,6 y F11 0,4), y la oficial AIG se usa solo para el mensaje de C-6; o **(c)** otra regla. Recomiendo **(a)**: mantiene el caso «copiar una oficial» que pide C-2 y no depende de los datos de demostración. |
| Z-5 | La skill `pick-ui-library` no existe en el entorno (igual que en las HU-05 a HU-11). | Sin componentes nuevos de terceros: un `<button>` y la página que reutiliza el formulario. | Informativa. |

### 5.1 Notas y desviaciones

| Nota | Motivo |
|---|---|
| K8 (`seleccion.test.ts`, HU-08) comparaba el objeto completo de `estadoAcciones(null)` con `toEqual`; al agregar `copiar` fallaba. Ahora usa `toMatchObject`, con los mismos valores de Modificar y Eliminar. | Lo que prueba no cambia; `copiar` se prueba en `copia.test.ts`. Es el mismo criterio que B-4 de D27 y Z-1 de la adenda 1 de D28. Lo reporto para que el Tech Lead lo confirme. |
| Con montos, la copia abre Montos y deja la pestaña Factores vacía; sin montos, abre Factores y deja Montos vacía. | C-4 al pie de la letra. Desde Montos, «Corregir factores» llena Factores después de Calcular, como en la HU-06. |
| La nota de Copiar se anuncia en un texto `sr-only` propio y no en la nota visible compartida. | La nota visible ya dice qué fila está seleccionada; repetir ahí la nota de Copiar la alargaba en cada selección. El lector de pantalla la anuncia al enfocar el botón, como pide el encargo. |
| `CALIFICACION_OFICIAL_EXISTE` es un error general y no del campo secuencia. | El encargo lo pide así si `CALIFICACION_DUPLICADA` es general, y lo es. |
| En la ruta de desarrollo se agregó la pantalla `copiar` y, en `modificar`, las rutas de Copiar y de Ingresar. | Solo para break-ui; no se incluye en producción. |

## 6. Pendientes

| ID | Pendiente | Responsable | Bloquea DoD |
|---|---|---|---|
| P-1 | Decidir Z-4 y aplicar la decisión en C2 y M2. | Tech Lead | Sí |
| P-2 | M1 a M3 con el inicio de sesión del usuario (§3b); al final, 10 calificaciones y 0 sesiones. | Usuario + programador | Sí |
| P-3 | Revisión de pares de la E2 (D15). | Equipo | Al cierre de E2 |
| P-4 | `git push`, al cerrar la HU. | Tech Lead, con el OK del usuario | — |

## 7. Definition of Done

| Criterio | Estado |
|---|---|
| Los 4 escenarios de D28 demostrados en la base, la API y la pantalla | ✅ base (C1) · ⏳ API (C2, Z-4) · ⏳ pantalla (M1 a M3) |
| El ingreso manual (HU-06, HU-07 y HU-10) ya no graba la llave de una oficial, y las pruebas previas siguen en verde | ✅ db:test 173/173 · test 303/303 · test:api: las 48 previas pasan |
| La copia nunca es un ajuste y nunca cambia la fila copiada | ✅ C1e · ⏳ C2 (a) |
| La nube queda sin restos: 10 calificaciones y 0 sesiones | ✅ al 3-dic · ⏳ después de M1 a M3 |
| Documentación: esta auditoría, con S-10 anotado | ✅ |
| Revisión de pares de la E2 | Abierta según D15 |
