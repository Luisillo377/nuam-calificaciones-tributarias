# Auditoría · HU-14 Publicar, corregir y retirar las calificaciones oficiales

| Campo | Valor |
|---|---|
| Historia | HU-14 · *Como administrador de la Bolsa, quiero publicar las calificaciones oficiales de cada evento de capital, para que todas las corredoras partan de la misma información.* |
| Jira | **NUAM-34** (subtareas **NUAM-65** T1, opción de publicación del administrador, y **NUAM-66** T2, prueba de que se conservan los ajustes locales) |
| Épica / Sprint | E2 · Sprint 3 · 5 pts · Should |
| Requisitos | **RF-08** y **RF-09** del informe U1 (el ajuste local manda y nunca pisa la oficial) · **RNF-01** (el administrador entra con segundo factor) · **RNF-02** (montos y factores sin `Number`) · Plan de pruebas §4, fila HU-14 |
| Encargo / decisiones | `docs/03_construccion/encargos/HU-14_publicar_oficiales.md` · **D29** (P-1 a P-8) y sus adendas 1 a 5 (Q-1 a Q-5, N-1, N-3, Z-1 a Z-3, (i), W-1 a W-3, C-1) · D23 · D24 F-2 · D25 E-2 y E-7 · D27 Z-2 · D28 C-6 y Z-2 |
| Fecha | 4-dic-2026 |
| Estado | **T1a aplicada en Supabase** (migración `20261203180000`, revisada en la adenda 3 y aplicada con el OK del usuario en la adenda 4; `db:test` 182/182). **T1b construida** con W-1 a W-3 y break-ui. **T2 en verde** en la base, la API y la pantalla. **M1 a M3 en verde** (4-dic, §3b). La nube quedó con 10 calificaciones, 0 sesiones y las oficiales 41 a 44 sin cambios. Queda la revisión de pares de la E2 y el `git push`. |
| Deuda técnica | **Ninguna.** |

## 1. Alcance

| Tarea | Estado | Dónde |
|---|---|---|
| T1a · `publicar_por_montos` y `publicar_por_factores` (P-2, P-3) | ✅ aplicada | `supabase/migrations/20261203180000_publicar_oficiales.sql` (528 líneas, commit `ea8518c`). `SECURITY INVOKER`, `search_path=public`, exigen `es_admin()` (`42501 SOLO_ADMIN`), graban SISTEMA con `corredor_id` nulo y devuelven `{id, vinculadas}` |
| T1a · `preparar_calificacion` generalizada (Q-4 + Z-3 b) | ✅ | Versión de 3 parámetros **sin DEFAULT** con toda la validación; con `p_oficial = true` exige `es_admin()`, acepta solo inscritos (`INSTRUMENTO_NO_INSCRITO`, sin crear el instrumento) y busca el duplicado entre las oficiales. La de 2 parámetros queda como envoltura SQL de una línea con `false`. La cabecera se valida en un solo lugar (D24 F-2) |
| T1a · `privado.vincular_propias(bigint)` (P-4, Q-5) | ✅ | Única función `SECURITY DEFINER` de `privado`, `search_path=''`, nombres calificados. Vuelve a comprobar `es_admin()` y que el id sea oficial, y hace un solo UPDATE de la llave exacta sobre filas con corredora y sin vínculo. Sin EXECUTE para `anon` ni `PUBLIC` |
| T1a · Corregir (P-5, Q-1, Q-2) | ✅ | `preparar_modificacion` acepta `es_admin()`; `modificar_por_*` escriben en la misma oficial cuando llama el administrador; `leer_fila` agrega la rama `es_admin()` con `FOR UPDATE`. La rama del analista no cambia |
| T1a · Retirar (P-6, Q-3) | ✅ | `eliminar_calificacion` con la rama `es_admin()`: atrapa `foreign_key_violation` solo si `CONSTRAINT_NAME = calificaciones_calificacion_oficial_id_fkey` y responde `OFICIAL_CON_AJUSTES` (23503); cualquier otra falla se vuelve a lanzar. `OFICIAL_NO_SE_ELIMINA` del analista no cambia |
| T1a · tipos | ✅ | `app/src/lib/database.types.ts` regenerado (commit `8e751a0`, +8 líneas: las dos RPC nuevas) |
| T1b · grilla del administrador (P-1, W-1) | ✅ | `CalificacionesPage.tsx` y `seleccion.ts`: **Publicar calificación** (siempre), **Corregir** y **Retirar** (con una oficial seleccionada), cada uno con su nota por `aria-describedby`. La selección se habilita también para el administrador. El analista y el auditor no ven ninguno |
| T1b · rutas (P-2, P-5) | ✅ | `App.tsx`, con `SoloRoles ['administrador']`: `/calificaciones/oficial/nueva` (formulario de ingreso en modo `oficial`, «Publicar calificación oficial») y `/calificaciones/:id/corregir` (`ModificarCalificacionPage` en modo `oficial`, «Corregir calificación oficial», llave en solo lectura). Ninguna duplica la página |
| T1b · mensajes (P-4, P-6, W-2, W-3) | ✅ | `publicacion.ts`: «Publicada.» + «1 corredora ya la tenía…» / «N corredoras ya la tenían…»; `OFICIAL_CON_AJUSTES`, `INSTRUMENTO_NO_INSCRITO` y `SOLO_ADMIN` traducidos. El botón dice «Publicar» al publicar y «Grabar» al corregir (W-3, commit `bbc2f22`) |
| T1b · Retirar | ✅ | `DialogoEliminar.tsx` en modo `retirar`: «Retirar» y el aviso de P-6 |
| T2 · conservación de los ajustes (NUAM-66) | ✅ | HU14-B (c), P14-C (b) y M2 |
| break-ui | ✅ | [HU-14_break_ui.md](HU-14_break_ui.md) (commit `0608a91`): 3 textos corregidos, 4 defectos corregidos durante la construcción, 9 capturas a 375 y 320 px |
| Pruebas | ✅ | HU14-B en `pruebas_nube.sql` (9), P14-C en `app/src/api/publicacion.apitest.ts` (5), P14-U en `app/src/calificaciones/publicacion.test.tsx` (29) |
| Documentación | ✅ | Esta auditoría, el informe de break-ui y el guion `HU-14_guion_M1_M3.md`. README sin cambios: no cambió ningún comando |

