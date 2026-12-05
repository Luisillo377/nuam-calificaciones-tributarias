# Carga inicial del tablero Jira (D18)

Fuentes:
- Informe EV2: Tabla 3 (cronograma T00–T24), Tabla 11 (épicas), Tabla 12 (backlog MoSCoW) y Tabla 17 (sprints).
- Auditorías de construcción y `git log`.

Columnas: **Por hacer · En progreso · En revisión · Hecho**.
- *En revisión* = cerrada técnicamente, a la espera de la revisión de pares (D15).
- *Hecho* = DoD completa.

> **⚠ Pendiente de confirmar por el usuario.** Antes de la carga hay que confirmar quién hizo cada ítem marcado con «?», y si T01–T05 están terminados. Lo que no se confirme queda en *Por hacer* o *En progreso*, nunca en *Hecho*.
>
> **Confirmado (15-nov):** el responsable real de HU-01, HU-02 y HU-03 es **Matías Soto**, como en el plan.
>
> **Corrección (16-nov):** el usuario aclaró que HU-01 a HU-04 y la T05 las construyó **Luis Muñoz**. Matías Soto es el responsable solo en el plan (Tabla 3). Las tarjetas se asignan a Luis Muñoz y las revisa Matías Soto (adenda 2 de D15). La línea anterior se conserva como historial.

## Sprints

| Sprint | Fechas | Épica | Objetivo (campo *Sprint goal*) | Estado en Jira |
|---|---|---|---|---|
| S1 | 26 oct – 12 nov | — | Diagnóstico, backlog e informe EV1 | Completado |
| S2 | 13 – 27 nov | E1 | Diseño de la solución y E1 (HU-01 a HU-04); EV2 | Activo |
| S3 | 30 nov – 16 dic | E2 | E2 (HU-05 a HU-15), Docker y respaldo; EV3 | Futuro |
| S4 | 17 – 18 dic | — | Ajustes, plan de pruebas, manual y demostración; EV4 | Futuro |

## Tareas del cronograma que no son HU

| ID | Ítem | Sprint | Resp. plan | Fechas plan | Estado propuesto | Evidencia |
|---|---|---|---|---|---|---|
| T00 | Diagnóstico, RF por actor, backlog e informe EV1 | S1 | Equipo | 26 oct–12 nov | Hecho | `docs/01_diagnostico/informe_U1_diagnostico.md`, entrega EV1 |
| — | Repositorio y tablero (Tabla 17, S1) | S1 → S2 | ? | 26 oct–12 nov | Hecho el 14-nov (tarde) | repo `e1904f0` (13-nov); tablero creado el 14-nov |
| — | Revisión del S1 con el docente | S1 | Equipo | 12 nov | Hecho | `docs/00_fuentes/audio_docente_2026-11-12_transcripcion.md` |
| T01 | Revisar los 10 hallazgos del HDU con el PO | S2 | Equipo | 13 nov | ? | — |
| T02 | Arquitectura 4+1 y casos de uso | S2 | Matías Cerda | 16–20 nov | ? (hay diagramas) | `docs/02_diseno/diagramas/01…07` |
| T03 | Modelo de datos y matriz RLS | S2 | Matías Soto | 16–18 nov | ? (hay diagramas y migraciones) | `02_logica_modelo_de_datos.drawio`, `03_logica_matriz_rls.drawio` |
| T04 | Prototipo Figma y su revisión | S2 | Luis Muñoz | 16–24 nov | Hecho (19-nov) | `docs/02_diseno/prototipo/` |
| T05 | Plan de pruebas y matriz OWASP | S2 | Matías Cerda | 23–25 nov | ? | `docs/02_diseno/pruebas/` |
| T10 | Informe de diseño EV2 y defensa | S2 | Equipo | 23–27 nov | En progreso | `Informe_EV2_Diseno_Solucion_nuam.docx` |
| T20 | Docker, respaldo y prueba de restauración | S3 | Matías Cerda | 11–14 dic | Por hacer | — |
| T21 | Ejecutar el plan de pruebas y entregar el software (EV3) | S3 | Equipo | 14–16 dic | Por hacer | — |
| T22 | Borrador del manual y memoria técnica | S3 | Luis Muñoz | 14–16 dic | Por hacer | — |
| T23 | Ajustes según la revisión de la EV3 | S4 | Equipo | 17 dic | Por hacer | — |
| T24 | Entrega final (EV4) | S4 | Equipo | 17–18 dic | Por hacer | — |

