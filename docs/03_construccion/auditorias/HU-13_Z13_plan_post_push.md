# HU-13 · Z-13 · Revisión formal antes del push y plan post-push (adenda 15 de D31)

- **Rama:** `luis/hu13-pantalla` (sin push).
- **Migración:** `supabase/migrations/20261208120000_carga_montos_por_lotes.sql`. Tiene 406 líneas y su SHA-256 es `26d65f163c62832fa09831114f70be8cc2f41f5cb9bceab3f947418591f96508`.
- **Estado:** **sin `db push`**. Espera la revisión del Tech Lead y el OK del usuario. Pg_cron no se activa.
- **Jira:** NUAM-33.

## 1. Qué hace la migración

| Cambio | Contenido |
|---|---|
| (a) RLS | La tabla `public.carga_preparacion` (llave `carga_id, posicion`; única `carga_id, fila`; montos ≤ 8 kB; textos ≤ 1.000) tiene RLS activa y 4 políticas (`prep_select`, `prep_insert`, `prep_update`, `prep_delete`). Las cuatro son `TO authenticated` y usan `(SELECT es_analista()) AND usuario_id = (SELECT auth.uid()) AND corredor_id = (SELECT mi_corredor())`. La tabla se quita entera a PUBLIC, anon y authenticated; authenticated recibe solo SELECT, INSERT, UPDATE y DELETE. |
| (b) Lote perdido | `grabar_carga_preparada(p_nombre_archivo, p_ruta, p_carga, p_total)` rechaza con `CARGA_INCOMPLETA` (22023) si no están exactamente las filas 1..p_total. |
| (c) Carga que ya no existe | `grabar_carga_preparada` y `pagina_carga_montos` responden `CARGA_NO_ENCONTRADA` (P0002). La pantalla muestra «Vuelve a elegir el archivo». |
| (d) Sin código muerto | La migración hace DROP de `previsualizar_carga_montos(jsonb)`, `grabar_carga_montos(text,text,jsonb)` y `privado.revisar_carga_montos(jsonb)`. |
| (e) Limpieza sin pg_cron | `preparar_lote_montos`, al empezar una carga nueva, borra las otras cargas del analista y las suyas de más de 2 horas. Todo DELETE lleva WHERE. |
| Opción 2 | `revisar_carga_preparada` devuelve solo el resumen. `pagina_carga_montos` devuelve hasta 200 filas y es STABLE. |

Las 7 funciones nuevas son `SECURITY INVOKER` y tienen `search_path = public`. Ninguna da EXECUTE a PUBLIC ni a anon, y todas dan EXECUTE a authenticated. No hay ningún `SECURITY DEFINER` nuevo: siguen las 17 de antes.

## 2. Evidencia antes del push (7-dic-2026)

| Comprobación | Resultado |
|---|---|
| Migración + `pruebas_nube.sql` concatenadas, en la nube y revertidas | **205 de 205** (P13-C (1) a (8) incluidas) |
| Migración + `verificacion_post_push_hu13.sql`, en la nube y revertidas | **42 de 43 OK**. La única FALLA es la lista de migraciones, esperable porque la versión se registra recién con el push. Z-13 (a), (d) y (e) dan todas OK. |
| La base después de esas corridas (solo lectura) | `carga_preparacion` no existe, `previsualizar_carga_montos` sigue y el tamaño es **134 MB** |
| App | 465 pruebas, lint, typecheck y build en verde; gitleaks sin hallazgos |

### `npx supabase db push --dry-run --remote` (solo lectura)

```
Target: project nuam-calificaciones-tributarias (cyyrrhjvzhzykuvetfqg) · production
Initialising login role...
DRY RUN: migrations will *not* be pushed to the database.
Would push these migrations:
 • 20261208120000_carga_montos_por_lotes.sql
{"upToDate":false,"dryRun":true,"migrations":["20261208120000_carga_montos_por_lotes.sql"],"seeds":[],"roles":[],"message":"Finished supabase db push.","target":{"kind":"linked","project_ref":"cyyrrhjvzhzykuvetfqg","project_name":"nuam-calificaciones-tributarias","environment":"production"}}
```

## 3. Riesgo de orden: base y app publicada

La migración borra las dos RPC que usa la «Carga x Monto» de la app publicada desde `main`. **Entre el `db push` y el despliegue de esta rama, la Carga x Monto publicada falla.** El error dice que no se pudo completar la carga, y no se graba nada. «Carga x Factor» y el resto de la app no cambian.

Propuesta (la decisión es del Tech Lead):

- hacer el push justo antes del merge y del despliegue de `luis/hu13-pantalla`, el mismo día;
- hacer la prueba manual con `npm run dev` contra la nube, antes del despliegue.

## 4. Plan post-push (jueves 10-dic, solo con la revisión del Tech Lead y el OK del usuario)

Cada paso se hace en orden. **Si un paso falla, se reporta antes de intentar arreglarlo.**

