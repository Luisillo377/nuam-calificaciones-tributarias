# HU-13 · Dry-run y plan posterior al push (NUAM-33)

Adenda 9 de D31, puntos 2 a 4. **Nada de este plan se ejecuta todavía.** El `db push` real necesita la revisión del dry-run por el Tech Lead y el OK explícito del usuario.

## 1. Estado de la nube antes del dry-run (SQL de solo lectura, 7-dic-2026 02:07 UTC)

| Comprobación | Valor |
|---|---|
| Tamaño de la base | 84 MB |
| `default_transaction_read_only` | off |
| Filas muertas | 0 en `factores` (20 MB), `bitacora` (47 MB) y `calificaciones` (2.400 kB) |
| Calificaciones | 10 |
| Sesiones | 0 en `auth.sessions` y 0 en `sesiones_actividad` |
| Última migración | `20261205120000` |
| Datos de prueba | 0 usuarios, corredoras, instrumentos, objetos y tablas de prueba; mercado `ZY` 0 |
| Lo que dejó `test:api` por diseño (D27 A-7) | 14 cargas masivas; 61 entradas de bitácora de las 21:43–21:44 |

## 2. Dry-run

`npx supabase db push --dry-run`, tal como está en la adenda, apunta al stack local con la CLI 3.1.0, y falló sin tocar nada:

```
Target: local stack (127.0.0.1:54322) · default; pass --remote for nuam-calificaciones-tributarias (cyyrrhjvzhzykuvetfqg)
DRY RUN: migrations will *not* be pushed to the database.
{"target":{"kind":"local","host":"127.0.0.1","port":54322},"_tag":"Error","error":{"code":"DbConnectError","message":"failed to connect to postgres: failed to connect to `host=127.0.0.1 user=postgres database=postgres`: dial error (connect ECONNREFUSED 127.0.0.1:54322)","suggestion":"Make sure Docker is running, then run: supabase start\nTo use the linked project instead, pass --remote."}}
```

Con `--remote` (regla de la nube: no se levanta Supabase local), `npx supabase db push --remote --dry-run`, salida completa:

```
Target: project nuam-calificaciones-tributarias (cyyrrhjvzhzykuvetfqg) · production
Initialising login role...
DRY RUN: migrations will *not* be pushed to the database.
Would push these migrations:
 • 20261206120000_calculo_montos_lote.sql
 • 20261206130000_suma_bitacora_por_conjunto.sql
 • 20261206140000_vista_previa_montos.sql
 • 20261206150000_carga_filas_una_lectura.sql
{"upToDate":false,"dryRun":true,"migrations":["20261206120000_calculo_montos_lote.sql","20261206130000_suma_bitacora_por_conjunto.sql","20261206140000_vista_previa_montos.sql","20261206150000_carga_filas_una_lectura.sql"],"seeds":[],"roles":[],"message":"Finished supabase db push.","target":{"kind":"linked","project_ref":"cyyrrhjvzhzykuvetfqg","project_name":"nuam-calificaciones-tributarias","environment":"production"}}
A new version of Supabase CLI is available: v3.5.0 (currently installed v3.1.0)
We recommend updating regularly for new features and bug fixes: https://supabase.com/docs/guides/cli/getting-started#updating-the-supabase-cli
```

Exactamente las cuatro migraciones, en orden, sin seeds ni roles. El push real sería `npx supabase db push --remote`.

## 3. Comprobaciones en la nube después del push (solo lectura salvo `db:test`)

| # | Qué | Cómo | Esperado |
|---|---|---|---|
| V1 | Funciones, permisos, DEFINER y triggers | `supabase/pruebas/verificacion_post_push_hu13.sql` | Todas las líneas en OK |
| V2 | Advisors | `npx supabase db advisors --remote --type all --level info -o json`, comparado con la lista de antes del push | 19 (11 WARN y 8 INFO), los mismos; ninguno nuevo |
| V3 | Tipos | `npm run db:types` y `git diff app/src/lib/database.types.ts` | Sin cambios: las firmas públicas no cambian |
| V4 | Base | `npm run db:test` (ya sin ensamblar) | 196 o más, todo revertido |
| V5 | API | `npm run test:api` | En verde (57 + 2 omitidas) |
| V6 | Locales | `npm test`, lint, tipos y build | En verde |
| V7 | Estado | SQL de solo lectura: tamaño, solo lectura, filas muertas, 10 calificaciones, 0 sesiones, última migración `20261206150000` | — |

`verificacion_post_push_hu13.sql` comprueba:
- las 4 versiones en `schema_migrations`;
- las 18 funciones nuevas o redefinidas: existencia, volatilidad, `search_path` fijo, nada para PUBLIC ni anon, EXECUTE para authenticated solo en las que se llaman;
- que siguen siendo las **mismas 17 funciones `SECURITY DEFINER`** de antes del push. Las dos de trigger que redefine la Z-8, `tg_validar_suma_factores` y `tg_bitacora_insert`, ya eran DEFINER;
- los 4 triggers por sentencia de la Z-8, habilitados y en su tabla; 15 triggers en total en `factores` y `calificaciones` (antes, 11);
- que `grabar_carga_montos` es la de la Z-11.

Lo corrí antes del push para probar el archivo:
- **en OK:** lo que ya existía (T0 y la HU-11) y los 17 DEFINER;
- **en FALLA:** lo que traen las migraciones (4 versiones, 8 funciones, 4 triggers y la Z-11). Es lo esperado sin push.

