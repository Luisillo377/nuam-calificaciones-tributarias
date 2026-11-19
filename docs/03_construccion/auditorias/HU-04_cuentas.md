# Auditoría · HU-04 Administrar las cuentas de usuario

| Campo | Valor |
|---|---|
| Historia | HU-04 · *Como administrador de la Bolsa, quiero registrar y desactivar cuentas de usuario con su rol y corredora, para controlar quién accede al sistema.* (Informe Diagnóstico) |
| Jira | **NUAM-24** (subtareas NUAM-46 T1 y NUAM-47 T2) |
| Épica / Sprint | E1 Acceso seguro y auditoría · Sprint 2 · 3 pts · Should |
| Requisitos | **RF-15** Registrar usuario · **RF-16** Desactivar usuario · Tabla 17 del Informe EV2 («Registro cerrado», «Contraseñas robustas», «Cuentas inactivas») · D12 (botón para cerrar sesiones) |
| Encargo / decisiones | `docs/03_construccion/encargos/HU-04_cuentas.md` · **D19**, su adenda del 15-nov (RUT de prueba) y la adenda del 15-nov sobre Z-1 a Z-7 · D10, D12, D15 |
| Diseño de referencia | Prototipo EV2, pantalla 29 «Administrador · usuarios y roles» (Figma `GwU05OWEwryzMuWCfNY0Xv`, nodo `9:12850`) |
| Fecha | 15-nov-2026 |
| Estado | **Construida y verificada en ensayo revertido (117/117) y en pruebas de la app (131/131).** Contradicciones Z-1 a Z-7 decididas por el Tech Lead y aplicadas (§5). **Aplicada en Supabase el 15-nov** (migración y Edge Function) y verificada en la base real (117/117). A7/A8 7/7 contra la API real y M1/M2 hechas por el usuario con inicio de sesión real (§3.1 y §3.2). Cerrada técnicamente (D15). **Hecho (19-nov-2026)**: revisión de pares de Matías Soto (adenda 2 de D15) y sesión guiada en el equipo del dueño, con `db:test` 121/121, `test:api` 19/19 y pruebas manuales OK. |
| Deuda técnica | **Deuda técnica: ninguna.** |

## 1. Alcance

| Tarea | Estado | Dónde |
|---|---|---|
| T0 Migración | ✅ nuevo | `supabase/migrations/20261115205420_cuentas.sql`: `rut_valido()` (IMMUTABLE, módulo 11, acepta K) y CHECK en `usuarios.rut` y `corredores.rut` sin `NOT VALID`; antes, los 5 `UPDATE` del DV de la adenda; columnas `creado_por` (`DEFAULT auth.uid()`), `desactivado_en`, `desactivado_por` y CHECK de coherencia; `admin_desactivar_usuario` y `admin_cerrar_sesiones` (SECURITY DEFINER, `search_path = ''`, `es_admin()`); `REVOKE UPDATE` sobre `usuarios`; `INSERT` solo sobre las columnas de datos |
| T0 Datos de ejemplo | ✅ corregidos | `supabase/seed.sql` y `docs/02_diseno/sql/03_datos_prueba.sql` con los RUT de la adenda (un ambiente nuevo nace válido) |
| T1 Registrar (NUAM-46) | ✅ nuevo | `supabase/functions/admin-crear-usuario/` (`index.ts` conecta los clientes; `manejador.ts` tiene la lógica), `supabase/functions/_shared/cuentas.ts` (reglas compartidas con la app), `[functions.admin-crear-usuario] verify_jwt = false` en `supabase/config.toml` |
| T1 `/activar-cuenta` | ✅ nuevo | `app/src/paginas/ActivarCuentaPage.tsx`, `app/src/cuentas/activacion.ts`, `app/src/cuentas/contrasena.ts`; ruta pública fuera de `AuthProvider` en `App.tsx`; aviso «Cuenta activada» en `LoginPage.tsx`. Enlace con `token_hash`: la página no verifica al cargar, solo al pulsar «Activar mi cuenta» (Z-5) |
| Script M2 (Z-6) | ✅ nuevo | `app/scripts/m2-ajuste-camila.ts` (`npm run m2:ajuste`): Camila inicia sesión con sus credenciales de `app/.env.test.local` y llama a `ajustar_calificacion_oficial` |
| T2 `/usuarios` (NUAM-47) | ✅ nuevo | `app/src/paginas/UsuariosPage.tsx` (reemplaza a `PendientePage`), `app/src/cuentas/api.ts`, `app/src/cuentas/administracion.ts`, estilos en `app/src/index.css` |
| T2 Cuenta desactivada | ✅ verificado | `estado.ts` ya resolvía `sin_acceso/inactivo` y cierra la sesión; se cambió el texto al del encargo (`MENSAJES.inactivo`) |
| Documentación | ✅ | README: sesiones (botón; SQL solo como respaldo), configuración de Auth y Edge Function; plantilla `app/.env.test.example` con la administradora |

