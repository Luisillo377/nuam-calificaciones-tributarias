# Respaldo y restauración de la base (T20, NUAM-16)

| Campo | Valor |
|---|---|
| Tarea | T20 · NUAM-16 · respaldo de la base y despliegue en contenedor |
| Script | `scripts/respaldo.ps1` |
| Fecha | 11-dic-2026 |
| Estado | **Respaldo probado contra la nube el 11-dic.** **Prueba de restauración pendiente:** falta un proyecto Supabase de prueba propio (§4). |

La base del equipo vive solo en la nube (`nuam-calificaciones-tributarias`, ref `cyyrrhjvzhzykuvetfqg`). Este procedimiento la respalda en archivos SQL y la restaura en **otro** proyecto Supabase. **Nunca se restaura sobre la nube del equipo.**

## 1. Qué se respalda

`scripts/respaldo.ps1` deja tres archivos en `respaldos/<fecha-hora>/`:

| Archivo | Comando | Contenido |
|---|---|---|
| `roles.sql` | `supabase db dump --remote --role-only` | Roles propios del proyecto |
| `esquema.sql` | `supabase db dump --remote` | Tablas, funciones, triggers, políticas RLS y permisos de los esquemas del proyecto |
| `datos.sql` | `supabase db dump --remote --data-only --use-copy` | Solo los registros, en bloques `COPY` |

- **La carpeta `respaldos/` está en `.gitignore`.** El script se niega a correr si no lo está. El volcado trae datos de `auth.users`, incluidos los hashes de contraseña de las cuentas ficticias, así que **nunca entra al repositorio** ni se comparte por chat.
- En la CLI 3.x, `--linked` es un alias obsoleto de `--remote` (la CLI avisa que se quitará en la v4). Los dos apuntan al proyecto vinculado con `npm run db:link`.
- **Requisitos:** Docker Desktop en marcha, porque la CLI corre `pg_dump` en un contenedor, y la CLI con sesión iniciada (`npx supabase login`).

## 2. Cómo respaldar

Desde la raíz del repositorio:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/respaldo.ps1
```

**Resultado del 11-dic** (`respaldos/20261211-204801/`):

| Archivo | Tamaño |
|---|---|
| `roles.sql` | 3 sentencias de rol |
| `esquema.sql` | 166,5 KB |
| `datos.sql` | 184,4 MB |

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

`pg_dump` avisa que `calificaciones` tiene una llave foránea circular (la copia de una corredora apunta a su oficial). Por eso los datos se cargan con `session_replication_role = replica` (§3, paso 4), como indica la guía de Supabase para restaurar.

La bitácora pesa casi todo el volcado. Un proyecto gratuito (500 MB) la recibe sin problema.

## 3. Cómo restaurar en un proyecto de prueba

1. **Crear un proyecto Supabase de prueba**, propio y vacío, en una cuenta personal. Nunca la nube del equipo.
2. **Copiar su cadena de conexión.** Está en *Connect → Session pooler* del panel del proyecto de prueba. Se guarda en una variable de la terminal y nunca en un archivo del repositorio:

   ```powershell
   $env:URL_PRUEBA = Read-Host 'Cadena de conexión del proyecto de PRUEBA'
   ```

3. **Verificar que la cadena no es la del equipo.** El comando tiene que imprimir `False`:

   ```powershell
   $env:URL_PRUEBA -match 'cyyrrhjvzhzykuvetfqg'
   ```

4. **Restaurar en una sola transacción**, con `psql` 17. Si no está instalado, se usa la imagen de Docker `postgres:17-alpine`. Desde `respaldos/<fecha-hora>/`:

   ```powershell
   docker run --rm -v "${PWD}:/r" -w /r postgres:17-alpine psql --single-transaction --variable ON_ERROR_STOP=1 --file roles.sql --file esquema.sql --command 'SET session_replication_role = replica' --file datos.sql --dbname "$env:URL_PRUEBA"
   ```

5. **Contar en el proyecto de prueba.** Tiene que dar 10 calificaciones y 300 factores:

   ```powershell
   docker run --rm postgres:17-alpine psql --dbname "$env:URL_PRUEBA" --command "select (select count(*) from public.calificaciones) as calificaciones, (select count(*) from public.factores) as factores;"
   ```

6. **Revisar las políticas RLS y los triggers de la bitácora.** Para eso se corre `supabase/pruebas/pruebas_nube.sql` contra el proyecto de prueba, que se revierte solo. Al terminar, el proyecto de prueba se puede pausar o borrar.

## 4. Prueba real de restauración

**Pendiente.** No hay un proyecto Supabase de prueba propio, y la regla del Tech Lead es avisar antes en vez de restaurar en otro lugar. Falta:

- [ ] Crear el proyecto de prueba (§3, paso 1) y restaurar el respaldo del 11-dic.
- [ ] Anotar aquí los conteos: **10 calificaciones y 300 factores** esperados.
- [ ] Anotar el resultado de `pruebas_nube.sql` en el proyecto de prueba.