## 2. Trazabilidad

### 2.1 Escenarios de D29

| Escenario | Implementación | Prueba | Resultado |
|---|---|---|---|
| **1. Publicar:** el administrador publica un instrumento inscrito y todas las corredoras la ven como «Sistema» | `publicar_por_*` + modo `oficial` | **HU14-B (a)** · **P14-C (a)** · **M1** | ✅ (a), P14-C (a), M1.1 a M1.3 |
| **2. Ajustes que se conservan (T2):** la corredora sigue viendo su ajuste y las demás ven la oficial corregida | Q-1 y Q-2 (corrige en la misma fila) | **HU14-B (c)** (30 factores y versión idénticos) · **P14-C (b)** · **M2** | ✅ (c), P14-C (b), M2.1 a M2.4 |
| **3. Fila propia previa (P-4):** queda como su ajuste y la grilla no duplica | `vincular_propias` | **HU14-B (d)** (`vinculadas = 1`, UPDATE en la bitácora, María ve una sola fila) · P14-U (texto singular y plural) | ✅ (d) · break-ui captura 5 (27 vinculadas) |
| **4. Retirar:** sin ajustes se retira; con ajustes no | Q-3 por `CONSTRAINT_NAME` | **HU14-B (e)** e **(i)** · **P14-C (c)** y **(d)** · **M2.5** · **M3.3** | ✅ |
| **5. Permisos:** el analista y el auditor no publican, corrigen ni retiran, ni por pantalla ni por API | `es_admin()` + `SoloRoles` + botones solo del administrador | **HU14-B (b)** e **(h)** · **P14-C (e)** · P14-U (botones y rutas) · **M3.1** | ✅ |

### 2.2 Decisiones P-1 a P-8 (D29)