**Fuera de alcance (D19):** reactivar una cuenta y editar el rol o la corredora de una cuenta existente.

## 2. Trazabilidad

| Requisito / criterio | Implementación | Prueba | Resultado |
|---|---|---|---|
| **RF-15 / Esc. 1** El administrador registra una cuenta con rol y corredora; la persona define su contraseña y entra | Edge Function (invitación sin contraseña, INSERT con el cliente del administrador, borrado en Auth si falla) + `/activar-cuenta` | Manejador con dobles (10 pruebas) · **A7** (API real) · **M1** (manual) | ✅ dobles · ✅ A7 · ✅ M1 |
| **Z-5** El enlace no se consume al abrirlo | `armarEnlace` → `<origen>/activar-cuenta?token_hash=<hashed_token>&type=invite`; `verificarInvitacion` (una llamada a `verifyOtp`) solo desde el botón; la página no tiene efectos | Armado del enlace (dobles) · página renderizada con un doble de Supabase: muestra «Activar mi cuenta» y `verifyOtp` no se llama · una sola llamada al pulsar | ✅ |
| Solo un administrador con aal2 registra | `es_admin()` con el token de quien llama, antes de tocar Auth | Dobles: 401 sin token o con token vencido, 403 si no es administrador; **A7**: 401, 403 analista y auditor | ✅ dobles · ✅ A7 |
| Datos válidos del lado servidor (largos, RUT, correo, rol, rol↔corredora) | `validarCuenta` en `_shared/cuentas.ts` + CHECK de la base | **A9** (12 pruebas) · dobles: 400 con campos · **A7**: 400 | ✅ · ✅ A7 |
| Correo o RUT repetido → 409 sin cuentas huérfanas | `email_exists` antes de crear; `23505` en el INSERT → `deleteUser` | Dobles: 409 por correo (no inserta) y por RUT (borra en Auth) · **A7** | ✅ dobles · ✅ A7 |
| Mensajes humanos, sin detalle técnico (400/401/403/409/500) | `MENSAJES_REGISTRO`, `mensajeRegistro` | **A10** | ✅ |
| **RF-16 / Esc. 2** El administrador desactiva; la cuenta no entra y su historial se conserva | `admin_desactivar_usuario`: activo = false, fecha y autor, borra `auth.sessions` | **A1** (BD) · **A2** (BD) · **M2** (manual) | ✅ ensayo · ✅ M2 |
| La bitácora queda intacta tras desactivar | La función no toca `bitacora` | **A1**: mismas filas y mismo `md5` del contenido | ✅ ensayo |
| Tabla 17 «Cuentas inactivas»: una cuenta inactiva no ve datos | `mi_rol()` exige `activo` (sin cambios) | **A2** (criterio ajustado por Z-1): con una sesión nueva y vigente, `mi_rol()` nulo, 0 filas en calificaciones, bitácora y otros usuarios, y solo su propia fila con `activo = false` | ✅ ensayo |
| Mensaje «Tu cuenta está desactivada. Si crees que es un error, contacta al administrador.» | `resolverEstado` → `inactivo`; `AuthProvider` cierra la sesión | **A10** | ✅ |
| Rechazos de la función | `HINT` estable: `propia_cuenta`, `ya_inactiva`, `no_existe`, `ultimo_administrador` | **A4** (ver Z-2) | ✅ ensayo |
| **D12** Cerrar las sesiones de un usuario | `admin_cerrar_sesiones` (cascada a `sesiones_actividad`) | **A5**: devuelve N, la sesión deja de ser vigente y su actividad se borra · **M2** | ✅ ensayo · ✅ M2 |
| Solo el administrador con aal2 usa las funciones | `es_admin()` dentro de cada función; `REVOKE` a `PUBLIC` y `anon` | **A3**: 42501 a analista, auditor y administrador en aal1 · **A8**: RPC con token de analista → 403/42501 | ✅ ensayo · ✅ A8 |
| D19 punto 5: sin UPDATE directo | `REVOKE UPDATE` (tabla y columnas) | **A6** (BD) · **A8**: `PATCH /rest/v1/usuarios` del administrador rechazado | ✅ ensayo · ✅ A8 |
| `creado_por` no se puede falsear | `DEFAULT auth.uid()` + `INSERT` solo sobre `id, rut, nombre, correo, rol, corredor_id` (ver §5.2) | **A6**: el cliente no escribe `creado_por`, `activo` ni `consentimiento_en`; el INSERT permitido deja `creado_por = Paula` | ✅ ensayo |
| Adenda D19: RUT válidos en `usuarios` y `corredores` | 5 `UPDATE` por el RUT viejo y CHECK sin `NOT VALID`; formato `^[1-9][0-9]{0,2}(\.[0-9]{3}){1,2}-[0-9K]$` (incluye RUT menores de 1.000.000, C-12) | **R1**: todas las filas válidas · **R2**: los 5 corregidos y ninguno viejo · **R3**: casos de `rut_valido`, con `999.999-K` y `1.000.000-9` · **A6**: DV malo rechazado en las dos tablas · **A9**: los mismos casos en el cliente | ✅ ensayo · ✅ |
| Tabla 17 «Contraseñas robustas» (12, minúsculas, mayúsculas, números) | Revisión en vivo en `/activar-cuenta`; la que manda es Auth | **A9** · configuración de Auth (P-3) | ✅ · ✅ Auth en 12 (aplicado por el usuario el 15-nov) |
| Enlace vencido, ya usado o inválido | `leerEnlace` (sin `token_hash` válido → inválido, sin llamar a Supabase); `mensajeVerificacion` (`otp_expired` → vencido o usado; otro → inválido; sin red → reintentar) | **A10** · pruebas de la página | ✅ |
| `service_role` solo en la Edge Function | `SUPABASE_SECRET_KEYS` del runtime; `env.ts` sigue rechazando una clave secreta en la app | Revisión del código: ningún archivo del repo ni de `app/` la contiene | ✅ |

