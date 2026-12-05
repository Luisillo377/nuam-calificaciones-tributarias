# Encargo · HU-14 Publicar las calificaciones oficiales de la Bolsa

| Campo | Valor |
|---|---|
| De | Tech Lead |
| Para | Agente programador |
| Fecha | 3-dic-2026 |
| Historia | HU-14 · *Como administrador de la Bolsa, quiero publicar las calificaciones oficiales de cada evento de capital, para que todas las corredoras partan de la misma información.* |
| Jira | **NUAM-34**, ya en *En progreso*. Subtareas: **NUAM-65** (T1, opción de publicación del administrador) y **NUAM-66** (T2, prueba de que se conservan los ajustes locales). Pon `NUAM-34` en cada commit. |
| Épica / Sprint | E2 · Sprint 3 · 5 pts · Should |
| Requisitos | RF-08 y RF-09 del informe U1 (el ajuste local manda y nunca pisa la oficial). RNF-01 (el administrador entra con segundo factor). Plan de pruebas §4, fila HU-14. |
| Decisiones | **D29**, el diseño de esta HU. También D23 y D24 (formulario e ingreso, F-2: la cabecera se valida en un solo lugar), D25 (modificar y eliminar, E-2 y E-7), D27 Z-2 (avisos por sentencia) y D28 (C-6 y Z-2). |
| Entrega | Objetivo: **6-dic**. |

## 0. Reglas que no se negocian

- **Responde y reporta siempre en español.**
- **Una HU a la vez.** No toques la HU-12, la HU-13 ni la HU-15.
- **Supabase solo en la nube.**
  - Ensaya la migración **en una transacción revertida**.
  - **Antes del `db push`, el Tech Lead revisa la migración**, y después el usuario da su OK.
  - El `git push` también necesita el OK del usuario.
  - Los comandos son `npx supabase db push --remote --dry-run` y `npm run db:push`; nunca `db push` sin `--remote`.
- **Credenciales:** solo en `app/.env.test.local` del usuario.
  - Las pruebas de API del administrador siguen **el mismo patrón que `cuentas.apitest.ts`**, que lee `PRUEBA_ADMIN_TOTP_SECRETO` de ese archivo. No pidas, imprimas ni copies el secreto.
  - En las pruebas manuales inicia sesión el usuario, incluido el código del segundo factor; tú solo navegas y capturas. Nada de tokens copiados, `service_role` ni «entrar como».
- **Datos ficticios**, que se retiran o eliminan al final (D29 P-8). **No toques las 4 oficiales que ya existen** (ADP, ADPCL, AGG y AIG del 2025).
- Corre **gitleaks** antes de hacer commit de evidencias. **Cero deuda técnica.**
- **No toques** mis archivos (`docs/02_decisiones.md`, `docs/03_construccion/tablero/` y `docs/03_construccion/encargos/`) ni los PDF de `docs/02_diseno/`. Agrega solo tus archivos, uno por uno, nunca con `git add -A`.
- **UI:**
  - Antes de escribir UI, carga `emil-design-eng`, `apple-design` y `mobile-native`.
  - Al terminar, corre `break-ui` sobre la grilla del administrador y el formulario en modo `oficial`.
- Termina con la auditoría en `docs/03_construccion/auditorias/HU-14_publicar_oficiales.md`, con el formato de la HU-10.

## 1. Lo que ya existe (no lo rehagas)

| Pieza | Dónde |
|---|---|
| La RLS deja al administrador (`es_admin()`, que exige `aal2`) escribir solo oficiales | `calif_*` y `fact_*` |
| La FK `calificacion_oficial_id` es `ON DELETE RESTRICT` | tabla `calificaciones` |
| `privado.preparar_calificacion`, la cabecera compartida (con C-6 de D28) | migración `20261203120000` |
| `calcular_factores`, `validar_montos` y `validar_factores` | HU-06 y HU-07 |
| Formulario de ingreso con los modos `edicion` y `copia`, y las páginas Modificar y Copiar | `IngresoCalificacionPage.tsx`, `ModificarCalificacionPage.tsx` y `CopiarCalificacionPage.tsx` |
| Grilla con selección y los botones del analista | `CalificacionesPage.tsx` y `seleccion.ts` |
| Avisos de Realtime por sentencia | migración de la HU-11 (D27 Z-2) |
| Prueba de API con el administrador y TOTP | `app/src/api/cuentas.apitest.ts` |