| # | Decisión | Dónde se cumple | Prueba |
|---|---|---|---|
| P-1 | Solo el administrador con `aal2`; tres botones nuevos que el analista y el auditor no ven | `es_admin()` en las RPC; `CalificacionesPage.tsx` | HU14-B (b) · P14-U «los tres botones solo para el administrador» · M3.1 |
| P-2 | Mismo formulario en modo `oficial`; dos RPC INVOKER; la cabecera en un solo lugar; SISTEMA, `corredor_id` nulo, `creado_por` = administrador | `IngresoCalificacionPage.tsx` (`oficial`) · `preparar_calificacion` de 3 parámetros | HU14-B (a) y permisos · P14-U «el formulario publica con las RPC del administrador» · M1 |
| P-3 | Solo instrumentos inscritos, con la secuencia que escribe; `INSTRUMENTO_NO_INSCRITO` y `CALIFICACION_DUPLICADA` | `preparar_calificacion` con `p_oficial = true` | HU14-B (f) · P14-U (no inscrito, secuencia obligatoria) · break-ui captura 4 |
| P-4 | Las filas propias con la misma llave y sin vínculo quedan como ajuste | `privado.vincular_propias` | HU14-B (d) y permisos · P14-U «Publicada.» y `{id, vinculadas}` |
| P-5 | Corregir en el mismo registro; la llave no se edita; los ajustes no cambian | `modificar_por_*` con la rama `es_admin()` · `ModificarCalificacionPage` en modo `oficial` | HU14-B (c) · P14-C (b) · P14-U «al corregir nunca se abre un ajuste» · M2.2 |
| P-6 | Retirar solo sin ajustes; `OFICIAL_CON_AJUSTES` con el texto exacto; la regla del analista no cambia | `eliminar_calificacion` · `DialogoEliminar` modo `retirar` | HU14-B (e) · P14-C (c) · P14-U (diálogo y texto) · M2.5 · M3.3 |
| P-7 | Realtime sin cambios; los avisos por sentencia ya notifican | La migración no toca los avisos de la HU-11 | M1.3 y M2.4: María y Andrés ven la oficial al entrar; P14-C (a) la ve por consulta. Los avisos en vivo ya los prueba la HU-11 y no se reescribieron |
| P-8 | Evento ficticio AIG 2025 30-09-2025 900020; todo se retira; las 4 oficiales no se tocan | Pruebas y guion | §3a: 10 calificaciones, 0 filas 900020, oficiales 41 a 44 con el mismo md5 y `modificado_en` nulo |

### 2.3 Adenda 1: Q-1 a Q-5, N-1, N-3 y las pruebas (h), (i) y (j)

| # | Decisión | Dónde | Prueba |
|---|---|---|---|
| Q-1 | `preparar_modificacion` acepta `es_admin()`; `modificar_por_*` escriben en la misma oficial (`o_es_oficial AND NOT es_admin()`) | Migración | HU14-B (c) · las 173 previas en verde (la rama del analista no cambió) |
| Q-2 | `leer_fila` con `FOR UPDATE` solo en la rama `es_admin()` | Migración | HU14-B (c): la versión antigua responde `CALIFICACION_DESACTUALIZADA` · break-ui captura 3 |
| Q-3 | Retirar por la FK `RESTRICT`, comparando `CONSTRAINT_NAME` | Migración | HU14-B (e) e (i) |
| Q-4 | `preparar_calificacion` con `p_oficial` (reemplazada por Z-3 b) | Migración | HU14-B permisos (sin DEFAULT) · 173 previas sin tocar, salvo Z-1 y Z-2 |
| Q-5 | `vincular_propias` DEFINER con `search_path=''` y EXECUTE para `authenticated` | Migración | HU14-B permisos · advisors (§3: no aparece) |
| N-1 | Al vincular cambia el `modificado_en` de la fila de la corredora | Comportamiento aceptado | HU14-B (d) |
| N-3 | Un administrador sin `aal2` recibe `SOLO_ANALISTA` en modificar y eliminar; lo que importa es el `42501` | Sin cambios de códigos | HU14-B (b): Paula sin `aal2` recibe 42501 al corregir y retirar |
| (h) | El administrador no corrige ni retira filas de corredora: `CALIFICACION_NO_ENCONTRADA` y la fila no cambia | RLS + rama `es_admin()` | HU14-B (h) |
| (i) | Otra falla de FK no se convierte en `OFICIAL_CON_AJUSTES` | `CONSTRAINT_NAME` | HU14-B (i), con una FK temporal dentro de la transacción revertida (ya no queda solo razonada) |
| (j) | El analista que modifica una oficial sigue creando su ajuste | Rama del analista sin cambios | HU14-B (c) (el ajuste de María es Manual y enlazado) · pruebas de la HU-08 en verde · M2.1 |

### 2.4 Adenda 2: Z-1 a Z-3 e (i), y el antes y el después de K4

| # | Decisión | Qué cambió |
|---|---|---|
| Z-1 (a) | Solo cambia el valor esperado para Paula en HU08-K4 | Ver tabla K4 abajo |
| Z-2 (a) | El barrido de K4 excluye solo `vincular_propias`, por su firma exacta | Ver tabla K4 abajo. HU14-B permisos le aplica su propia regla y exige que sea la **única** DEFINER de `privado` |
| Z-3 (b) | Envoltura de 2 parámetros en lugar del DROP | J5 (`'privado.preparar_calificacion(jsonb,boolean)'::regprocedure`) y `ingresar_por_*` **sin tocar** |
| (i) | Razonarla en la auditoría | Se pudo provocar: HU14-B (i) |

