# Auditoría · HU-09 Ver el origen de cada calificación

| Campo | Valor |
|---|---|
| Historia | HU-09 · *Como analista tributario, quiero ver el origen de cada calificación en la grilla, para saber si el dato viene de la Bolsa, de un archivo o de un ingreso manual.* |
| Jira | **NUAM-29** (subtarea NUAM-57 T1 columna Origen en la grilla) |
| Épica / Sprint | E2 · Sprint 3 · 2 pts · Should |
| Requisitos | **RF-03** Consultar calificaciones · criterio de la HU-09 · plan de pruebas §4, fila HU-09 · D22 C-8 |
| Encargo / decisiones | `docs/03_construccion/encargos/HU-09_ver_origen.md` · **D26** y su adenda (`d05df8e`, Z-1) · D22 (Z-8 y R4) · Z-7 de D23 |
| Fecha | 30-nov-2026 |
| Estado | **Construida y verificada. Sin cambios en la base** (Z-1 de la adenda de D26: la migración se descartó y no hubo `db push`). `db:test` **164/164**, `test:api` **45/45**, `npm test` **269/269**. Advisors 22, ninguno nuevo. gitleaks sin hallazgos. M1 a M3 hechas el 30-nov. |
| Deuda técnica | **Ninguna.** |

## 1. Alcance

| Tarea | Estado | Dónde |
|---|---|---|
| T1 · Base | ✅ sin cambios | La grilla lee `v_calificaciones_vigentes`, que ya expone `es_ajuste_local` (HU-05). La migración `20261130120000_grilla_origen_ajuste.sql` se escribió, se ensayó (164/164, R4 con el mismo plan) y **se descartó** por decisión del Tech Lead (Z-1): commit `14050cf` la borra, sin reescribir el historial. Nunca se aplicó |
| T1 · `consulta.ts` | ✅ ya estaba | `esAjusteLocal` existe desde la HU-05 (`es_ajuste_local` en `SELECCION` y en `aFila`) |
| T1 · `calificaciones/origen.ts` | ✅ nuevo | `etiquetasOrigen` (O-3), `leyendaOrigen(rol)` (O-4) y la preferencia de la leyenda (`leerLeyendaVisible`, `guardarLeyendaVisible`, con `try/catch`) |
| T1 · `LeyendaOrigen.tsx` | ✅ nuevo | `<dl>` con Sistema, Manual, Ajuste y Archivo; un solo botón «Ocultar/Mostrar» con `aria-expanded` y `aria-controls` |
| T1 · Grilla (`CalificacionesPage.tsx`) | ✅ | Columna Origen con «Manual» + «Ajuste» para los ajustes; la leyenda va entre los filtros y la grilla |
| Estilos (`index.css`) | ✅ | `.origen-ajuste` (contorno, sin relleno: el texto la distingue y el borde la refuerza), `.etiquetas-origen` y la leyenda en una grilla de dos columnas que pasa a una a 375 px |
| Pruebas | ✅ | `pruebas_nube.sql` (HU09-N1), `app/src/api/consulta.apitest.ts` (N2) y `origen.test.tsx` (N3) |
| Documentación | ✅ | Sin tipos que regenerar (la base no cambió). README sin cambios |

## 2. Trazabilidad