## 3. Calidad

| Control | Comando | Resultado |
|---|---|---|
| Ensayo revertido de la migración | migración + `pruebas_nube.sql` en una sola consulta que termina en `RAISE EXCEPTION` | ✅ **117/117** (95 previas + 22 nuevas: R1–R3, A1–A6), repetido tras C-12 · base intacta después (sin `rut_valido`, sin columnas nuevas, RUT originales, sin usuarios de prueba ni sesiones) |
| Bitácora sin esos RUT (adenda, punto 4) | consulta de solo lectura | ✅ 0 de 5 registros mencionan los RUT viejos o nuevos |
| Pruebas de la app | `npm test` | ✅ **131/131** (83 previas + 48 nuevas: A9, A10, el manejador y la página de activación) |
| Lint · tipos · build | `npm run lint` (ahora también `app/scripts`) · `npm run typecheck` · `npm run build` | ✅ sin advertencias |
| Pruebas de API | `npm run test:api` (15-nov, tras M1/M2) | ✅ **17/17**: A7/A8 7/7 (§3.1), HU-03 6/6 y HU-02 4/4 |
| break-ui | `/_dev/peores-casos?pantalla=usuarios` (Demo, Worst case, One, Empty, Error) a 375, 614 y 1440 px, tema oscuro, y `/activar-cuenta` con enlace vencido e inválido | ✅ tras corregir C-4 a C-7 · sin errores en consola |
| Despliegue (15-nov) | `db push --remote --dry-run` (solo `20261115205420_cuentas.sql`) → `db push --remote` → `functions deploy admin-crear-usuario` | ✅ aplicado; la función compiló en el runtime de Deno (cierra C-11) |
| Base real tras aplicar | `npm run db:test` | ✅ **117/117** |
| Tipos regenerados | `npm run db:types` | ✅ idénticos a los escritos a mano (sin diferencias) |
| Función publicada (humo) | `POST` sin token · `OPTIONS` desde otro origen | ✅ 401 · 403 |
| Advisors de seguridad (15-nov, tras aplicar) | `get_advisors security` | ✅ sin hallazgos de otra categoría. **Nuevo en una categoría ya aceptada:** `admin_desactivar_usuario` y `admin_cerrar_sesiones` aparecen en el aviso 0029 «SECURITY DEFINER ejecutable por `authenticated`». Es intencional (D19 punto 5: deben tocar `auth.sessions`, y cada una exige `es_admin()` adentro; A3 y A8 lo prueban), igual que `es_admin`, `mi_rol`, `sesion_vigente` y `registrar_actividad` (R-1, aceptado en HU-01). Siguen el INFO de `sesiones_actividad` y la protección de contraseñas filtradas (R-3 de HU-01) |

