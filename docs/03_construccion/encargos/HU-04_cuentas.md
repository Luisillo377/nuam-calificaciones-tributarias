# Encargo · HU-04 Administrar las cuentas de usuario

| Campo | Valor |
|---|---|
| De | Tech Lead |
| Para | Agente programador |
| Fecha | 15-nov-2026 |
| Historia | HU-04 · *Como administrador de la Bolsa, quiero registrar y desactivar cuentas de usuario con su rol y corredora, para controlar quién accede al sistema.* (Informe Diagnóstico) |
| Jira | **NUAM-24** (subtareas NUAM-46 T1 y NUAM-47 T2). Pon `NUAM-24` en cada commit. |
| Épica / Sprint | E1 · Sprint 2 · 3 pts · Should |
| Requisitos | **RF-15** Registrar usuario · **RF-16** Desactivar usuario · Tabla 17 del Informe EV2: «Registro cerrado», «Contraseñas robustas», «Cuentas inactivas» · D12 (botón para cerrar sesiones) |
| Decisiones | **D19** (diseño de esta HU), además de D10, D12 y D15, en `docs/02_decisiones.md`. Léelas antes de empezar. |
| Entrega | Antes del **20-nov**, para dejar margen a la revisión de pares de la E1 (25-nov). |

## 0. Reglas que no se negocian

- **Una HU a la vez.** No toques nada de HU-05 en adelante.
- **Supabase solo en la nube** (ref `cyyrrhjvzhzykuvetfqg`). Ensaya la migración **dentro de una transacción revertida** con `pruebas_nube.sql`, como en HU-02 y HU-03. Pide el OK del usuario antes de cada una de estas acciones:
  - `db push`;
  - `functions deploy`;
  - cualquier cambio de configuración de Auth;
  - `git push`.
- **La clave `service_role` solo vive en la Edge Function** (variable de entorno del runtime). Nunca va al repo, a `.env` del front ni al navegador.
- **Nada de atajos de sesión** en pruebas manuales: ni tokens copiados, ni `t_como`, ni `service_role` para "entrar como" alguien.
- **Cero deuda técnica.** Un defecto se corrige antes de cerrar; no se rebaja a riesgo.
- **No toques** los cambios del Tech Lead que todavía no están commiteados: `docs/02_decisiones.md` (D18, D19) y `docs/03_construccion/tablero/`. No los agregues a tus commits.
- **UI:** antes de escribir UI, carga las skills `emil-design-eng` y `apple-design`; al terminar la pantalla, corre `break-ui`. Para el prototipo:
  - Figma: fileKey `GwU05OWEwryzMuWCfNY0Xv`, pantallas de usuarios del administrador (Informe EV2: pantallas 27 y 29).
  - Si no existen, sigue `docs/02_diseno/prototipo/13_guia_de_estilos.png` y anótalo como desviación.
- Termina con la auditoría en `docs/03_construccion/auditorias/HU-04_cuentas.md`, con el mismo formato que la de HU-03.

## 1. Lo que ya existe (verifícalo, no lo rehagas)

| Pieza | Dónde |
|---|---|
| Tabla `usuarios` con `activo`, el CHECK analista↔corredora y la FK `RESTRICT` desde calificaciones, cargas y bitácora | `20261113202944_modelo.sql` |
| RLS `usuarios_insert` y `usuarios_update` solo para `es_admin()` (exige aal2); sin política DELETE | `20261113203003_seguridad_rls.sql` |
| `mi_rol()`/`mi_corredor()` exigen `activo` y `sesion_vigente()` → una cuenta inactiva no ve nada | `20261113212917_sesion_vigente.sql` |
| Sesión única y `sesiones_actividad` (FK `ON DELETE CASCADE` desde `auth.sessions`) | `20261113223749_sesion_unica_inactividad.sql` |
| La app ya reconoce `sin_acceso/inactivo` | `app/src/auth/estado.ts` |
| Ruta `/usuarios` protegida con `SoloRoles ['administrador']`, hoy con `PendientePage` | `app/src/App.tsx` |
| SQL manual para cerrar sesiones (lo reemplaza esta HU) | `README.md`, sección «Sesiones» |

## 2. Tareas

### T0 · Migración `supabase/migrations/<timestamp>_cuentas.sql` (D19)
1. `usuarios`: agrega `creado_por uuid REFERENCES usuarios(id) ON DELETE RESTRICT`, `desactivado_en timestamptz` y `desactivado_por uuid REFERENCES usuarios(id) ON DELETE RESTRICT`. Agrega un CHECK de coherencia: si la cuenta está activa, `desactivado_en` y `desactivado_por` son nulos; si no lo está, ambos tienen valor.
2. Validación del **RUT chileno** (formato y dígito verificador módulo 11) en la base, con una función `IMMUTABLE` y un CHECK sobre `usuarios.rut`. **Antes de crear el CHECK**, verifica que los RUT de las 4 cuentas actuales lo cumplen. Si alguno no lo cumple, **detente y repórtamelo**; no modifiques datos por tu cuenta.
3. `admin_desactivar_usuario(p_usuario uuid) RETURNS void`:
   - `SECURITY DEFINER`, `SET search_path = ''`.
   - Exige `public.es_admin()`; si no, error 42501.
   - Rechaza estos casos con mensajes claros:
     - desactivarse a sí mismo;
     - desactivar al último administrador activo;
     - un usuario inexistente;
     - un usuario ya inactivo.
   - Pone `activo = false`, `desactivado_en = now()` y `desactivado_por = auth.uid()`.
   - Hace `DELETE FROM auth.sessions WHERE user_id = p_usuario`.
