# Plan de pruebas y matriz OWASP · Mantenedor de Calificaciones Tributarias nuam

| Campo | Valor |
|---|---|
| Actividad | **T05** Plan de pruebas y matriz OWASP (Jira **NUAM-14**) |
| Estado | **Borrador para revisión**, actualizado con **D20** (brechas G-1 a G-8). Lo revisa Matías Cerda (responsable de T05 en la Tabla 3 del Informe EV2). |
| Fecha | 15-nov-2026 (D20 aplicada el mismo día) |
| Fuentes | Informe Diagnóstico vigente (`Informe_Diagnostico_nuam_ready.docx`): Tabla 9 (RF-01 a RF-19), Tabla 10 (RNF-01 a RNF-10) y **§4.4, Tabla 19 (riesgos OWASP)**, que es la fuente de los riesgos de esta matriz (D20 G-1) · Informe EV2 (`docs/02_diseno/Informe_EV2_Diseno_Solucion_nuam.docx`): Tabla 17 (autenticación), Tabla 20 (amenazas), Tabla 21 (codificación segura) y Tabla 22 (plan por nivel) · auditorías de HU-01 a HU-04 (`docs/03_construccion/auditorias/`) · decisiones D8 a D19 (`docs/02_decisiones.md`) |
| Alcance | Las pruebas que ya existen (E1, cerrada técnicamente) y las que la E2 debe agregar (HU-05 a HU-15) |

Este documento actualiza la Tabla 22 del EV2 con lo que realmente se construyó: desde D8 la base vive en Supabase en la nube, así que los scripts de Docker del EV2 (`04_pruebas_modelo.sql` y `06_pruebas_seguridad.sql`) se portaron a una sola batería que corre en la nube dentro de una transacción que se revierte.

## 1. Estrategia de pruebas

### 1.1 Niveles

| Nivel | Qué prueba | Comando | Dónde vive | Cuándo | Criterio de aprobación | Estado al 15-nov |
|---|---|---|---|---|---|---|
| **Unitarias** | Lógica del frontend sin red: estado de la sesión, mensajes de error, sesión única, consulta y diferencias de la bitácora, validación de cuentas (RUT, correo, contraseña), manejador de la Edge Function con dobles, página de activación, variables de entorno | `npm test` | `app/src/**/*.test.ts(x)` (Vitest) · el manejador en `supabase/functions/admin-crear-usuario/manejador.ts` | En cada cambio y en el CI (cada push y pull request) | 100 % en verde | ✅ **131/131** en 12 archivos |
| **Base en la nube, revertida** | Cálculo (P), integridad, RLS por rol (S), consentimiento (C), sesión única (U), ajuste local (H), bitácora (B), RUT (R), cuentas (A) e inyección SQL (I) | `npm run db:test` | `supabase/pruebas/pruebas_nube.sql` | Antes de cada `db push` (ensayo con la migración nueva antepuesta), después de aplicarla y en cada cierre de HU, registrado en la auditoría. **No corre en el CI** (D20 G-3) | El reporte dice `REPORTE N de N pruebas OK (todo revertido)`; ninguna `FALLA` | ✅ **120/120** |
| **API real** | Lo mismo que vería un atacante con un token válido: PostgREST y la Edge Function con inicio de sesión real | `npm run test:api` | `app/src/api/*.apitest.ts` · config. `app/vitest.api.config.ts` (un archivo a la vez, D12) | Al cerrar cada HU y antes de cada entrega. No corre en el CI (necesita credenciales) | 100 % en verde; sin usuarios ni sesiones de prueba al terminar | ✅ **19/19** (HU-02 4, HU-03 6, HU-04 7, inyección SQL 2) |
| **Manuales con evidencia** | Escenarios Gherkin que necesitan una pantalla y una persona: inicio de sesión con TOTP, bloqueo por intentos, bitácora vista por el auditor, alta y baja de cuentas | El usuario en la app (`npm run dev`), con su propio inicio de sesión | Capturas en `docs/03_construccion/auditorias/evidencias/` y registro en la auditoría de cada HU | Al cerrar cada HU | Cada paso con su resultado y su captura; al terminar, 0 filas en `auth.sessions` | ✅ HU-01 (manual 13-nov), HU-03 (B7), HU-04 (M1/M2) |
| **Rendimiento** | Vista previa de un CSV de 10.000 filas (RNF-03) | Abrir `docs/02_diseno/pruebas/prueba_rendimiento_csv.html` en Chrome, Edge y Firefox | `docs/02_diseno/pruebas/` · histórico del EV2 en `docs/02_diseno/sql/08_pruebas_rendimiento.sql` y `resultado_pruebas_rendimiento.txt` | Antes de cada entrega y al terminar HU-11 | Vista previa en menos de 3 s (RNF-03); grabado de 10.000 filas en menos de 60 s y página de la grilla en menos de 1 s (criterios del equipo, EV2) | ✅ vista previa 150–340 ms (12-nov, EV2) · ⏳ grabado y grilla en la nube con HU-11 y HU-05 |
| **Controles estáticos** | Estilo (incluida `react/no-danger`), tipos, compilación, dependencias vulnerables y secretos en el historial | `npm run lint` · `npm run typecheck` · `npm run build` · `npm audit --omit=dev --audit-level=high` · gitleaks 8.21.2 (job `secretos`, historial completo) · Dependabot semanal | `.github/workflows/ci.yml` · `.github/dependabot.yml` · `app/.oxlintrc.json` | En el CI, en cada push y pull request; Dependabot cada lunes | CI en verde | ✅ lint, tipos, build y `npm audit` en verde (job `app` del CI sobre `f200ea8`) · Dependabot ejecutado el 16-nov (4 pull requests abiertas, sin integrar) · ⏳ gitleaks: el primer run sobre `f200ea8` encontró 2 falsos positivos, excluidos por huella exacta (ver nota de A05); en local da 0 hallazgos y falta su verde en el CI |
| **Advisors de Supabase** | Configuración de seguridad y rendimiento de la base | Supabase → *Advisors* (o la herramienta `get_advisors`) | Registrado en cada auditoría | Después de cada `db push` | Sin hallazgos nuevos fuera de los aceptados (R-1 y R-3 de HU-01) | ✅ 15-nov |