## Historias

| HU | Épica | MoSCoW | Pts | Tarea crono. | Sprint | Resp. plan | Fechas plan | Estado propuesto | Evidencia |
|---|---|---|---|---|---|---|---|---|---|
| HU-01 Iniciar sesión y operar según el rol | E1 | Must | 5 | T06 | S2 | Matías Soto | 19–20 nov | En revisión | cerrada técnicamente el 13-nov · `958d3fc` · auditoría HU-01 |
| HU-02 Aislar la información de cada corredor | E1 | Must | 8 | T07 | S2 | Matías Soto | 23–24 nov | En revisión | 13-nov · `3814077` · auditoría HU-02 |
| HU-03 Registrar los cambios en una bitácora | E1 | Must | 5 | T08 | S2 | Matías Soto | 25 nov | En progreso → En revisión tras B7 | `48780c4`, `f941721` · auditoría HU-03 |
| HU-04 Administrar las cuentas de usuario | E1 | Should | 3 | T09 | S2 | Luis Muñoz | 25–26 nov | Por hacer | — |
| HU-05 Consultar calificaciones con filtros | E2 | Must | 5 | T12 | S3 | Luis Muñoz | 30 nov–2 dic (inicio adelantado al 22-nov, D22) | En revisión | cerrada técnicamente el 23-nov · auditoría HU-05 · D22 Z-1 a Z-10 |
| HU-06 Ingresar por montos y calcular factores | E2 | Must | 8 | T11 + T13 | S3 | M. Soto / L. Muñoz | 30 nov–4 dic (inicio el 23-nov, D23) | En revisión (cerrada técnicamente 23-nov) | encargo `HU-06_ingreso_montos.md` |
| HU-07 Ingresar o corregir factores con validación | E2 | Must | 5 | T14 | S3 | Matías Cerda | 2–4 dic (inicio el 25-nov, D24) | En revisión (cerrada técnicamente 26-nov) | encargo `HU-07_ingreso_factores.md` |
| HU-08 Modificar y eliminar una calificación | E2 | Must | 5 | T15 | S3 | Luis Muñoz | 7–8 dic (inicio el 27-nov, D25) | En revisión (cerrada técnicamente 30-nov) | encargo `HU-08_modificar_eliminar.md` |
| HU-09 Ver el origen de cada calificación | E2 | Should | 2 | T12 | S3 | Luis Muñoz | 30 nov–2 dic (inicio el 30-nov, D26) | En revisión (cerrada técnicamente 30-nov) | encargo `HU-09_ver_origen.md` |
| HU-10 Copiar una calificación como base | E2 | Could | 3 | T19 | S3 | Luis Muñoz | 9–11 dic (inicio el 3-dic, D28) | En revisión (cerrada técnicamente 3-dic) | encargo `HU-10_copiar_calificacion.md` |
| HU-11 Carga masiva de factores por CSV | E2 | Must | 8 | T16 | S3 | Matías Cerda | 7–10 dic (inicio el 30-nov, D27) | En revisión (cerrada técnicamente 3-dic) | encargo `HU-11_carga_factores_csv.md` |
| HU-12 Ver el formato del archivo de carga | E2 | Should | 2 | T17 | S3 | Matías Soto | 9–11 dic | En revisión (5-dic, D30 adenda 3) | encargo `HU-12_ver_formato.md` · auditoría `HU-12_ver_formato.md` |
| HU-13 Carga masiva de montos (DJ 1948) | E2 | Should | 8 | T17 | S3 | Matías Soto | 9–11 dic | En progreso (inicio el 5-dic, D31) | encargo `HU-13_carga_montos.md` |
| HU-14 Publicar las calificaciones oficiales de la Bolsa | E2 | Should | 5 | T18 | S3 | Matías Soto | 7–8 dic (inicio el 3-dic, D29) | En revisión (cierre técnico el 5-dic) | encargo `HU-14_publicar_oficiales.md` |
| HU-15 Consultar y exportar como auditor | E2 | Could | 3 | T19 | S3 | Luis Muñoz | 9–11 dic | Por hacer | — |
| HU-16 Enviar la declaración al SII | — | Won't | — | — | Backlog | — | — | Resuelta «Won't do» | Tabla 12 |