**HU08-K4 en `supabase/pruebas/pruebas_nube.sql` (commit `ea8518c`):**

| Punto | Antes | Después | Por qué no se debilita |
|---|---|---|---|
| Valor esperado para Paula (Z-1) | `(PAULA, 'aal2', '42501\|SOLO_ANALISTA')` | `(PAULA, 'aal2', 'P0002\|CALIFICACION_NO_ENCONTRADA')` | K4 sigue comprobando que la administradora no toca la fila de María y que su descripción no cambia. Con Q-1 Paula pasa la comprobación de rol y la RLS le esconde la fila; es la misma regla de la prueba nueva (h) y el mismo código que ya recibía Andrés |
| Barrido de permisos de `privado` (Z-2) | Toda función de `privado` debía ser INVOKER con `search_path=public` | Se agrega `AND p.oid <> 'privado.vincular_propias(bigint)'::regprocedure   -- Z-2 de la adenda 2 de D29: su regla está en HU14-B` | Se excluye por firma exacta, no por patrón. Si aparece otra DEFINER, K4 la detecta, y HU14-B exige que `vincular_propias` sea la única |
| Texto del OK (adenda 3) | «OK    HU08-K4 Jorge y Paula reciben 42501; Andrés recibe CALIFICACION_NO_ENCONTRADA al modificar o eliminar lo de María; …» | «OK    HU08-K4 Jorge recibe 42501; Paula (administradora, D29 P-5) y Andrés reciben CALIFICACION_NO_ENCONTRADA al modificar o eliminar lo de María; …» | Solo el texto, que quedaba falso; lo que se comprueba no cambia. Aceptado en la adenda 3 |

### 2.5 Adenda 4: W-1 a W-3, y el antes y el después de K8

| # | Decisión | Dónde | Prueba |
|---|---|---|---|
| W-1 | La selección pasa de «solo el analista» a «analista o administrador» | `CalificacionesPage.tsx` | K8 (abajo) · P14-U |
| W-2 | Singular con 1: «1 corredora ya la tenía y la conserva como su ajuste.» | `textoPublicada(n)` en `publicacion.ts`, con `es-CL` para N | P14-U «Publicada.» (0, 1 y N) · break-ui captura 5 |
| W-3 | «Publicar» solo al publicar; «Grabar» al corregir y en los demás modos | `textoBotonGrabar(publicando, enCurso)` (commit `bbc2f22`) y los textos junto al botón (commit `0608a91`) | P14-U «W-3: el botón dice…» y «break-ui de W-3: la nota junto al botón usa el mismo verbo que el botón» · M1.1 · M2.2 |

**K8 en `app/src/calificaciones/seleccion.test.ts` (commit `8e751a0`):**

| Punto | Antes | Después | Por qué no se debilita |
|---|---|---|---|
| Título | «solo el analista ve la columna de selección y los botones» | «el analista y el administrador ven la columna de selección; los botones del analista, solo el analista» | Nombra la regla nueva de W-1 |
| Lo que se fija | `seleccion={esAnalista ?` | `const esAnalista = perfil.rol === 'analista'`, `const esAdmin = perfil.rol === 'administrador'`, `const conSeleccion = esAnalista \|\| esAdmin`, `seleccion={conSeleccion ?` y el patrón `/\{esAnalista && \(\s*<div className="acciones-grilla">/` | Sigue fijando que Modificar, Copiar y Eliminar son solo del analista, y que el auditor no selecciona (no está en `conSeleccion`). Los botones del administrador se prueban en P14-U |

### 2.6 Adenda 5: C-1

| # | Qué pasaba | Decisión | Dónde se cumplió |
|---|---|---|---|
| C-1 | El guion de M2 corregía solo F8 = 0,7 y la suma de F8 a F16 quedaba en 1,1; la regla de la HU-07 deshabilita Grabar | Paula corrige **F8 = 0,7 y F11 = 0,3**; el ajuste de María queda en F8 = 0,5 y F11 = 0,4 | Guion (commit `25213ea`) · M2.2, M2.3 y M2.4 (§3b) · P14-C (b) ya usaba esos valores (`publicacion.apitest.ts:204`) |

