# Auditoría · HU-04 Administrar las cuentas de usuario

| Campo | Valor |
|---|---|
| Historia | HU-04 · *Como administrador de la Bolsa, quiero registrar y desactivar cuentas de usuario con su rol y corredora, para controlar quién accede al sistema.* (Informe Diagnóstico) |
| Jira | **NUAM-24** (subtareas NUAM-46 T1 y NUAM-47 T2) |
| Épica / Sprint | E1 Acceso seguro y auditoría · Sprint 2 · 3 pts · Should |
| Requisitos | **RF-15** Registrar usuario · **RF-16** Desactivar usuario · Tabla 17 del Informe EV2 («Registro cerrado», «Contraseñas robustas», «Cuentas inactivas») · D12 (botón para cerrar sesiones) |
| Encargo / decisiones | `docs/03_construccion/encargos/HU-04_cuentas.md` · **D19** y su adenda del 15-nov (RUT de prueba) · D10, D12, D15 |
| Diseño de referencia | Prototipo EV2, pantalla 29 «Administrador · usuarios y roles» (Figma `GwU05OWEwryzMuWCfNY0Xv`, nodo `9:12850`) |
| Fecha | 15-nov-2026 |
| Estado | **Construida y verificada en ensayo revertido (117/117) y en pruebas de la app (120/120).** Pendiente: aplicar en la nube con el OK del usuario (`db push`, `functions deploy`, configuración de Auth), A7/A8 con credenciales de la administradora, y las pruebas manuales M1 y M2 del usuario. Hay **contradicciones abiertas para el Tech Lead** (§5). |
| Deuda técnica | **Deuda técnica: ninguna.** |

## 1. Alcance

| Tarea | Estado | Dónde |
|---|---|---|
| T0 Migración | ✅ nuevo | `supabase/migrations/20261115205420_cuentas.sql`: `rut_valido()` (IMMUTABLE, módulo 11, acepta K) y CHECK en `usuarios.rut` y `corredores.rut` sin `NOT VALID`; antes, los 5 `UPDATE` del DV de la adenda; columnas `creado_por` (`DEFAULT auth.uid()`), `desactivado_en`, `desactivado_por` y CHECK de coherencia; `admin_desactivar_usuario` y `admin_cerrar_sesiones` (SECURITY DEFINER, `search_path = ''`, `es_admin()`); `REVOKE UPDATE` sobre `usuarios`; `INSERT` solo sobre las columnas de datos |
| T0 Datos de ejemplo | ✅ corregidos | `supabase/seed.sql` y `docs/02_diseno/sql/03_datos_prueba.sql` con los RUT de la adenda (un ambiente nuevo nace válido) |
| T1 Registrar (NUAM-46) | ✅ nuevo | `supabase/functions/admin-crear-usuario/` (`index.ts` conecta los clientes; `manejador.ts` tiene la lógica), `supabase/functions/_shared/cuentas.ts` (reglas compartidas con la app), `[functions.admin-crear-usuario] verify_jwt = false` en `supabase/config.toml` |
| T1 `/activar-cuenta` | ✅ nuevo | `app/src/paginas/ActivarCuentaPage.tsx`, `app/src/cuentas/activacion.ts`, `app/src/cuentas/contrasena.ts`; ruta pública fuera de `AuthProvider` en `App.tsx`; aviso «Cuenta activada» en `LoginPage.tsx` |
| T2 `/usuarios` (NUAM-47) | ✅ nuevo | `app/src/paginas/UsuariosPage.tsx` (reemplaza a `PendientePage`), `app/src/cuentas/api.ts`, `app/src/cuentas/administracion.ts`, estilos en `app/src/index.css` |
| T2 Cuenta desactivada | ✅ verificado | `estado.ts` ya resolvía `sin_acceso/inactivo` y cierra la sesión; se cambió el texto al del encargo (`MENSAJES.inactivo`) |
| Documentación | ✅ | README: sesiones (botón; SQL solo como respaldo), configuración de Auth y Edge Function; plantilla `app/.env.test.example` con la administradora |

**Fuera de alcance (D19):** reactivar una cuenta y editar el rol o la corredora de una cuenta existente.

