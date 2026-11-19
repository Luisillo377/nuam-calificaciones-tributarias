# Guía de revisión de pares · E1 Acceso seguro y auditoría (D15)

| Campo | Valor |
|---|---|
| Épica | **E1** Acceso seguro y auditoría (Jira **NUAM-5**) · HU-01 a HU-04 |
| Decisión | **D15**: cada HU se cerró técnicamente; la revisión de otro integrante se hace una sola vez para toda la épica |
| Plazo | **25-nov-2026** |
| Estado de las HU | **Hecho (19-nov-2026)** en Jira (NUAM-21 a NUAM-24, NUAM-14 y la épica NUAM-5): revisión terminada por Matías Soto con sesión guiada (`db:test` 121/121, `test:api` 19/19 y pruebas manuales OK); hallazgos E1-R1 a E1-R3 corregidos |
| Matriz de seguridad | [Plan de pruebas y matriz OWASP](../../02_diseno/pruebas/plan_de_pruebas_y_matriz_owasp.md) (T05, revisado por Matías Soto el 19-nov; ver §1 y §3) |

## 1. Asignación

| Revisor | Rol en el informe EV2 | Revisa | Jira |
|---|---|---|---|
| **Matías Soto** | Datos y seguridad | **HU-01** Iniciar sesión y operar según el rol · **HU-02** Aislar la información de cada corredor · **HU-03** Registrar los cambios en una bitácora · **HU-04** Administrar las cuentas de usuario · **T05** Plan de pruebas y matriz OWASP | NUAM-21 · NUAM-22 · NUAM-23 · NUAM-24 · NUAM-14 |

> Construidas por Luis Muñoz; en la Tabla 3 del EV2, el responsable de HU-01 a HU-03 era Matías Soto y el de T05 Matías Cerda. Desviación registrada en la adenda 2 de D15.

## 2. Cómo se reproducen las pruebas (D20 G-7)

Las credenciales de los usuarios de prueba **no salen del `app/.env.test.local` del dueño del proyecto**. Por eso la revisión tiene dos partes.

### 2.1 El revisor, solo y sin credenciales

1. Clona o actualiza el repositorio en `main` y sigue la **Parte A** del README (`npm install`; `app/.env.local` desde `app/.env.example`, que solo tiene la URL y la clave publicable).
2. Lee el código, las migraciones, las auditorías y las evidencias de §3.
3. Corre, desde la raíz:

```bash
npm test
```
Pruebas unitarias del frontend (131 al 15-nov).

```bash
npm run lint && npm run typecheck && npm run build
```
El lint incluye la regla `react/no-danger` (D20 G-6).

### 2.2 Sesión guiada con el dueño (con credenciales)

Las pruebas que necesitan credenciales las **ejecuta el dueño del proyecto** en su equipo, mientras el revisor observa y verifica la salida. El revisor puede pedir que se repita cualquier comando o que se abra cualquier archivo.

```bash
npm run db:test
```
Termina con un error que dice `REPORTE 121 de 121 pruebas OK (todo revertido)`. Ese error es intencional: obliga a Postgres a deshacer todos los datos de prueba.

```bash
npm run test:api
```
Pruebas contra la API real con inicio de sesión real (19 al 15-nov). Antes, el dueño cierra en la app las sesiones de los usuarios de prueba: solo se permite una sesión a la vez (D12).

- **Pruebas manuales** (inicio de sesión con TOTP, bitácora como auditor, alta y baja de cuentas): las hace el dueño en la app y el revisor compara con las capturas de la auditoría.
- Al terminar, el dueño verifica que no quedaron sesiones abiertas.

## 3. Material por historia

### HU-01 · Iniciar sesión y operar según el rol (NUAM-21) · revisa Matías Soto