### 1.2 Criterios de entrada

- La HU tiene encargo y decisiones vigentes (`docs/03_construccion/encargos/`, `docs/02_decisiones.md`).
- Las migraciones nuevas pasaron el **ensayo revertido** antes de `db push`.
- `app/.env.local` (URL y clave publicable) y, para `test:api`, `app/.env.test.local` creado desde `app/.env.test.example` por cada persona.
- Los usuarios de prueba **no tienen sesiones abiertas** (sesión única, D12): se cierran con «Cerrar sesión» en la app o con el SQL de respaldo del README.

### 1.3 Criterios de salida (una HU se cierra técnicamente, D15)

- `db:test`, `npm test`, lint, typecheck y build en verde; `test:api` en verde con credenciales.
- Las pruebas manuales de los escenarios Gherkin, con captura en la auditoría.
- Advisors sin hallazgos nuevos.
- 0 sesiones abiertas y 0 usuarios de prueba (`@nuam.test`) al terminar.
- Auditoría de la HU con trazabilidad, hallazgos corregidos y «Deuda técnica: ninguna».
- La revisión de pares queda abierta y se hace por épica (D15).

### 1.4 Ambiente

- **Solo la nube:** proyecto Supabase `cyyrrhjvzhzykuvetfqg`. No se levanta Supabase local (D8). La CLI se usa siempre con `--remote`.
- **Nunca datos reales:** usuarios, corredoras y calificaciones son ficticios (`supabase/seed.sql`). Las pruebas de la base crean sus datos (`prueba.*@nuam.test`) dentro de una transacción que termina en `RAISE EXCEPTION`, así que no dejan nada.
- **Sin atajos de sesión en pruebas manuales:** ni tokens copiados, ni `t_como`, ni la clave `service_role` para «entrar como» alguien. `t_como` existe solo dentro del ensayo revertido.
- **Credenciales:** cada persona en su propio `app/.env.test.local` (ignorado por git). Las pruebas las leen; nadie las imprime, copia ni comparte por chat.
- **La clave secreta** existe solo en la Edge Function (variable del runtime). La app se niega a arrancar si alguien la pone en `.env.local` (`app/src/lib/env.ts`).
- Navegadores soportados (RNF-10): Chrome, Edge y Firefox actuales.

