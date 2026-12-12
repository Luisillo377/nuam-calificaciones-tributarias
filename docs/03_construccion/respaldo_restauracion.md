# Respaldo y restauración de la base (T20, NUAM-16)

| Campo | Valor |
|---|---|
| Tarea | T20 · NUAM-16 · respaldo de la base y despliegue en contenedor |
| Scripts | `scripts/respaldo.ps1` · `scripts/restauracion_preparar.py` · `scripts/restauracion_permisos.sql` |
| Fecha | 11-dic-2026 |
| Estado | **Probado de punta a punta el 11-dic.** Se respaldó la nube del equipo y se restauró en el proyecto de prueba `nuam-restauracion` (ref `lcaovtfpclcebxkadzee`). Los datos, las definiciones y los permisos coinciden con producción, y las pruebas funcionales pasan (§4). |

La base del equipo vive solo en la nube (`nuam-calificaciones-tributarias`, ref `cyyrrhjvzhzykuvetfqg`). Este procedimiento la respalda en archivos SQL y la restaura en **otro** proyecto Supabase. **Nunca se restaura sobre la nube del equipo.**

## 1. Qué se respalda

`scripts/respaldo.ps1` deja cinco archivos en `respaldos/<fecha-hora>/`:

| Archivo | Comando | Contenido |
|---|---|---|
| `roles.sql` | `supabase db dump --remote --role-only` | Roles propios del proyecto |
| `esquema.sql` | `supabase db dump --remote` | Tablas, funciones, triggers, políticas RLS y permisos de los esquemas del proyecto |
| `datos.sql` | `supabase db dump --remote --data-only --use-copy` | Solo los registros, en bloques `COPY` |
| `migraciones_esquema.sql` y `migraciones_datos.sql` | `supabase db dump --remote --schema supabase_migrations` (con y sin `--data-only`) | El historial de migraciones aplicadas, que el volcado normal no incluye |

- **La carpeta `respaldos/` está en `.gitignore`.** El script se niega a correr si no lo está. El volcado trae `auth.users` con los hashes de contraseña y los secretos TOTP de las cuentas ficticias, así que **nunca entra al repositorio** ni se comparte por chat. Hay que borrarla cuando ya no se necesite: está en una carpeta de OneDrive.
- En la CLI 3.x, `--linked` es un alias obsoleto de `--remote` (la CLI avisa que se quitará en la v4). Los dos apuntan al proyecto vinculado con `npm run db:link`.
- **Requisitos:** Docker Desktop en marcha, porque la CLI corre `pg_dump` en un contenedor, y la CLI con sesión iniciada (`npx supabase login`).

## 2. Cómo respaldar