## 2. Trazabilidad

| Requisito / criterio | Implementación | Prueba | Resultado |
|---|---|---|---|
| **RF-15 / Esc. 1** El administrador registra una cuenta con rol y corredora; la persona define su contraseña y entra | Edge Function (invitación sin contraseña, INSERT con el cliente del administrador, borrado en Auth si falla) + `/activar-cuenta` | Manejador con dobles (9 pruebas) · **A7** (API real) · **M1** (manual) | ✅ dobles · ⏳ A7 · ⏳ M1 |
| Solo un administrador con aal2 registra | `es_admin()` con el token de quien llama, antes de tocar Auth | Dobles: 401 sin token o con token vencido, 403 si no es administrador; **A7**: 401, 403 analista y auditor | ✅ dobles · ⏳ A7 |
| Datos válidos del lado servidor (largos, RUT, correo, rol, rol↔corredora) | `validarCuenta` en `_shared/cuentas.ts` + CHECK de la base | **A9** (12 pruebas) · dobles: 400 con campos · **A7**: 400 | ✅ · ⏳ A7 |
| Correo o RUT repetido → 409 sin cuentas huérfanas | `email_exists` antes de crear; `23505` en el INSERT → `deleteUser` | Dobles: 409 por correo (no inserta) y por RUT (borra en Auth) · **A7** | ✅ dobles · ⏳ A7 |
| Mensajes humanos, sin detalle técnico (400/401/403/409/500) | `MENSAJES_REGISTRO`, `mensajeRegistro` | **A10** | ✅ |
| **RF-16 / Esc. 2** El administrador desactiva; la cuenta no entra y su historial se conserva | `admin_desactivar_usuario`: activo = false, fecha y autor, borra `auth.sessions` | **A1** (BD) · **A2** (BD) · **M2** (manual) | ✅ ensayo · ⏳ M2 |
| La bitácora queda intacta tras desactivar | La función no toca `bitacora` | **A1**: mismas filas y mismo `md5` del contenido | ✅ ensayo |
| Tabla 17 «Cuentas inactivas»: una cuenta inactiva no ve nada | `mi_rol()` exige `activo` (sin cambios) | **A2**: con una sesión nueva y vigente, `mi_rol()` nulo y 0 filas en calificaciones, bitácora y otros usuarios (ver Z-1) | ✅ ensayo |
| Mensaje «Tu cuenta está desactivada. Si crees que es un error, contacta al administrador.» | `resolverEstado` → `inactivo`; `AuthProvider` cierra la sesión | **A10** | ✅ |
| Rechazos de la función | `HINT` estable: `propia_cuenta`, `ya_inactiva`, `no_existe`, `ultimo_administrador` | **A4** (ver Z-2) | ✅ ensayo |
| **D12** Cerrar las sesiones de un usuario | `admin_cerrar_sesiones` (cascada a `sesiones_actividad`) | **A5**: devuelve N, la sesión deja de ser vigente y su actividad se borra · **M2** | ✅ ensayo · ⏳ M2 |
| Solo el administrador con aal2 usa las funciones | `es_admin()` dentro de cada función; `REVOKE` a `PUBLIC` y `anon` | **A3**: 42501 a analista, auditor y administrador en aal1 · **A8**: RPC con token de analista → 403/42501 | ✅ ensayo · ⏳ A8 |
| D19 punto 5: sin UPDATE directo | `REVOKE UPDATE` (tabla y columnas) | **A6** (BD) · **A8**: `PATCH /rest/v1/usuarios` del administrador rechazado | ✅ ensayo · ⏳ A8 |
| `creado_por` no se puede falsear | `DEFAULT auth.uid()` + `INSERT` solo sobre `id, rut, nombre, correo, rol, corredor_id` (ver §5.2) | **A6**: el cliente no escribe `creado_por`, `activo` ni `consentimiento_en`; el INSERT permitido deja `creado_por = Paula` | ✅ ensayo |
| Adenda D19: RUT válidos en `usuarios` y `corredores` | 5 `UPDATE` por el RUT viejo y CHECK sin `NOT VALID` | **R1**: todas las filas válidas · **R2**: los 5 corregidos y ninguno viejo · **R3**: casos de `rut_valido` · **A6**: DV malo rechazado en las dos tablas | ✅ ensayo |
| Tabla 17 «Contraseñas robustas» (12, minúsculas, mayúsculas, números) | Revisión en vivo en `/activar-cuenta`; la que manda es Auth | **A9** · configuración de Auth (P-3) | ✅ · ⏳ P-3 |
| Enlace vencido, ya usado o inválido | `leerEnlace` (`otp_expired` → vencido o usado; otro → inválido) | **A10** · break-ui (§3) | ✅ |
| `service_role` solo en la Edge Function | `SUPABASE_SECRET_KEYS` del runtime; `env.ts` sigue rechazando una clave secreta en la app | Revisión del código: ningún archivo del repo ni de `app/` la contiene | ✅ |