4. `admin_cerrar_sesiones(p_usuario uuid) RETURNS integer`:
   - `SECURITY DEFINER`, `SET search_path = ''`.
   - Exige `es_admin()`.
   - No permite cerrar las propias: para eso está «Cerrar sesión».
   - Borra las filas de `auth.sessions` del usuario y devuelve cuántas borró.
5. `REVOKE EXECUTE` de ambas funciones a `PUBLIC` y `anon`, y `GRANT` a `authenticated`.
6. **Revoca** `UPDATE` sobre `usuarios` a `authenticated` (D19 punto 5). Mantén el `INSERT` con su política.
7. Agrega `DEFAULT auth.uid()` a `creado_por` o asígnalo en la Edge Function. Decide tú cuál y justifícalo en la auditoría; debe quedar imposible de falsear desde el cliente.

**Criterio:**
- Un analista, un auditor y un administrador **sin aal2** reciben 42501 en ambas funciones.
- Un `PATCH /rest/v1/usuarios` directo queda rechazado para todos.
- La bitácora queda intacta tras desactivar.

### T1 · Registrar (NUAM-46) · Edge Function `supabase/functions/admin-crear-usuario/`
- **Entrada:** `{ nombre, rut, correo, rol, corredor_id }`. Valídala del lado servidor: los mismos límites de largo que la tabla, el RUT, el correo, `rol ∈ {analista, auditor, administrador}` y la coherencia rol↔corredora.
- **Pasos:**
  1. Crea un cliente con el `Authorization` del que llama y ejecuta `rpc('es_admin')`. Si no es `true`, responde **403** sin tocar Auth.
  2. Con el cliente `service_role`, ejecuta `auth.admin.generateLink({ type: 'invite', email: correo, options: { redirectTo: <origen>/activar-cuenta } })`.
  3. Con el **cliente del administrador**, inserta en `usuarios`. La RLS autoriza.
  4. Si el paso 3 falla, ejecuta `auth.admin.deleteUser(id)` y responde el error.
  5. Responde **201** con `{ id, enlace }`. El enlace no se guarda en ningún lado.
- **Errores con mensaje humano y sin detalle técnico:**
  - 400: datos inválidos;
  - 403: no autorizado;
  - 409: correo o RUT ya registrado;
  - 500: cualquier otro error.
- **CORS:** permite solo el origen de la app.
- **Configuración de Auth en la nube.** No la cambies tú: **repórtame el valor actual y el necesario** para que lo apruebe el usuario.
  - `/activar-cuenta` debe estar en las *Redirect URLs*.
  - La política de contraseñas debe ser la de la Tabla 17: **mínimo 12** y `lower_upper_letters_digits`. El `config.toml` local dice 10: anótalo como contradicción.
- **Ruta pública `/activar-cuenta`:**
  1. Toma la sesión del enlace.
  2. Pide la contraseña dos veces y valida la política en el cliente, para dar un mensaje claro; la validación real es la de Auth.
  3. Ejecuta `updateUser({ password })`.
  4. Cierra esa sesión y lleva al login con el aviso «Cuenta activada. Ya puedes iniciar sesión».
  5. Cubre los casos de enlace vencido, enlace ya usado y enlace inválido, con mensajes humanos.

### T2 · Desactivar y cerrar sesiones (NUAM-47) · pantalla `/usuarios`
- Reemplaza `PendientePage` por `UsuariosPage`. Solo la ve el administrador; la ruta ya está protegida, pero la base es la que manda.
- **Tabla:** nombre, RUT, correo, rol (Analista, Auditor o Administrador), corredora («Bolsa» si no tiene) y estado (Activa o Desactivada, con la fecha).
- **Botón «Registrar usuario»:** formulario con validación en vivo. Al guardar, muestra el enlace de activación **una sola vez**, con un botón «Copiar» y el aviso «Entrégalo por un canal seguro. Vence en 24 horas». Verifica el plazo real de Auth y escribe ese.
- **Acción «Desactivar»:** pide confirmación con el nombre de la persona y explica que no podrá entrar y que su historial se conserva. Ejecuta `admin_desactivar_usuario`. No la muestres para la propia cuenta.
- **Acción «Cerrar sesiones»:** ejecuta `admin_cerrar_sesiones` y muestra «Se cerraron N sesiones de …». Actualiza el README: el SQL manual de la sección «Sesiones» pasa a ser el botón, y el SQL queda solo como respaldo para el dueño del proyecto.
- **Usuario desactivado que intenta entrar:** la app cierra su sesión y muestra «Tu cuenta está desactivada. Si crees que es un error, contacta al administrador.» Verifica que `estado.ts` ya lo hace y, si no, complétalo.
- **Estados:** cargando, vacío y error, con mensajes humanos. Debe ser accesible con teclado, tener `<th scope>` y diálogos con foco atrapado.