Si algo falla después del push, se corrige con una **migración nueva**; nunca se edita una aplicada.

## 4. Medición por la API (C-9, umbral de 45 s, mediana de 3)

**Prueba nueva:** `app/src/api/rendimiento_hu13.apitest.ts`, con el patrón de `rendimiento_hu11.apitest.ts`.
- Se omite salvo con `NUAM_RENDIMIENTO_HU13=1`. La corre el usuario con la sesión de María de `app/.env.test.local`; nadie copia credenciales.
- **Una corrida por invocación**, para poder aplicar la regla de tamaño entre corridas.
- **Datos:** 10.000 filas ficticias con el peor caso de P13 (30 montos de 19 caracteres; unos 9,7 MB por envío), instrumentos existentes del mercado AC, ejercicio 2024, llaves propias por fecha y secuencia, y descripción `PRUEBAHU13_RENDIMIENTO`.
- **Cada corrida:**
  1. subir el archivo;
  2. `previsualizar_carga_montos` (se informa el tiempo; la meta de la vista previa es en la base, donde ya da 4,2 s);
  3. `grabar_carga_montos` de las 10.000 nuevas, **45 s o menos**;
  4. limpieza en la misma corrida: María elimina sus filas con `eliminar_calificacion`, a lo más 8 llamadas a la vez, sin SQL directo ni service_role.
- **La recarga queda fuera.** La HU-11 la midió con la recarga (b) incluida. La dejo fuera porque solo sumaría bitácora permanente; si la quieres, se agrega como fase aparte.
- **Regla de tamaño (adenda 8), que aplico yo entre corridas:**
  - antes de cada corrida: base bajo 400 MB y lectura y escritura;
  - después de cada una: `VACUUM` de `factores`, `calificaciones` y `bitacora`, y el tamaño;
  - a lo más 8 corridas;
  - todos los intentos con su hora; un corte no cuenta y se repite;
  - si la base queda en solo lectura, se detiene todo y se avisa.
- **Resultado:** la mediana de los 3 grabados contra 45 s. Si no cumple, se reporta como Z sin bajar el límite.

**Lo que deja cada corrida por diseño (D27 A-7):**
- 1 registro en `cargas_masivas`;
- 1 objeto en Storage de unos 9,7 MB, que cuenta para el límite de Storage y no para el de la base;
- la bitácora de 10.000 INSERT y 10.000 DELETE, que no se borra.

**Estimación del crecimiento permanente de la base:** la HU-11 dejó 60.000 entradas que ocupan 47 MB con índices (~0,77 kB cada una). Una corrida de montos dejaría unas 20.000 entradas, ~15 MB. **Las 3 corridas sumarían ~45–50 MB permanentes**, y la base pasaría de 84 MB a unos 135 MB. Queda bajo 400 MB, pero no se recupera.

**Riesgos que reporto antes de correr:**
- Si la API rechaza el envío de 9,7 MB, se reporta como Z (adenda 1 §2.3).
- La eliminación de 10.000 filas por la API tarda; en la HU-11 entró en la misma corrida.

## 5. Pruebas T1 y T2 de la app

**Estado de hoy:**
- La parte de la app de T1 (NUAM-63) y T2 (NUAM-64) **no está escrita**: no hay lector de montos, ni vista previa con factores, ni «Carga x Monto».
- Lo que existe es la base: T0 y las Z-7 a Z-11, más P13-B en `pruebas_nube.sql`.

**Orden de trabajo después del push:**
1. **Construcción de T1 y T2** según el encargo (C-2, C-3, C-5, C-6 y C-8).
   - Antes: las skills `emil-design-eng` y `apple-design`, `pick-ui-library` antes de agregar componentes, y `mobile-native`.
   - Se generaliza la página de carga de la HU-11 sin cambiar «Carga x Factor».
2. **P13-U (unitarias):**
   - (a) el ejemplo de montos pasa `leerCsv`;
   - (b) cada columna con un valor que rompe su regla da error en su columna;
   - (c) el encabezado del diálogo de montos;
   - (d) un archivo cruzado (factores en montos y al revés) da error de archivo con el mensaje de la carga correcta;
   - (e) ningún monto pasa por `Number` ni `parseFloat`;
   - (f) la vista previa une las dos capas sin repetir pares y muestra los factores de la base;
   - (g) «Carga x Factor» sigue igual.
3. **P13-API:** una carga chica de punta a punta como María: vista previa, subida, grabado, recarga sin duplicados y limpieza con Eliminar. Va en `app/src/api/`, sin imprimir secretos.
4. **break-ui:** la vista previa a 375 y 320 px, con 10.000 filas, nombres largos, filas con error y teclado. Va en `HU-13_break_ui.md`, con capturas.
5. **M1 a M3 (usuario):** antes de empezar aviso y espero el OK.
   - **M1:** factores iguales a RF-05, sin grabar.
   - **M2:** errores en su celda y Grabar deshabilitado.
   - **M3:** grabar, recargar (0 nuevas) y eliminar con Eliminar.
   - Al final, SQL de solo lectura: 10 calificaciones y 0 sesiones.
6. **Previas en verde** (`npm test`, `db:test`, `test:api`, lint, tipos y build), y la auditoría `HU-13_carga_montos.md`.
