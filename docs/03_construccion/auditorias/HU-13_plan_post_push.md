# HU-13 · Dry-run y plan posterior al push (NUAM-33)

Adenda 9 de D31, puntos 2 a 4. **Este plan se escribió antes de ejecutarse.** Cada `db push` real esperó la revisión del dry-run por el Tech Lead y el OK explícito del usuario; los pushes quedaron documentados en las secciones 6 y 7.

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

## 6. Push de la Z-7 a la Z-11 y corrección Z-12 (adendas 10 y 11 de D31)

**Push (13:23 hora local, 7-dic-2026):** `npx supabase db push --remote --yes` aplicó las 4 migraciones, con código 0.
- **Pasaron:** V1 a V4 y V6.
- **V5 (`test:api`) falló:** 20 de 57.
  - El rol `authenticator` carga `safeupdate`, que rechaza todo DELETE o UPDATE sin WHERE (error 21000).
  - La Z-8 tenía dos DELETE sin WHERE, que vacían las colas en el COMMIT.
  - No hubo daño en los datos.

**Z-12, `20261207120000_safeupdate_colas.sql`:**
- Redefine solo `tg_validar_suma_factores` y `tg_bitacora_insert`, con el cuerpo de `pg_get_functiondef` sacado de la nube.
- Las dos líneas cambian a `DELETE FROM … WHERE true;`.
- Sin TRUNCATE y sin editar la Z-8.

**Diff de `pg_get_functiondef`** entre la nube de hoy y la Z-12 aplicada en una transacción revertida. Solo cambian esas dos líneas; el dueño (`postgres`) y los permisos (`{postgres=X/postgres,service_role=X/postgres}`) son iguales antes y después:

```diff
--- antes_tg_validar_suma_factores.sql	2026-12-07 13:51:42.501825500 -0300
+++ despues_tg_validar_suma_factores.sql	2026-12-07 13:52:08.277471000 -0300
@@ -44,7 +44,7 @@
    WHERE s.suma > 1
    ORDER BY s.primera
    LIMIT 1;
-  DELETE FROM pg_temp.suma_factores_cola;
+  DELETE FROM pg_temp.suma_factores_cola WHERE true;
   IF v_id IS NOT NULL THEN
     RAISE EXCEPTION 'SUMA_FACTORES: la suma de los factores 8 al 16 es % y no puede superar 1',
       replace(v_suma::numeric(18,8)::text, '.', ',') USING ERRCODE = '23514';
--- antes_tg_bitacora_insert.sql	2026-12-07 13:51:42.500825800 -0300
+++ despues_tg_bitacora_insert.sql	2026-12-07 13:52:08.275961200 -0300
@@ -14,7 +14,7 @@
       FROM pg_temp.bitacora_insert_cola q
      WHERE NOT EXISTS (SELECT 1 FROM public.bitacora b WHERE b.calificacion_id = q.calificacion_id AND b.accion = 'INSERT')
      ORDER BY q.orden;
-    DELETE FROM pg_temp.bitacora_insert_cola;
+    DELETE FROM pg_temp.bitacora_insert_cola WHERE true;
   END IF;
   IF NOT EXISTS (SELECT 1 FROM public.bitacora b WHERE b.calificacion_id = NEW.id AND b.accion = 'INSERT') THEN
     INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
```

**Pruebas:**

| Prueba | Resultado |
|---|---|
| (a) `LOAD 'safeupdate'` como `postgres` | No permitido: `42501 access to library "safeupdate" is not allowed`. Se sigue con (b) y con `test:api` después del push. |
| (b) SU1 en `pruebas_nube.sql`: barrido de las funciones de `public` y `privado`, con un control malo y uno bueno | Sin la Z-12: **196/197**; SU1 marca exactamente los dos DELETE. Con la Z-12 armada: **197/197**. |
| `equivalencia_z8` (la nube de hoy contra la nube con la Z-12) | 27 escenarios, **0 diferencias**. 23 y 22 llegan al COMMIT con las colas con filas, así que las líneas nuevas se ejecutan. |
| `verificacion_post_push_hu13.sql` con la Z-12 (línea 7 nueva) | Armada: las líneas de la Z-12 en OK. Contra la nube de hoy: en FALLA, como se espera antes del push. |
| Lint, tipos y build | Código 0 |