### 2.7 Requisitos

| Requisito | Dónde | Prueba | Resultado |
|---|---|---|---|
| RF-08 El ajuste local nunca pisa la oficial ni la oficial al ajuste | Q-1 (corrige la misma fila) | HU14-B (c) · P14-C (b) · M2.3 | ✅ |
| RF-09 La grilla no duplica la llave | P-4 + D28 C-6 | HU14-B (d) · M2.1 (María ve solo su ajuste) | ✅ |
| RF-10 Bitácora de cada cambio | Triggers existentes | HU14-B (a), (c), (d), (e) · §3a (7 filas de M1 a M3) | ✅ |
| RNF-01 El administrador entra con segundo factor | `es_admin()` exige `aal2` | HU14-B (b) (Paula sin `aal2` → 42501) · M1 a M3 (Paula entró con su segundo factor) | ✅ |
| RNF-02 Ningún monto ni factor pasa por `Number` | `construirFactores`, montos como texto | P14-U «publicar llama a publicar_por_montos con la cabecera y los montos como texto» | ✅ |
| Accesibilidad: notas con `aria-describedby`; sin desplazamiento horizontal a 375 y 320 px | Botones + `sr-only` | P14-U · break-ui | ✅ |

## 3. Calidad

| Control | Comando | Resultado |
|---|---|---|
| Ensayo revertido (adenda 3) | migración + `pruebas_nube.sql` en una transacción revertida | ✅ **182/182** (173 previas + 9 de HU14-B) |
| Despliegue (adenda 4, con el OK del usuario) | `npx supabase db push --remote --dry-run` → `npm run db:push` | ✅ aplicada; última migración `20261203180000` |
| Base real (4-dic, después de M1 a M3) | `npm run db:test` | ✅ **182/182** («REPORTE 182 de 182 pruebas OK (todo revertido)») |
| HU14-B | dentro de `db:test` | ✅ **9**: (a) publicar por montos y por factores · (b) 42501 `SOLO_ADMIN` · (c)+(j) T2 · (d) P-4 · (e) retirar y `OFICIAL_CON_AJUSTES` · (f) no inscrito y duplicada · (h) `CALIFICACION_NO_ENCONTRADA` · (i) otra FK · permisos |
| Pruebas de la app (4-dic) | `npm test` | ✅ **332/332** en 26 archivos (303 previas + **29 de P14-U**) |
| Lint · tipos · build (4-dic) | `npm run lint` · `npm run typecheck` · `npm run build` | ✅ sin advertencias |
| Pruebas de API (4-dic, adenda 4) | `npm run test:api` | ✅ **57 pasan y 2 omitidas**: las 52 previas y las **5 de P14-C**; las 2 omitidas son las de medición, como siempre. Después solo cambió texto de la pantalla (W-3 y break-ui), que la API no usa. Sesiones 0 antes y después |
| P14-C | dentro de `test:api` | ✅ **5**: (e) María y Andrés reciben 42501 · (a) Paula publica AIG 900020 · (b) T2 con 0,5/0,4 → 0,7/0,3 · (c) `OFICIAL_CON_AJUSTES` · (d) limpieza |
| Advisors (4-dic) | `get_advisors` security y performance | ✅ **19** (12 de seguridad y 7 de rendimiento), los mismos de antes; ninguno nuevo y `vincular_propias` no aparece (detalle abajo) |
| gitleaks | `gitleaks dir` sobre cada archivo nuevo o cambiado | ✅ «no leaks found» antes de cada commit, también el de esta auditoría y las 17 capturas de M1 a M3 |
| break-ui | `/_dev/peores-casos?pantalla=oficial\|publicar`, escritorio, 375 y 320 px | ✅ [HU-14_break_ui.md](HU-14_break_ui.md) · sin errores en consola |

**Advisors (19), sin cambios desde la HU-10:**

| Tipo | Cantidad | Detalle |
|---|---|---|
| Seguridad · `rls_enabled_no_policy` | 1 | `sesiones_actividad` (ya registrado en HU anteriores) |
| Seguridad · `authenticated_security_definer_function_executable` | 10 | `admin_cerrar_sesiones`, `admin_desactivar_usuario`, `es_admin`, `es_analista`, `es_auditor`, `mi_corredor`, `mi_rol`, `registrar_actividad`, `registrar_consentimiento`, `sesion_vigente` (todas de `public`, ya registradas en HU anteriores) |
| Seguridad · `auth_leaked_password_protection` | 1 | Configuración de Auth (ya registrado en HU anteriores) |
| Rendimiento · `unindexed_foreign_keys` | 5 | Los mismos de antes |
| Rendimiento · `unused_index` | 2 | `ix_bitacora_jsonb` e `ix_usuarios_corredor` |

