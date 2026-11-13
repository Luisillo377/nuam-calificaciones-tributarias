# Auditoría: correcciones del docente (audio del 12-nov-2026) vs. informe diagnóstico

**Fecha de la auditoría:** 12-nov-2026  
**Fuente:** `docs/00_fuentes/audio_docente_2026-11-12_transcripcion.md`. Es una transcripción automática con Whisper y algunos tramos quedaron ilegibles (ver la sección 4).  
**Documentos auditados:**
- `Informe_Diagnostico_nuam_ready.docx` y `Informe_Diagnostico_nuam_ready_v2.pdf` (32 páginas)
- `docs/02_diseno/diagramas/` (diagramas 00 a 07 y `01_casos_de_uso.puml`)
- `docs/02_diseno/Informe_EV2_Diseno_Solucion_nuam.docx` y `EV2_2.2_Arquitectura_e_Infraestructura.docx`
- Comentarios de `docs/02_diseno/sql/`

**Calendario acordado con el equipo:** cada sprint termina en una evaluación del curso.

| Sprint | Fechas | Contenido | Termina en |
|---|---|---|---|
| 1 | 26-oct – 12-nov (~2,5 semanas) | Diagnóstico | EV1 (12-nov) |
| 2 | 13 – 27-nov (2 semanas) | Diseño + épica E1 | EV2 (27-nov) |
| 3 | 30-nov – 16-dic (~2,5 semanas) | Desarrollo de la épica E2 | EV3, software (16-dic) |
| 4 | 17 – 18-dic (2 días) | Cierre: ajustes, plan de pruebas, manual y demostración | EV4, entrega final (18-dic) |

---

## 1. Resumen

| # | Lo que pidió el docente | Estado |
|---|---|---|
| 1 | Actores del **software**, no del negocio | Corregido |
| 2 | RF **separados por actor** | Corregido |
| 3 | RF con **nombres atómicos, claros y concisos**, y la descripción al lado | Corregido |
| 4 | Los RF **son** los casos de uso: el diagrama sale de esa lista (PlantUML) | Corregido |
| 5 | RNF | Estaban bien; no se tocaron |
| 6 | HU **separadas por sprint**, sprints **agrupados por épicas** | Corregido |
| 7 | **3 épicas a lo más** (había 5) | Corregido: quedan 2 |
| 8 | Sprints de **2 a 4 semanas**, no uno de 9 semanas | Corregido en los Sprints 1 a 3. El Sprint 4 dura 2 días y queda justificado (sección 3) |
| 9 | Faltaban **épicas, historias, duración y fechas** en el plan | Corregido |
| 10 | Las fechas tienen que **calzar con las semanas reales** | Corregido: cada sprint termina en su evaluación |
| 11 | Sprint → HU → **tareas** (pizarra) | Corregido |
| 12 | Con React + Supabase **no hay diagrama de clases** | Ya se cumplía en el EV2; se verificó |
| 13 | Empezar a desarrollar cuanto antes (el software se entrega el 16-dic) | El plan pone el desarrollo en el Sprint 2 (base segura) y el Sprint 3 (resto) |

Además de revisar el texto, una verificación automática comprobó **157 reglas de consistencia** entre las tablas del informe, los diagramas y el EV2. Todas se cumplen (sección 2.3).

---

## 2. Detalle por observación

### 2.1 Requerimientos y actores

**[04:39–05:02] Actores del sistema**
- *Qué dijo:* preguntó si la tabla tenía a los actores de la empresa o a los del software, y la respuesta fue los del software. Su ejemplo: un usuario de la Bolsa de Comercio con un rol que deja claro lo que puede hacer.
- *Antes:* la Tabla 2 ponía en el mismo nivel a los usuarios del sistema (analista, auditor) y a organizaciones que no lo usan (Bolsa, corredora, SII, CMF).
- *Ahora:* la Tabla 2 se llama "Actores del sistema y partes interesadas" y tiene dos grupos:
  - **Actores del sistema:** analista tributario del corredor, administrador de la Bolsa y auditor, cada uno con lo que puede hacer.
  - **Partes interesadas:** corredora, SII y CMF.
- *Dónde:* informe, sección 1.1, Tabla 2 (pág. 7).