| Ítem | Detalle |
|---|---|
| Criterios de aceptación | **Esc. 1:** dado que un analista ingresa credenciales correctas, cuando inicia sesión, entonces ve solo las calificaciones de su corredora y no ve las opciones de administración. **Esc. 2:** dado que se superan los intentos fallidos permitidos, cuando intenta entrar de nuevo, entonces el sistema rechaza nuevos intentos por un tiempo y el evento queda en el registro de auditoría. |
| Requisitos | RF-01, RF-02 · RNF-01, RNF-06 · D10, D11, D12, D13 |
| Commits | `4502d6c`, `4c89927`, `0fcfc4a`, `9946216`, `0cbd8a0`, `3dfb601`, `85abb84`, `742b4bb`, `958d3fc` |
| Archivos clave | `app/src/auth/` (`AuthProvider.tsx`, `estado.ts`, `errores.ts`, `sesionUnica.ts`, `bloqueoLogin.ts`, `navegacion.ts`) · `app/src/paginas/LoginPage.tsx`, `VerificacionPage.tsx`, `ConsentimientoPage.tsx` · `app/src/rutas/Guardias.tsx` · migraciones `20261113212917_sesion_vigente.sql`, `20261113213734_consentimiento.sql`, `20261113223749_sesion_unica_inactividad.sql` |
| Auditoría y evidencia | [HU-01_iniciar_sesion.md](../auditorias/HU-01_iniciar_sesion.md) (pruebas manuales del 13-nov, `auth_logs`) |
| Pruebas | BD: S0–S8, C1–C5, U1–U7 · unitarias: `estado.test.ts`, `errores.test.ts`, `sesionUnica.test.ts`, `bloqueoLogin.test.ts`, `navegacion.test.ts`, `env.test.ts` |

### HU-02 · Aislar la información de cada corredor (NUAM-22) · revisa Matías Soto

| Ítem | Detalle |
|---|---|
| Criterios de aceptación | **Esc. 1 (ajuste local):** dado que la Bolsa publicó una calificación para COPEC, cuando la corredora X la modifica, entonces X ve su propia versión con origen «Manual» y la corredora Y sigue viendo la versión de la Bolsa. **Esc. 2 (acceso indebido):** dado que un usuario pertenece a la corredora Y, cuando intenta consultar por la API un registro de X, entonces la consulta no devuelve ningún registro, porque las políticas RLS lo filtran en la base. |
| Requisitos | RF-08 · RNF-04 · D14 |
| Commits | `4e65c1b`, `60798da`, `3814077` |
| Archivos clave | `supabase/migrations/20261113203003_seguridad_rls.sql`, `20261114020624_ajuste_local_corredora.sql` · `app/src/api/aislamiento.apitest.ts` |
| Auditoría y evidencia | [HU-02_aislar_corredor.md](../auditorias/HU-02_aislar_corredor.md) |
| Pruebas | BD: S0–S2, H1–H12 · API: `aislamiento.apitest.ts` (4) |

### HU-03 · Registrar los cambios en una bitácora (NUAM-23) · revisa Matías Soto

| Ítem | Detalle |
|---|---|
| Criterios de aceptación | **Esc. 1:** dado que un analista modifica el factor 8 de una calificación, cuando graba, entonces la bitácora guarda fecha y hora, usuario, corredor, acción, origen, valor anterior y valor nuevo. **Esc. 2:** dado que existe un registro en la bitácora, cuando cualquier usuario intenta editarlo o eliminarlo, entonces la operación es rechazada. |
| Requisitos | RF-17 · RNF-05, RNF-02 · D16, D17 |
| Commits | `46cff28`, `265402a`, `fb283b6`, `821a118`, `224de8c`, `14af5b6`, `8501f30`, `48780c4`, `1a61d35`, `f941721`, `c3b7b73` |
| Archivos clave | `supabase/migrations/20261114024232_bitacora_consulta.sql` (y los triggers de `20261113202950_logica.sql`) · `app/src/bitacora/` (`consulta.ts`, `diferencias.ts`) · `app/src/paginas/BitacoraPage.tsx` · `app/src/api/bitacora.apitest.ts` |
| Auditoría y evidencia | [HU-03_bitacora.md](../auditorias/HU-03_bitacora.md) · captura B7: [evidencias/HU-03_B7_bitacora_ajuste_ADP.png](../auditorias/evidencias/HU-03_B7_bitacora_ajuste_ADP.png) |
| Pruebas | BD: B1–B3g · unitarias: `consulta.test.ts`, `diferencias.test.ts` · API: `bitacora.apitest.ts` (6) |

### HU-04 · Administrar las cuentas de usuario (NUAM-24) · revisa Matías Soto