### 3.1 A7 y A8 contra la API real (15-nov)

Credenciales de Paula (con TOTP), María y Jorge leídas por la prueba desde `app/.env.test.local`; nadie las imprimió ni copió. La primera corrida se detuvo antes de empezar por `otra_sesion` (D12): Paula tenía una sesión abierta en Chrome desde el re-enrolamiento del TOTP. No se cerró con atajos: el usuario la cerró desde la app y se verificó en `auth.sessions` (0 sesiones de Paula) antes de repetir.

```
✓ A7 sin token → 401
✓ A7 con token de analista o de auditor → 403
✓ A7 administrador con datos inválidos (RUT malo, analista sin corredora) → 400 con los campos
✓ A7 correo ya registrado en Auth → 409 (no crea nada)
✓ A7 RUT ya registrado → 409 y el usuario recién creado en Auth se borra
✓ A8 PATCH /rest/v1/usuarios con token de administrador (aal2) es rechazado
✓ A8 POST /rpc/admin_desactivar_usuario con token de analista → 403 / 42501
Test Files  1 passed (1) · Tests  7 passed (7)
```

Después, por SQL: 0 usuarios `a7.%@nuam.test` en Auth (4 en Auth y 4 en `usuarios`, sin huérfanos) y 0 sesiones abiertas.

### 3.2 M1 y M2 (15-nov, el usuario con inicio de sesión real)

Navegador A: el integrado. Navegador B: otro navegador del usuario. Nadie ingresó contraseñas por el usuario y no se usaron tokens, `t_como` ni `service_role`.