**Límite del barrido SU1:**
- Se basa en el texto. No ve un DELETE armado en un `EXECUTE` dinámico.
- Da por bueno un DELETE cuyo WHERE está en una subconsulta de la misma sentencia.
- Lo que el barrido no ve lo cubre `test:api` después de cada push (regla 6 de la adenda 11).

**Dry-run, `npx supabase db push --remote --dry-run`:**

```
Target: project nuam-calificaciones-tributarias (cyyrrhjvzhzykuvetfqg) · production
Initialising login role...
DRY RUN: migrations will *not* be pushed to the database.
Would push these migrations:
 • 20261207120000_safeupdate_colas.sql
{"upToDate":false,"dryRun":true,"migrations":["20261207120000_safeupdate_colas.sql"],"seeds":[],"roles":[],"message":"Finished supabase db push.","target":{"kind":"linked","project_ref":"cyyrrhjvzhzykuvetfqg","project_name":"nuam-calificaciones-tributarias","environment":"production"}}
A new version of Supabase CLI is available: v3.5.0 (currently installed v3.1.0)
We recommend updating regularly for new features and bug fixes: https://supabase.com/docs/guides/cli/getting-started#updating-the-supabase-cli
```

Solo la Z-12. El push esperó la aprobación del Tech Lead y el OK del usuario, y se hizo según la sección 7.

## 7. Push de la Z-12 y medición por la API (adenda 12 de D31)

**Push** (14:00:38–14:00:49 hora local): `npx supabase db push --remote --yes` aplicó solo `20261207120000_safeupdate_colas.sql`, con código 0.
- `verificacion_post_push_hu13.sql`: todo en OK, con 5 versiones.
- Advisors: 19, ninguno nuevo y ninguno resuelto.
- **`test:api`: 57 pasan y 2 omitidas.** Los ingresos por la API vuelven a funcionar.

**Medición** (`rendimiento_hu13.apitest.ts`, una corrida por invocación, regla de tamaño). Datos de cada corrida: 10.000 filas con 30 montos de 19 caracteres, un archivo de 6,27 MB y un envío de 9,23 MB (`content_length` de 9.673.460 bytes en el gateway).

| Corrida | Hora local | Base antes | Subir | Vista previa | Grabar | Limpieza | Base después |
|---|---|---|---|---|---|---|---|
| 1 | 14:04–14:10 | 85 MB | 1,7 s | 27,3 s | **61,1 s** (insertadas 10.000) | 10.000 de 10.000 en 250,8 s; quedan 0 | 120 MB después del `VACUUM` |
| 2 | 14:10–14:12 | 120 MB | — | — | **Error 520 de Cloudflare a los ~75 s** | Error 522; no hubo filas que limpiar | `VACUUM` rechazado con 57P03 |

**Corrida 1, tiempos del servidor** (`x_envoy_upstream_service_time` en los logs del gateway):
- grabar: **59,2 s**;
- vista previa: **24,4 s**.

El tiempo se va en el servidor, no en la red. En la base, con `postgres`, la Z-10b había dado 28,1 s y 4,2 s.

**Corrida 2, el servidor se cayó:**
- Postgres se reinició durante el grabado: `pg_postmaster_start_time` es 17:12:20 UTC, y el log dice «database system was not properly shut down; automatic recovery in progress» a las 17:12:21 UTC.
- El grabado se revirtió completo: 0 filas `PRUEBAHU13_RENDIMIENTO` y la carga no quedó registrada.

**La serie se detuvo** sin la corrida 3. El grabado por la API no cumple los 45 s (61,1 s en la única medición completa) y su carga tumbó el servidor del plan Free. Se reporta como Z, sin bajar el límite.

**Estado después** (solo lectura, 17:12:55 UTC):
- base de 120 MB, en lectura y escritura;
- 10 calificaciones y 0 filas de prueba;
- 16 cargas: las 14 de antes, más la 413 (Q6 de `test:api`, por diseño) y la 414 (la corrida 1, por diseño);
- 1 sesión: la de María de la corrida 2. El `afterAll` no alcanzó a cerrarla por el error 522.