Las subtareas T1, T2, T3 de cada HU se toman de la Tabla 17 del informe al momento de la carga.

## Reglas de actualización

- El Tech Lead mueve una tarjeta solo después de revisar el reporte del programador. Cada movimiento lleva un comentario con el commit y la auditoría que lo respaldan.
- Ninguna tarjeta pasa a *Hecho* sin la revisión de pares (D15).
- No se edita la historia: si algo se registró mal, se corrige con un comentario nuevo, no borrando.

## Carga realizada (15-nov-2026)

Sitio `lfelipem25.atlassian.net`, proyecto **NUAM** (clave NUAM). Sprints: S1 = id 3, S2 = id 4, S3 = id 5, S4 = id 6 (campo `customfield_10020`). Transiciones: 21 En progreso · 31 En revisión · 41 Hecho.

| Clave Jira | Ítem | Sprint | Estado |
|---|---|---|---|
| NUAM-5 | E1 Acceso seguro y auditoría | — | En progreso |
| NUAM-6 | E2 Gestión e intercambio de calificaciones | — | Por hacer |
| NUAM-7 | T00 Diagnóstico e informe EV1 | S1 | Hecho |
| NUAM-8 | Revisión del S1 con el docente | S1 | Hecho |
| NUAM-9 | Repositorio y tablero (atrasada) | S1 | Hecho |
| NUAM-10 | T01 Hallazgos del HDU con el PO | S2 | Hecho (confirmado por el usuario) |
| NUAM-11 | T02 Arquitectura 4+1 (los tres) | S2 | Hecho (confirmado) |
| NUAM-12 | T03 Modelo de datos y matriz RLS | S2 | Hecho (confirmado) |
| NUAM-13 | T04 Prototipo Figma y su revisión | S2 | Hecho (19-nov: sin sesión con el docente, confirmado por el usuario) |
| NUAM-14 | T05 Plan de pruebas y matriz OWASP | S2 | Hecho (confirmado) |
| NUAM-15 | T10 Informe EV2 y defensa | S2 | En progreso |
| NUAM-16..18 | T20, T21, T22 | S3 | Por hacer |
| NUAM-19..20 | T23, T24 | S4 | Por hacer |
| NUAM-21 | HU-01 | S2 | En revisión (subtareas NUAM-37..39 Hecho) |
| NUAM-22 | HU-02 | S2 | En revisión (subtareas NUAM-40..42 Hecho) |
| NUAM-23 | HU-03 | S2 | En progreso (NUAM-43, 44 Hecho; NUAM-45 T3 En progreso por B7) |
| NUAM-24 | HU-04 | S2 | Por hacer (NUAM-46, 47) |
| NUAM-25 | HU-05 | S3 | En revisión desde el 23-nov (cerrada técnicamente; subtareas NUAM-48, 49 Hecho; revisión de pares de la E2 según D15) |
| NUAM-26 | HU-06 | S3 | En revisión desde el 23-nov (cerrada técnicamente; subtareas NUAM-50, 51, 52 Hecho; revisión de pares de la E2 según D15) |
| NUAM-27 | HU-07 | S3 | En revisión desde el 26-nov (cerrada técnicamente; subtareas NUAM-53, 54 Hecho; revisión de pares de la E2 según D15) |
| NUAM-28 | HU-08 | S3 | En revisión desde el 30-nov (cerrada técnicamente; subtareas NUAM-55, 56 Hecho; revisión de pares de la E2 según D15) |
| NUAM-29 | HU-09 | S3 | En revisión desde el 30-nov (cerrada técnicamente; subtarea NUAM-57 Hecho; revisión de pares de la E2 según D15) |
| NUAM-30 | HU-10 | S3 | En revisión desde el 3-dic (cerrada técnicamente; subtareas NUAM-58 y NUAM-68 Hecho; revisión de pares de la E2 según D15) |
| NUAM-31 | HU-11 | S3 | En revisión desde el 3-dic (cerrada técnicamente; subtareas NUAM-59, 60, 61 Hecho; revisión de pares de la E2 según D15) |
| NUAM-32..35 | HU-12 a HU-15 | S3 | Por hacer (subtareas NUAM-62..67), salvo NUAM-34 (HU-14), en revisión desde el 5-dic (D29; NUAM-65 y 66), NUAM-32 (HU-12), en revisión desde el 5-dic (D30; NUAM-62 en Hecho), y NUAM-33 (HU-13), en progreso desde el 5-dic (D31; NUAM-63 y 64) |
| NUAM-36 | HU-16 (Won't) | Backlog | Por hacer, etiqueta `Wont` |

`NUAM-4` es una subtarea de ejemplo de la plantilla: la borra el dueño del sitio.

**Estado de los sprints (15-nov-2026):** S1 cerrado el 15-nov con 3/3 en Hecho (para poder iniciarlo, NUAM-7, 8 y 9 pasaron por un momento a En progreso; quedó un comentario en cada una). S2 activo del 13-nov al 27-nov, con 10 actividades. S3 y S4 futuros.

## Movimientos posteriores a la carga

| Fecha | Clave | Movimiento | Respaldo |
|---|---|---|---|
| 15-nov | NUAM-23 HU-03 | En progreso → En revisión; NUAM-45 → Hecho | B7 hecho, `c3b7b73`, auditoría HU-03 |
| 15-nov | NUAM-24 HU-04 | Por hacer → En progreso | T0–T2, `b962464`, `46726a6` |
| 15-nov | NUAM-24 HU-04 | En progreso → En revisión; NUAM-46 y NUAM-47 → Hecho | A7/A8 7/7, M1/M2, `304dc22`, auditoría HU-04 |
| 15-nov | NUAM-14 T05 | Hecho → En progreso (corrección del registro) | El usuario confirmó que no existe el documento con la matriz OWASP |
| 16-nov | NUAM-14, NUAM-21 a NUAM-24 | Responsable: Luis Muñoz; revisor de pares: Matías Soto | Aclaración del usuario; adenda 2 de D15 |
| 19-nov | NUAM-14, NUAM-21 a NUAM-24 | En revisión → Hecho | Revisión de pares de Matías Soto: 3 hallazgos bajos corregidos (E1-R1 a E1-R3, `3ee611f`..`d2b29c0`). Sesión guiada en el equipo del dueño: db:test 121/121, test:api 19/19 y pruebas manuales OK |
| 19-nov | NUAM-5 E1 | En progreso → Hecho | Las 4 HU de la épica están en Hecho |

E1 completa técnicamente (HU-01 a HU-04 en *En revisión*). Ninguna pasa a *Hecho* hasta la revisión de pares agrupada (D15), a más tardar el 25-nov.

**Actualización (19-nov):** la revisión de pares terminó y la **E1 está en *Hecho*** (HU-01 a HU-04 y T05). En el S2 quedan pendientes T04 (validar el prototipo con el docente) y T10 (informe EV2 y defensa).

**Actualización (19-nov, tarde):** la **T04 pasa a *Hecho*** sin sesión con el docente, porque el usuario confirmó que no habrá esa reunión. La retroalimentación del prototipo es la revisión de Matías Soto (Tabla 12 del informe EV2). En el S2 queda solo la T10 (informe EV2 y defensa).

**Actualización (22-nov):** en Jira, HU-01 a HU-04 y T01 a T05 están en *Hecho*; NUAM-15 (informe EV2) está en *En revisión* hasta la defensa del 27-nov. Como el S2 ya no tiene historias pendientes, la **HU-05 (Sprint 3) inicia antes**, el 22-nov (D22 C-1): NUAM-25 pasa a *En progreso* con un comentario. Una HU a la vez: ninguna otra HU de la E2 parte hasta que la HU-05 esté en *Hecho*.

**Actualización (23-nov):** la **HU-05 queda cerrada técnicamente** y pasa a *En revisión*, como HU-01 a HU-04: la revisión de pares se hace al cierre de la E2 (D15). Las subtareas NUAM-48 y NUAM-49 están en *Hecho*. Resultados: db:test 142/142, test:api 28/28, npm test 183/183 y R4 en 45–113 ms. La HU-06 parte solo cuando el Tech Lead emita su encargo.

**Actualización (23-nov, tarde):** la **HU-06** (Sprint 3) parte hoy, porque la HU-05 está cerrada técnicamente (D23). NUAM-26 pasa a *En progreso*. Encargo: `HU-06_ingreso_montos.md`.

**Actualización (23-nov, noche):** el Tech Lead auditó la HU-06 y repitió las pruebas: lint, tipos, `npm test` 207/207 y build. El programador informó `db:test` 148/148 y `test:api` 34/34. M1 a M3 están en verde, y en la nube quedaron verificadas las funciones y la calificación 70876. **NUAM-50 (T1) y NUAM-52 (T3) pasan a *Hecho*.** La **NUAM-51 (T2, formulario)** sigue abierta por dos correcciones antes del cierre (adenda de D23, noche): Z-7, la parada de tabulación de `<Ayuda>` en los montos, y H-5, el ancho de la tabla de factores. También falta la prueba M4, entrando por el botón. Cuando estén listas, la HU-06 pasa a *En revisión* y se pide el OK para el `git push`.

**Actualización (23-nov, cierre):** la **HU-06 queda cerrada técnicamente** y pasa a *En revisión*, como la HU-05. Z-7 y H-5 se corrigieron en `71065a5`, y M4 está en verde: se entra por el botón, se calcula sin grabar y no queda nada en la base (`85176f9`). El Tech Lead repitió lint, tipos, `npm test` 214/214 y el build, y verificó en la nube 7 calificaciones, 31 registros de bitácora y 0 sesiones. El programador informó `test:api` 34/34. NUAM-50, 51 y 52 pasan a *Hecho*. La HU-07 parte solo cuando el Tech Lead emita su encargo.

**Actualización (25-nov):** la **HU-07** (Sprint 3) parte hoy, porque la HU-06 está cerrada técnicamente y subida (D24). NUAM-27 pasa a *En progreso*. Encargo: `HU-07_ingreso_factores.md`. Las pruebas manuales van después de la defensa del 27-nov.

**Actualización (26-nov):** en la HU-07, la migración `20261125120000` quedó aplicada con el OK del usuario y `db:test` da 155/155. **NUAM-53 (T1) pasa a *Hecho*.** T2 (NUAM-54) está construida y revisada por el Tech Lead (`npm test` 236/236; `test:api` 39/39 informado). Solo faltan M1 a M3, con la sesión del usuario después de la defensa del 27-nov.

**Actualización (26-nov, cierre):** la **HU-07 queda cerrada técnicamente** y pasa a *En revisión*. A pedido del usuario, M1 a M3 se hicieron antes de la defensa (`9ffc769`, 5 capturas). El Tech Lead verificó en la nube: PRUEBAHU07 (id 70951) con secuencia 100000951, origen MANUAL, 30 factores con `monto` null y F8, F9 y F11 iguales al HDU; 8 calificaciones y 0 sesiones. NUAM-54 pasa a *Hecho*. La HU-08 parte solo cuando el Tech Lead emita su encargo.

**Actualización (27-nov):** la **HU-08** (Sprint 3) parte hoy, porque la HU-07 está cerrada técnicamente y subida (D25). NUAM-28 pasa a *En progreso*. Encargo: `HU-08_modificar_eliminar.md`.

**Actualización (30-nov):** la **HU-08 queda cerrada técnicamente** y pasa a *En revisión*. La migración `20261127120000` quedó aplicada después de dos revisiones del Tech Lead (H-1 y H-2 corregidos). M1 a M3 están en verde, con 7 capturas (`fd3e1f4`). El Tech Lead repitió `npm test` 260/260 y verificó en la nube: PRUEBAHU06 modificada, el ajuste de AGG creado sin cambiar la oficial, PRUEBAHU07 eliminada y 0 sesiones. El programador informó `db:test` 163/163 y `test:api` 44/44. NUAM-55 y 56 pasan a *Hecho*. La HU-09 parte solo cuando el Tech Lead emita su encargo.

**Actualización (30-nov, tarde):** la **HU-09** parte hoy, porque la HU-08 está cerrada técnicamente y subida (D26). NUAM-29 pasa a *En progreso*. Encargo: `HU-09_ver_origen.md`.

**Actualización (30-nov, noche):** la **HU-09 queda cerrada técnicamente** y pasa a *En revisión*, sin cambios en la base: la migración se descartó por Z-1 (adenda de D26). M1 a M3 están en verde, con 4 capturas; M3 usa datos de prueba. El Tech Lead repitió `npm test` 269/269 y verificó en la nube 8 calificaciones, 0 filas ARCHIVO y 0 sesiones. NUAM-57 pasa a *Hecho*. La HU-10 parte solo cuando el Tech Lead emita su encargo.

**Actualización (30-nov, noche):** el usuario pidió la HU-10 y la HU-11. El Tech Lead fija el orden (D27): primero la **HU-11** (Must), que parte hoy, y después la **HU-10** (Could; regla de Copiar pendiente del cliente). NUAM-31 pasa a *En progreso*. Encargo: `HU-11_carga_factores_csv.md`.

**Actualización (3-dic):** la **HU-11 queda cerrada técnicamente** y pasa a *En revisión* (D27, adendas 1 a 5 y cierre).
- La migración `20261201120000` quedó aplicada con el OK del usuario.
- La medición por la API dio 34,0 s al grabar 10.000 filas, sin corte.
- M1 a M3 están en verde. La carga 47 dejó AIG 800001 y ADP 800002 como datos de demostración.
- Las 6 pruebas anteriores que buscaban solo por instrumento ahora usan la llave completa (Z-13).
- Resultados: `test:api` 48/50 (2 omitidas por la medición), `npm test` 289/289 (repetido por el Tech Lead) y `db:test` 168/168.
- En la nube: 0 sesiones y 10 calificaciones.
- NUAM-59, 60 y 61 pasan a *Hecho*.

La HU-10 parte solo cuando el Tech Lead emita su encargo.

**Actualización (3-dic, noche):** el push de la HU-11 quedó hecho con el OK del usuario (`c63efd2..4f14ad8`). La **HU-10** parte hoy con D28.
- La regla de Copiar la propuso el equipo y queda como supuesto S-10 para el cliente: Copiar abre el ingreso con los datos y la secuencia vacía, y graba una calificación nueva de origen Manual, nunca un ajuste.
- Al diseñarla, el Tech Lead encontró que el ingreso manual acepta la llave de una oficial. Se corrige en esta HU con la subtarea nueva **NUAM-68** (D28 C-6).
- NUAM-30 pasa a *En progreso*. Encargo: `HU-10_copiar_calificacion.md`.

**Actualización (3-dic, cierre):** la **HU-10 queda cerrada técnicamente** y pasa a *En revisión* (D28, adendas 1 a 4 y cierre).
- La migración `20261203120000`, que impide que el ingreso manual use la llave de una oficial, quedó aplicada con el OK del usuario.
- Resultados: `db:test` 173/173, `test:api` 52 en verde y 2 omitidas, y `npm test` 303/303 (repetido por el Tech Lead).
- M1 a M3 están en verde, con 10 capturas. Las 3 filas de prueba se eliminaron, y la nube quedó con 10 calificaciones y 0 sesiones.
- NUAM-58 y NUAM-68 pasan a *Hecho*.
- Siguen pendientes: el supuesto S-10 para el cliente y la revisión de pares de la E2 (D15).

**Actualización (3-dic, noche):** el push de la HU-10 quedó hecho (`4f14ad8..1f8ec68`). El usuario no puede hacer todavía la revisión de pares de la E2 y pidió seguir programando, así que el Tech Lead elige la **HU-14** (D29):
- es la primera del plan entre las que quedan;
- resuelve Z-2 de D28.

NUAM-34 pasa a *En progreso*. Encargo: `HU-14_publicar_oficiales.md`. El programador debe reportar primero la revisión del §2, antes de escribir la migración.

**Actualización (4-dic):** la migración `20261203180000_publicar_oficiales.sql` de la HU-14 quedó aplicada en la nube, con el OK del usuario (adendas 3 y 4 de D29).
- `db:test` dio 182 de 182; los advisors siguen en 19; la nube tiene 10 calificaciones, 0 sesiones y las 4 oficiales sin cambios.
- La pantalla T1b, P14-U y P14-C están en el commit local `8e751a0`.
- Falta: W-3 (el botón «Publicar»), el informe de break-ui, M1 a M3 con el usuario y la auditoría.

NUAM-34 sigue *En progreso*.

**Actualización (5-dic):** se cierra técnicamente la HU-14.
- M1 a M3 quedaron en verde, con 17 capturas.
- La nube quedó con 10 calificaciones, 0 sesiones y las 4 oficiales sin cambios.
- NUAM-34 pasa a *En revisión* y queda pendiente el `git push`, con el OK del usuario.

**Actualización (5-dic, tarde):** la HU-14 ya está en main (`1f8ec68..e701576`), con el OK del usuario.
- El Tech Lead elige la **HU-12** (D30): fija el contrato del archivo en un solo lugar, y la HU-13 lo va a extender.
- NUAM-32 y NUAM-62 pasan a *En progreso*. El encargo está en `HU-12_ver_formato.md`, y el programador reporta primero la revisión del §2.

**Actualización (5-dic, noche):** la revisión de pares de la E2 se hace en una sola tanda al final, antes del 16-dic (adenda 3 de D15). El revisor queda por definir. NUAM-65 pasó a *Hecho*. NUAM-66 sigue en *Por hacer*, porque se denegó el permiso para moverla.

**Actualización (5-dic, cierre de la HU-12):** E-1 quedó corregido y M1 en verde, sin grabar nada. La nube sigue con 10 calificaciones y 0 sesiones (adenda 3 de D30).
- NUAM-62 pasa a *Hecho* y NUAM-32 a *En revisión*; la revisión de pares queda para la tanda final de la E2.
- Falta el `git push`, con el OK del usuario.

**Actualización (5-dic, noche):** la HU-12 ya está en main (`e701576..649bb44`), con el OK del usuario («Sí, autorizo») y gitleaks sin hallazgos en los 9 commits. NUAM-32 sigue *En revisión* hasta la revisión de pares de la E2.

**Actualización (5-dic, noche, HU-13):** el Tech Lead elige la **HU-13** (D31): carga de montos con «Carga x Monto», factores calculados por la base en la vista previa y la grabación de la HU-11 reutilizada.
- NUAM-33, NUAM-63 y NUAM-64 pasan a *En progreso*.
- El encargo está en `HU-13_carga_montos.md`. El programador reporta primero la revisión del §2, antes de escribir la migración.
