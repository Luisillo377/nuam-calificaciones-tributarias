# Auditoría · HU-01 Iniciar sesión según el rol

| Campo | Valor |
|---|---|
| Historia | HU-01 · *Como usuario del sistema, quiero iniciar y cerrar sesión con mis credenciales y un segundo factor cuando corresponda, para acceder solo a las funciones de mi rol.* (Informe Diagnóstico, Anexo B) |
| Épica / Sprint | E1 Acceso seguro y auditoría · Sprint 2 (13–27 nov) · tarea T06 del cronograma EV2 |
| Requisitos | RF-01 Iniciar sesión · RF-02 Cerrar sesión · RNF-01 Seguridad (Auth, segundo factor, RBAC) · RNF-06 (HTTPS) |
| Diseño de referencia | Diagrama `05_procesos_secuencia_login_rls.drawio` · Prototipo Figma, pantallas 01–05, 25, 29 |
| Fecha | 13-nov-2026 |
| Auditor | Claude (Tech Lead), a pedido del equipo |
| Estado | **Hecho (19-nov-2026)**: revisión de pares de Matías Soto (adenda 2 de D15) y sesión guiada en el equipo del dueño, con `db:test` 121/121, `test:api` 19/19 y pruebas manuales OK. Los hallazgos de la revisión, E1-R1 a E1-R3 (severidad baja), se corrigieron el 16-nov: E1-R1 con la migración `20261116200610_search_path_vacio.sql` y la prueba Z1; E1-R2 y E1-R3 en la matriz T05. Antes: cerrada técnicamente (D15) el 14-nov-2026, con todos los criterios con evidencia (§2); el 15-nov, D20 (G-8) corrigió el estado, que decía «Cerrada». |

## 1. Alcance auditado

| Capa | Archivos |
|---|---|
| Lógica de sesión (pura, probada) | `app/src/auth/estado.ts`, `errores.ts`, `navegacion.ts` |
| Integración con Supabase Auth | `app/src/auth/AuthProvider.tsx`, `contexto.ts` |
| Rutas y guardias | `app/src/rutas/Guardias.tsx`, `app/src/App.tsx` |
| Pantallas | `app/src/paginas/LoginPage.tsx`, `VerificacionPage.tsx`, `ConsentimientoPage.tsx`, `AppLayout.tsx`, `CalificacionesPage.tsx`, `PendientePage.tsx`, `app/src/componentes/*` |
| Base de datos | `supabase/migrations/20261113212917_sesion_vigente.sql` (RF-02), `20261113213734_consentimiento.sql` (pantalla 04), `20261113223749_sesion_unica_inactividad.sql` (D12) |
| Sesión única (D12) | `app/src/auth/sesionUnica.ts` y el control de actividad en `AuthProvider.tsx` |
| Pruebas | `app/src/auth/*.test.ts` (Vitest) · `supabase/pruebas/pruebas_nube.sql` (`npm run db:test`) |

## 2. Trazabilidad

Requisito → criterio → implementación → prueba → resultado.