## 2. Primer paso: revisar antes de escribir la migración

Antes de escribir SQL, revisa y **repórtame**:
1. Si `modificar_por_montos` y `modificar_por_factores` pueden servir al administrador sobre una oficial (D29 P-5), sin cambiar lo que hacen para el analista. Para el analista, modificar una oficial crea su ajuste.
2. Si `eliminar_calificacion` puede atender P-6 sin cambiar la regla del analista (`OFICIAL_NO_SE_ELIMINA`).
3. Cómo vas a generalizar `preparar_calificacion` para P-2 y P-3 sin romper a los dos que la llaman hoy.

Si algo de D29 no calza, **detente y repórtalo con tu propuesta**. No lo resuelvas en silencio.

## 3. Tareas

### T1a · Base · migración `<timestamp>_publicar_oficiales.sql`

- **P-2 y P-3:**
  - agrega `publicar_por_montos(p_cabecera jsonb, p_montos jsonb)` y `publicar_por_factores(p_cabecera jsonb, p_factores jsonb)`, `SECURITY INVOKER` y con `search_path = public`;
  - exigen `es_admin()`; si no, responden `42501` con el prefijo `SOLO_ADMIN`;
  - validan la cabecera con `preparar_calificacion` generalizada, sin copiar la validación;
  - aceptan solo instrumentos inscritos (`INSTRUMENTO_NO_INSCRITO`);
  - graban con `corredor_id` nulo y origen SISTEMA;
  - devuelven `jsonb {id, vinculadas}`.
- **P-4:** agrega `privado.vincular_propias(p_oficial bigint) RETURNS integer`.
  - Es `SECURITY DEFINER`, con `search_path = ''` y nombres calificados.
  - Vuelve a comprobar `es_admin()` y que `p_oficial` sea una oficial.
  - Hace un solo `UPDATE` que pone `calificacion_oficial_id = p_oficial` en las filas con la llave exacta, `corredor_id IS NOT NULL` y `calificacion_oficial_id IS NULL`, y devuelve cuántas filas cambió.
  - Se le revoca a `PUBLIC` y `anon`.
- **P-5 y P-6:** según lo que acordemos en el §2.
- **Permisos:** `REVOKE` a `PUBLIC` y `anon`, y `GRANT EXECUTE` a `authenticated`. Agrega los códigos nuevos a la traducción de errores del módulo de datos.
- Regenera los tipos.

### T1b · Pantalla (NUAM-65)

- **Grilla del administrador:**
  - agrega los botones **Publicar calificación** (siempre), **Corregir** y **Retirar** (con una fila seleccionada);
  - la selección se habilita también para el administrador;
  - la nota de cada botón se anuncia con `aria-describedby`;
  - el analista y el auditor no ven ninguno de los tres.
- **Rutas solo para el administrador** (`SoloRoles ['administrador']`):
  - `/calificaciones/oficial/nueva`: el formulario en modo `oficial`, con el título «Publicar calificación oficial»;
  - `/calificaciones/:id/corregir`: la página de modificar en modo `oficial`, con la llave en solo lectura.
  - Ninguna de las dos duplica la página.
- **Mensajes:**
  - al publicar: «Publicada.», y si `vinculadas > 0`, «N corredoras ya la tenían y la conservan como su ajuste.»;
  - `OFICIAL_CON_AJUSTES`, `INSTRUMENTO_NO_INSCRITO` y `SOLO_ADMIN`, traducidos.
- **Retirar:** usa la confirmación de Eliminar con el texto «Retirar».
- A 375 px, sin desplazamiento horizontal.

### T2 · Conservación de los ajustes (NUAM-66)

Son las pruebas P14-B (c) y P14-C (b) del §4.

## 4. Pruebas obligatorias

