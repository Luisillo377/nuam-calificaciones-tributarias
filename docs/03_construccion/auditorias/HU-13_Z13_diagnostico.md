# HU-13 · Z-13 · Diagnóstico de la carga de 10.000 filas por la API (NUAM-33)

Adenda 13 de D31. Sin cargas grandes por la API. Todo en transacciones revertidas con `supabase/pruebas/rendimiento_z13.sql`, un modo por corrida. Aplica la regla de tamaño: 120 MB antes, 124 MB después del `VACUUM`.

## Resumen
- **La RLS no explica la diferencia.**
  - Vista previa de 10.000 filas: **factor 1,00**.
  - Grabado de 1.000 filas: **factor de 1,19 a 1,20**.
  - Las mediciones de antes (`rendimiento_p13.sql` y Z-10b) ya corrían como `authenticated`, con los claims de una analista y con los triggers del COMMIT. La hipótesis de la adenda (que la Z-10b corrió como `postgres`, sin RLS) no se sostiene.
- **La diferencia está en el camino de la API sobre una instancia Nano.**
  - La misma sentencia que arma PostgREST, ejecutada en SQL, tarda entre 8,4 y 22,1 s; la llamada directa, 3,2 s.
  - Los tiempos se degradan dentro de la misma sesión: el mismo `json_to_record` tarda 0,7 s y luego 7,2 s.
  - El plan Free es **Nano: CPU compartida que funciona por ráfagas y memoria de hasta 0,5 GB**, compartida con PostgREST, Auth, Realtime, Storage y el pooler (documentación de Supabase, «Compute and Disk»).
- **El reinicio fue de la instancia completa, no solo de Postgres.**
  - Postgres, PostgREST, pgbouncer y Auth arrancan juntos entre las 17:12:19 y las 17:12:22 UTC.
  - En los logs accesibles no hay una línea de OOM ni de señal 9. Postgres dice «database system was interrupted; last known up at 17:11:07».
  - Es compatible con una muerte por falta de memoria a nivel de la máquina, pero no está demostrado.

## (a) Vista previa de 10.000 filas: authenticated contra postgres, por pasos

Los datos tienen la forma de la API: los 9 instrumentos AC reales, ejercicio 2024, 300 fechas y 30 montos de 19 caracteres, con un `p_filas` de 10,41 MB.

| Medición | authenticated | postgres | Factor |
|---|---|---|---|
| `previsualizar_carga_montos` (forma de la API) | 3.181 ms | 3.194 ms | **1,00** |
| `previsualizar_carga_montos` (datos de P13, control) | 3.214 ms | 3.142 ms | 1,02 |

**Por pasos, como authenticated** (forma de la API):

| Paso | Tiempo |
|---|---|
| 1 `verificar_filas_carga` | 80 ms |
| 2 lectura de `p_filas` a arreglos | 382 ms |
| 3 `calculo_montos_lote` | **2.492 ms (78 %)** |
| 4 `errores_cabecera_lote` | 292 ms |

**La sentencia de PostgREST** (`json_to_record` del cuerpo, la función y `json_agg`) ejecutada en SQL como authenticated:
- 8.412 ms la primera vez;
- **22.070 ms** la segunda.

Por la API, el log de `auto_explain` midió 20.433 y 20.822 ms para esa misma sentencia.

**Por partes, dos veces seguidas en la misma sesión:**

| Parte | Vez 1 | Vez 2 |
|---|---|---|
| A: el cuerpo json a `p_filas` jsonb | 721 ms | **7.213 ms** |
| B: la función | 3.758 ms | 5.822 ms |
| C: `json_agg` de la respuesta (4,16 MB) | 82 ms | 172 ms |
| D: A + B en una sentencia | 8.168 ms | 13.419 ms |

La memoria del proceso se queda en 31 a 41 MB (`pg_backend_memory_contexts`). La misma operación, sobre los mismos datos, tarda hasta 10 veces más poco después: eso apunta a CPU y memoria de la instancia, no al SQL.

## (b) Grabado de 1.000 filas: factor de la RLS por paso

Cada grabado va en una subtransacción revertida, con dos rondas por rol. Los dos triggers del COMMIT se miden por separado con `SET CONSTRAINTS … IMMEDIATE`.

| Rol | Sentencia | Bitácora del COMMIT | Suma F8–F16 del COMMIT | Total |
|---|---|---|---|---|
| authenticated (1) | 1.527 ms | 350 ms | 187 ms | 2.064 ms |
| postgres (1) | 1.269 ms | 278 ms | 187 ms | 1.734 ms |
| authenticated (2) | 1.418 ms | 157 ms | 190 ms | 1.765 ms |
| postgres (2) | 1.153 ms | 138 ms | 191 ms | 1.482 ms |
| **Factor authenticated / postgres** | **1,20 y 1,23** | 1,26 y 1,14 | 1,00 | **1,19 y 1,19** |

**Proyección lineal a 10.000 filas con la instancia en calma:** de 18 a 21 s como authenticated, de 15 a 17 s como postgres. La RLS cuesta de 3 a 4 s.