| Paso | Resultado | Evidencia |
|---|---|---|
| M1.1–3 Paula (aal2) registra a **Camila Reyes**, RUT 18.765.432-7, analista de Corredora X | Fila «Activa». En la base: `creado_por` = Paula, sin contraseña hasta activar | Captura 1: [HU-04_M1_1_camila_registrada.png](evidencias/HU-04_M1_1_camila_registrada.png) |
| M1.4 Camila abre el enlace en B, pulsa «Activar mi cuenta» y define su contraseña | En la base: correo confirmado y contraseña propia | Captura 2: **no se tomó** (ver nota) |
| M1.5 Camila entra y acepta el consentimiento | Ve «Oficiales de la Bolsa: 4» y «De Corredora X: 1», y nada de la Corredora Y; su menú solo tiene *Calificaciones* | Captura 3: [HU-04_M1_3_camila_calificaciones.png](evidencias/HU-04_M1_3_camila_calificaciones.png) |
| M2.1 `npm run m2:ajuste` con el navegador de Camila cerrado | «✓ Camila creó el ajuste 432 sobre la oficial 42 (ADPCL · sec. 133948)». En `v_bitacora`: registro 200426, INSERT, MANUAL, Camila Reyes, Corredora X. La sesión del script se cerró | Salida del script |
| M2.2 Paula desactiva a Camila | «La cuenta de Camila Reyes quedó desactivada.» y «Desactivada el 15-11-2026». En la base: `activo = false`, `desactivado_en` 21:15, `desactivado_por` = Paula, 0 sesiones, su fila de bitácora intacta | Captura 4: [HU-04_M2_4_camila_desactivada.png](evidencias/HU-04_M2_4_camila_desactivada.png) |
| M2.3 Camila intenta entrar en B | «Tu cuenta está desactivada. Si crees que es un error, contacta al administrador.» La sesión que alcanzó a abrir quedó cerrada (0 sesiones) | Captura 5: [HU-04_M2_5_camila_rechazada.png](evidencias/HU-04_M2_5_camila_rechazada.png) |
| M2.4 Andrés entra en B; Paula pulsa «Cerrar sesiones» | «Se cerró 1 sesión de Andrés Soto.» En la base: 1 → 0 sesiones; la cuenta sigue activa | Captura 6: [HU-04_M2_6_cerrar_sesiones_andres.png](evidencias/HU-04_M2_6_cerrar_sesiones_andres.png) |
| M2.5 Jorge (auditor) abre la bitácora | Primera fila: «15-11-2026 21:14:06 · Camila Reyes · Corredora X · Creó · Manual · ADPCL · sec. 133948», con su detalle (descripción «Ajuste de prueba M2 (HU-04)», ajuste de la oficial 42). El registro sigue aunque Camila esté desactivada | Captura 7: [HU-04_M2_7_bitacora_camila.png](evidencias/HU-04_M2_7_bitacora_camila.png) |
| Cierre | Jorge cerró sesión desde la app. Por SQL: 0 sesiones, 0 filas en `sesiones_actividad`, 0 usuarios de prueba | — |

**Nota sobre la captura 2 (desviación de evidencia, reportada al Tech Lead):** el usuario no tomó la captura del aviso «Cuenta activada». El aviso solo aparece al activar y el enlace ya se usó; rehacerlo exigiría registrar otra cuenta. La activación queda probada por la base (correo confirmado, contraseña propia, consentimiento) y por la captura 3 (Camila dentro de la app), y el aviso por la prueba unitaria de la página.

**Detalle del registro de Camila:** no muestra filas de factores porque la oficial ADPCL tiene todos sus factores en 0 y la foto de la bitácora solo guarda los distintos de cero (comportamiento de `fn_foto_calificacion`, ya documentado en HU-03).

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
| C-11 | Baja (verificación) | Deno no está instalado: `index.ts` (la conexión con los clientes reales) no se compila localmente. | La lógica está en `manejador.ts`, que TypeScript revisa y Vitest prueba. **Verificado el 15-nov:** `index.ts` compiló al desplegar y la función responde 401 sin token. |
| C-12 | Media (correctitud, **encontrado por el Tech Lead**) | `rut_valido()` y el validador del cliente solo aceptaban cuerpos de 7 u 8 dígitos y rechazaban RUT válidos menores de 1.000.000 (p. ej. `999.999-K`). | Formato `^[1-9][0-9]{0,2}(\.[0-9]{3}){1,2}-[0-9K]$` en la base y cuerpo de 4 a 9 dígitos en el cliente. Pruebas R3 (base) y A9 (cliente) con `999.999-K` y `1.000.000-9`. Corregido en la misma migración, que aún no estaba aplicada (commit nuevo). |
| C-13 | Baja (consecuencia de C-12, revisión propia) | El formato nuevo admite 9 dígitos de cuerpo (`100.000.000-7`), que no caben en `rut varchar(12)`: la base respondería «valor demasiado largo» y la función, un 500. | El validador compartido rechaza un RUT canónico de más de 12 caracteres con «El RUT es demasiado largo» (400). La base sigue protegida por el largo de la columna. Prueba A9. |
| C-14 | Baja (revisión propia) | Si `generateLink` creara el usuario sin devolver `hashed_token`, quedaría una cuenta huérfana en Auth. | `index.ts` borra ese usuario y responde 500. |

