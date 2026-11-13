# Mantenedor de Calificaciones Tributarias · nuam

Proyecto Integrado TIHV43 (INACAP). React + TypeScript (Vite) en `app/` y Supabase en la nube (Postgres, Auth, RLS, Storage).

La fuente de verdad del alcance es `Informe_Diagnostico_nuam_ready_v2.pdf`. El diseño (EV2) está en `docs/02_diseno/`.

## Estructura

| Carpeta | Contenido |
|---|---|
| `app/` | Frontend React + TypeScript |
| `supabase/migrations/` | Esquema, lógica y RLS (portados de `docs/02_diseno/sql/` 01, 02, 03 y 05) |
| `supabase/seed.sql` | Datos ficticios para el proyecto del equipo (no producción) |
| `docs/` | Diagnóstico, diseño EV2, diagramas y pruebas SQL |

## Puesta en marcha

Requisitos: Node 22+.

```bash
npm install
```

Copia `app/.env.example` como `app/.env.local` y pega la **clave publicable** del proyecto (Dashboard → Project Settings → API Keys). Nunca la secret / service_role.

```bash
npm run dev
```

## Base de datos (Supabase en la nube)

Una vez por equipo: iniciar sesión en la CLI y vincular el proyecto.

```bash
npx supabase login
```

```bash
npm run db:link
```

| Script | Qué hace |
|---|---|
| `npm run db:migrations` | Lista las migraciones aplicadas en la nube |
| `npm run db:push` | Aplica las migraciones nuevas (pide confirmación) |
| `npm run db:seed` | Aplica migraciones + `seed.sql` (crear antes los 4 usuarios de prueba en Auth) |
| `npm run db:types` | Genera los tipos TypeScript del esquema |
| `npm run db:test` | Corre 38 pruebas de cálculo, integridad y RLS en la nube; se revierten solas y no dejan datos. Termina con un error `REPORTE N de N pruebas OK`: ese error es intencional y es lo que revierte todo |

`supabase/config.toml` solo describe el entorno local de la CLI. La configuración de Auth del proyecto en la nube (registro deshabilitado, TOTP, política de contraseñas) se ajusta en el dashboard.

## Calidad

```bash
npm run lint && npm run typecheck && npm test && npm run build
```

GitHub Actions corre lo mismo en cada push y PR.