`privado.vincular_propias` no aparece porque el esquema `privado` no lo expone la API. Por eso no hizo falta la justificación de N-2 que preveía Q-5.

### 3a. Lo que queda en la nube

SQL de solo lectura, 4-dic:

| Dato | Antes de M1 | Después de M3 |
|---|---|---|
| Calificaciones | 10 | **10** |
| Filas con la secuencia 900020 | 0 | **0** |
| `auth.sessions` | 0 | **0** |
| `sesiones_actividad` | — | **0** |
| Bitácora | 60.612 | **60.619** (+7) |
| Oficiales 41 a 44: `left(md5(fila::text), 8)` | 41 `91f86c93` · 42 `54fd14c8` · 43 `b2bada72` · 44 `07f386d3` | **los mismos** |
| Oficiales 41 a 44: `modificado_en` | nulo | **nulo** |

**Las 7 filas nuevas de la bitácora (AIG 900020):**

| id | Acción | Qué es | Paso |
|---|---|---|---|
| 507568 | INSERT | La oficial 133587 (SISTEMA) | M1.2 |
| 507569 | UPDATE | F8 = 0,5 en el ajuste 133588 de María (corredor 9) | M2.1 |
| 507570 | INSERT | El ajuste 133588 (MANUAL) | M2.1 |
| 507571 | UPDATE | F8 = 0,7 en la oficial | M2.2 |
| 507572 | UPDATE | F11 = 0,3 en la oficial | M2.2 |
| — (507573) | — | Hueco: el id lo tomó el DELETE de M2.5, que se revirtió | M2.5 |
| 507574 | DELETE | El ajuste de María | M3.2 |
| 507575 | DELETE | La oficial | M3.3 |

El guion esperaba 5 trazas (§3 del guion). Hay 7 por dos razones que ya existían:
- `tr_bitacora_factor_update` escribe **un UPDATE por cada factor que cambia**. M2.2 cambió dos factores, así que deja dos filas. Es lo mismo que registraron Z-10 de la HU-08 y Z-9 de la HU-11.
- Al crear el ajuste, el UPDATE de su factor aparece **antes** que su INSERT, porque `ct_bitacora_insert` es un trigger de restricción diferido.

M2.5 no dejó traza, como decía el guion: el retiro se rechazó y su id quedó como hueco.

## 3b. Pruebas manuales M1 a M3 (las hace el usuario)

Hechas el 4-dic con el guion `HU-14_guion_M1_M3.md` (commit `25213ea`, con C-1). El usuario inició cada sesión en la pantalla de inicio, la de Paula con su segundo factor. El programador hizo los clics, los cierres de sesión y las capturas. No leyó `.env.test.local`, no escribió contraseñas ni códigos y no usó tokens. Navegador integrado, `http://localhost:5173` contra la nube. Las capturas están en `evidencias/` y ninguna muestra una contraseña ni un código.