## 3. Calidad

| Control | Comando | Resultado |
|---|---|---|
| Ensayo revertido de la migración | migración + `pruebas_nube.sql` en una sola consulta que termina en `RAISE EXCEPTION` | ✅ **117/117** (95 previas + 22 nuevas: R1–R3, A1–A6) · base intacta después (sin `rut_valido`, sin columnas nuevas, RUT originales, sin usuarios de prueba) |
| Bitácora sin esos RUT (adenda, punto 4) | consulta de solo lectura | ✅ 0 de 5 registros mencionan los RUT viejos o nuevos |
| Pruebas de la app | `npm test` | ✅ **120/120** (83 previas + 37 nuevas: A9, A10 y el manejador) |
| Lint · tipos · build | `npm run lint` · `npm run typecheck` · `npm run build` | ✅ sin advertencias |
| Pruebas de API | `npm run test:api` | ✅ 10/10 previas (HU-02 y HU-03) · A7/A8 omitidas sin credenciales de la administradora (P-5) |
| break-ui | `/_dev/peores-casos?pantalla=usuarios` (Demo, Worst case, One, Empty, Error) a 375, 614 y 1440 px, tema oscuro, y `/activar-cuenta` con enlace vencido e inválido | ✅ tras corregir C-4 a C-7 · sin errores en consola |
| Advisors de seguridad | tras `db push` | ⏳ P-4 |

## 4. Hallazgos

| # | Severidad | Hallazgo | Resolución |
|---|---|---|---|
| C-1 | **Alta** (datos) | 3 de 4 cuentas y las 2 corredoras tenían el dígito verificador mal: el CHECK de RUT no se podía crear. | Reportado antes de crear el CHECK. **Adenda de D19**: se corrige solo el DV en la misma migración, en los seeds y en las pruebas. |
| C-2 | Media (pruebas) | Las pruebas existentes usaban RUT inválidos (`9.000.001-1`, `99.000.001-1`…), una cuenta inactiva sin fecha ni autor y la desactivación por `UPDATE` directo (S5). | RUT de prueba válidos, Camila desactivada con fecha y autora, y S5 usa `admin_desactivar_usuario`. Es la consecuencia directa de D19 punto 5, no un cambio de criterio. |
| C-3 | **Alta** (seguridad, revisión propia) | El `GRANT INSERT ON usuarios` era de tabla: un administrador podía crear una cuenta con `consentimiento_en` ya lleno (consentimiento falso, Ley 19.628), `creado_en` inventado o, desde HU-04, `creado_por` de otra persona. | `INSERT` solo sobre `id, rut, nombre, correo, rol, corredor_id`; el resto toma su valor por omisión. Prueba A6. La política `usuarios_insert` no cambia. |
| C-4 | **Alta** (break-ui) | Con la columna «Acciones», la página entera se desplazaba hacia los lados: el texto `sr-only` (posición absoluta) se escapaba del contenedor desplazable de la tabla. | `.tabla-desplazable { position: relative }`. Corrige también cualquier tabla futura con un encabezado oculto al final. |
| C-5 | Media (break-ui) | Los correos se cortaban a mitad de palabra («corredoray.c / l»). | Puntos de corte después de la `@` y antes de cada punto (`<wbr>`); el correo se lee completo. |
| C-6 | Media (break-ui) | A 1440 px la columna de acciones quedaba fuera y había que desplazarse para ver «Desactivar». | Los dos botones se apilan si falta ancho; la tabla cabe completa en escritorio. |
| C-7 | Media (break-ui) | Al abrir «Registrar usuario», «Nombre completo» aparecía en rojo: `showModal()` mueve el foco y el campo vacío quedaba marcado como tocado. | Un campo vacío solo se marca al enviar; al salir de un campo escrito, se valida en vivo. |
| C-8 | Media (correctitud, encontrado por A9) | «12.456.789» (con puntos y sin guion) se interpretaba como cuerpo 1.245.678 con DV 9. | Si el RUT trae puntos, debe traer el guion. |
| C-9 | Baja (lint) | Dos `setState` dentro de efectos. | Estado inicial derivado al montar y recarga con contador de versión (mismo patrón de la bitácora). |
| C-10 | Baja (documentación) | El README decía «38 pruebas», asignaba el registro a RF-16 y la contraseña mínima a 10. | Corregido: 117 pruebas, RF-15 y 12 caracteres. |
| C-11 | Baja (verificación) | Deno no está instalado: `index.ts` (5 líneas de conexión) no se compila localmente. | La lógica está en `manejador.ts`, que TypeScript revisa y Vitest prueba. `index.ts` se compila al desplegar (P-2); si falla, se corrige antes de cerrar. |