## 5. Contradicciones reportadas y su resolución

| # | Contradicción | Decisión del Tech Lead (adenda de D19, 15-nov) | Cómo quedó |
|---|---|---|---|
| Z-1 | **A2** pedía «0 filas en `usuarios`», pero `usuarios_select` le deja leer su propia fila y la app la necesita para decir «Tu cuenta está desactivada». | **Se acepta.** La cuenta desactivada lee solo su propia fila (`activo = false`) y nada más. La RLS no cambia. | A2 prueba exactamente eso (dos líneas). |
| Z-2 | **A4** pedía probar «desactivar al último administrador activo», inalcanzable por un solo llamador. | **Se acepta.** Queda como protección ante concurrencia, con el bloqueo advisory. | Sin cambios: la regla y el `pg_advisory_xact_lock` siguen; A4 prueba lo alcanzable. |
| Z-3 | «Vence en 24 horas» vs `otp_expiry = 3600`. | **1 hora**, Auth sin cambio. | La app dice «Vence en 1 hora». |
| Z-4 | Configuración de Auth en la nube distinta de la documentada. | **Se aprueban** los cambios de §5.3; los aplica el usuario en el dashboard. | P-3. |
| Z-5 | El enlace de un solo uso podía gastarlo la vista previa de un chat. | **`token_hash` + `verifyOtp`**, verificando solo al pulsar «Activar mi cuenta». | La función devuelve `<origen>/activar-cuenta?token_hash=…&type=invite` (`data.properties.hashed_token`); la página no llama a Supabase al cargar. Pruebas del armado del enlace, de la página y de vencido, usado e inválido. |
| Z-6 | M2 pedía un ajuste local de Camila sin pantalla (HU-08). | **Opción (b):** script con el patrón de `test:api`, con las credenciales de Camila que el usuario escribe en `app/.env.test.local`, con su navegador cerrado (D12). | `npm run m2:ajuste` (anexo, M2 paso 1). |
| Z-7 | Diferencias del prototipo 29 con el encargo y D19. | **Se mantiene lo implementado.** La persona de M1 y M2 es **Camila Reyes**. | Anexo actualizado; el resto, desviación del prototipo (§5.1). |

**Observación nueva (Z-8, informativa):** con el enlace por `token_hash` (Z-5), la app ya no usa `redirectTo`, así que la *Redirect URL* `http://localhost:5173/activar-cuenta` aprobada en Z-4 deja de ser necesaria para la activación. No hace daño mantenerla y el Tech Lead ya la aprobó; si se prefiere la lista de redirecciones mínima, se puede omitir. La *Site URL* sí sigue siendo necesaria.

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
| *URL Configuration → Redirect URLs* | (vacía) | **`http://localhost:5173/activar-cuenta`** | Aprobado en Z-4. Con Z-5 ya no lo exige la activación (ver Z-8) |
| *URL Configuration → Site URL* | `http://localhost:3000` | **`http://localhost:5173`** | El README ya decía 5173; con 3000, cualquier redirección no permitida cae en un puerto donde no hay nada |
| *Email → OTP expiration* (`otp_expiry`) | 3600 s | sin cambio (Z-3: 1 hora) | Vigencia del enlace |
| *Allow new users to sign up* | desactivado | sin cambio | Registro cerrado |

### 5.4 Deuda técnica

**Deuda técnica: ninguna.** Los hallazgos C-1 a C-14 están corregidos y las contradicciones Z-1 a Z-7 están decididas y aplicadas.

## 6. Pendientes

| ID | Pendiente | Responsable | Bloquea DoD |
|---|---|---|---|
| ~~P-8~~ | ~~Revisión de pares (D15)~~ → **hecha el 19-nov**: Matías Soto (adenda 2 de D15), con sesión guiada (`cuentas.apitest.ts` 9/9). | Equipo | — |

