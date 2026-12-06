# HU-13 (NUAM-33) · Riesgo residual de las colas de la Z-8

Migración analizada: `supabase/migrations/20261206130000_suma_bitacora_por_conjunto.sql` (no aplicada).
Evidencia de roles y permisos: [evidencias/HU-13_Z8_roles_login.sql](evidencias/HU-13_Z8_roles_login.sql) (solo lectura, 2026-12-06).

## Qué son las colas

La Z-8 usa tres tablas temporales, creadas por triggers por sentencia `SECURITY INVOKER`:

| Tabla temporal | La llena | La lee y la vacía | Para qué |
|---|---|---|---|
| `pg_temp.suma_factores_cola` | `tr_factores_suma_cola_insert/update` | `tg_validar_suma_factores` (DEFINER) | validar la suma F8–F16 una vez por calificación |
| `pg_temp.suma_factores_en_curso` | `tr_factores_suma_inicio` | `tg_validar_suma_factores` | saber si un disparo de fila ocurre dentro de una sentencia (caso `SET CONSTRAINTS … IMMEDIATE`) |
| `pg_temp.bitacora_insert_cola` | `tr_calificaciones_bitacora_cola` | `tg_bitacora_insert` (DEFINER) | escribir la entrada INSERT de la bitácora por conjunto |

Las tres son `ON COMMIT DROP`, viven en el esquema temporal de la sesión y desaparecen al terminar la transacción.

## Quién podría alterarlas

Una tabla temporal solo es visible para la sesión que la creó. El `GRANT … TO PUBLIC` sobre ellas no la abre a otras sesiones: solo hace falta porque el trigger INVOKER la crea con el rol de la sesión y la función DEFINER (dueño `postgres`) la lee.

Para meter o borrar filas en una cola hay que ejecutar SQL libre en la misma transacción que el `INSERT`/`UPDATE` sobre `factores` o `calificaciones`. La aplicación no lo permite:

- PostgREST ejecuta cada llamada como una transacción con una sola sentencia o una sola RPC; el usuario no puede intercalar SQL.
- Las RPC de la app no reciben SQL ni nombres de tabla.

Por lo tanto, solo puede alterarlas quien tenga una conexión SQL directa con un rol capaz de escribir en `factores`/`calificaciones`. Según la evidencia, son:

| Rol con LOGIN | Cómo llega | Qué puede hacer ya hoy, sin las colas |
|---|---|---|
| `postgres` | dueño de las tablas y de las funciones | deshabilitar triggers, reemplazar funciones, escribir la bitácora directamente |
| `supabase_admin` | superusuario de la plataforma | todo |
| `authenticator`, `cli_login_postgres`, `supabase_storage_admin` | `SET ROLE authenticated` o `service_role` (credenciales de plataforma) | con `service_role`: INSERT/UPDATE/DELETE directo en `factores` y `bitacora`, saltando RLS |
| `supabase_etl_admin`, `supabase_read_only_user` | solo lectura | no pueden escribir en `factores` ni en las colas por esa vía |
| `pgbouncer`, `supabase_auth_admin`, `supabase_replication_admin` | sin permisos sobre las tablas | nada |

## Riesgo residual

1. **Saltarse la validación de suma.** Quien borre filas de `suma_factores_cola` en su propia transacción podría dejar una suma > 1 sin error. Para hacerlo necesita SQL libre con un rol de plataforma o el dueño, y esos roles ya pueden hacer lo mismo hoy con `ALTER TABLE … DISABLE TRIGGER` o con `service_role` escribiendo directo. **No aparece una capacidad nueva.** Además, el disparo de fila que no encuentra la cola valida su calificación de forma individual, como hoy, así que borrar o renombrar la tabla completa no salta la validación.
2. **Falsear la bitácora INSERT.** Quien cambie `corredor_id` u `origen` en `bitacora_insert_cola` antes del COMMIT escribiría una entrada con esos datos. Requiere el mismo acceso de plataforma, que hoy ya puede insertar en `bitacora` directamente (`service_role`/`postgres` tienen INSERT). El usuario (`auth.uid()`) y la foto (`fn_foto_calificacion`) los calcula la función DEFINER, no la cola. Cada disparo de fila comprueba que exista su propia entrada INSERT y la escribe si falta, así que vaciar la cola no deja calificaciones sin entrada.
3. **Suplantar una tabla temporal antes del trigger.** Una sesión podría crear antes su propia `pg_temp.suma_factores_cola` con otra forma. El trigger INVOKER solo la crea si `to_regclass('pg_temp.…')` es NULL, y la función DEFINER la nombra siempre como `pg_temp.<nombre>`, así que nunca lee una tabla de otro esquema. Si la forma no calza, la sentencia falla y se revierte: el efecto queda limitado a la propia transacción de quien la crea, y para hacerlo vuelve a necesitar SQL libre.
4. **Borde de modo mixto.** Si se ejecuta `SET CONSTRAINTS ct_validar_suma_factores IMMEDIATE` dentro de una sentencia sobre `factores` que aún corre (solo posible desde una función o trigger de usuario), el resultado sigue siendo seguro: toda calificación se valida y el error es el mismo. Lo único que puede cambiar es cuál calificación inválida se informa primero cuando hay varias. La app no tiene ese camino; está cubierto por E4c en `equivalencia_z8.sql`.
5. **Funciones nuevas expuestas.** Las tres funciones nuevas de trigger tienen `REVOKE EXECUTE` a PUBLIC, anon y authenticated. No se agrega ningún `SECURITY DEFINER` nuevo; solo cambia el cuerpo de las dos DEFINER que ya existían.

## Conclusión

Las colas no amplían lo que un rol puede hacer. Todo camino para alterarlas exige SQL directo con un rol de plataforma o con el dueño, y esos roles ya hoy pueden deshabilitar triggers o escribir la bitácora. Para los usuarios de la app (`anon`/`authenticated` vía PostgREST), el riesgo residual es nulo.

Control que ya existe y que conviene mantener: no distribuir credenciales de `service_role` ni de `postgres` fuera de la plataforma.