| Requisito / criterio | Implementación | Prueba | Resultado |
|---|---|---|---|
| **RF-01** Entrar con correo y contraseña | `AuthProvider.iniciarSesion` → `signInWithPassword` · `LoginPage` | Manual con María en el navegador de pruebas (13-nov, 22:14 UTC): ingreso correcto, sesión registrada en `auth.sessions` | ✅ los 4 usuarios (13-nov, 22:14–22:52 UTC; ingresos registrados en el registro de auditoría de Supabase Auth) |
| **RF-01** Mensaje sin revelar qué campo falló (OWASP A07) | `errores.ts` → `MENSAJES.credenciales` | `errores.test.ts` «credenciales incorrectas», «correo inexistente = mismo mensaje» | ✅ |
| **RF-01** Un usuario sin rol no entra | `estado.ts` → `sin_acceso/sin_rol`; `AuthProvider` cierra la sesión | `estado.test.ts` «RF-01: usuario autenticado sin fila…» · BD: RLS sin rol = 0 filas (S6) | ✅ |
| **RF-01** El administrador no entra sin segundo factor | `estado.ts` → `mfa_enrolar` / `mfa_verificar` · `VerificacionPage` · BD: `es_admin()` exige `aal2` | `estado.test.ts` (3 casos RNF-01) · BD S4 y S5 · **Manual con Paula**: enroló TOTP con QR (1 factor verificado; eventos `factor_in_progress` y `verification_attempted` en la auditoría de Auth) | ✅ |
| **RF-02** Cerrar sesión e invalidar el token | `AuthProvider.cerrarSesion` → `signOut({scope:'local'})` · BD: `sesion_vigente()` en `mi_rol()`/`mi_corredor()`/`usuarios_select` | BD S8 (×4) · **Manual con token real de María**: antes del logout 4 filas; después, 0 filas y la inserción devuelve **403** | ✅ |
| **D12** Una sola sesión a la vez | BD `registrar_actividad()` + `sesion_vigente()` · `estado.ts` → `sin_acceso/otra_sesion` · aviso con navegador y hora | BD U1, U2, U4, U5 · `estado.test.ts` · `sesionUnica.test.ts` · **Manual (13-nov, 19:4x hora Chile)**: Jorge abierto en el navegador de pruebas; al entrar como Jorge desde Chrome apareció el aviso y en la base quedó una sola sesión (la original) | ✅ |
| **D12** Cierre tras 30 min sin actividad | BD `limite_inactividad()` · `AuthProvider` (actividad real, latido ≤ 1/min, compartida entre pestañas) | BD U3, U6 · `sesionUnica.test.ts` (límite exacto, latido, pestañas) | ✅ |
| **D12** La tabla de actividad no es accesible por la API | RLS activa sin políticas + `REVOKE` | BD U7 | ✅ |
| **HU-01 esc. 1** El analista ve solo las calificaciones de su corredora | RLS `calif_select` · `CalificacionesPage` (conteos) | BD S1, S2 · **Manual con la sesión real de María**: 4 oficiales, 0 de otras corredoras, 0 bitácora, 1 usuario | ✅ |
| **HU-01 esc. 1** El analista no ve las opciones de administración | `navegacion.ts` `navPorRol` · `SoloRoles` en `/bitacora`, `/usuarios` | `navegacion.test.ts` (5 casos) · **Manual con María**: menú solo «Calificaciones»; `/usuarios` y `/bitacora` la devuelven a Calificaciones | ✅ |
| **HU-01 esc. 2** Superados los intentos, se rechazan nuevos intentos por un tiempo | Límite de intentos de Supabase Auth (decisión del informe, Tabla de seguridad) · `errores.ts` mapea 429 / `over_request_rate_limit` | `errores.test.ts` (2 casos) · **Manual (14-nov, 01:56 UTC)**: tras ~30 intentos seguidos, Supabase respondió `429 over_request_rate_limit` (registrado en `auth_logs` a las 01:56:07 y 01:56:11 desde la IP de prueba). La app muestra el aviso y bloquea el formulario 5 min (`bloqueoLogin.test.ts`, verificado en el navegador: bloqueo, persistencia al recargar y desbloqueo automático) | ✅ |
| **HU-01 esc. 2** El evento queda en el registro de auditoría | Registros de Supabase Auth | **Manual (13-nov, 22:52:59–22:54:28 UTC)**: cada intento fallido quedó en `auth_logs` como `400 invalid_credentials` con hora e IP; ingresos, verificación TOTP y cierres de sesión quedan en `auth_audit_logs` | ✅ (retención del plan Free: 1 día, ver R-6) |
| **RNF-01** RBAC: cada perfil accede solo a sus funciones | RLS (fuente de verdad) + menú y rutas por rol | BD S0–S7 · `navegacion.test.ts` | ✅ |
| **RNF-01** Tokens con expiración | JWT 1 h + rotación de refresh token (config. Supabase) | — | ✅ por configuración |
| **RNF-06** HTTPS | `env.ts` rechaza URL sin `https` | `env.test.ts` «rechaza http sin TLS» | ✅ |
| **RF-16 / HU-04** Cuenta desactivada no entra | `estado.ts` → `sin_acceso/inactivo` · BD `mi_rol()` exige `activo` | `estado.test.ts` · BD S6 | ✅ |
| **Pantalla 04 / Ley 19.628** Consentimiento en el primer ingreso | `estado.ts` → `consentimiento` · `ConsentimientoPage` · BD `registrar_consentimiento()` | `estado.test.ts` (2 casos) · BD C1–C5 | ✅ aplicada en la base real |