## 2. Matriz OWASP Top 10 (2021)

**Regla de estado:** ✅ **cubierto** solo si una prueba en verde lo demuestra hoy. Si no, **planificado** (con la HU o la tarea que lo cubrirá) o **no aplica** (con su razón). Un riesgo puede tener amenazas cubiertas y otras planificadas: se indica cada una.

| Riesgo | Amenaza concreta en nuam | Control (archivo o decisión) | Prueba que lo demuestra (ID · archivo) | Estado |
|---|---|---|---|---|
| **A01** Pérdida de control de acceso | (a) La corredora Y lee o modifica datos de X cambiando un ID en la API (EV2 T20 n.° 1). (b) Un analista se asigna el rol de administrador (n.° 2). (c) Un administrador sin segundo factor opera. (d) Una cuenta desactivada sigue viendo datos. (e) Clickjacking o CSRF (n.° 15). | RLS en todas las tablas (`20261113203003_seguridad_rls.sql`), `(SELECT f())` por rendimiento · D14 (ajuste local, `v_calificaciones_vigentes` security_invoker) · `es_admin()` exige `aal2` · D10 `sesion_vigente()` · D19: sin `UPDATE` directo sobre `usuarios`, `INSERT` por columnas · menú y rutas por rol (`navegacion.ts`, `SoloRoles`) | (a) S1, S2, H2–H7 (`pruebas_nube.sql`) · `aislamiento.apitest.ts` esc. 1 y 2 · B4 (`bitacora.apitest.ts`, analista con 0 filas) · (b) S1 «María se cambia el rol», A6 (`pruebas_nube.sql`) · A8 PATCH (`cuentas.apitest.ts`) · (c) S4/S5, A3 (`pruebas_nube.sql`) · `estado.test.ts` · (d) S6, A2 (`pruebas_nube.sql`) · M2.3 (captura 5) · `navegacion.test.ts` | ✅ (a)–(d) · (e) **planificado (T20)**: `frame-ancestors 'none'` es parte de la CSP que define el servidor de despliegue de Docker (D20). El token viaja en el encabezado `Authorization`, no en cookies (supabase-js), así que no hay CSRF clásico |
| **A02** Fallas criptográficas | (a) Tráfico sin cifrar. (b) La clave secreta llega al navegador. (c) Contraseñas en texto plano o datos sin cifrar en reposo. (d) Respaldo sin protección. | `env.ts` exige `https` y rechaza claves secretas (D9, RNF-06) · Supabase Auth (bcrypt) y cifrado en reposo de Supabase · RNF-08 respaldo | (a) `env.test.ts` «rechaza http sin TLS» · (b) `env.test.ts` «rechaza una secret key nueva», «rechaza la service_role legada» | ✅ (a) y (b) · (c) **control de la plataforma**, sin prueba propia: no se marca cubierto · (d) **planificado (T20, RNF-08)** |
| **A03** Inyección | (a) SQL en filtros o en funciones (EV2 T20 n.° 4). (b) XSS que roba la sesión (n.° 9). (c) Fórmulas maliciosas en un CSV exportado (n.° 10). | PostgREST y supabase-js parametrizados; las funciones no arman SQL con texto (`format()` con `%L`); tipos y largos estrictos. **Control adicional de la plataforma** (no reemplaza la prueba de parametrización): el cortafuegos de Cloudflare delante de Supabase corta con 403 las URL con `DROP TABLE` o `x' OR 1=1--` (X-7) · React escapa el contenido; sin `dangerouslySetInnerHTML` · `neutralizarFormula` (Código 6 del EV2) | (a) **I1** (`ingresar_por_montos` guarda literalmente un instrumento `X'; DROP TABLE F;--` y una descripción `'; DROP TABLE bitacora; -- ' OR '1'='1 "--`, dentro del largo de cada campo; las tablas siguen y solo se agrega esa fila), **I2** (el filtro `' OR '1'='1` devuelve 0 filas), **I3** (`ajustar_calificacion_oficial` guarda literalmente `'); DELETE FROM factores; UPDATE usuarios SET rol='administrador'; --` y nada cambia) en `pruebas_nube.sql` · **G-2** en `cuentas.apitest.ts`: la Edge Function recibe en el cuerpo del POST un nombre `Robert'); DROP TABLE usuarios;-- ' OR '1'='1` que llega al INSERT de PostgREST como dato y la base rechaza con 409 por el RUT repetido, sin dejar ninguna cuenta (**división de cobertura:** esta prueba demuestra que la carga se evalúa como dato y no altera nada; que el texto se **guarda literal** lo demuestran I1 e I3 en la base), y cinco filtros de PostgREST con comillas, `OR`, comentarios, paréntesis y comas devuelven 0 filas sin borrar nada · (b) `react/no-danger` como `error` en `app/.oxlintrc.json` (verificado con una muestra que usa `dangerouslySetInnerHTML`: oxlint la marca como error) | ✅ (a) y (b, lint) · (b, CSP) **planificado (T20)** · (c) **planificado**: prueba unitaria de `neutralizarFormula` con HU-15 (T19) |
| **A04** Diseño inseguro | (a) Un CSV con errores deja datos grabados a medias (n.° 11). (b) Archivo demasiado grande o que no es CSV. (c) La vista previa de un chat gasta el enlace de activación (Z-5 de D19). (d) Dos administradores se desactivan a la vez y no queda ninguno (Z-2). | Carga en dos pasos con una transacción por archivo y límites de 10 MB y 10.000 filas (D5, D7) · bucket privado solo `.csv` · D19 adenda Z-5: enlace con `token_hash`, verifica al pulsar · `pg_advisory_xact_lock` en `admin_desactivar_usuario` | (b) S1 «María sube un archivo que no es CSV» y «a la carpeta de Y» (`pruebas_nube.sql`) · (c) `activarCuenta.test.tsx` (la página no llama a `verifyOtp` al cargar) · `registro.test.ts` «armarEnlace» · (d) A4 (`pruebas_nube.sql`; el caso es inalcanzable por un solo llamador, Z-2) | ✅ (b), (c) y (d) · (a) **planificado (HU-11, T16)** |
| **A05** Configuración insegura | (a) Una tabla nueva sin RLS (n.° 6). (b) La clave `service_role` en el frontend o en GitHub (n.° 5). (c) Funciones `SECURITY DEFINER` mal configuradas. (d) Auth en la nube distinto de lo documentado (Z-4). | S0 en cada ensayo · `env.ts` · D9 (solo la clave publicable va al repo) · `SET search_path = ''` y `REVOKE … FROM PUBLIC, anon` en cada función privilegiada · Advisors · `supabase config diff` (solo lectura) | (a) S0 (`pruebas_nube.sql`) · (b) `env.test.ts` · `.gitignore` · (c) A3 y A8 (las funciones rechazan a quien no es administrador con aal2) · Advisors del 15-nov sin hallazgos nuevos · (d) `config diff` del 15-nov: contraseña mínima 12, *Site URL* y *Redirect URL* como en la auditoría de HU-04 | ✅ (a), (c) y (d) · (b) ✅ en el frontend (`env.test.ts`); en el historial de git, **gitleaks** en el CI (D20 G-5): **parcial hasta que el job `secretos` quede en verde en el CI** (ver la nota bajo la matriz). S0 no corre en el CI a propósito (D20 G-3, ver X-4) |
| **A06** Componentes vulnerables | Una librería con una vulnerabilidad conocida (n.° 12). | `npm audit --omit=dev --audit-level=high` detiene el CI · `package-lock.json` versionado · versiones exactas en `package.json` | CI de GitHub Actions en verde (último run sobre `437e0ac`, 16-nov 00:27 UTC) · `.github/dependabot.yml` (npm en `/`, que cubre también el workspace `app/` porque hay un solo `package-lock.json`; GitHub Actions; semanal; `@types/node` sin saltos de versión mayor) · `@types/node` fijado en 22.20.5, alineado con el runtime mínimo (Node 22: CI, `engines`, README) · gitleaks fijado en 8.21.2 con SHA-256 verificado | ✅ `npm audit` · Dependabot **ejecutado** el 16-nov: abrió 4 pull requests. **Decisión del Tech Lead (16-nov):** #1 (`actions/setup-node` 4 → 7) y #2 (`actions/checkout` 4 → 7) se aceptan cuando todo el CI quede en verde; #3 y #4 (`@types/node` 24 → 26) se rechazan, porque los tipos siguen al runtime mínimo soportado (Node 22) y #4 además duplicaba #3 (la entrada `/app` sobraba y se eliminó) · gitleaks: ver la nota de A05. Queda parcial hasta que el CI completo esté en verde |
| **A07** Fallas de identificación y autenticación | (a) Fuerza bruta o robo de credenciales (n.° 3). (b) Contraseñas débiles. (c) Sesiones que no expiran o tokens que siguen sirviendo tras cerrar sesión. (d) Dos sesiones simultáneas de la misma cuenta. (e) Enumerar cuentas por los mensajes de error. (f) Administrador sin segundo factor. | D13 (límite de Supabase Auth + formulario bloqueado 5 min) · Tabla 17: mínimo 12 con mayúsculas, minúsculas y números · D10 (`sesion_vigente`) y JWT de 1 h · D12 (sesión única y 30 min de inactividad) · mensaje genérico (`errores.ts`) · TOTP (RNF-01) | (a) `errores.test.ts` (429) · `bloqueoLogin.test.ts` (6) · manual HU-01 esc. 2 (13-nov, `auth_logs`) · (b) A9 (`validacion.test.ts`) y política de Auth en 12 verificada con `config diff` · (c) S8 (`pruebas_nube.sql`) · manual HU-01 con token real tras cerrar sesión · (d) U1–U7 (`pruebas_nube.sql`) · `sesionUnica.test.ts` · (e) `errores.test.ts` «un correo inexistente recibe el mismo mensaje» · (f) S4, S5, A3 · `estado.test.ts` · `cuentas.apitest.ts` (TOTP real) | ✅ (a)–(f) |
| **A08** Fallas de integridad de software y datos | (a) Un factor alterado sin dejar rastro (n.° 7). (b) Factores inconsistentes (suma F8–F16 mayor que 1, fuera de rango). (c) Pérdida de precisión de los números en la pantalla de la bitácora. | Triggers de bitácora y `tr_bitacora_inalterable` + `tr_bitacora_sin_truncate` (RNF-05) · CHECK y validación de la suma (D1) · `json_numeros_exactos` (D17) · `npm ci` con lockfile | (a) B1, B2 (UPDATE, DELETE y TRUNCATE para todos los roles y el dueño), B3g (`pruebas_nube.sql`) · B4 PATCH/DELETE (`bitacora.apitest.ts`) · (b) P3 (`pruebas_nube.sql`) · (c) B3f (`pruebas_nube.sql`) · B5 (`diferencias.test.ts`) | ✅ (a)–(c) |
| **A09** Fallas de registro y monitoreo | (a) Un cambio sobre calificaciones sin registro. (b) Uso indebido por un usuario autorizado (n.° 13). (c) Intentos de inicio de sesión fallidos que nadie ve. | Bitácora por triggers, consultada por el auditor (RF-17, D16) · desactivación inmediata (RF-16, D19) · registro de auditoría de Supabase Auth | (a) B1, B3b–B3g (`pruebas_nube.sql`) · B7 (captura de HU-03) · (b) A1 (la bitácora no cambia al desactivar) · M2.2–M2.5 (capturas 4, 5 y 7) · (c) manual HU-01 esc. 2: cada intento quedó en `auth_logs` | ✅ (a)–(c). Límite conocido: el plan Free conserva los registros de Auth **1 día** (R-6 de HU-01); para la defensa se captura la evidencia el mismo día |
| **A10** SSRF | Que el servidor haga peticiones a una dirección que entrega el usuario. | Ningún componente propio hace peticiones a URL del usuario. La Edge Function solo llama a la URL del proyecto (variable del runtime) y arma el enlace con un origen de una lista cerrada (`ORIGENES_APP`) | `registro.test.ts`: un origen que no está en la lista recibe 403 | **No aplica** (EV2 §2.5.3) |