| Requisito / criterio | Implementación | Prueba | Resultado |
|---|---|---|---|
| **Criterio HU-09** La columna Origen indica Sistema, Archivo o Manual en cada fila | `etiquetasOrigen` + columna Origen | **HU09-N1** (`ARCHIVO`, `MANUAL` y `SISTEMA` en la vista) · **N2** · **N3** · **M1**, **M2** y **M3** | ✅ |
| D26 O-5 `ARCHIVO` demostrado sin dejar datos | Carga y fila creadas en la transacción revertida | **HU09-N1** · **M3** con datos de prueba | ✅ |
| D26 O-3 Un ajuste se distingue con texto («Manual» + «Ajuste») | `etiquetasOrigen` | **N3** · **N2** (AGG de María, `es_ajuste_local`) · **M1** | ✅ |
| Aislamiento: Andrés no ve ajustes de otra corredora | RLS sin cambios + `v_calificaciones_vigentes` | **N2** · **M2** | ✅ |
| D26 O-4 Leyenda `<dl>` con los cuatro significados; Manual cambia para el auditor | `leyendaOrigen(rol)`, `LeyendaOrigen` | **N3** · break-ui (auditor) | ✅ |
| D26 O-4 La leyenda se oculta y se recuerda, con `try/catch` | `leer/guardarLeyendaVisible` | **N3** (incluye `localStorage` roto) · break-ui (recarga) | ✅ |
| Z-7 de D23 Sin paradas de tabulación por fila | Sin ayudas ni controles en la celda | **N3** (una sola parada en la leyenda; la celda no tiene controles) · break-ui (0 enfocables en la columna) | ✅ |
| WCAG 1.4.1 Nada solo con color | Texto en cada etiqueta | **N3** · M1 | ✅ |
| 375 px sin desplazamiento horizontal | Leyenda en una columna | break-ui · **M3** | ✅ |
| D22 Z-8 y R4 La vista mantiene permisos y rendimiento | La base no cambia | **V1** en `db:test` | ✅ |

## 3. Calidad

| Control | Comando | Resultado |
|---|---|---|
| Ensayo revertido de la migración descartada (30-nov) | migración + `pruebas_nube.sql` | 164/164 · R4: mismo plan (45 nodos), ~46 ms contra ~42 ms. Solo como antecedente: la migración se descartó (Z-1) |
| Base real | `npm run db:test` | ✅ **164/164** (163 previas + HU09-N1, contra `v_calificaciones_vigentes`) |
| Advisors | `db advisors --remote --type all --level info` | ✅ **22**, ninguno nuevo |
| Pruebas de la app | `npm test` | ✅ **269/269** (260 previas + 9 de N3) · 22 archivos |
| Lint · tipos · build | `npm run lint` · `npm run typecheck` · `npm run build` | ✅ sin advertencias |
| Pruebas de API | `npm run test:api` | ✅ **45/45** (44 previas + N2) · sesiones 0 antes y después |
| gitleaks | `gitleaks dir` en cada archivo y captura · `gitleaks detect` | ✅ «no leaks found» (121 commits) |
| break-ui | `/_dev/peores-casos?pantalla=calificaciones` (analista y auditor) en escritorio y 375 px, tema oscuro | ✅ tras corregir B-1 (§4) · sin errores en consola · botón de la leyenda de 44 px |

**Lo que deja `test:api` en la nube:** igual que en la HU-08, **47 registros de bitácora** por ejecución (N2 solo lee). Verificado el 30-nov: la bitácora pasó de 101 a 148 con una ejecución; las 8 calificaciones siguen iguales (`max(id)` 71156).

## 3b. Pruebas manuales M1 a M3 (30-nov)

El usuario inició y cerró las sesiones de María y Andrés; el programador solo navegó y capturó, sin escribir credenciales. Navegador integrado, `http://localhost:5173`, contra la base en la nube. La grilla se desplazó para mostrar la columna Origen junto al instrumento.

| Paso | Resultado | Evidencia |
|---|---|---|
| **M1** María (Corredora X), Acciones · Todos · 2025 | Leyenda visible («Ingresada por tu corredora»). AIG «Sistema»; PRUEBAHU06 «Manual»; ADP, ADPCL y AGG «Manual» + «Ajuste». ADPCL también es un ajuste de Corredora X (432), aunque el encargo no lo nombra | [HU-09_M1_maria_origen_y_ajuste.jpg](evidencias/HU-09_M1_maria_origen_y_ajuste.jpg) |
| **M2** Andrés (Corredora Y), la misma búsqueda | «Filas 1–4 de 4»: ADP, ADPCL, AGG y AIG «Sistema», sin «Ajuste». No ve PRUEBAHU06 ni ningún ajuste de X | [HU-09_M2_andres_oficiales.jpg](evidencias/HU-09_M2_andres_oficiales.jpg) |
| **M3** `/_dev/peores-casos?data=worst&pantalla=calificaciones` en escritorio — **datos de prueba (D26 O-5)** | El auditor ve la leyenda («Ingresada por una corredora») y filas «Archivo», «Manual», «Manual» + «Ajuste» y «Sistema» | [HU-09_M3_1_datos_prueba_archivo_escritorio.jpg](evidencias/HU-09_M3_1_datos_prueba_archivo_escritorio.jpg) |
| **M3** lo mismo a 375 px — **datos de prueba** | La leyenda pasa a una columna, sin desplazamiento horizontal; la columna Origen junto al instrumento fijo | [HU-09_M3_2_datos_prueba_archivo_375.jpg](evidencias/HU-09_M3_2_datos_prueba_archivo_375.jpg) |