1. **Push.**
   - Primero, el tamaño de la base: debe estar bajo 400 MB.
   - Luego `npx supabase db push --remote`. Debe aplicar solo `20261208120000_carga_montos_por_lotes.sql`.
2. **Verificación de solo lectura.**
   - Comando: `npx supabase db query --remote --read-only -f supabase/pruebas/verificacion_post_push_hu13.sql`.
   - Esperado: **43 de 43 OK**. Las 6 migraciones deben aparecer y no debe haber ninguna FALLA.
3. **`db:types` sin diferencias.**
   - Comando: `npm run db:types`, y después `git diff --exit-code app/src/lib/database.types.ts`.
   - Hoy el archivo está actualizado a mano.
   - Si la única diferencia es de orden o de formato, se acepta el archivo generado y se informa. Si cambia un tipo, se reporta.
4. **`npm run db:test`.** Esperado: **205 de 205**.
5. **`npm run test:api`.**
   - Esperado: 57 pasan y 3 se omiten, como antes. Las mediciones de rendimiento siguen omitidas sin su variable.
   - Debe correr sin ninguna sesión abierta en el navegador del panel; si hay una, se le pide al usuario que la cierre.
6. **Prueba manual con dos pestañas**, como María, con datos ficticios. Usa `npm run dev` contra la nube o el despliegue, según lo que decida el Tech Lead en §3.
   1. En la pestaña A se elige un CSV de 1.500 filas sin errores. El resumen dice «1.500 filas · 0 con errores» y los factores llegan al desplazar.
   2. En la pestaña B se elige otro archivo. Con eso, `preparar_lote_montos` borra la carga de A.
   3. En A, al bajar hasta una página que aún no se leyó, debe aparecer «…ya no está disponible… Vuelve a elegir el archivo.», y Grabar debe quedar deshabilitado.
   4. En B se graba. El resultado debe decir «N nuevas · M actualizadas».
   5. Las filas de prueba se eliminan con `eliminar_calificacion` (HU-08).
   6. Al final, `carga_preparacion` debe tener 0 filas de María (lectura con `--read-only`).
7. **Medición de 10.000 filas** con `rendimiento_hu13.apitest.ts`. Mide el flujo de la pantalla: lotes, revisión, primera página y grabado. **Como máximo 3 corridas, una por invocación**, con la regla de tamaño.
   - **Antes de cada corrida:** tamaño bajo 400 MB.
   - **Corrida:** `$env:NUAM_RENDIMIENTO_HU13 = '1'`, después `npx vitest run --config vitest.api.config.ts --silent=false src/api/rendimiento_hu13.apitest.ts`, y al final `Remove-Item Env:NUAM_RENDIMIENTO_HU13`.
   - **Después de cada corrida:**
     - `VACUUM` de `factores`, `calificaciones` y `bitacora`;
     - revisar el tamaño;
     - confirmar 0 filas `PRUEBAHU13_RENDIMIENTO` y 0 filas en `carga_preparacion`.
   - **Si la base queda en solo lectura, se detiene todo.**
   - **Umbral:** grabar en 45 s o menos.
   - **Se informa:** la vista previa (preparar y revisar más la primera página) contra la meta de 5 s, la mediana de las corridas y el lote más grande en MB.
   - **Crecimiento permanente estimado:** ~15 MB de bitácora por corrida, ~45 MB con las 3. La base pasaría de 134 MB a unos 180 MB.
8. **Después:**
   - actualizar `docs/04_entrega_final/modelo_datos/inventario_esquema.md`, que pasa de 27 a 28 migraciones y suma 1 tabla;
   - escribir el resultado en esta auditoría.

## 5. Scripts históricos

Estos 9 scripts llaman a funciones que la migración borra, por eso ahora llevan el aviso **HISTÓRICO** en la cabecera. No se actualizan y dejan de correr después del push:

- `equivalencia_z7.sql`, `equivalencia_z8.sql`, `equivalencia_z9.sql` y `equivalencia_z11.sql`;
- `rendimiento_p13.sql`, `rendimiento_z7.sql`, `rendimiento_z9.sql`, `rendimiento_z10.sql` y `rendimiento_z13.sql`.

Las migraciones antiguas no se tocan.

`verificacion_post_push_hu13.sql` se actualizó así:

- la línea de la Z-11 sobre `grabar_carga_montos` pasa a comprobar que las tres funciones borradas ya no existen;
- se suman las 7 funciones nuevas;
- se suman las líneas 8 a 10, con la RLS y las 4 políticas, los DELETE con WHERE y que pg_cron no esté instalado.

## 6. Resultado del push y del plan post-push (7-dic-2026)

**Push y merge**

| Paso | Resultado |
|---|---|
| PR #15 antes del push | 4 checks en verde, SHA-256 `26d65f16…f96508` (el aprobado) |
| Antes del push | dry-run con solo `20261208120000`; base de 134 MB, sin solo lectura |
| `db push --remote` | aplicó solo `20261208120000_carga_montos_por_lotes.sql`, sin errores |
| Verificación de solo lectura, enseguida | **43 de 43 OK** (las 6 migraciones registradas) |
| Merge del PR #15 | 23:03:46 UTC (`dfa6faf`), hecho por Luis después del 43/43 |