**Nota de A05 · primer run de gitleaks (16-nov, CI sobre `f200ea8`):** el job `secretos` quedó en rojo con **2 hallazgos `generic-api-key` que no son secretos**, revisados por el Tech Lead: (1) la clave **publicable** de Supabase en `app/.env.example` (commit `5018de4`, línea 12), pública por diseño (D9); (2) un `token_hash` **ficticio** en un doble de prueba de `app/src/cuentas/registro.test.ts` (commit `0290df6`, línea 30). Se excluyeron en `.gitleaksignore` **solo esas dos huellas exactas** (`commit:archivo:regla:línea`), cada una con su razón; la regla `generic-api-key` sigue activa, no hay excepciones por ruta ni por patrón y el historial no se tocó. Verificación local con el binario oficial 8.21.2 (SHA-256 verificado): `gitleaks git --redact --exit-code 1 .` → 42 commits, **0 hallazgos**; sin el archivo, los mismos 2 hallazgos (control). A05 pasa a cubierto cuando el CI lo confirme.

**Resumen (con D20):** de los 10 riesgos, **3 cubiertos por completo** (A07, A08, A09), **6 parciales** (A01, A02, A03, A04, A05, A06: con amenazas cubiertas y otras planificadas o pendientes de su primera ejecución en el CI), **0 solo planificados** y **1 no aplica** (A10).