## 3. Lista de verificación de calidad

| Ámbito | Verificación | Resultado |
|---|---|---|
| Pruebas frontend | `npm test` | ✅ 56/56 |
| Pruebas de base | Ensayo revertido antes de aplicar y `npm run db:test` después de aplicar | ✅ 55/55 en el ensayo (con D12) |
| Tipos | `npm run db:types` tras aplicar, comparado con los tipos escritos antes | ✅ idénticos |
| Advisors de Supabase | Seguridad tras aplicar D12 | ✅ solo R-1 y R-3 (aceptados) y el INFO intencional de `sesiones_actividad` |
| Base real tras D12 | `npm run db:test` | ✅ 55/55 |
| Estático | `npm run lint`, `npm run typecheck` | ✅ sin advertencias |
| Build | `npm run build` | ✅ · la ruta `/_dev/peores-casos` no entra al bundle |
| Secretos | Búsqueda de `service_role`, `sb_secret`, tokens | ✅ ninguno; solo la clave publicable (D9) |
| XSS | Sin `dangerouslySetInnerHTML` ni `innerHTML`; el QR es una imagen `data:` devuelta por Supabase | ✅ |
| Autorización | La UI nunca concede acceso: oculta opciones, pero la RLS decide | ✅ |
| Contraseñas | `autocomplete="current-password"`, máx. 72 (límite bcrypt), botón Mostrar/Ocultar | ✅ |
| Accesibilidad | Labels en todos los campos, `aria-invalid`, errores con `role="alert"`, foco al campo tras error, foco visible, `lang="es-CL"`, reducción de movimiento | ✅ |
| Celular | 16 px en inputs (sin zoom iOS), `inputMode`/`autocomplete="one-time-code"` en el código, safe-area | ✅ |
| Fidelidad al prototipo | Pantallas 01–05 y menú 25/29 comparadas con Figma | ✅ (desviaciones en §5) |
| break-ui | Peor caso (nombres de 58 y 98 caracteres), un solo carácter, admin, 320 px, zoom 200 %, modo oscuro | ✅ 4 hallazgos corregidos (§4) |

## 4. Hallazgos y resolución