**Post-push**

| Paso | Resultado |
|---|---|
| `npm run db:types` | **Una diferencia de tipo.** `carga_preparacion.montos` sale como `NonNullable<Json>` en Row, Insert y Update; a mano estaba como `Json`. Es más estricto y correcto, porque la columna es NOT NULL. Se acepta el generado; typecheck en verde. |
| `npm run db:test` | **205 de 205** OK (revertido) |
| `npm run test:api` | **57 pasan y 3 se omiten** (12 archivos) |

**Prueba manual en producción** (https://nuam-calificaciones-tributarias.vercel.app, como María, Corredora X, datos ficticios `PRUEBAHU13_MANUAL`)

El sitio ya servía la versión nueva: el código de la app llama a `preparar_lote_montos` y ya no usa `previsualizar_carga_montos`.

| Caso | Resultado | Evidencia |
|---|---|---|
| Carga normal, 150 filas | Resumen «150 filas · 0 con errores». La página 2 se lee al desplazar, con F8 = 0,52277431. Grabar dio «Carga grabada · 150 nuevas · 0 actualizadas». | `evidencias/HU-13_Z13_1_carga_normal_vista_previa.jpg`, `HU-13_Z13_2_carga_normal_grabada.jpg` |
| Con errores (NEMO inexistente en las filas 50 y 130) | Resumen «150 filas · 2 con errores». «Ir al primer error» lleva a la fila 50. El error de la fila 130 entra a la lista al leerse su página. Grabar queda deshabilitado. | `HU-13_Z13_3_errores_pagina_1.jpg`, `HU-13_Z13_4_errores_pagina_2.jpg` |
| CARGA_NO_ENCONTRADA con dos pestañas | A revisó 250 filas sin errores. B eligió otro archivo, y eso borró la carga de A. Al bajar en A apareció «La revisión de este archivo ya no está disponible… Vuelve a elegir el archivo.» y Grabar quedó deshabilitado. | `HU-13_Z13_5_carga_no_encontrada.jpg` |

**Después de la prueba:**

- Las 150 filas grabadas se eliminaron con `eliminar_calificacion`: 150 de 150, quedan 0.
- La carga que dejó la pestaña B (20 filas en `carga_preparacion`) se borró sola al empezar la medición, con la limpieza (e).

**Hallazgo aparte, no es de esta HU:** abrir directo `/login` (o cualquier ruta que no sea `/`) en Vercel responde 404. Faltan las reescrituras de la app de una sola página. Queda para que decida el Tech Lead.

**Medición de 10.000 filas** (`rendimiento_hu13.apitest.ts`, flujo de la pantalla)

| Corrida | Tamaño antes | Vista previa (cliente) | Grabar (cliente) | Grabar (servidor) | Revisar (servidor) | Lotes (servidor, prom.) | Resultado | Tamaño después del VACUUM |
|---|---|---|---|---|---|---|---|---|
| 1 | 135 MB | **14,7 s** (preparar y revisar 14,3 s + página 0,4 s) | **42,2 s** | 42,0 s | 4,3 s | 0,7 s | ✓ (≤ 45 s) | 173 MB |
| 2 | 173 MB | **28,9 s** (28,2 s + 0,7 s) | **69,7 s** | 69,5 s | 5,4 s | 1,5 s | ✗ (> 45 s) | 207 MB |
| 3 | — | — | — | — | — | — | **no se corrió**: el Tech Lead decide | — |

En las dos corridas:

- se grabaron 10.000 filas nuevas;
- la limpieza dejó 0 filas `PRUEBAHU13_RENDIMIENTO` y 0 en `carga_preparacion`;
- la base nunca pasó a solo lectura;
- el envío más grande fue de 0,92 MB (un lote), contra ~10 MB antes de la Z-13.

**Lectura de los números**

- **El tiempo se va en la base, no en la red.** Los tiempos del servidor (`x_envoy_upstream_service_time`) son casi iguales a los del cliente al grabar.
- **La segunda corrida, seguida de la primera, fue ~1,65 veces más lenta en todo** (lotes, revisión y grabado). Es la degradación de la instancia Nano que ya describió el diagnóstico Z-13.
- **El grabado pasó de 60 s y aun así terminó.** El `statement_timeout` de 60 s corta la sentencia, pero los triggers diferidos del COMMIT (bitácora y suma F8–F16) quedan fuera de ese límite.
- **La meta de 5 s de la vista previa no se cumple en ninguna corrida:** 14,7 s y 28,9 s. Desde el cliente, cerca de la mitad es la subida de los 10 lotes.
- **Crecimiento permanente:** 72 MB en dos corridas, de 135 a 207 MB. Es más que lo estimado (~15 MB por corrida). La base sigue bajo 400 MB.