**Comprobación en la base (SQL de solo lectura) al cerrar:** `auth.sessions` = 0, `sesiones_actividad` = 0, 8 calificaciones (`max(id)` 71156), 0 cargas y 0 filas `ARCHIVO` (N1 se revirtió). M1 y M2 solo leyeron. gitleaks 8.30.1: «no leaks found» en las 4 capturas y en el repositorio.

## 4. Hallazgos

| # | Severidad | Hallazgo | Resolución |
|---|---|---|---|
| B-1 | Baja (break-ui) | La leyenda tenía un margen inferior además del espacio de la grilla de la página: quedaban 36 px entre la leyenda y la tabla. | Se quitó el margen propio; queda el espacio común de 20 px. |
| B-2 | — (break-ui, herramienta) | Al desplazar la grilla por script, la columna Origen puede quedar bajo la columna fija del instrumento. | No es un defecto: es el comportamiento fijo de D22 C-6; con el desplazamiento correcto se ve completa. |

Lo que break-ui no rompió: razón social de 120 caracteres, instrumento de 20, «Manual» + «Ajuste» sin partirse en dos líneas, la leyenda a 375 px, la preferencia guardada al recargar y la leyenda visible si `localStorage` falla (N3).

## 5. Contradicciones reportadas

| # | Contradicción | Qué hice | Qué se necesita |
|---|---|---|---|
| Z-1 | D26 O-2 pedía agregar `es_ajuste_local` a `v_grilla_calificaciones`, pero la grilla lee `v_calificaciones_vigentes`, que ya lo expone. | Escribí y ensayé la migración y la reporté. | **Decidida** en la adenda de D26 (`d05df8e`): se descarta; borrada en `14050cf`. |
| Z-2 | El texto de «Ajuste» de O-4 dice «tu corredora», que no aplica al auditor (ni al administrador), que no tiene corredora. | Para el auditor y el administrador: «Cambio de una corredora sobre la versión oficial; solo lo ve esa corredora y la oficial no cambia.» | Confirmar el texto. |
| Z-3 | G5 (HU-05) esperaba que María viera AGG como oficial; desde M2 de la HU-08 (D25 E-9) AGG tiene su ajuste, y N2 pide justo eso. | Quité esa línea de G5 (con un comentario que remite a N2). Es una línea de una prueba anterior. | Confirmar. |
| Z-4 | La skill `pick-ui-library` no existe en el entorno. | Componentes nativos (`<dl>`, `<button>`), sin dependencias. | Informativa. |

## 6. Pendientes

| ID | Pendiente | Responsable | Bloquea DoD |
|---|---|---|---|
| P-1 | Decidir Z-2 y Z-3. | Tech Lead | No |
| P-2 | Revisión de pares de la E2 (D15). | Equipo | Al cierre de E2 |
| P-3 | `git push`, al cerrar la HU. | Tech Lead, con el OK del usuario | — |

## 7. Definition of Done

| Criterio | Estado |
|---|---|
| El criterio de la HU-09 queda demostrado en la base (incluido `ARCHIVO`), en la API y en la pantalla | ✅ (HU09-N1, N2, M1 a M3) |
| Los ajustes se distinguen con texto, y la leyenda es accesible y no agrega paradas de tabulación | ✅ (N3, break-ui) |
| La vista mantiene sus permisos y su rendimiento (V1 y R4) | ✅ (la base no cambió; V1 en verde) |
| Documentación: auditoría HU-09 y tipos regenerados | ✅ (sin tipos que regenerar) |
| Revisión de pares de la E2 | Abierta según D15 |