| Ítem | Detalle |
|---|---|
| Criterios de aceptación | **Esc. 1:** dado que el administrador registra a un analista de la corredora X, cuando el analista inicia sesión, entonces solo ve las calificaciones de X. **Esc. 2:** dado que el administrador desactiva una cuenta, cuando ese usuario intenta entrar, entonces el acceso es rechazado y sus registros siguen en la bitácora. |
| Requisitos | RF-15, RF-16 · RNF-01, RNF-06 · Tabla 17 del EV2 · D12, D19 (con sus adendas) |
| Commits | `b962464`, `46726a6`, `b4b6e54`, `0290df6`, `0107bb6`, `304dc22`, `437e0ac` |
| Archivos clave | `supabase/migrations/20261115205420_cuentas.sql` · `supabase/functions/admin-crear-usuario/` y `supabase/functions/_shared/cuentas.ts` · `app/src/cuentas/` · `app/src/paginas/UsuariosPage.tsx`, `ActivarCuentaPage.tsx` · `app/scripts/m2-ajuste-camila.ts` · `app/src/api/cuentas.apitest.ts` |
| Auditoría y evidencia | [HU-04_cuentas.md](../auditorias/HU-04_cuentas.md) · capturas M1/M2 en [evidencias/](../auditorias/evidencias/) (`HU-04_M1_*`, `HU-04_M2_*`; la captura 2 es una desviación aceptada) |
| Pruebas | BD: R1–R3, A1–A6 · unitarias: `validacion.test.ts`, `mensajes.test.ts`, `registro.test.ts`, `activarCuenta.test.tsx` · API: `cuentas.apitest.ts` (7, necesita el TOTP de la administradora) |

### T05 · Plan de pruebas y matriz OWASP (NUAM-14) · revisa Matías Soto

| Ítem | Detalle |
|---|---|
| Entregable | [`docs/02_diseno/pruebas/plan_de_pruebas_y_matriz_owasp.md`](../../02_diseno/pruebas/plan_de_pruebas_y_matriz_owasp.md): estrategia y niveles de prueba (§1), matriz OWASP Top 10 (§2), trazabilidad por HU (§3 y §4), diferencias con el Informe EV2 resueltas por D20 (§5) y defectos de T05 (§6) |
| Qué revisar | Cada riesgo **cubierto** (A05, A06, A07, A08 y A09) y cada parte con ✅ de los parciales (A01 a A04). Para cada uno, comprueba que la prueba citada **existe**, que **demuestra lo que dice la matriz** y que **pasa**. Cita archivo:línea. Revisa también que el resumen bajo la matriz cuadre: 5 cubiertos, 4 parciales, 0 solo planificados y 1 no aplica (A10) |
| Requisitos | Tablas 20 y 22 del Informe EV2 · D20 (G-1 a G-8) · adendas 1 y 2 de D15 |
| Commits | `56a7c53`, `f200ea8`, `70cb377`, `11a0b26`, `1b15cda`, `2c69ae3`, `03f44b7` |
| Archivos clave | El plan · `.github/workflows/ci.yml` (jobs `app` y `secretos`) · `.github/dependabot.yml` · `.gitleaksignore` · `app/.oxlintrc.json` (`react/no-danger`) · `supabase/pruebas/pruebas_nube.sql` (familias S, C, U, H, B, R, A e I) · `app/src/api/*.apitest.ts` |
| Sin credenciales (§2.1) | `npm test` (131) y `npm run lint && npm run typecheck && npm run build` · el CI de `main` en GitHub Actions (jobs `app` y `secretos` en verde; última evidencia en la matriz: runs 43932893199 y 43935820551) · `.gitleaksignore`: solo dos huellas exactas, cada una con su razón, sin excepciones por ruta ni por patrón · `dependabot.yml`: una entrada npm en la raíz (cubre `app/`), GitHub Actions, y `@types/node` sin saltos de versión mayor |
| Sesión guiada (§2.2) | `npm run db:test` (121 pruebas, entre ellas I1–I3 de inyección SQL y Z1 de `search_path`) y `npm run test:api` (19, entre ellas G-2 de `cuentas.apitest.ts`). Las corre el dueño; el revisor verifica que la salida coincide con lo que cita la matriz |

## 4. Lista de verificación

Marca cada casilla en la HU que revisas. Si algo no se cumple, repórtalo (§5). La [matriz OWASP](../../02_diseno/pruebas/plan_de_pruebas_y_matriz_owasp.md) indica qué prueba demuestra cada control.