## 7. Definition of Done

| Criterio | Estado |
|---|---|
| Escenarios 1 y 2 con evidencia en la base, la API y la pantalla | ✅ base (ensayo y base real) · ✅ API (A7/A8) · ✅ pantalla (M1/M2, §3.2) |
| Pruebas A1–A10, M1 y M2 en verde, sin regresiones | ✅ A1–A6 (ensayo y base real), A7, A8, A9, A10, M1, M2 · db:test 117/117, test 131/131, test:api 17/17 |
| RLS: la matriz no cambia; el estado de una cuenta solo cambia por las funciones de D19; `service_role` solo en la Edge Function | ✅ |
| Las cuentas no se borran y la bitácora se conserva | ✅ (sin política DELETE; A1) |
| Documentación al día: auditoría, README y tipos regenerados | ✅ auditoría · ✅ README · ✅ tipos regenerados (idénticos) |
| Deuda técnica | ✅ ninguna |
| Revisión de pares | ✅ Matías Soto, 19-nov (adenda 2 de D15) |

## Anexo · Pasos de M1 y M2 (los hace el usuario, con inicio de sesión real)

Antes: P-1, P-2 y P-3 aplicados. Se usan **dos navegadores distintos** (A: el navegador integrado; B: otro navegador o una ventana privada). Si Camila abre el enlace en el mismo navegador donde está Paula, la sesión de Paula se reemplaza (D12).

**M1 · Escenario 1**
1. A: Paula inicia sesión con su contraseña y el código de su app autenticadora.
2. A: *Usuarios → Registrar usuario*: nombre **Camila Reyes**, RUT **18.765.432-7**, correo **camila.reyes@corredorax.cl**, rol **Analista**, corredora **Corredora X** → *Registrar*.
3. A: *Copiar* el enlace (se muestra una sola vez; vence en 1 hora) y *Listo*. La tabla muestra a Camila «Activa». **Captura 1.**
4. B: pegar el enlace. La página dice «Activar cuenta» con el botón **«Activar mi cuenta»** (abrir el enlace no lo gasta). Pulsarlo, definir una contraseña de 12 caracteres o más, con mayúsculas, minúsculas y números, y repetirla → *Guardar contraseña*. El login muestra «Cuenta activada. Ya puedes iniciar sesión.» **Captura 2.**
5. B: Camila inicia sesión, acepta el registro de acciones y llega a *Calificaciones*: ve «Oficiales de la Bolsa» y «De Corredora X», y nada de la Corredora Y. **Captura 3.**
6. B: Camila cierra sesión y se cierra el navegador B.

**M2 · Escenario 2**
1. El usuario escribe en `app/.env.test.local` el correo y la contraseña de Camila (`PRUEBA_CAMILA_CORREO`, `PRUEBA_CAMILA_CLAVE`). **Con el navegador de Camila cerrado** (sesión única, D12), corre `npm run m2:ajuste`. El script inicia sesión como Camila, crea el ajuste local sobre una oficial que la Corredora X no haya ajustado, muestra «✓ Camila creó el ajuste …» y cierra su sesión.
2. A: Paula, en *Usuarios*, pulsa *Desactivar* en la fila de Camila → confirma. La fila dice «Desactivada el …». **Captura 4.**
3. B: Camila intenta entrar y ve «Tu cuenta está desactivada. Si crees que es un error, contacta al administrador.» **Captura 5.**
4. B: Andrés inicia sesión. A: Paula pulsa *Cerrar sesiones* en la fila de Andrés → «Se cerró 1 sesión de Andrés Soto». En B, la siguiente acción de Andrés lo lleva al login. **Captura 6.**
5. A: Paula cierra sesión. Jorge inicia sesión en A, abre *Bitácora* y el registro de Camila («Creó · Manual · Camila Reyes · Corredora X») sigue ahí. **Captura 7.**
6. Al terminar, el programador verifica con SQL que `auth.sessions` y `sesiones_actividad` quedaron sin filas.
