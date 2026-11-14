# Encargo · HU-03 Registrar los cambios en una bitácora

| Campo | Valor |
|---|---|
| De | Tech Lead |
| Para | Agente programador |
| Fecha | 13-nov-2026 |
| Historia | HU-03 · *Como auditor, quiero ver quién creó, modificó o eliminó cada calificación, con sus valores anteriores y nuevos, para responder ante una fiscalización.* (Informe Diagnóstico §3.2) |
| Épica / Sprint | E1 · Sprint 2 · 5 pts · Must |
| Requisitos | **RF-17** Consultar bitácora (auditor; el administrador también la consulta) · **RNF-05** Bitácora de solo inserción |
| Decisiones | **D16** (diseño de la consulta) y **D15** (revisión de pares agrupada) en `docs/02_decisiones.md`. Léelas antes de empezar. |
| Entrega | Antes del **18-nov** (deja margen para HU-04 y para la revisión de la E1) |

## 0. Reglas que no se negocian

- **Una HU a la vez.** No toques nada de HU-04 ni de HU-05 o posteriores. Las rutas `/usuarios` y la grilla siguen como están.
- **Supabase solo en la nube** (ref `cyyrrhjvzhzykuvetfqg`). No uses `supabase start`. Ensaya cada migración **dentro de una transacción revertida** con `pruebas_nube.sql`, como en HU-02. **No hagas `db push` ni `git push` sin el OK del usuario.**
- La lógica sensible vive en la base. Las políticas usan `(SELECT f())`. No agregues `SECURITY DEFINER`.
- Antes de escribir UI, carga las skills `emil-design-eng` y `apple-design`. Al terminar la pantalla, corre `break-ui`. El prototipo está en Figma: fileKey `GwU05OWEwryzMuWCfNY0Xv`, página «2 Prototipo escritorio». Busca la pantalla de bitácora; si no existe, sigue la guía de estilos (`docs/02_diseno/prototipo/13_guia_de_estilos.png`) y anótalo como desviación.
- Termina con la auditoría escrita en `docs/03_construccion/auditorias/HU-03_bitacora.md`, con el mismo formato que la de HU-02.

## 1. Lo que ya existe (no lo rehagas, verifícalo)

| Tarea del informe | Estado | Dónde |
|---|---|---|
| T1 Tabla de solo inserción | ✅ | `supabase/migrations/20261113202944_modelo.sql` (`bitacora`), RLS `bitacora_select` solo para administrador y auditor en `…_seguridad_rls.sql:100` |
| T2 Triggers de ingreso, modificación y eliminación | ✅ | `…_logica.sql`: `ct_bitacora_insert` (diferido), `tr_calificacion_update`, `tr_bitacora_factor_update`, `tr_bitacora_delete`, `tr_bitacora_inalterable` |
| T3 Pantalla de consulta | ❌ | `app/src/App.tsx`: la ruta `/bitacora` muestra `PendientePage`, protegida con `SoloRoles ['administrador','auditor']` |

## 2. Tareas

### T2b · Endurecimiento de la base (0,5 día)
Crea la migración `supabase/migrations/<timestamp>_bitacora_consulta.sql` con lo siguiente:
1. Un trigger `BEFORE TRUNCATE ... FOR EACH STATEMENT` sobre `bitacora` que reutilice el error `BITACORA_INALTERABLE` (42501).
2. La vista `v_bitacora WITH (security_invoker = true)` según D16. Columnas mínimas: `id, fecha_hora, accion, origen, calificacion_id, usuario_id, usuario_nombre, corredor_id, corredor_nombre, instrumento, mercado, ejercicio, valor_anterior, valor_nuevo`.
   - `instrumento`, `mercado` y `ejercicio` salen de la **propia bitácora**: la foto `valor_nuevo` del INSERT de esa `calificacion_id`; si no existe, la `valor_anterior` del DELETE. **No hagas JOIN con `calificaciones`**: D16 explica por qué.
   - Haz LEFT JOIN con `usuarios` y `corredores`, porque el nombre puede ser nulo.
   - Aplica `GRANT SELECT` solo a `authenticated` y `REVOKE` a `anon`.
3. Si `EXPLAIN` muestra un *seq scan* sobre `bitacora` en la subconsulta del instrumento, agrega un índice parcial `(calificacion_id) WHERE accion IN ('INSERT','DELETE')`.

**Criterio de aceptación:** `TRUNCATE bitacora` falla incluso como dueño de la tabla. El auditor y el administrador ven el instrumento de una calificación de corredora y de una calificación eliminada. El analista ve 0 filas en `v_bitacora`.