## 3. Trazabilidad de la E1 (HU-01 a HU-04, cerradas técnicamente)

| Requisito | HU | Pruebas automáticas | Pruebas manuales y evidencia |
|---|---|---|---|
| **RF-01** Iniciar sesión (sin rol no entra; administrador con segundo factor) | HU-01 | `estado.test.ts`, `errores.test.ts`, `navegacion.test.ts` · S4, S5, S6, C1–C5 (`pruebas_nube.sql`) | Manual HU-01 con los 4 usuarios (13-nov), TOTP de Paula |
| **RF-02** Cerrar sesión (el token anterior se rechaza) | HU-01 | S8 (`pruebas_nube.sql`) | Manual HU-01 con el token real de María |
| **RF-08** Ajustar calificación oficial | HU-02 | H1–H12 (`pruebas_nube.sql`) · `aislamiento.apitest.ts` esc. 1 | — |
| **RF-15** Registrar usuario | HU-04 | A6 (`pruebas_nube.sql`) · `registro.test.ts`, `validacion.test.ts`, `mensajes.test.ts`, `activarCuenta.test.tsx` · A7 (`cuentas.apitest.ts`) | M1 (capturas 1 y 3) |
| **RF-16** Desactivar usuario | HU-04 | A1–A5 (`pruebas_nube.sql`) · A8 (`cuentas.apitest.ts`) · `estado.test.ts` | M2 (capturas 4, 5 y 7) |
| **RF-17** Consultar bitácora | HU-03 | B1–B3g (`pruebas_nube.sql`) · `consulta.test.ts`, `diferencias.test.ts` · B4 (`bitacora.apitest.ts`) | B7 (captura de HU-03) |
| **RNF-01** Supabase Auth, segundo factor y RBAC | HU-01, HU-04 | S0–S7, A3 · `estado.test.ts`, `navegacion.test.ts` · `cuentas.apitest.ts` (TOTP) | Manual HU-01 (TOTP) |
| **RNF-02** Exactitud (NUMERIC, cálculo en la base) | HU-03 (en E1); HU-06/07 en E2 | P1 (ejemplo del HDU), P3, B3f (`pruebas_nube.sql`) · `diferencias.test.ts` | — |
| **OWASP A03** Inyección SQL (D20 G-2) | Transversal | I1–I3 (`pruebas_nube.sql`) · G-2 (`cuentas.apitest.ts`) | — |
| **RNF-04** Aislamiento por corredor (RLS en todas las tablas) | HU-02 | S0, S1, S2, H4–H7 · `aislamiento.apitest.ts` | Manual HU-01 con María (0 filas de otras corredoras) · M1 (captura 3) |
| **RNF-05** Bitácora de solo inserción | HU-03 | B2, B3g · B4 PATCH y DELETE | — |
| **RNF-06** HTTPS, contraseñas con hash, cifrado | HU-01, HU-04 | `env.test.ts` · A9 | Política de Auth en 12, verificada con `config diff` |
| **D12** Sesión única y 30 min de inactividad | HU-01, HU-04 | U1–U7 · `sesionUnica.test.ts` · A5 | Manual HU-01 (dos navegadores) · M2.4 (captura 6) |
| **D13** Límite de intentos | HU-01 | `errores.test.ts`, `bloqueoLogin.test.ts` | Manual HU-01 esc. 2 (`auth_logs`) |