**[06:30–07:48] RF separados por actor y con nombres atómicos**
- *Qué dijo:* "tienen el mismo problema que todos". Los RF van agrupados por actor, cada uno con un nombre claro, conciso y preciso ("Iniciar sesión", "Cerrar sesión", "Ver notas") y con la descripción al lado.
- *Antes:* había 15 RF mezclados y escritos como frases largas. Algunos juntaban dos acciones ("Ingresar o editar factores"). Otros describían comportamiento interno, como el upsert por llave o el registro en la bitácora.
- *Ahora:* son 19 RF (RF-01 a RF-19) en la Tabla 9, con una fila de grupo por actor:
  - Usuario autenticado: RF-01 y RF-02.
  - Analista: RF-03 a RF-13.
  - Administrador de la Bolsa: RF-14 a RF-16.
  - Auditor: RF-17 a RF-19.

  Cada RF tiene el nombre en negrita, en infinitivo y con una sola acción. Debajo va la descripción con su fuente en el HDU. El comportamiento interno quedó dentro de la descripción del RF que corresponde.
- *Dónde:* informe, sección 2.4, Tabla 9 (págs. 13 a 15).
- *Verificado:* los RF son correlativos, están agrupados por actor y la numeración avanza de un actor al siguiente. Todos los nombres empiezan con un verbo y ninguno junta dos acciones. El más largo tiene 6 palabras.

**[07:52–08:58] Los RF son los casos de uso, con trazabilidad y PlantUML**
- *Qué dijo:* se le entrega la lista de RF por actor a la IA, ella genera el código PlantUML y con eso se dibuja el caso de uso. Si la lista no está separada por actor, el diagrama sale mal.
- *Antes:* el diagrama de casos de uso tenía casos que no eran RF y relaciones «include» y «extend».
- *Ahora:*
  - El diagrama `01_escenarios_casos_de_uso` se generó desde la Tabla 9: hay un caso de uso por RF, con el mismo nombre, su código de RF y su HU.
  - `01_casos_de_uso.puml` es la misma lista escrita en PlantUML.
  - El color de cada caso de uso indica su épica y su sprint (E1 en el Sprint 2, E2 en el Sprint 3).
  - En el EV2 se reescribió el párrafo de la vista de escenarios.
- *Verificado:* los 19 nombres de RF aparecen tal cual en el `.drawio` y en el `.puml`.

**[09:04] RNF**
- Dijo que estaban bien. No se tocaron (RNF-01 a RNF-10).

### 2.2 Metodología: sprints, épicas, historias y fechas

**[09:13–09:49] HU separadas por sprint y sprints separados por épicas**
- *Antes:* el backlog estaba ordenado por prioridad. Los números de HU no seguían el orden de los sprints y una misma épica tenía historias repartidas en tres sprints.
- *Ahora:*
  - Las HU se renumeraron (HU-01 a HU-16) en orden de sprint.
  - El backlog (Tabla 12) está agrupado por "Épica · Sprint (fechas)":
    - E1 Acceso seguro y auditoría → Sprint 2 (13 al 27-nov): HU-01 a HU-04.
    - E2 Gestión e intercambio de calificaciones → Sprint 3 (30-nov al 16-dic): HU-05 a HU-15.
    - HU-16 queda fuera de alcance.
  - Las HU detalladas y el Anexo B indican su épica y su sprint.
- *Verificado:* la épica y el sprint de cada HU coinciden en el backlog, en las HU detalladas, en el Anexo B y en la Tabla 17.

**[10:00–10:15 y 11:23] No 5 épicas, 3 a lo más; los sprints duran de 2 a 4 semanas**
- *Antes:* había cinco épicas, y el texto ("un sprint por cada unidad, en un total de nueve semanas") se podía leer como un solo sprint de nueve semanas.
- *Ahora:* hay **2 épicas**, una por cada sprint de desarrollo, como pide el modelo del docente (las épicas agrupan los sprints).
  - Se unieron las antiguas "Gestión de calificaciones" e "Intercambio masivo", porque las dos se construyen en el único sprint de desarrollo completo (Sprint 3). Si se dejaran separadas, un mismo sprint tendría dos épicas.
  - Los Sprints 1 a 3 duran entre 2 y 2,5 semanas.
  - El Sprint 4 dura 2 días. Ver la sección 3.