### T3a · Capa de datos (0,5 día)
- `app/src/bitacora/consulta.ts`: consulta a `v_bitacora` con **paginación en el servidor** (50 filas, `range()`), orden `fecha_hora DESC, id DESC` y filtros por:
  - rango de fechas (por defecto, los últimos 7 días, en hora de Chile);
  - acción (INSERT, UPDATE o DELETE);
  - corredora;
  - usuario;
  - ID de calificación.
- `app/src/bitacora/diferencias.ts`: función pura que recibe `valor_anterior` y `valor_nuevo` y devuelve la lista de campos con su valor antes y después. Debe cubrir tres formas:
  - la foto completa del INSERT o del DELETE;
  - el UPDATE de cabecera (solo las llaves que cambiaron);
  - el UPDATE de factor (`{columna, monto, factor}`).

  Los factores se muestran en formato chileno con 8 decimales (`0,52277431`) y los montos con separador de miles. **Nunca uses `parseFloat` para mostrar un factor**: formatea el string que viene de la base. Ver RNF-02.
- Regenera los tipos (`database.types.ts`) cuando la vista esté aplicada.

### T3b · Pantalla `/bitacora` (1 día)
- Reemplaza `PendientePage` por `BitacoraPage`. Es de **solo lectura**: no tiene botones de editar ni de eliminar, ni para el administrador.
- La tabla muestra: fecha y hora (24 h, Chile), usuario («Sistema» si es nulo), corredora («Bolsa» si es nula), acción en una etiqueta legible (Creó, Modificó, Eliminó), origen (reusa la Etiqueta de origen del prototipo) e instrumento.
- Al expandir una fila se ve el detalle con el valor anterior y el valor nuevo, campo por campo, desde `diferencias.ts`.
- Estados: cargando, vacío («No hay cambios en este rango») y error, con un mensaje humano sin detalles técnicos.
- Accesible: navegable con teclado, con encabezados `<th scope>` y un detalle expandible con `aria-expanded`.

## 3. Pruebas obligatorias

| ID | Tipo | Qué prueba | Archivo |
|---|---|---|---|
| B1 | BD | **Esc. 1 exacto:** María (analista) modifica el factor 8 de una calificación de su corredora. La bitácora guarda fecha y hora, `usuario_id` de María, `corredor_id`, `UPDATE`, origen, valor anterior (`factor` viejo) y valor nuevo. | `supabase/pruebas/pruebas_nube.sql` |
| B2 | BD | **Esc. 2:** `UPDATE`, `DELETE` y `TRUNCATE` sobre `bitacora` fallan como analista, como auditor y como administrador. | ídem |
| B3 | BD | `v_bitacora`: el auditor y el administrador ven el instrumento de una calificación de corredora y de una eliminada; el analista ve 0 filas. | ídem |
| B4 | API real | Con el token del auditor, `PATCH` y `DELETE` sobre `/rest/v1/bitacora` son rechazados. Con el token de la analista, `GET /rest/v1/v_bitacora` devuelve 0 filas. Sin credenciales, la prueba se omite y no rompe la CI. | `app/src/api/bitacora.apitest.ts` |
| B5 | Unitaria | `diferencias.ts` con las tres formas de JSON, los valores nulos y el formato de 8 decimales con coma. | `app/src/bitacora/diferencias.test.ts` |
| B6 | Unitaria | Construcción de filtros y rango de fechas en hora de Chile, incluido el cambio de horario. | `app/src/bitacora/consulta.test.ts` |
| B7 | Manual | Jorge (auditor) abre `/bitacora` y encuentra el ajuste de HU-02 sobre ADP: acción «Creó», origen Manual, María como autora y, en el detalle, Factor-08 «— → 0,60000000». *(Corregido por D17: el ajuste es un INSERT de una versión nueva, no un UPDATE de la oficial.)* Deja una captura en la auditoría. | evidencia |

Además, deben pasar: `npm run db:test` (todo en verde, incluidas las 71 previas), `npm test`, lint, typecheck, build y los advisors de seguridad sin hallazgos nuevos.

## 4. Definition of Done (informe)

- [ ] Esc. 1 y Esc. 2 con evidencia en la base, la API y la pantalla.
- [ ] Pruebas B1–B7 en verde y sin regresiones.
- [ ] RLS: la matriz no cambia, la vista es `security_invoker` y el analista ve 0 filas.
- [ ] La bitácora sigue siendo inalterable, incluido `TRUNCATE`.
- [ ] Documentación: auditoría HU-03, README si hay un comando nuevo y tipos regenerados.
- [ ] Revisión de pares: **queda abierta según D15** (revisa Matías Soto, hasta el 25-nov).

## 5. Qué me entregas

1. Un resumen de la auditoría: trazabilidad, hallazgos con severidad y pendientes.
2. Los comandos exactos que el usuario debe aprobar (`db push --remote`, `git push`).
3. Cualquier contradicción que encuentres entre el informe, el código o el prototipo. **No la resuelvas en silencio: la decido yo.**