## 4. Pruebas que la E2 debe agregar (HU-05 a HU-15)

| HU | Requisitos | Pruebas previstas | Nivel |
|---|---|---|---|
| **HU-05** Consultar con filtros | RF-03, RNF-07 | Filtros por mercado, origen y período; «No hay registros»; Limpiar; 30 factores a 8 decimales con coma; paginación en el servidor; la grilla usa `v_calificaciones_vigentes` | Unitarias · API (aislamiento en la grilla) · rendimiento: primera página en menos de 1 s con 10.000 filas (EV2 R4) · manual esc. 1–3 |
| **HU-06** Ingresar por montos | RF-04, RF-05, RNF-02, RNF-09 | Ejemplo del HDU (F8 = 0,52277431 y los 6 factores); montos en cero no habilitan Grabar; secuencia automática mayor a 10.000 (la inyección SQL ya la cubre I1) | BD (P1 ya existe) · unitarias · manual |
| **HU-07** Ingresar o corregir factores | RF-06, D1 | Suma F8–F16 de 1,05 rechazada y de 1,00 grabada; 9 decimales se redondean a 8; factor fuera de 0..1 rechazado | BD (P3 ya cubre la suma y el rango) · unitarias · manual |
| **HU-08** Modificar y eliminar | RF-07, RF-09, D3 | Recalcula factores y guarda la fecha de modificación; eliminar pide confirmación y deja el DELETE en la bitácora (B3d ya prueba la foto del DELETE); Y no puede modificar ni eliminar lo de X | BD · API · manual |
| **HU-09** Ver el origen | RF-03 | Columna Origen con Sistema, Archivo o Manual | Unitarias · manual |
| **HU-10** Copiar (Could) | RF-10 | Formulario con los datos copiados y secuencia nueva | Unitarias · manual |
| **HU-11** Carga de factores por CSV | RF-11, RNF-03, RNF-07, RNF-10, D5, D7 | Error en la fila 15 (FEC_PAGO) marcado y nada se graba sin confirmar; dos cargas del mismo archivo no duplican; una transacción por archivo (A04-a); límites de 10 MB y 10.000 filas; solo `.csv` en el bucket privado de la corredora; CSV UTF-8 exportado desde Excel; vista previa en menos de 3 s y grabado en menos de 60 s | Unitarias (`csv.ts`) · BD (`grabar_carga_factores`) · API (Storage) · rendimiento en la nube · manual en Chrome, Edge y Firefox |
| **HU-12** Ver formato del archivo | RF-13 | Cada campo con posición, tipo, largo, decimales, obligatoriedad y ejemplo | Unitarias · manual |
| **HU-13** Carga de montos DJ 1948 | RF-12 | Los factores de la vista previa coinciden con RF-05; filas con montos 8–19 en cero marcadas | Unitarias · BD · manual |
| **HU-14** Publicar oficiales | RF-14 | Al actualizar la oficial, X conserva su ajuste y las demás ven la nueva versión; solo el administrador con aal2 publica | BD (extender H) · API · manual |
| **HU-15** Consultar y exportar como auditor (Could) | RF-18, RF-19 | El auditor no ve opciones para modificar; el archivo tiene las columnas y filtros de la grilla; `neutralizarFormula` neutraliza `=`, `+`, `-`, `@`, tabulación y retorno (A03-c) | Unitarias · manual |
| **Transversal (T20)** Respaldo y despliegue | RNF-08, A01-e, A03-b | `pg_dump` diario programado en GitHub Actions y **una restauración probada** durante el proyecto (A02-d) · CSP con `frame-ancestors 'none'` en el servidor de despliegue de Docker (D20) | Manual con evidencia · revisión de encabezados |
| **Transversal (T21)** Pruebas y entrega | RNF-06, RNF-10 | Recorrido de extremo a extremo de las historias Must; pruebas en Chrome, Edge y Firefox; cobertura de al menos 80 % en la lógica del frontend (criterio de la Tabla 22 del EV2, hoy sin medir); revisar los primeros resultados de gitleaks y Dependabot | Manual · CI |