## 3. Pruebas obligatorias

| ID | Tipo | Qué prueba | Archivo |
|---|---|---|---|
| A1 | BD | Paula (aal2) desactiva a una cuenta de prueba dentro de la transacción. Se cumplen tres cosas: `activo = false`, se llenan `desactivado_en` y `desactivado_por`, y se borran sus filas de `auth.sessions`. Sus filas de `bitacora` siguen iguales en número y contenido. | `supabase/pruebas/pruebas_nube.sql` |
| A2 | BD | Con un token de esa cuenta desactivada, `mi_rol()` es nulo y ve **0 filas** en `calificaciones`, `bitacora` y `usuarios` (Tabla 17, «Cuentas inactivas»). | ídem |
| A3 | BD | Las funciones de administración responden 42501 a quien no es administrador con aal2: analista, auditor y administrador en aal1. | ídem |
| A4 | BD | Se rechaza que Paula se desactive a sí misma, que desactive al último administrador activo, que desactive a un usuario ya inactivo y que cierre sus propias sesiones. | ídem |
| A5 | BD | `admin_cerrar_sesiones` devuelve N y, después, la sesión del usuario deja de ser vigente (`sesion_vigente()` falso). | ídem |
| A6 | BD | `UPDATE usuarios` directo como `authenticated` (incluido el administrador) queda rechazado. Un RUT con dígito verificador inválido queda rechazado por el CHECK. | ídem |
| A7 | API real | `admin-crear-usuario`: sin token → 401/403; con token de analista o auditor → 403; con token de administrador y datos inválidos (RUT malo, analista sin corredora) → 400; con correo ya existente → 409. Ninguno de estos casos deja usuarios en Auth. Sin credenciales, la prueba se omite y no rompe la CI. | `app/src/api/cuentas.apitest.ts` |
| A8 | API real | `PATCH /rest/v1/usuarios` con token de administrador es rechazado. `POST /rest/v1/rpc/admin_desactivar_usuario` con token de analista → 403/42501. | ídem |
| A9 | Unitaria | Validación de RUT (casos válidos, DV `K`, puntos y guion, inválidos), de correo y de la política de contraseña, en el cliente. | `app/src/cuentas/*.test.ts` |
| A10 | Unitaria | Construcción de mensajes de error 400/403/409/500 y del estado «cuenta desactivada». | ídem |
| M1 | Manual (usuario) | **Escenario 1 de la HU.** Paula (administradora, con su TOTP) registra a **Camila Rojas**, analista de la **Corredora X**, con un RUT válido. Camila abre el enlace, define su contraseña y entra. **Solo ve las calificaciones de X.** Captura en la auditoría. | evidencia |
| M2 | Manual (usuario) | **Escenario 2 de la HU.** Camila crea un ajuste local sobre una calificación oficial; queda en la bitácora. Paula desactiva a Camila. Camila intenta entrar y ve «Tu cuenta está desactivada». Jorge abre `/bitacora` y **el registro de Camila sigue ahí**. Paula prueba también «Cerrar sesiones» sobre una sesión abierta de Andrés. Captura en la auditoría. | evidencia |

Las pruebas M1 y M2 las hace el **usuario** con inicio de sesión real. Tú preparas el ambiente y le das los pasos exactos. Al terminar, verifica que no queden sesiones abiertas.

Además, deben pasar todos estos controles, sin hallazgos nuevos:
- `npm run db:test`, todo en verde, incluidas las 95 previas;
- `npm test`;
- lint;
- typecheck;
- build;
- los advisors de seguridad.

## 4. Definition of Done (informe)

- [ ] Escenarios 1 y 2 con evidencia en la base, la API y la pantalla.
- [ ] Pruebas A1–A10, M1 y M2 en verde, sin regresiones.
- [ ] RLS: la matriz no cambia. El estado de una cuenta solo cambia por las funciones de D19. `service_role` existe solo en la Edge Function.
- [ ] Las cuentas no se borran y la bitácora se conserva.
- [ ] Documentación al día: auditoría HU-04, README (sesiones, Edge Function y cómo desplegarla) y tipos regenerados.
- [ ] Revisión de pares: **abierta según D15** (revisa Matías Soto, hasta el 25-nov; adenda 2 de D15).

## 5. Qué me entregas

1. Un resumen de la auditoría: trazabilidad RF-15 / RF-16 / D12, hallazgos con severidad y pendientes.
2. Los comandos exactos que el usuario debe aprobar: `db push --remote`, `functions deploy admin-crear-usuario`, los cambios de configuración de Auth con su valor actual y el nuevo, y `git push`.
3. Cualquier contradicción que encuentres entre el informe, D19, el código o el prototipo. **No la resuelvas en silencio: la decido yo.**