| ID | Tipo | Qué prueba | Archivo |
|---|---|---|---|
| P14-B | BD | Dentro de una transacción revertida:<br>(a) Paula, con `aal2`, publica por montos y por factores; las filas quedan SISTEMA y con `corredor_id` nulo;<br>(b) sin `aal2`, o como María o Jorge, responde `42501`;<br>(c) **T2:** Paula corrige una oficial que María ajustó, y el ajuste queda idéntico (compara sus 30 factores y su versión);<br>(d) **P-4:** María graba una fila AIG 30-09-2025 900020 y después Paula la publica: la fila de María queda vinculada, `vinculadas = 1`, la bitácora tiene el UPDATE y la vista de María muestra una sola fila;<br>(e) retirar una oficial sin ajustes funciona, y una con ajustes responde `OFICIAL_CON_AJUSTES`;<br>(f) un instrumento no inscrito responde `INSTRUMENTO_NO_INSCRITO`, y una llave repetida responde `CALIFICACION_DUPLICADA`;<br>(g) las pruebas de la HU-06, HU-07 y HU-10 siguen en verde. | `supabase/pruebas/pruebas_nube.sql` |
| P14-C | API real | Con el administrador (TOTP, como `cuentas.apitest.ts`), María y Andrés:<br>(a) el administrador publica AIG 30-09-2025 900020, y María y Andrés la ven como «Sistema»;<br>(b) **T2:** María la ajusta, el administrador la corrige, María sigue viendo su ajuste sin cambios y Andrés ve la oficial corregida;<br>(c) retirar con ajustes responde `OFICIAL_CON_AJUSTES`;<br>(d) **limpieza:** María elimina su ajuste y el administrador retira la oficial;<br>(e) María y Andrés no pueden llamar a `publicar_*` (`42501`).<br>Busca por id o por la llave completa. Si no hay credenciales, la prueba se omite. | `app/src/api/publicacion.apitest.ts` |
| P14-U | Unitaria | El estado de los botones del administrador, el modo `oficial` del formulario, los mensajes nuevos y las rutas con un id inválido. | junto a cada módulo |
| M1 | Manual (usuario) | Paula, con su segundo factor, publica AIG 30-09-2025 900020 por factores (F8 = 0,60000000 y F11 = 0,40000000). Ve «Publicada.». María la ve como «Sistema». **Capturas.** | evidencia |
| M2 | Manual (usuario) | María la ajusta (F8 = 0,5) y Paula la corrige (F8 = 0,7 y F11 = 0,3; C-1 de la adenda 5 de D29). María sigue viendo su ajuste con 0,5 («Manual» + «Ajuste»), y Andrés ve la oficial con 0,7 y 0,3. Paula intenta retirarla y ve el mensaje `OFICIAL_CON_AJUSTES`. **Capturas.** | evidencia |
| M3 | Manual (usuario) | María no ve los tres botones nuevos. **Limpieza:** María elimina su ajuste y Paula retira la oficial. Al final hay 10 calificaciones y 0 sesiones. **Capturas.** | evidencia |

Además, deben pasar todos estos controles, sin hallazgos nuevos:
- `npm run db:test`, incluidas las 173 previas;
- `npm run test:api`, incluidas las 52 previas, más las 2 omitidas de la medición;
- `npm test`, incluidas las 303 previas;
- lint, typecheck y build;
- los advisors: 19, y cualquiera nuevo se justifica;
- gitleaks.

Antes de `test:api`, confirma que María, Andrés y Paula no tienen sesión abierta. Al final, `auth.sessions` y `sesiones_actividad` deben quedar en 0, y la nube debe tener las mismas 10 calificaciones de antes.

## 5. Definition of Done

- [ ] Los 5 escenarios de D29 quedan demostrados en la base, en la API y en la pantalla.
- [ ] La cabecera se valida en un solo lugar, y `vincular_propias` es la única función nueva `SECURITY DEFINER`, con `search_path = ''` y la comprobación de rol.
- [ ] Las 4 oficiales que ya existían no cambiaron, y la nube queda sin restos de las pruebas.
- [ ] Documentación al día: la auditoría de la HU-14 y los tipos regenerados.
- [ ] Revisión de pares de la E2: **abierta según D15**.

## 6. Qué me entregas

1. **Primero, el reporte del §2**, antes de escribir la migración.
2. **Antes del `db push`:** la migración, el resultado del ensayo revertido y los advisors.
3. Al cerrar: un resumen de la auditoría y los comandos exactos que el usuario debe aprobar.
4. Cualquier contradicción. **No la resuelvas en silencio: la decido yo.**