## 5. Diferencias con el Informe EV2 y cómo se resolvieron (D20)

| # | Diferencia | Resolución |
|---|---|---|
| X-1 | El EV2 (Tabla 22) planificaba los scripts `04` y `06` en Docker con `psql`. | Desde D8 se reemplazaron por `pruebas_nube.sql` en la nube, con transacción revertida. Las familias P y S se conservan. |
| X-2 | El EV2 nombra ESLint (`react/no-danger`); el proyecto usa oxlint. | **D20 G-6:** `react/no-danger` activa como `error` en oxlint; el informe pasa a nombrar oxlint. |
| X-3 | La prueba de A03 quedó en el script de Docker y rechazaba por largo. | **D20 G-2:** I1–I3 en `pruebas_nube.sql` y G-2 en la API real, con cargas dentro del largo de cada campo. |
| X-4 | El EV2 dice «S0 en el CI». | **D20 G-3:** no se ponen credenciales de la nube en GitHub: el token de Supabase da control total de la cuenta y guardarlo en un tercero empeora A05/A07. `db:test` corre contra la nube en cada cierre de HU y queda en la auditoría. Se corrige el texto del informe EV2 (T10). |
| X-5 | Dependabot y escaneo de secretos prometidos y no configurados. | **D20 G-4 y G-5:** `.github/dependabot.yml` y gitleaks en el CI sobre el historial completo (el escaneo nativo de GitHub no está disponible para repositorios privados del plan gratuito). |
| X-6 | `frame-ancestors 'none'` y CSP prometidos. | **D20:** planificados en T20 (servidor de despliegue de Docker). |
| X-7 | **Nuevo (15-nov):** el cortafuegos de Supabase (Cloudflare) responde 403 con una página HTML, antes de llegar a PostgREST, a las URL que contienen `DROP TABLE` o `x' OR 1=1--`. | **Aceptado por el Tech Lead (16-nov).** Es un control adicional de la plataforma, no un control propio. Las cargas con `DROP TABLE` se prueban donde llegan a la base (cuerpo del POST de la Edge Function e I1–I3), y los filtros GET de PostgREST usan `' OR '1'='1`, comillas, comentarios, paréntesis y comas. Evidencia abajo. |

