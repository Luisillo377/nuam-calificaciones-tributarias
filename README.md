# Mantenedor de Calificaciones Tributarias · nuam

**Aplicación en producción: https://nuam-calificaciones-tributarias.vercel.app**

- **Contenedor:** `app/Dockerfile` compila la app y la sirve con nginx, con la misma CSP de `app/vercel.json`. Desde la raíz del repo:
  `docker build --build-context raiz=. --build-arg VITE_SUPABASE_URL=... --build-arg VITE_SUPABASE_PUBLISHABLE_KEY=... -t nuam-app app` y después `docker run --rm -p 8080:8080 nuam-app` (http://localhost:8080).
- **Respaldo de la base:** `scripts/respaldo.ps1`. El procedimiento y la restauración están en `docs/03_construccion/respaldo_restauracion.md`.

Proyecto Integrado TIHV43 (INACAP). Sistema web para que cada corredor mantenga sus calificaciones tributarias (factores 8 a 37) con reglas de cálculo únicas, aislamiento por corredor y bitácora de cambios.

- **Frontend:** React 19 + TypeScript (Vite), en `app/`.
- **Backend:** Supabase en la nube (Postgres, Auth, RLS, Storage). No hay servidor propio ni base local.
- **Fuente de verdad del alcance:** `Informe_Diagnostico_nuam_ready_v2.pdf`. El diseño (EV2) está en `docs/02_diseno/`.

Todo el equipo trabaja contra **un solo proyecto Supabase compartido**: `nuam-calificaciones-tributarias` (ref `cyyrrhjvzhzykuvetfqg`).

---

## Paso a paso para empezar

Hay dos niveles. Para programar pantallas basta con la **Parte A**. La **Parte B** solo hace falta para cambiar la base de datos (migraciones, pruebas SQL, tipos).

### Parte A · Correr la app (todos)

**1. Requisitos:** [Node.js 22 o superior](https://nodejs.org) y Git. Comprueba las versiones:

```bash
node --version
```

**2. Clonar el repositorio** (es privado: pide que te agreguen como colaborador en GitHub).

```bash
git clone https://github.com/Luisillo377/nuam-calificaciones-tributarias.git
```

```bash
cd nuam-calificaciones-tributarias
```

> Recomendación: clónalo **fuera de OneDrive, Dropbox o Google Drive** (por ejemplo en `C:\dev\`). Esas carpetas sincronizan `node_modules` y `.git` y pueden corromperlos.

**3. Instalar dependencias** (una sola vez, desde la raíz del repo):

```bash
npm install
```

**4. Crear tu archivo de configuración** copiando la plantilla. Ya trae la URL y la clave publicable del proyecto, no hay que editar nada:

```bash
cp app/.env.example app/.env.local
```

En PowerShell de Windows, si `cp` falla:

```powershell
Copy-Item app/.env.example app/.env.local
```

**5. Levantar la app:**

```bash
npm run dev
```

Abre <http://localhost:5173>. Debe decir **"Conectado · Auth v…"**. Si dice otra cosa, revisa [Problemas comunes](#problemas-comunes).

**6. Usuarios de prueba.** Ya existen en el proyecto (datos ficticios). Las contraseñas **no están en el repositorio**: pídelas al equipo por un canal privado.

| Correo | Rol | Corredora | Notas |
|---|---|---|---|
| `maria.perez@corredorax.cl` | Analista | Corredora X | |
| `andres.soto@corredoray.cl` | Analista | Corredora Y | Sirve para probar que Y no ve los datos de X |
| `jorge.silva@nuam.example` | Auditor | — | Ve todo, no modifica nada |
| `paula.diaz@nuam.example` | Administradora | — | Necesita segundo factor (TOTP) para actuar como admin |

### Parte B · Trabajar con la base de datos (quien haga migraciones o pruebas SQL)

**1. Ser miembro de la organización en Supabase.** El dueño del proyecto te invita en supabase.com → *Organization settings → Team → Invite*, con rol **Developer**. Acepta la invitación desde tu correo.

**2. Iniciar sesión en la CLI de Supabase** (abre el navegador; se hace una vez por computador):

```bash
npx supabase login
```

**3. Vincular tu copia del repo con el proyecto** (una vez por clon):

```bash
npm run db:link
```

**4. Comprobar que todo funciona:** lista las migraciones aplicadas en la nube. Deben aparecer las mismas que hay en `supabase/migrations/`.

```bash
npm run db:migrations
```

No necesitas la contraseña de la base: la CLI usa tu sesión.

**Opcional · MCP de Supabase para Claude Code.** El repo ya trae `.mcp.json`. Abre `claude` en la carpeta del proyecto, acepta el servidor `supabase`, escribe `/mcp` → `supabase` → *Authenticate* y autoriza con tu cuenta.

---

## Comandos

Todos se ejecutan desde la **raíz** del repositorio.

### App

| Comando | Qué hace |
|---|---|
| `npm run dev` | Levanta la app en <http://localhost:5173> |
| `npm run lint` | Revisa el código con oxlint |
| `npm run typecheck` | Revisa los tipos de TypeScript |
| `npm test` | Corre las pruebas del frontend (Vitest) |
| `npm run build` | Genera la versión de producción en `app/dist` |

### Pruebas contra la API real (`npm run test:api`)

Inician sesión de verdad con usuarios de prueba y consultan Supabase igual que la app (HU-02, escenario 2 «a través de la API»). No corren en `npm test` ni en el CI.

1. Copia la plantilla y completa las contraseñas (el archivo `.local` nunca se sube):

   ```bash
   cp app/.env.test.example app/.env.test.local
   ```

2. Cierra las sesiones de esos usuarios en los navegadores (solo se permite una sesión a la vez, D12).
3. Ejecuta:

   ```bash
   npm run test:api
   ```

Antes de subir cambios, corre los cuatro:

```bash
npm run lint && npm run typecheck && npm test && npm run build
```

### Base de datos (requiere la Parte B)

| Comando | Qué hace | ¿Cambia la nube? |
|---|---|---|
| `npm run db:migrations` | Lista las migraciones locales y las aplicadas en la nube | No |
| `npm run db:test` | Corre 148 pruebas de cálculo, integridad, RLS, permisos de las vistas, ingreso por montos, bitácora, cuentas, consulta de calificaciones, aviso Realtime, inyección SQL y configuración de funciones en la nube | No (se revierten solas) |
| `npm run db:r4` | Mide la prueba de rendimiento R4 (primera página de la grilla con 10.000 calificaciones) y entrega el `EXPLAIN ANALYZE` | No (todo va entre `BEGIN` y `ROLLBACK`) |
| `npm run db:types` | Regenera `app/src/lib/database.types.ts` desde el esquema real | No |
| `npm run db:push` | Aplica las migraciones nuevas | **Sí** (pide confirmación) |
| `npm run db:seed` | Aplica migraciones + datos de prueba (`seed.sql`) | **Sí** (pide confirmación) |

**Sobre `npm run db:test`:** termina con un error que dice `REPORTE 148 de 148 pruebas OK (todo revertido)`. **Ese error es intencional**: es lo que obliga a Postgres a deshacer todos los datos de prueba. Si alguna prueba falla, el mensaje dice `FALLA` y el nombre de la prueba. Las pruebas G4 del aviso Realtime necesitan la partición del día en `realtime.messages`, que crea el servicio Realtime mientras está activo: si G4 dice «no tiene partición para hoy», abre la app (eso activa Realtime) y repite.

---

## Cómo cambiar la base de datos

La nube es compartida: un cambio mal hecho afecta a todo el equipo. Sigue siempre este orden:

1. **Crea la migración** con la CLI (nunca inventes el nombre del archivo):

   ```bash
   npx supabase migration new nombre_descriptivo
   ```

2. Escribe el SQL en el archivo que se creó en `supabase/migrations/`. **No edites migraciones que ya están aplicadas**: crea una nueva.
3. Si tocas tablas, funciones o políticas, toda tabla nueva lleva `ENABLE ROW LEVEL SECURITY` y sus políticas, y las políticas usan `(SELECT f())`.
4. Revisa qué se aplicaría, sin cambiar nada:

   ```bash
   npx supabase db push --remote --dry-run
   ```

5. Avisa al equipo y aplica:

   ```bash
   npm run db:push
   ```

6. Verifica y regenera los tipos:

   ```bash
   npm run db:test
   ```

   ```bash
   npm run db:types
   ```

7. Sube la migración, los tipos y las pruebas en el mismo commit o PR.

---

## Qué va y qué no va en el repositorio

| Va en el repo | **Nunca** va en el repo |
|---|---|
| URL del proyecto y clave **publicable** (`sb_publishable_…`) en `app/.env.example` | **Secret key / `service_role`**: salta toda la seguridad RLS |
| Migraciones, seed con datos ficticios, pruebas | Contraseña de la base de datos |
| `.mcp.json` (solo tiene el ref del proyecto) | Contraseñas de los usuarios de prueba |
| | Datos reales de inversionistas |

La clave publicable es pública por diseño (va en el navegador); los datos los protege la RLS de la base. La app se niega a arrancar si alguien pega la `service_role` en `.env.local`.

---

## Estructura

| Carpeta | Contenido |
|---|---|
| `app/` | Frontend React + TypeScript |
| `app/src/lib/supabase.ts` | Cliente único de Supabase, tipado con el esquema |
| `app/src/lib/database.types.ts` | Tipos generados con `npm run db:types` (no editar a mano) |
| `supabase/migrations/` | Esquema, lógica de cálculo, bitácora y RLS, en orden de aplicación |
| `supabase/seed.sql` | Datos ficticios: corredoras X e Y, roles de los 4 usuarios y 4 calificaciones oficiales |
| `supabase/pruebas/pruebas_nube.sql` | Las 148 pruebas de `npm run db:test` |
| `supabase/pruebas/rendimiento_r4.sql` | La medición R4 de `npm run db:r4` |
| `supabase/functions/admin-crear-usuario/` | Edge Function que registra cuentas (HU-04); usa la clave secreta solo en el servidor |
| `supabase/functions/_shared/cuentas.ts` | Reglas de una cuenta (RUT, correo, rol↔corredora): las usan la Edge Function y la app |
| `supabase/config.toml` | Configuración de la CLI. **No** controla el Auth de la nube (eso se ajusta en el dashboard) |
| `docs/` | Diagnóstico, diseño EV2, diagramas, SQL original y registro de decisiones (`docs/02_decisiones.md`) |

---

## Problemas comunes

| Síntoma | Causa probable | Solución |
|---|---|---|
| La app dice *"Falta VITE_SUPABASE_URL…"* | No existe `app/.env.local` | Paso A.4 |
| La app dice *"No se pudo contactar al proyecto"* | El proyecto se pausó: el plan gratuito lo pausa tras **una semana sin uso** | El dueño lo reactiva en supabase.com → proyecto → *Restore* |
| `npm run db:*` dice *"Access token not provided"* | No iniciaste sesión en la CLI | Paso B.2 |
| `npm run db:*` dice *"Cannot find project ref"* | Tu clon no está vinculado | Paso B.3 |
| La CLI dice *"You do not have permission"* | No eres miembro de la organización | Paso B.1 |
| Un usuario no puede iniciar sesión: *WeakPasswordError* | Su contraseña no cumple la política (mín. 12, mayúscula, minúscula y número) | El administrador lo registra de nuevo desde *Usuarios* (enlace de activación) |
| El usuario inicia sesión pero no ve ningún dato | No tiene fila en `usuarios` (sin rol) o está inactivo | Revisar `seed.sql` / administración de cuentas |
| `npm run dev` dice que el puerto 5173 está ocupado | Ya hay otra instancia corriendo | Cierra la otra terminal; el puerto es fijo porque Auth lo usa para redirecciones |

---

## Sesiones (decisiones D10 y D12)

- **Una sola sesión a la vez por usuario.** Si alguien ya tiene la app abierta en un navegador e intenta entrar desde otro, el segundo recibe el aviso *«Ya tienes una sesión abierta en … desde las …»* y no entra.
- **Cierre por inactividad:** tras **30 minutos** sin usar la app (mouse, teclado o toques), la sesión se cierra sola. Varias pestañas del mismo navegador cuentan como una sola sesión.
- **Cerrar sesión** invalida el token en el acto (RF-02): aunque alguien lo haya copiado, ya no sirve.
- **Si una sesión quedó «pegada»** (se cayó el navegador): se libera sola a los 30 minutos. Si no se puede esperar, el **administrador** la cierra en la app: *Usuarios → Cerrar sesiones* en la fila de esa persona (HU-04, función `admin_cerrar_sesiones`). La app avisa cuántas sesiones cerró.
- **Desactivar una cuenta** (*Usuarios → Desactivar*) también cierra sus sesiones. La cuenta no se borra y su historial queda en la bitácora.
- **Respaldo solo para el dueño del proyecto** (si no hay ningún administrador disponible): supabase.com → *SQL Editor*, cambiando el correo:

  ```sql
  delete from auth.sessions
   where user_id = (select id from auth.users where email = 'correo@del.usuario');
  ```

---

## Configuración de Auth en la nube (solo el dueño del proyecto)

Esto es lo que debe quedar configurado (se documenta por si hay que revisarlo o rehacerlo). Todo en supabase.com → *Authentication*:

- **Sign In / Providers:** registro libre desactivado (*Allow new users to sign up* = off). Las cuentas las crea el administrador (RF-15).
- **Sign In / Providers → Email:** contraseña mínima de **12** caracteres, con minúsculas, mayúsculas y números (Informe EV2, Tabla 17).
- **Multi-Factor:** TOTP habilitado (el rol administrador exige segundo factor, RNF-01).
- **URL Configuration:** *Site URL* `http://localhost:5173` mientras no haya hosting, y en *Redirect URLs* `http://localhost:5173/activar-cuenta`.

Para registrar una cuenta: el administrador entra a *Usuarios → Registrar usuario*. La app muestra **una sola vez** el enlace de activación (vence en 1 hora, `otp_expiry` de Auth); se entrega por un canal seguro. El enlace apunta a `/activar-cuenta?token_hash=…`: abrirlo no gasta nada (una vista previa de chat no lo consume); la invitación se verifica recién cuando la persona pulsa **«Activar mi cuenta»** y luego define su propia contraseña.

### Edge Function `admin-crear-usuario` (HU-04)

Crea el usuario en Auth sin contraseña y su fila en `usuarios` (D19), y arma el enlace con el `hashed_token` de la invitación (adenda Z-5). Usa la clave secreta que Supabase entrega al runtime (`SUPABASE_SECRET_KEYS`): **no hay que configurar ningún secreto** y nunca se copia a ningún archivo. Para publicarla o actualizarla (cambia la nube, requiere el OK del dueño):

```bash
npx supabase functions deploy admin-crear-usuario
```

`verify_jwt = false` está en `supabase/config.toml` a propósito: el gateway no reconoce las claves nuevas, así que la función revisa por su cuenta que quien llama sea administrador con segundo factor (`es_admin()`). Si la app se publica en un hosting, su origen se agrega a `ORIGENES_APP` en `index.ts` y a las *Redirect URLs*.

---

## Despliegue

El frontend se publica en **Vercel**; el backend sigue siendo el proyecto Supabase en la nube.

- **Root Directory:** `app` (Vercel detecta Vite: `npm run build`, salida en `dist/`).
- **Variables de entorno** (en Vercel → *Settings → Environment Variables*, para *Production* y *Preview*). Los valores son los mismos de `app/.env.example`; aquí solo van los nombres:
  - `VITE_SUPABASE_URL`
  - `VITE_SUPABASE_PUBLISHABLE_KEY`

  Nunca se configura la secret key / `service_role`: todo lo que empieza con `VITE_` queda dentro del JavaScript que descarga el navegador.
- **`app/vercel.json`** hace dos cosas:
  1. **Rutas de la SPA:** toda ruta que no sea un archivo real se sirve con `/index.html`, para que recargar `/calificaciones` (o abrir un enlace directo) no dé 404; react-router resuelve la ruta en el navegador.
  2. **Encabezados de seguridad** en todas las respuestas: `Content-Security-Policy` (solo scripts, estilos, fuentes e imágenes del propio sitio, y conexiones solo a nuestro Supabase), `X-Frame-Options: DENY`, `X-Content-Type-Options: nosniff`, `Referrer-Policy: strict-origin-when-cross-origin` y `Permissions-Policy` (sin cámara, micrófono ni ubicación). Si la app empieza a cargar algo de otro dominio, hay que agregarlo a la CSP o el navegador lo bloqueará.
- **Después del primer despliegue** (dueño del proyecto): agregar la URL de producción a *Site URL* / *Redirect URLs* de Supabase Auth (`…/activar-cuenta`) y a `ORIGENES_APP` de la Edge Function `admin-crear-usuario` (ver la sección anterior); si no, el enlace de activación y el registro de usuarios no funcionan desde el sitio publicado.

URL de producción: https://nuam-calificaciones-tributarias.vercel.app

---

## Calidad continua

GitHub Actions (`.github/workflows/ci.yml`) corre en cada push y PR: auditoría de dependencias, lint (con `react/no-danger`), typecheck, pruebas y build, y un job `secretos` que busca claves en **todo el historial** con gitleaks (versión fija y suma verificada). Dependabot (`.github/dependabot.yml`) propone cada lunes actualizaciones de npm (raíz y `app/`) y de las acciones. Un PR con el CI en rojo no se integra.

`npm run db:test` y `npm run test:api` **no corren en el CI** a propósito (D20 G-3): necesitarían credenciales de la nube en GitHub. Se ejecutan en cada cierre de HU y quedan en su auditoría.