| Paso | Quién | Qué se hizo | Resultado | Evidencia |
|---|---|---|---|---|
| **M1.1** ✅ | Paula | «Publicar calificación» → Acciones, 2025, AIG, 30-09-2025, secuencia 900020, descripción «PRUEBA HU-14 M1 (ficticia, se retira)» → Factores: F8 = 0,60000000 y F11 = 0,40000000 | Título «Publicar calificación oficial»; el botón dice **«Publicar»** y la nota «Listo para publicar los factores.» (W-3) | [M1_1](evidencias/HU-14_M1_1_formulario_publicar.jpg) · [M1_1b](evidencias/HU-14_M1_1b_cabecera_publicar.jpg) |
| **M1.2** ✅ | Paula | Publicar | Vuelve a la grilla con **«Publicada.»** (0 vinculadas, sin la segunda frase). Oficial id 133587 | [M1_2](evidencias/HU-14_M1_2_publicada.jpg) |
| **M1.3** ✅ | María | Grilla filtrada por AIG | La fila 30-09-2025 · 900020 aparece como **«Sistema»** | [M1_3](evidencias/HU-14_M1_3_maria_ve_sistema.jpg) |
| **M3.1** ✅ | María | Grilla (hecho en la misma sesión de M1.3) | No ve «Publicar calificación», Corregir ni Retirar; ve sus botones de analista | [M3_1](evidencias/HU-14_M3_1_maria_sin_botones_admin.jpg) |
| **M2.1** ✅ | María | Selecciona la oficial → Modificar → F8 = 0,50000000 → Grabar | «Calificación modificada · secuencia 900020»; la grilla muestra **«Manual» + «Ajuste»** con F8 = 0,5 y F11 = 0,4 (ajuste id 133588) | [M2_1](evidencias/HU-14_M2_1_maria_ajuste.jpg) · [M2_1b](evidencias/HU-14_M2_1b_maria_ajuste_f11.jpg) |
| **M2.2** ✅ | Paula | Selecciona la oficial → **Corregir** → F8 = 0,70000000 y F11 = 0,30000000 (C-1) → **Grabar** | Título «Corregir calificación oficial», el botón dice «Grabar» (W-3); la grilla dice **«Calificación oficial corregida · secuencia 900020»** con 0,7 y 0,3 | [M2_2](evidencias/HU-14_M2_2_paula_corrige.jpg) · [M2_2b](evidencias/HU-14_M2_2b_oficial_corregida.jpg) |
| **M2.5** ✅ | Paula | En la misma sesión: selecciona la oficial → Retirar → confirma | **«No se puede retirar: hay corredoras que la ajustaron.»**; la fila sigue en la grilla | [M2_5](evidencias/HU-14_M2_5_retirar_con_ajustes.jpg) |
| **M2.4** ✅ | Andrés | Grilla filtrada por AIG | Ve la oficial como **«Sistema»** con **F8 = 0,7 y F11 = 0,3** | [M2_4](evidencias/HU-14_M2_4_andres_oficial_corregida.jpg) · [M2_4b](evidencias/HU-14_M2_4b_andres_ve_sistema.jpg) |
| **M2.3** ✅ | María | Grilla filtrada por AIG | Sigue viendo su ajuste con **F8 = 0,5 y F11 = 0,4** («Manual» + «Ajuste»): la corrección no lo tocó (T2) | [M2_3](evidencias/HU-14_M2_3_maria_ajuste_intacto.jpg) · [M2_3b](evidencias/HU-14_M2_3b_maria_ajuste_f11.jpg) |
| **M3.2** ✅ | María | En la misma sesión: selecciona su ajuste → Eliminar → confirma | «Calificación eliminada · secuencia 900020»; vuelve a verse la oficial como «Sistema» | [M3_2a](evidencias/HU-14_M3_2a_dialogo_eliminar_ajuste.jpg) · [M3_2](evidencias/HU-14_M3_2_maria_elimina_ajuste.jpg) |
| **M3.3** ✅ | Paula | Selecciona la oficial → Retirar → confirma | **«Calificación retirada · secuencia 900020»**; la grilla vuelve a las 4 oficiales | [M3_3](evidencias/HU-14_M3_3_paula_retira.jpg) |
| Cierre ✅ | — | Cada persona cerró su sesión | SQL de solo lectura: §3a | — |

**Orden.** M3.1 y M2.5 se hicieron antes de lo que dice el guion, para aprovechar la sesión ya abierta de María y la de Paula. No cambia ningún resultado: M3.1 solo mira la grilla, y M2.5 se rechazó y no cambió nada. Los demás pasos siguieron el orden del guion.

**Un clic equivocado en M2.1, sin efecto.** El primer clic cayó en F11 en vez de F8 y escribió 0,5 ahí. La suma quedó en 1,1 y Grabar se deshabilitó (regla de la HU-07), así que no se grabó nada. Se volvió F11 a 0,4, se escribió F8 = 0,5 y se grabó. La bitácora lo confirma: el ajuste tiene una sola traza de UPDATE, la de F8 (§3a).

## 4. Hallazgos

Los de break-ui están en [HU-14_break_ui.md](HU-14_break_ui.md):
- **3 textos corregidos**, todos por la misma causa. W-3 cambió el botón a «Publicar», pero la nota de Montos, los motivos de Factores, el recuadro de la suma y el aviso seguían diciendo «grabar». Se corrigieron con `verbo` en `IngresoCalificacionPage.tsx` y en `motivoNoGrabarFactores`, y lo fija la prueba «break-ui de W-3…».
- **4 defectos corregidos durante la construcción:**
  - «1 corredoras» (W-2);
  - el control «solo oficiales» bloqueaba al analista;
  - `new Date()` en el render;
  - el botón decía «Grabar» al publicar (W-3).