## 5. Contradicciones reportadas (decide el Tech Lead)

| # | Contradicción | Qué hice mientras tanto |
|---|---|---|
| Z-1 | **A2** pide «0 filas en `usuarios`» para la cuenta desactivada, pero la política `usuarios_select` (que la DoD dice que no cambia) le deja leer su propia fila, y la app necesita esa fila para mostrar «Tu cuenta está desactivada». | No cambié la RLS. A2 prueba 0 filas en calificaciones, bitácora y **otros** usuarios, y una segunda línea registra que lee solo su fila con `activo = false`. Opciones: aceptar así, o cambiar la política y que la app detecte el estado por una función. |
| Z-2 | **A4** pide probar «desactivar al último administrador activo», pero es inalcanzable: quien llama es administrador activo (`es_admin()`) y no puede desactivarse, así que siempre queda él. | La función tiene la regla igual, con un `pg_advisory_xact_lock` para que dos administradores no se desactiven a la vez. A4 prueba que desactivar a otra administradora deja a Paula activa. |
| Z-3 | El encargo dice «Vence en 24 horas»; Auth en la nube tiene `otp_expiry = 3600` (**1 hora**). | La app dice «Vence en 1 hora» (`VIGENCIA_ENLACE`), como pide «escribe el plazo real». Si se quieren 24 horas, es un cambio de Auth (`mailer_otp_exp = 86400`, el máximo). |
| Z-4 | Configuración de Auth en la nube distinta de la documentada (verificado con `supabase config diff`, solo lectura). | No toqué la nube. Valores en §5.3. `config.toml` local quedó con 12 y la *Redirect URL*. |
| Z-5 | El enlace de invitación es de un solo uso y pasa por `GET /auth/v1/verify`. Si el administrador lo entrega por WhatsApp, Teams o Slack, la vista previa del chat puede abrirlo antes que la persona y gastarlo. | Seguí el encargo (`redirectTo`). Propuesta: que la función devuelva un enlace a `/activar-cuenta?token_hash=…&type=invite` y que la página llame a `verifyOtp` (patrón de Supabase); así abrir el enlace no consume nada hasta que corre la app. No lo hice: cambia el diseño de D19. |
| Z-6 | **M2** pide que Camila «crea un ajuste local», pero la pantalla para modificar calificaciones es HU-08 (Sprint 3): hoy no hay forma de hacerlo desde la app. | No agregué nada. Opciones: (a) usar el ajuste de María de HU-02 como registro de una cuenta que luego se desactiva; (b) que Camila haga el ajuste por la API con su propio inicio de sesión (un script como los de `test:api`, sin atajos); (c) mover ese paso a HU-08. |
| Z-7 | Prototipo 29 vs encargo y D19: botón «Nuevo usuario» (encargo: «Registrar usuario»); acciones «Activar» y «Editar» (D19: fuera de alcance); columna «Segundo factor» (no pedida); roles con género («Analista tributaria», «Administradora»); «Bolsa (nuam)»; el texto dice RF-15 para desactivar (es RF-16); la usuaria de ejemplo es «Camila Reyes» y M1 dice «Camila Rojas». | Seguí el encargo y D19: «Registrar usuario», sin Activar ni Editar, sin «Segundo factor», roles neutros (Analista, Auditor, Administrador) y «Bolsa». Ver §5.1. |