**Evidencia de X-7** (15-nov, `curl` a `/rest/v1/calificaciones?select=id&instrumento=eq.<carga>` solo con la clave publicable en el encabezado `apikey`, sin sesión; la clave no se reproduce aquí):

| Carga (codificada en la URL) | Respuesta | Quién responde |
|---|---|---|
| `' OR '1'='1` | 401 `{"code":"42501",…}` | PostgREST (sin sesión no hay permiso: la carga llegó a la base como valor) |
| `'; DROP TABLE calificaciones;--` | **403**, página HTML | Cloudflare (`Server: cloudflare`, encabezado `CF-Ray`) |
| `ADP),id.gt.0,(x` | 401 `{"code":"42501",…}` | PostgREST |
| `ADP" OR "1"="1` | 401 `{"code":"42501",…}` | PostgREST |
| `Robert'); DROP TABLE usuarios;-- ' OR '1'='1` | **403**, página HTML | Cloudflare |
| `x'--` · `O'Brien` · `'--` · `O'Brien'; SELECT 1;--` | 401 `{"code":"42501",…}` | PostgREST |
| `x' OR 1=1--` | **403**, página HTML | Cloudflare |

## 6. Defectos encontrados y corregidos durante T05

| # | Defecto | Corrección |
|---|---|---|
| T05-1 | En `cuentas.apitest.ts`, si el código TOTP de la administradora se rechazaba (por ejemplo, al repetir la suite dentro de los mismos 30 s), `entrar()` lanzaba el error **sin cerrar la sesión que ya había abierto con la contraseña**. Esa sesión quedaba viva y, por la sesión única (D12), bloqueaba la siguiente corrida con `otra_sesion`. | `entrar()` cierra la sesión (`signOut`) antes de lanzar el error, tanto si falta el factor como si el código se rechaza, y el mensaje recuerda esperar 30 s entre corridas. La sesión que había quedado abierta no se cerró con atajos: venció sola. |
| T05-2 | I1 (`pruebas_nube.sql`), en su primera versión, contaba las calificaciones después de I3, que agrega otra fila, y fallaba sin que hubiera un defecto en la base. | El conteo se toma como dueño justo después de I1. 120/120. |