Por la API, la corrida 1 tardó 59,2 s en el servidor:
- 29,2 s la sentencia RPC, según `auto_explain`;
- solo el INSERT de la bitácora del COMMIT, 14,4 s.

## (c) Causa del reinicio de las 17:12 UTC

| Hora UTC | Fuente | Evento |
|---|---|---|
| 17:11:07 | postgres | `checkpoint complete … write=269.603 s` (147 MB de WAL de la corrida 1 y su limpieza) |
| 17:11:16 | postgres | `unexpected EOF on standby connection` |
| 17:11:23 | postgres | `auto_explain`: la vista previa de la corrida 2 tardó 20.822 ms |
| 17:11:37 | postgres | `checkpoint starting: time` (último registro antes del corte) |
| 17:11:37 a 17:12:19 | — | Sin registros. El grabado de la corrida 2 (9,67 MB) estaba en curso. |
| 17:12:19–22 | postgrest, pgbouncer, auth y postgres | Todos arrancan de nuevo: `Starting PostgREST`, `listening on 0.0.0.0:6543`, `starting PostgreSQL 17.11` |
| 17:12:20–21 | postgres | `database system was interrupted; last known up at 17:11:07` y `not properly shut down; automatic recovery in progress` |

- No hay `server process … was terminated by signal 9` ni `out of memory` en los logs que se pueden consultar.
- Un backend muerto por OOM deja esa línea y Postgres se reinicia solo. Aquí se detuvo la máquina entera.
- **Conclusión:** reinicio de la instancia Nano durante el segundo envío de ~10 MB seguido. Lo más probable es falta de memoria a nivel de la máquina (0,5 GB para Postgres, PostgREST y los demás servicios). No se puede confirmar sin las métricas de la instancia, que están en el panel de Supabase, en Observability.

## (d) Opciones, con su ahorro estimado (sin elegir)

Los ahorros parten de lo medido. En calma, la base hace la vista previa en ~3,2 s y el grabado en ~18–21 s. Por la API se observaron 24,4 s y 59,2 s. La diferencia (~21 s y ~38 s) viene de manejar un envío de ~10 MB en una instancia Nano.

| # | Opción | Qué cambia | Ahorro estimado | Costo o riesgo |
|---|---|---|---|---|
| 1 | Envío por lotes de 1.000 filas a una tabla de preparación, y grabado final en una llamada | Cada petición lleva ~1 MB. La vista previa y el grabado leen lo ya preparado, sin pasar 10 MB por PostgREST. | La mayor parte del sobrecosto de la API (~21 s y ~38 s). El pico de memoria por petición baja unas 10 veces. Queda el trabajo en la base, ~3 s y ~18–21 s. | Tabla nueva con RLS, más una limpieza de lo preparado que no se grabe. El grabado sigue siendo uno solo y atómico. Requiere medir 1.000 filas por la API (no se hizo). |
| 2 | Vista previa paginada | La base revisa todo, pero devuelve todos los errores y los factores solo de la página visible (p. ej., 100 filas). | Respuesta de 4,4 MB a ~50 kB. Ahorra el `json_agg` y la serialización (0,1–0,2 s en la base, más el tránsito por PostgREST). | Una llamada más al cambiar de página. No ataca el envío de entrada. |
| 3 | Montos en arreglo posicional, no en objeto con claves | `p_filas` pasa de 10,4 MB a ~7 MB. | ~30 % del sobrecosto que depende del tamaño. | Cambia el formato interno del envío, pero no las firmas: `p_filas` sigue siendo `jsonb`. |
| 4 | Políticas de RLS más baratas con la misma semántica (p. ej., `fact_insert` sin el EXISTS sobre `calificaciones`, o una comprobación de pertenencia por sentencia), sin `SECURITY DEFINER` nuevo | Menos trabajo por fila en el grabado | Como máximo, el 19–20 % del grabado en la base: 3–4 s de 18–21 s. 0 en la vista previa. | Hay que demostrar la misma semántica con S0–S7 y H1–H12. |
| 5 | Límite menor de filas por archivo, documentado como restricción del plan Free | Limitar a, p. ej., 2.000 filas (~2 MB por envío) | Proporcional a las filas (~5 veces menos trabajo), lejos del corte de 60 s y del pico de memoria | Reabrir C-9 y el RF de 10.000 filas (lo decide el usuario) |
| 6 | Pasar a Micro (1 GB, 2 núcleos ARM compartidos, ~US$10 al mes) | Doble de memoria, y CPU que no compite igual | No medible sin el cambio. Quita la causa más probable del reinicio. | Costo mensual; reinicio de menos de 2 minutos al cambiar. Lo decide el usuario. |
| 7 | Grabado en segundo plano (cola y `pg_cron`), con aviso por Realtime | La petición solo encola | El cliente ya no espera 60 s; desaparece el riesgo del `statement_timeout`. | No baja la carga de la instancia. Es más complejo y cambia la experiencia de la HU. |

Las opciones 1 a 4 no cambian las firmas públicas actuales; la 1 agrega funciones nuevas. Antes de elegir entre 1, 2, 3 y 5, sirve una medición de 1.000 filas por la API (unos 1 MB, lejos del caso que botó la instancia), si se autoriza.