**[10:30–10:39 y 11:16–11:21] Faltaban épicas, historias, duración y fechas; las fechas tienen que calzar**
- *Antes:* la Tabla 17 tenía "Semanas y unidad" y una lista de tareas, sin épicas ni fechas.
- *Ahora:* la Tabla 17 tiene las columnas Sprint, Fechas y semanas, Épica y objetivo, Historias y tareas, y Entregable. **Cada sprint termina en su evaluación:** Sprint 1 → EV1, Sprint 2 → EV2, Sprint 3 → EV3 y Sprint 4 → EV4. El texto de la sección 4.2 lo explica y la Tabla 16 lo repite.
- *Verificado:* las fechas de cada sprint, la evaluación con que termina cada uno, las HU de cada sprint y la existencia de tareas para cada HU.

**[Pizarra] Sprint → HU → tareas**
- En la Tabla 17, cada HU tiene sus tareas (T1, T2, T3) y sus puntos.
- En el EV2, la Tabla 3 y la carta Gantt llegan a las 25 tareas (T00 a T24), con responsable, fechas, dependencias y holgura.
- La ruta crítica es: T00 → T01 → T03 → T06 → T07 → T11 → T13 → T16 → T21 → T24.

**Observación de Matías en el chat (cada épica dura de 2 a 4 semanas)**
- Se cumple: E1 dura 2 semanas y E2 unas 2,5 semanas.

### 2.3 Diagramas y coherencia con el EV2

**[01:16–02:36] No hay diagrama de clases con React + Supabase (opción 2 de la guía)**
- El EV2 ya lo justificaba. Se verificó que no hay diagrama de clases en ningún documento.

**Coherencia**
- La Gantt muestra los 4 sprints, cada uno terminado en su evaluación, con los hitos EV1 (12-nov), EV2 (27-nov), EV3 (16-dic) y EV4 (18-dic).
- Los diagramas 02 a 07, los dos Word del EV2 y los comentarios del SQL usan la numeración nueva.
- La prueba de restauración del respaldo pasó al Sprint 3, como T20.

**Verificación automática (`auditar.py`, 157 reglas, 0 fallas)**
Entre otras cosas, comprueba que:
- todos los RF estén en la matriz de trazabilidad y en una épica, y que su necesidad coincida entre la Tabla 9 y la matriz;
- los puntos sumen Must 49, Should 20 y Could 6;
- cada sprint termine con su evaluación;
- no queden restos del plan anterior ("Sprint 0", "19 oct", "tres épicas", "E3", "Intercambio masivo de calificaciones", «include», "RF-01 a RF-15");
- las referencias del EV2 estén dentro de RF-01..19 y HU-01..16.

### 2.4 Auditoría de diagramas vs. informe EV2 y código (13-nov-2026)

Se contrastaron los 8 diagramas con tres fuentes: la *Guía metodológica 4+1* (opción 2, BaaS), el texto del informe EV2 y los scripts SQL. La guía exige que *"todo nombre de tabla, atributo, actor, ruta de archivo o componente dibujado en los diagramas debe tener su contraparte exacta en el código"*.

| # | Hallazgo | Corrección |
|---|---|---|
| 1 | Casos de uso sin «include». La guía pide mostrar la delegación de autenticación con «include». | 17 relaciones «include» hacia *Iniciar sesión*, en el `.drawio` y en el `.puml`. El EV2 lo explica. |
| 2 | Los diagramas 06 y 07 y el EV2 citaban migraciones que no existen (`001_…` a `006_…`), `seed.sql` y pruebas pgTAP. | Se reemplazaron por los archivos reales (`01_modelo.sql`, `02_logica.sql`, `05_seguridad_rls.sql`, `03_datos_prueba.sql` y las pruebas 04, 06 y 08). `07_carga_masiva.sql` queda marcado como Sprint 3. |
| 3 | `validar_carga_factores()` y `grabar_carga_factores()` aparecían en los diagramas 04, 06 y 07, pero no existen en el SQL. | En los diagramas quedan marcadas como funciones que se programan en el Sprint 3 (HU-11). |
| 4 | En la matriz RLS, el administrador no podía borrar catálogos, pero la política del SQL (`FOR ALL`) sí lo permitía. Los privilegios ya lo impedían. | Se separó la política en INSERT y UPDATE, y se agregó una prueba en S5 que confirma el rechazo. |
| 5 | La matriz RLS decía "carpeta propia" para el administrador; el SQL usa la carpeta `bolsa`. La carga del administrador no indicaba `corredor_id IS NULL`. | Matriz alineada con el SQL. |
| 6 | El diagrama 05 citaba la política `id = auth.uid() AND activo`, que no es la del SQL. | Ahora cita la política real. |
| 7 | El diagrama 02 decía que la suma F8–F16 se valida "en la función de grabado". | Ahora dice que se valida en el trigger diferido `ct_validar_suma_factores`, que es lo que hace el código. |
| 8 | Al medir el rendimiento (`08_pruebas_rendimiento.sql`), grabar 10.000 filas tomaba más de 10 minutos porque las políticas evaluaban sus funciones fila por fila. | Las políticas usan `(SELECT f())` y la validación de la suma se ejecuta solo para las columnas 8 a 16, como `SECURITY DEFINER`. Ahora toma unos 28 s. Las pruebas P1–P8 y S0–S7 se repitieron sin cambios en el resultado. |