Desde la raíz del repositorio:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/respaldo.ps1
```

**Respaldo del 11-dic** (`respaldos/20261211-204801/`, 20:48 hora de Chile): `esquema.sql` 166,5 KB, `datos.sql` 184,4 MB y `roles.sql` con 3 sentencias de rol. El historial de migraciones se respaldó por separado, con los mismos comandos que ahora tiene el script.

Filas en `datos.sql`, contadas entre cada `COPY` y su `\.`:

| Tabla | Filas |
|---|---|
| `public.bitacora` | 228.022 |
| `public.factores` | **300** |
| `public.cargas_masivas` | 54 |
| `public.columnas_sii` | 30 |
| `public.calificaciones` | **10** |
| `public.instrumentos` | 9 |
| `public.usuarios` | 6 |
| `public.corredores` | 2 |
| `public.mercados` | 1 |
| `auth.users` | 6 |
| `storage.objects` | 65 |

## 3. Cómo restaurar en un proyecto de prueba

Todos los comandos van desde la raíz del repositorio. `psql` corre en la imagen de Docker `postgres:17-alpine`, la misma versión mayor de la nube.

1. **Crear un proyecto Supabase de prueba**, propio y vacío, en una cuenta personal. Nunca la nube del equipo.
2. **Guardar su cadena de conexión** (*Connect → Session pooler*) en `app/.env.test.local`, que git ignora, como `RESTAURACION_DB_URL`. **La cadena nunca se imprime**: va de ese archivo a una variable de entorno y de ahí al contenedor.

   ```powershell
   $env:RDB = (Select-String -Path app/.env.test.local -Pattern '^RESTAURACION_DB_URL=(.+)$').Matches[0].Groups[1].Value.Trim('"', "'")
   ```

3. **Verificar el destino antes de escribir.** Primero, que la cadena no sea la del equipo; el comando tiene que imprimir `False`:

   ```powershell
   $env:RDB -match 'cyyrrhjvzhzykuvetfqg'
   ```

   Después, que la base de destino esté vacía; tiene que dar `0` tablas en `public`:

   ```powershell
   docker run --rm -e RDB postgres:17-alpine sh -c 'psql -X "$RDB" -At -c "select current_database(), (select count(*) from pg_tables where schemaname = ''public'')"'
   ```

4. **Preparar los datos.** El script escribe `datos_restaurable.sql` (sin los bloques `COPY` vacíos de las tablas que administra Supabase) y `storage_politicas.sql` (las políticas de `storage.objects`, tomadas de las migraciones). El respaldo original no se modifica.

   ```powershell
   python -I scripts/restauracion_preparar.py respaldos/<fecha-hora>
   ```

5. **Restaurar en una sola transacción.** Si algo falla, no queda nada a medias.

   ```powershell
   docker run --rm -e RDB -v "${PWD}/respaldos/<fecha-hora>:/r" -w /r postgres:17-alpine sh -c 'psql -X "$RDB" --single-transaction -v ON_ERROR_STOP=1 -f roles.sql -f esquema.sql -c "SET session_replication_role = replica" -f datos_restaurable.sql'
   ```

   `session_replication_role = replica` desactiva los triggers y las llaves foráneas durante la carga. Así la bitácora no registra la restauración como cambios nuevos, y la llave circular de `calificaciones` (la copia de una corredora apunta a su oficial) no bloquea el orden de carga.

6. **Restaurar el historial de migraciones, las políticas de storage y los permisos**:

   ```powershell
   docker run --rm -e RDB -v "${PWD}:/w" -w /w postgres:17-alpine sh -c 'psql -X "$RDB" --single-transaction -v ON_ERROR_STOP=1 -f respaldos/<fecha-hora>/migraciones_esquema.sql -f respaldos/<fecha-hora>/migraciones_datos.sql -f respaldos/<fecha-hora>/storage_politicas.sql -f scripts/restauracion_permisos.sql'
   ```

   `scripts/restauracion_permisos.sql` corrige los permisos (§5, diferencia 3). **Sin ese paso, la copia queda más permisiva que producción.**

7. **Verificar.** Comparar los conteos, las definiciones y los permisos con producción, y correr las pruebas (§4).

Cuando la prueba termina, el proyecto de prueba se borra y la carpeta `respaldos/` también.

## 4. Prueba real de restauración (11-dic-2026)

Se restauró el respaldo de las 20:48 en `nuam-restauracion` (ref `lcaovtfpclcebxkadzee`, plan Free). Antes de escribir se confirmó que la cadena de conexión contenía ese ref y no el de producción, y que la base estaba vacía (`postgres`, 0 tablas en `public`, PostgreSQL 17.12). La carga de roles, esquema y datos tardó **2 minutos**. En producción solo se corrieron consultas SELECT.

### Conteos

| Medida | Producción | Restauración | |
|---|---|---|---|
| Calificaciones (oficiales) | 10 (4) | **10 (4)** | ✅ |
| Factores (suma de los factores) | 300 (4,50000000) | **300 (4,50000000)** | ✅ |
| Bitácora hasta el último id del respaldo (1.766.065) | 228.022 | **228.022** | ✅ |
| Usuarios de la app / `auth.users` / `auth.identities` | 6 / 6 / 6 | 6 / 6 / 6 | ✅ |
| Corredores / instrumentos / mercados / columnas SII | 2 / 9 / 1 / 30 | 2 / 9 / 1 / 30 | ✅ |
| Tablas de `public` / con RLS activa / vistas / índices | 11 / 11 / 3 / 30 | 11 / 11 / 3 / 30 | ✅ |
| Funciones de `public` y `privado` | 77 | 77 | ✅ |
| Triggers de la bitácora / de `public` y `privado` | 2 / 17 | 2 / 17 | ✅ |
| Políticas de `public` / de `storage` | 30 / 2 | 30 / 2 | ✅ (con el paso 6) |
| Migraciones registradas (última) | 32 (`20261210160000`) | 32 (`20261210160000`) | ✅ (con el paso 6) |

### Definiciones y permisos

Se calculó un hash md5 de cada grupo de definiciones en las dos bases:

| Grupo | Resultado |
|---|---|
| Funciones de `public` y `privado` (`pg_get_functiondef`) | ✅ idénticas |
| Políticas de `public` y `storage` | ✅ idénticas |
| Triggers (`pg_get_triggerdef`) | ✅ idénticos |
| Vistas e índices de `public` | ✅ idénticos |
| `proconfig` (los `SET search_path` de cada función) | ✅ idéntico |
| Permisos de tablas, vistas, secuencias, esquemas y funciones (`aclexplode`) | ✅ 509 entradas idénticas, con el paso 6 |

### Pruebas funcionales en la restauración

- **Bitácora inalterable:** un UPDATE, un DELETE y un TRUNCATE sobre `bitacora` fallan con `BITACORA_INALTERABLE: la bitácora es de solo inserción (RNF-05)`, y la tabla sigue con 228.022 filas.
- **Cálculo:** `privado.calculo_montos_lote` con el ejemplo de la HDU (montos 8 = 192.770.580, 9 = 64.161.878, 11 = 111.812.860, 25 = 71.298.705, 30 = 15.837.333) da **F8 = 0,52277431**, F9 = 0,17400052 y F11 = 0,30322517, sin error.
- **`supabase/pruebas/pruebas_nube.sql`: 209 de 212 OK, todo revertido.**
  - Corre como bloque único que se revierte solo, igual que en la nube.
  - Pasan, entre otras, P1, HU06-I1, S1, B3c, B3d y B3e.
  - **Las 3 fallas tienen la misma causa** (HU11-Q4, P13-B (10) y G4): `realtime.messages` no tiene la partición de hoy. Esas particiones las crea el servicio Realtime de Supabase mientras hay un cliente conectado, y en el proyecto de prueba nadie abrió la app. Sin la partición, cada uno de esos bloques anota 1 falla en vez de sus pruebas, por eso el total es 212 y no 218. No es una diferencia de la base restaurada.
  - **No se usó `npm run db:test`**: el script está atado a `--remote`, el proyecto vinculado, que es producción. Se corrió el mismo archivo con `psql` contra el proyecto de prueba, para no apuntar la CLI a otro proyecto.

## 5. Diferencias encontradas y su causa

1. **La bitácora tiene 67 filas más en producción (228.089), las cargas 3 más (57) y los objetos de storage 3 más (68).** Son posteriores al respaldo: empiezan a las 20:55, con los `test:api` de la verificación de dependencias. Hasta el último id del respaldo, producción tiene exactamente 228.022 filas de bitácora. **No es una pérdida.**
2. **El primer intento falló con `permission denied for table buckets_vectors`** y se revirtió entero (`--single-transaction`). El dump de datos trae 30 tablas que administra Supabase (`auth`, `storage`, más `carga_preparacion` y `sesiones_actividad` vacías), y el rol `postgres` de un proyecto nuevo no puede escribir `storage.buckets_vectors`. Las 30 venían vacías, así que `restauracion_preparar.py` omite sus `COPY` sin perder datos.
3. **Permisos más amplios en la copia.** Un proyecto Supabase nuevo trae privilegios por defecto que dan a `anon` y `authenticated` TRUNCATE, REFERENCES, TRIGGER y MAINTAIN sobre cada tabla y vista nueva de `public`, incluida la bitácora. `pg_dump` compara los permisos con los de fábrica de Postgres, no con los del proyecto, así que no genera los REVOKE. Producción los quitó con la migración `20261113203003`. **`scripts/restauracion_permisos.sql` los quita en la copia**, y con eso los permisos quedan idénticos a producción.
4. **Faltaban el historial de migraciones y las 2 políticas de storage** (`csv_select` y `csv_insert`). `supabase db dump` no incluye los esquemas `supabase_migrations` ni `storage`. Desde el 11-dic, `respaldo.ps1` respalda el historial por separado, y `restauracion_preparar.py` saca las políticas de storage de `supabase/migrations`.
5. **Lo que no viaja en el respaldo** porque lo administra Supabase y no es parte de los datos:
   - la configuración de Auth (URL del sitio, plantillas de correo, MFA, protección de contraseñas filtradas);
   - las Edge Functions (`admin-crear-usuario`) y sus secretos;
   - los archivos binarios de Storage (el dump trae las filas de `storage.objects`, no el contenido de los CSV);
   - las particiones de Realtime.

   Las Edge Functions se vuelven a desplegar desde `supabase/functions/`, y la configuración de Auth se repite en el panel.