- **Sin desplazamiento horizontal** a 375 y 320 px, y sin errores en consola.

M1 a M3 no dejaron hallazgos.

## 5. Contradicciones reportadas

| # | Contradicción | Qué hice | Qué se necesita |
|---|---|---|---|
| §2 del encargo | `modificar_por_*`, `eliminar_calificacion` y `preparar_calificacion` no calzaban tal cual con P-5, P-6 y P-2 | Lo reporté antes de escribir SQL, con mi propuesta | ✅ **Decidido en la adenda 1 (Q-1 a Q-5).** |
| Z-1 a Z-3 | Tres pruebas previas (K4 y J5) chocaban con la condición 2 de la adenda 1 | Lo reporté sin tocarlas | ✅ **Decidido en la adenda 2.** Solo cambian dos valores de K4 (§2.4) |
| W-1 a W-3 | K8, el singular y el texto del botón | Lo consulté | ✅ **Decidido en la adenda 4** (§2.5) |
| **C-1** | El guion de M2 corregía solo F8 = 0,7, y la suma quedaba en 1,1: M2 no se podía completar | Lo reporté en el guion (commit `82e494a`), sin cambiar los valores | ✅ **Decidido en la adenda 5:** F8 = 0,7 y F11 = 0,3 (§2.6) |

### 5.1 Notas y desviaciones

| Nota | Motivo |
|---|---|
| La bitácora subió 7 y el guion esperaba 5 trazas | Un UPDATE por factor y el INSERT diferido (§3a). No es una contradicción: es el comportamiento de los triggers que ya existían |
| M3.1 y M2.5 se hicieron antes de lo que dice el guion | Para usar las sesiones ya abiertas. Ninguno de los dos cambia datos (§3b) |
| `test:api` no se volvió a correr después de W-3 y break-ui | Esos cambios son solo de texto de la pantalla y no los usa la API. Correrla otra vez habría agregado trazas a la bitácora después de la verificación de §3a. `npm test`, lint, tipos, build y `db:test` sí se corrieron el 4-dic |
| La prueba (i) crea una tabla con FK hacia `calificaciones` dentro de la transacción revertida | Bloquea las escrituras sobre `calificaciones` durante los segundos que dura `db:test`. Aceptado en la adenda 3 |
| La skill `pick-ui-library` no existe en el entorno (igual que en las HU-05 a HU-11) | No hay componentes nuevos de terceros: botones y las páginas que ya existían, en modo `oficial` |
| Las 4 oficiales de demostración siguen con sus factores en cero (Z-4b) | P-8: corregirlas es una tarea operativa del administrador cuando el cliente entregue los valores reales. No se tocaron |
| En la ruta de desarrollo se agregaron las pantallas `oficial` y `publicar` | Solo para break-ui; no se incluyen en producción |

## 6. Pendientes

| ID | Pendiente | Responsable | Bloquea DoD |
|---|---|---|---|
| P-1 | ~~C-1 en el guion de M2.~~ Decidido en la adenda 5. | Tech Lead | ✅ |
| P-2 | ~~M1 a M3 y la limpieza de la nube.~~ Hechos el 4-dic: 10 calificaciones y 0 sesiones. | Usuario + programador | ✅ |
| P-3 | Revisión de pares de la E2 (D15). | Equipo | Al cierre de E2 |
| P-4 | `git push`, al cerrar la HU. | Tech Lead, con el OK del usuario | — |

## 7. Definition of Done

| Criterio | Estado |
|---|---|
| Los 5 escenarios de D29 demostrados en la base, la API y la pantalla | ✅ base (HU14-B) · ✅ API (P14-C) · ✅ pantalla (M1 a M3) |
| La cabecera se valida en un solo lugar, y `vincular_propias` es la única función nueva `SECURITY DEFINER`, con `search_path = ''` y la comprobación de rol | ✅ HU14-B permisos y K4 (Z-2) |
| Las pruebas previas siguen en verde; solo cambiaron K4 (Z-1, Z-2) y K8 (W-1), con su antes y después | ✅ db:test 182/182 · test 332/332 · test:api 57 + 2 omitidas |
| Las 4 oficiales que ya existían no cambiaron, y la nube queda sin restos | ✅ mismo md5, `modificado_en` nulo, 10 calificaciones, 0 filas 900020, 0 sesiones |
| Documentación: esta auditoría, el informe de break-ui y los tipos regenerados | ✅ |
| Revisión de pares de la E2 | Abierta según D15 |