| # | Severidad | Hallazgo | Resolución |
|---|---|---|---|
| A-1 | **Alta** (seguridad) | RF-02 no se cumplía: tras cerrar sesión, el token anterior seguía leyendo datos y **podía insertar calificaciones** hasta su expiración (1 h). Prueba S8: 3 fallas sobre la base actual. | Migración `sesion_vigente`: las funciones de rol exigen que la sesión exista en `auth.sessions`. S8 pasa. Aplicada el 13-nov-2026. |
| A-2 | Media (correctitud) | El resumen contaba filas en el navegador; con más de 1.000 calificaciones los números serían incorrectos (límite de la API). | Conteos en la base (`count: 'exact', head: true`). |
| A-3 | Media (funcional) | La pantalla 04 del prototipo (consentimiento) no estaba implementada; el usuario no puede escribir su `consentimiento_en`. | Función `registrar_consentimiento()` (solo su propia fila, idempotente) + pantalla + pruebas C1–C5. Aplicada el 13-nov-2026. |
| A-4 | Alta (usabilidad) | break-ui #1: con zoom 200 % o pantallas bajas, «Cerrar sesión» quedaba inalcanzable. | `overflow-y: auto` en el menú; verificado a 1280×480 al 200 %. |
| A-5 | Baja | break-ui #2–#4: menú estirado en celular, usuario oculto en celular, razón social larga en 4 líneas. | Corregidos y verificados a 320 px. |
| A-6 | Baja | Mensaje «sin rol» engañoso si la sesión fue revocada (efecto de A-1). | Texto cubre ambos casos; con D12 la sesión revocada tiene su propio mensaje. |
| A-7 | Media (funcional) | Durante la prueba manual, María quedó con dos sesiones vivas a la vez (Chrome y navegador de pruebas). | D12 decidida por el usuario: una sola sesión y cierre a los 30 min sin actividad. |
| A-8 | Media (correctitud) | Revisión de D12: con dos pestañas abiertas, el reloj de la pestaña olvidada habría cerrado la sesión compartida mientras el usuario trabajaba en la otra. | La última actividad se comparte entre pestañas (`localStorage`), con pruebas. |
| A-10 | Baja (UX) | Prueba manual de D12: la hora salía «07:44 p. m..» (doble punto) y la contraseña quedaba escrita tras el aviso. | Hora en formato 24 h («19:44») con prueba de regresión; la contraseña se borra al mostrarse cualquier aviso. |
| A-11 | Media (seguridad) | Prueba manual de HU-01 esc. 2: 10 intentos fallidos no bloquearon. El login con contraseña usa `/auth/v1/token`: límite **por IP** de 150 cada 5 min con ráfagas de 30. Un bloqueo **por cuenta** requiere el *Password Verification Hook* (solo planes Team y Enterprise). El mensaje de bloqueo no decía con claridad que era por seguridad. | D13 (opción A): se usa el límite nativo y se documenta (R-5). Mensaje explícito («Por seguridad, bloqueamos temporalmente… Espera unos minutos»). Se corrigió una primera recomendación errónea (campo «Sign-ups and sign-ins», que no aplica al login). |
| A-12 | Media (UX / criterio de aceptación) | Prueba manual P-2: tras el mensaje de bloqueo, el siguiente intento mostraba «Correo o contraseña incorrectos», porque Supabase vuelve a dejar pasar ~1 intento cada 2 s. La pantalla contradecía el mensaje. | Formulario bloqueado 5 min tras el `429`, con hora de desbloqueo y cuenta regresiva; persiste al recargar; 7 pruebas nuevas. Documentado en D13 como capa de UX. |
| A-9 | Baja (prueba) | En el primer ensayo de D12, la prueba U1 falló porque el claim `sub` quedaba de una prueba anterior (`auth.uid()` lo lee primero). | Corregida la prueba, no el código: 55/55. |

## 5. Desviaciones conscientes respecto del prototipo

| Prototipo | Implementación | Motivo |
|---|---|---|
| Código de 6 casillas separadas | Un solo campo con espaciado | Pegar el código y el autocompletado de iOS/Android funcionan mejor en un campo único; misma apariencia. |
| Textos con códigos de requisito («(RNF-01)», «(HU-07)») | Sin códigos | Son anotaciones del prototipo, no texto para el usuario final. |
| «Analista tributaria», «Administradora» | «Análisis tributario», «Administración» | No inferir género a partir del nombre. |
| Botones de atajo «entrar como…» | No existen | Eran solo del prototipo; en la app serían una puerta trasera. |
| (no existía) | Pantalla de enrolamiento TOTP con QR | Paula no tiene factor; sin enrolamiento nunca llegaría a aal2. |

## 6. Pendientes y riesgos (declarados, no ocultos)