**El EV2 quedó completo:**
- 2.6 Pruebas y QA: plan por nivel (Tabla 22), resultados medidos (Tabla 23) y herramientas automáticas y manuales (Tabla 24).
- Conclusiones.
- Referencias.

La verificación automática pasó de 157 a **200 reglas, sin fallas**. Las nuevas reglas comprueban:
- que los archivos, tablas y funciones nombrados en los diagramas existan en el SQL;
- las 17 relaciones «include»;
- que no queden marcas de "[Pendiente]" en el EV2;
- que los resultados de seguridad no tengan fallas.

---

## 3. Riesgos y puntos para confirmar con el docente

1. **El Sprint 4 dura 2 días.** No cumple el rango de 2 a 4 semanas. Se mantuvo porque el equipo quiere que cada sprint termine en una evaluación, y entre la EV3 (16-dic) y la EV4 (18-dic) hay solo dos días. En el informe se presenta como un sprint de cierre que no agrega historias. Es el argumento que dio el docente: con fechas reales, se acomoda a eso. Si el docente lo objeta, la alternativa es unir los Sprints 3 y 4.
2. **El Sprint 3 concentra la carga.** Tiene 54 puntos en unas 2,5 semanas; el Sprint 2 tiene 21. El informe lo reconoce: las historias Could solo se hacen si sobra tiempo, y si falta, se posterga una Should y nunca una Must.
3. **Los Sprints 1 y 4 no tienen épica**, porque no construyen funciones (diagnóstico y cierre). En la pizarra, el Sprint 1 tenía HU. Si el docente espera que todo sprint esté dentro de una épica, habría que crear una épica de "Descubrimiento" o de "Entrega".
4. **Iniciar sesión** está una sola vez, en "Usuario autenticado", y los tres actores la heredan. En el ejemplo del docente, el inicio de sesión aparece dentro de cada actor. Si lo quiere repetido, son tres filas más en la Tabla 9 y en el diagrama.
5. **Semanas de calendario.** Del 26-oct al 18-dic hay 8 semanas; la planificación del curso habla de 9. Por eso las Tablas 1 y 14 hablan del plazo con fechas. Hay que confirmar que el curso empezó el 26-oct.
6. **El `.puml` no se renderizó.** Queda para dibujarlo en la página de PlantUML. El `.drawio` ya tiene los mismos casos de uso.

## 4. Límites de esta auditoría

- **Tramos ilegibles del audio.** No se pudieron auditar porque la transcripción no los entendió:
  - [03:47–04:12]: el docente pregunta si van a usar una herramienta (Whisper escribió "Thanksgiving") y quién organizó el trabajo.
  - [10:52]: dice "¿Tenemos tag así?".
  - [10:59]: dice "Esto está bien", sin que se sepa a qué parte se refiere.
- **`EV2_2.2_Arquitectura_e_Infraestructura.docx`:** se verificaron su texto y sus tablas, pero no se revisaron sus páginas en imagen.
- **Pendiente del EV2.** Solo faltan las filas 2 y 3 de la Tabla 12 (retroalimentación de usuarios). Requieren la sesión real con el docente y con un usuario en el rol de auditor, así que no se inventaron.