**RLS y permisos por rol**
- [ ] Toda tabla nueva tiene RLS y políticas en la misma migración (S0 en verde).
- [ ] Un analista no ve ni modifica datos de otra corredora (S1, S2, H y la API real).
- [ ] Las acciones de administrador exigen rol administrador **y** segundo factor (`es_admin()` con `aal2`).
- [ ] Ocultar un botón no es el control: la base rechaza la operación aunque se llame directo a la API.
- [ ] Las funciones `SECURITY DEFINER` tienen `SET search_path = ''`, `REVOKE` a `PUBLIC` y `anon`, y su propia comprobación de rol.

**Errores sin detalles técnicos**
- [ ] Los mensajes al usuario no muestran SQL, códigos de Postgres, JWT ni trazas.
- [ ] El inicio de sesión no revela si falló el correo o la contraseña.
- [ ] La Edge Function responde 400/401/403/409/500 con mensajes humanos.

**Sin secretos en el frontend**
- [ ] Solo la clave publicable está en el repositorio (`app/.env.example`); la app se niega a arrancar con una clave secreta.
- [ ] La clave secreta (`service_role`) existe solo en la Edge Function, como variable del runtime.
- [ ] No hay contraseñas, secretos TOTP ni tokens en el código, en los commits ni en los registros.

**Bitácora inalterable**
- [ ] Nadie, ni el dueño de la tabla, puede hacer UPDATE, DELETE ni TRUNCATE sobre `bitacora` (B2, B4).
- [ ] Desactivar una cuenta no cambia sus filas en la bitácora (A1, M2).
- [ ] Los números de la bitácora se muestran exactos, sin pasar por punto flotante (B3f).

**Sesión única (D12)**
- [ ] Un segundo navegador con la misma cuenta recibe «Ya tienes una sesión abierta…» (U1, U2).
- [ ] Tras 30 minutos sin actividad la sesión se cierra (U3, U6).
- [ ] «Cerrar sesión» invalida el token en el servidor (S8) y el administrador puede cerrar las sesiones de otro (A5).

**Accesibilidad básica**
- [ ] Se puede usar todo con teclado y el foco es visible.
- [ ] Las tablas tienen `<th scope>` y los campos tienen `<label>`.
- [ ] Los diálogos atrapan el foco y se cierran con Esc.
- [ ] Los avisos usan `role="alert"` o `role="status"`.
- [ ] La pantalla funciona a 375 px de ancho sin desplazamiento horizontal de la página.

## 5. Cómo reportar un hallazgo

Cada hallazgo va como **comentario en la tarjeta Jira de la HU** (NUAM-21 a NUAM-24) **o de la T05** (NUAM-14), con este formato:

```
Hallazgo: <título corto>
Severidad: alta | media | baja
Pasos para reproducir:
1. …
2. …
Resultado esperado: …
Resultado obtenido: …
Evidencia: <captura, salida del comando o archivo:línea>
```

- **Alta:** expone datos de otra corredora, permite alterar la bitácora o saltar un rol, o deja un secreto expuesto.
- **Media:** un criterio de aceptación no se cumple o una prueba no reproduce lo que dice la auditoría.
- **Baja:** mensajes, textos, accesibilidad o documentación.

El Tech Lead convierte los hallazgos en un encargo de corrección. Las HU siguen En revisión hasta que se corrijan los de severidad alta y media. Si no hay hallazgos, deja un comentario «Revisada sin hallazgos» con la fecha.

## 6. Credenciales

- **D20 G-7:** las contraseñas de los usuarios de prueba y el secreto TOTP de la administradora **no salen del `app/.env.test.local` del dueño del proyecto**. Ese archivo está en `.gitignore` y nunca se sube.
- **Sin credenciales**, el revisor corre solo lo que no las necesita: revisión del código, `npm test`, lint, typecheck y build (§2.1).
- **Con credenciales** (`db:test`, `test:api` y las pruebas manuales), se hace una **sesión guiada**: las ejecuta el dueño mientras el revisor observa y verifica (§2.2).
- Nadie comparte credenciales por chat, correo ni Jira.
- Esta guía no contiene contraseñas, secretos TOTP ni tokens, y los reportes tampoco deben contenerlos (si una captura los muestra, se tapan antes de adjuntarla).
- No se usan atajos para entrar como otra persona: ni tokens copiados, ni `t_como`, ni la clave `service_role`.