| ID | Pendiente | Responsable | Bloquea DoD |
|---|---|---|---|
| ~~P-1~~ | ~~Prueba manual de los 4 usuarios~~ → **hecha** el 13-nov por el equipo; evidencia en la base y en la auditoría de Auth. | Equipo | — |
| ~~P-2~~ | ~~Evidencia del bloqueo~~ → **hecha**: `429` en los logs (14-nov, 01:56:07 y 01:56:11 UTC) y bloqueo visible en la app. | Equipo + Tech Lead | — |
| ~~P-3~~ | ~~Aplicar migraciones en Supabase~~ → **hecho**: aplicadas, tipos regenerados y 47/47 en la base real. | Tech Lead | — |
| ~~P-4~~ | ~~Revisión de pares (D15)~~ → **hecha el 19-nov**: Matías Soto (adenda 2 de D15), con sesión guiada; hallazgos E1-R1 a E1-R3 corregidos. | Equipo | — |
| P-5 | ~~Bloqueo del segundo navegador~~ → **verificado** con Jorge. Queda opcional observar el cierre real a los 30 min sin actividad (ya cubierto por U3, U6 y pruebas unitarias del límite exacto). | Equipo | No |
| P-6 | Botón del administrador para cerrar las sesiones de un usuario. Mientras tanto, SQL documentado en el README. | HU-04 | No (HU-04) |
| R-1 | Riesgo aceptado: las funciones de rol, `sesion_vigente`, `registrar_consentimiento` y `registrar_actividad` son `SECURITY DEFINER` ejecutables por `authenticated` (advertencia del advisor). Solo leen o escriben datos del propio usuario, identificado por su JWT. Desde E1-R1 (revisión de pares, 16-nov; migración `20261116200610_search_path_vacio.sql`), todas las funciones `SECURITY DEFINER` de `public` fijan `search_path = ''` y califican cada objeto con su esquema; antes, 11 de ellas tenían `search_path = public`. Lo comprueba Z1 en `pruebas_nube.sql`. Quedan con `search_path = public` 5 funciones **`SECURITY INVOKER`**: `tg_bitacora_inalterable`, `ajustar_calificacion_oficial`, `calcular_factores`, `ingresar_por_montos` y `fn_foto_calificacion`. No se cambian: corren con los privilegios de quien las llama (la RLS se aplica igual), así que un `search_path` no puede darles más permisos de los que ya tiene el usuario, y su `search_path` ya está fijo, que es lo que exige el advisor (lint 0011). Z1 cubre solo las `SECURITY DEFINER`, que son las que corren con privilegios del dueño. El aviso «RLS sin políticas» en `sesiones_actividad` es intencional: la tabla solo se usa desde esas funciones. | — | No |
| R-3 | La protección contra contraseñas filtradas (HaveIBeenPwned) está desactivada; en Supabase es una función del plan Pro. Mitigación: política de 12 caracteres con mayúsculas, minúsculas y números (`supabase/config.toml:185`; corregido el 16-nov por E1-R1, antes decía 10). Si el proyecto pasa a Pro, activarla. | — | No |
| R-4 | Riesgo aceptado (D12): quien entra primero gana. Si alguien entra con la contraseña de otro, el dueño queda bloqueado hasta 30 min o hasta que se cierre esa sesión (P-6). | — | No |
| R-5 | Limitación de plataforma (D13): el bloqueo es **por IP**, no por cuenta, y se activa tras ~30 intentos seguidos; después frena a ~1 intento cada 2 s (Free/Pro no tienen el hook de verificación de contraseña). Varias personas tras la misma IP comparten el límite, y un atacante que cambia de IP no queda bloqueado. Lo mitigan la política de contraseñas, el segundo factor del administrador y D12. Coincide con lo que define el informe. | — | No |
| R-6 | Los registros de Auth del plan Free se conservan **1 día**. Para la defensa, capturar la evidencia el mismo día. | — | No |
| R-2 | Riesgo aceptado: los tokens viven en `localStorage` (comportamiento estándar de supabase-js); mitigado sin `innerHTML` en la app y con RF-02. | — | No |

## 7. Definition of Done (Informe, §Plan de sprints)

| Criterio | Estado |
|---|---|
| Cumple sus criterios de aceptación | ✅ todos, con evidencia manual y automática (§2) |
| Pasa sus pruebas | ✅ 56 frontend · ✅ 55 base |
| Respeta las políticas RLS | ✅ |
| Revisada por otro integrante | ✅ Matías Soto, 19-nov (adenda 2 de D15) |
| Documentación actualizada | ✅ este documento · decisiones D10 a D13 en `docs/02_decisiones.md` · README «Sesiones» |