### 5.1 Desviaciones del prototipo y de los datos de ejemplo

| Pantalla | Desviación | Motivo |
|---|---|---|
| 29 | **Desviación de datos de ejemplo:** muestra los RUT viejos `15.234.567-8`, `16.345.678-9`, `13.567.890-1` y `17.678.901-2` (este último tampoco es válido: el DV correcto es 8). | Adenda D19: no se modifica lo entregado. La app y los seeds usan los RUT corregidos. |
| 29 | Sin «Activar», «Editar» ni «Segundo factor»; «Registrar usuario»; roles neutros; «Bolsa». | Z-7. |
| 29 | Se agrega «Cerrar sesiones» en cada fila. | D12 lo comprometió para esta HU; el prototipo es anterior a D12. |
| — | `/activar-cuenta` no está en el prototipo. | Sigue la guía de estilos y el diseño de las pantallas de acceso (01–04). |

### 5.2 Decisión propia: `creado_por`

Se usa **`DEFAULT auth.uid()` y, además, el `INSERT` se limita a las columnas de datos**. Con solo el `DEFAULT`, un cliente podía enviar `creado_por` explícito; con solo asignarlo en la Edge Function, una llamada directa a `POST /rest/v1/usuarios` (que la política `usuarios_insert` permite al administrador) lo dejaba libre. Con el privilegio por columnas, PostgREST rechaza cualquier valor de `creado_por` venga de donde venga, y el valor siempre es quien hizo el INSERT. Las cuentas del seed quedan con `creado_por` nulo (las creó el dueño del proyecto).

### 5.3 Configuración de Auth en la nube (requiere el OK del usuario)

| Ajuste (supabase.com → *Authentication*) | Valor actual en la nube | Valor necesario | Motivo |
|---|---|---|---|
| *Sign In / Providers → Email* → largo mínimo de la contraseña | 10 | **12** | Tabla 17 |
| *Sign In / Providers → Email* → requisitos | minúsculas, mayúsculas y números | sin cambio | Tabla 17 |
| *URL Configuration → Redirect URLs* | (vacía) | **`http://localhost:5173/activar-cuenta`** | Sin ella, Auth manda el enlace a la *Site URL* |
| *URL Configuration → Site URL* | `http://localhost:3000` | **`http://localhost:5173`** | El README ya decía 5173; con 3000, cualquier redirección no permitida cae en un puerto donde no hay nada |
| *Email → OTP expiration* (`otp_expiry`) | 3600 s | sin cambio (o 86400 si el Tech Lead decide 24 h, Z-3) | Vigencia del enlace |
| *Allow new users to sign up* | desactivado | sin cambio | Registro cerrado |

### 5.4 Deuda técnica

**Deuda técnica: ninguna.** Los hallazgos C-1 a C-11 están corregidos. Las contradicciones Z-1 a Z-7 no son deuda: esperan una decisión del Tech Lead y bloquean el cierre hasta que se resuelvan.

## 6. Pendientes

| ID | Pendiente | Responsable | Bloquea DoD |
|---|---|---|---|
| P-1 | `npx supabase db push --remote` (antes `--dry-run`: solo `20261115205420_cuentas.sql`) y después `npm run db:test` en la base real (117/117). | Usuario (OK) · programador | Sí |
| P-2 | `npx supabase functions deploy admin-crear-usuario`. | Usuario (OK) · programador | Sí |
| P-3 | Cambios de Auth de §5.3. | Usuario (en el dashboard) | Sí |
| P-4 | `npm run db:types` (comparar con los tipos escritos a mano) y advisors de seguridad. | Programador | Sí |
| P-5 | A7/A8 con `PRUEBA_ADMIN_CORREO`, `PRUEBA_ADMIN_CLAVE` y `PRUEBA_ADMIN_TOTP_SECRETO` en `app/.env.test.local`; después, verificar con SQL que no quedó ningún usuario `a7.%@nuam.test` en Auth. | Usuario (credenciales) · programador | Sí |
| P-6 | **M1** (pasos en el anexo). | Usuario | Sí |
| P-7 | **M2** (pasos en el anexo; depende de Z-6). | Usuario | Sí |
| P-8 | Revisión de pares (D15): abierta para la E1, a más tardar el 25-nov (Matías Cerda). | Equipo | No (D15) |

## 7. Definition of Done

| Criterio | Estado |
|---|---|
| Escenarios 1 y 2 con evidencia en la base, la API y la pantalla | ✅ base (ensayo) · ⏳ API (A7/A8) · ⏳ pantalla (M1/M2) |
| Pruebas A1–A10, M1 y M2 en verde, sin regresiones | ✅ A1–A6 (ensayo), A9, A10 · ⏳ A7, A8, M1, M2 |
| RLS: la matriz no cambia; el estado de una cuenta solo cambia por las funciones de D19; `service_role` solo en la Edge Function | ✅ |
| Las cuentas no se borran y la bitácora se conserva | ✅ (sin política DELETE; A1) |
| Documentación al día: auditoría, README y tipos regenerados | ✅ auditoría · ✅ README · ⏳ tipos (P-4) |
| Deuda técnica | ✅ ninguna |
| Revisión de pares | Abierta según D15 (Matías Cerda, 25-nov) |

## Anexo · Pasos de M1 y M2 (los hace el usuario, con inicio de sesión real)

Antes: P-1, P-2 y P-3 aplicados. Se usan **dos navegadores distintos** (A: el navegador integrado; B: otro navegador o una ventana privada). Si Camila abre el enlace en el mismo navegador donde está Paula, la sesión de Paula se reemplaza (D12).

**M1 · Escenario 1**
1. A: Paula inicia sesión con su contraseña y el código de su app autenticadora.
2. A: *Usuarios → Registrar usuario*: nombre **Camila Rojas**, RUT **18.765.432-7**, correo **camila.rojas@corredorax.cl**, rol **Analista**, corredora **Corredora X** → *Registrar*.
3. A: *Copiar* el enlace (se muestra una sola vez; vence en 1 hora) y *Listo*. La tabla muestra a Camila «Activa». **Captura 1.**
4. B: pegar el enlace. En «Activar cuenta», definir una contraseña de 12 caracteres o más, con mayúsculas, minúsculas y números, y repetirla → *Guardar contraseña*. El login muestra «Cuenta activada. Ya puedes iniciar sesión.» **Captura 2.**
5. B: Camila inicia sesión, acepta el registro de acciones y llega a *Calificaciones*: ve «Oficiales de la Bolsa» y «De Corredora X», y no ve nada de la Corredora Y. **Captura 3.**

**M2 · Escenario 2** (el primer paso depende de Z-6)
1. Camila tiene un registro suyo en la bitácora (según lo que decida el Tech Lead en Z-6).
2. A: Paula, en *Usuarios*, pulsa *Desactivar* en la fila de Camila → confirma. La fila dice «Desactivada el …». **Captura 4.**
3. B: Camila intenta entrar y ve «Tu cuenta está desactivada. Si crees que es un error, contacta al administrador.» **Captura 5.**
4. Andrés inicia sesión en B (después de que Camila salga). A: Paula pulsa *Cerrar sesiones* en la fila de Andrés → «Se cerró 1 sesión de Andrés Soto». En B, la siguiente acción de Andrés lo lleva al login. **Captura 6.**
5. Paula cierra sesión. Jorge inicia sesión en A, abre *Bitácora* y el registro de Camila sigue ahí. **Captura 7.**
6. Al terminar, el programador verifica con SQL que `auth.sessions` y `sesiones_actividad` quedaron sin filas.
