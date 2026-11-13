# Contexto del Proyecto Integrado (TIHV43): Mantenedor de Calificaciones Tributarias nuam

Actualizado el 13-nov-2026 para que coincida con el **Informe Diagnóstico entregado** (`Informe_Diagnostico_nuam_ready_v2.pdf`).

> **Fuente de verdad:** el PDF del informe diagnóstico. Si este archivo, `docs/02_decisiones.md` o cualquier borrador dice algo distinto, manda el PDF. Las tablas citadas abajo (Tabla 9, Tabla 12, etc.) son las del PDF.

## 0. Orden de autoridad de las fuentes

1. **Informe Diagnóstico** (`Informe_Diagnostico_nuam_ready_v2.pdf` y su `.docx`): requisitos, actores, épicas, HU, sprints, stack y decisiones.
2. **Entregables del diseño (EV2)** en `docs/02_diseno/`: SQL, diagramas 4+1, prototipo e informe EV2. Implementan el informe y no pueden contradecirlo.
3. **Feedback del docente:** `docs/00_fuentes/audio_docente_2026-11-12_transcripcion.md` y `docs/01_diagnostico/auditoria_feedback_docente_2026-11-12.md`.
4. **Material del cliente:** `HDU_Inacap.xlsx` (Eduardo Leiva) y la transcripción del video en `docs/00_fuentes/`.
5. **Planificación Académica TIHV43:** solo define entregables, fechas y rúbricas.
6. **Guía y Ejemplo Modelo:** es un ejemplo del docente, no una especificación.

Si dos fuentes no coinciden, la diferencia se registra como pregunta para el cliente (Anexo A del informe) y no se resuelve en silencio.

## 1. El curso y el equipo

- Asignatura: Proyecto Integrado TIHV43, INACAP Sede Santiago Sur. Docente: Helton Smith Bustos Sáez, que además actúa como **Product Owner** en representación de nuam.
- Equipo de tres integrantes: Luis Muñoz, Matías Cerda y Matías Soto. El Scrum Master rota entre ellos.
- Plazo: del 26 de octubre al 18 de diciembre de 2026. Herramientas gratuitas: GitHub, Docker, Figma y un tablero Kanban. No hay acceso a datos reales.
- Las entregas se suben por AAI hasta las 23:00 del día fijado.

| Evaluación | Fecha | Contenido |
| --- | --- | --- |
| EV1 | 12-nov | Informe diagnóstico y defensa |
| EV2 | 27-nov | Informe de diseño y defensa, con la base de datos, el inicio de sesión, las políticas RLS y la bitácora probadas |
| EV3 | 16-dic | Software terminado y probado |
| EV4 | 18-dic | Entrega final: plan de pruebas, manual de usuario, demostración y defensa |

## 2. El problema (caso nuam)

nuam Exchange integra las bolsas de Santiago, Lima y Colombia. Los corredores informan al SII la **DJ 1949** (dividendos de acciones) y la **DJ 1922** (fondos mutuos y de inversión), a partir de los montos de la **DJ 1948**. Cada calificación tiene hasta 30 factores (columnas 8 a 37).

Hoy cada corredora calcula los factores con sus propias herramientas, con redondeos distintos, y un ajuste local puede sobrescribir el dato oficial de la Bolsa.

**Causa raíz (cinco porqués):** falta un mantenedor centralizado que aplique reglas de cálculo únicas, separe la información por origen y por corredor, y registre cada cambio en una bitácora.

**Necesidades TI (Tabla 5):** NEC-01 cálculo único a 8 decimales · NEC-02 aislamiento por corredor · NEC-03 trazabilidad · NEC-04 carga masiva validada · NEC-05 identidad y control de acceso (todas alta) · NEC-06 consulta clara · NEC-07 respaldo y continuidad (media).

## 3. Reglas de negocio (versión del informe)

- **Fórmula:** Factor_i = Monto_i / Σ(montos de las columnas 8 a 19), redondeado a 8 decimales. Los créditos (columnas 20 a 33) usan el mismo denominador. No se aplica ningún ajuste por mayor resto.
- **Validación:** la suma de los **factores 8 al 16** no puede superar 1 (Tabla 21, hallazgo 1). Esta validación importa sobre todo en el ingreso directo y en la carga por archivo, porque los factores 8 a 19 calculados desde montos siempre suman uno.
- **Montos en cero:** si los montos 8 a 19 suman cero, se bloquea el cálculo y se muestra un error.
- **Ajuste local:** lo que ingresa un corredor prima sobre la versión de la Bolsa, solo para ese corredor (RF-08). Cuando la Bolsa actualiza la versión oficial, la corredora con ajuste conserva el suyo (RF-14).
- **Secuencia de evento:** mayor a 10.000 en los ingresos manuales de instrumentos no inscritos.
- **Origen de cada calificación:** Sistema (Bolsa), Archivo o Manual.
- **Llave de negocio para actualizar en la carga masiva:** ejercicio + mercado + instrumento + fecha de pago + secuencia de evento + corredor.
- **Mercado:** código de 2 caracteres del mockup (`AC` = Acciones). CFI y Fondos Mutuos aparecen en el filtro, pero su código de 2 caracteres aún no está definido.
- **Precisión:** los montos del CSV tienen 4 decimales y los factores 8. En la base, NUMERIC(18,8). El cálculo se hace en PostgreSQL, nunca con punto flotante en JavaScript.
- **Eliminación:** se elimina una calificación a la vez, con confirmación, y la acción queda en la bitácora con la foto del registro.
- **Bitácora:** de solo inserción, la llenan los triggers de la base y ningún rol puede modificarla ni borrarla. Guarda la fecha y hora, el usuario, el corredor, la acción, el origen, el valor anterior y el valor nuevo.
- **Alcance del cálculo automático:** solo acciones (DJ 1949). CFI y fondos mutuos (DJ 1922) admiten el ingreso y la carga directa de factores; su cálculo automático queda como mejora futura.

**Ejemplo verificado (HDU, hoja 3.2):** Σ col 8–19 = 368.745.318 → F8 = 0,52277431 · F9 = 0,17400052 · F10 = 0 · F11 = 0,30322517 · F25 = 0,19335488 · F30 = 0,04294924.

**Formato del CSV (HDU):** EJERCICIO(4), MERCADO(2), NEMO, FEC_PAGO (DD-MM-AAAA), SEC_EVE, DESCRIPCION, F8…F37. El archivo va en UTF-8 y se acepta un CSV exportado desde Excel (RNF-10).

## 4. Actores del sistema (Tabla 2)

| Actor | Qué hace |
| --- | --- |
| Analista tributario del corredor | Consulta, ingresa, calcula, modifica y elimina las calificaciones de su corredora, y hace las cargas masivas |
| Administrador de la Bolsa | Publica las calificaciones oficiales y administra las cuentas (con segundo factor) |
| Auditor | Consulta en solo lectura las calificaciones de todas las corredoras y la bitácora |

RF-01 y RF-02 los comparten los tres actores (usuario autenticado). Corredora, SII y CMF son partes interesadas: no usan el software.

## 5. Requerimientos

**Funcionales por actor (Tabla 9):**

| Actor | RF |
| --- | --- |
| Usuario autenticado | RF-01 Iniciar sesión · RF-02 Cerrar sesión |
| Analista | RF-03 Consultar calificaciones · RF-04 Ingresar calificación · RF-05 Calcular factores por montos · RF-06 Ingresar factores · RF-07 Modificar calificación · RF-08 Ajustar calificación oficial · RF-09 Eliminar calificación · RF-10 Copiar calificación · RF-11 Cargar factores por archivo · RF-12 Cargar montos por archivo · RF-13 Ver formato de archivo |
| Administrador de la Bolsa | RF-14 Publicar calificación oficial · RF-15 Registrar usuario · RF-16 Desactivar usuario |
| Auditor | RF-17 Consultar bitácora · RF-18 Consultar calificaciones de todas las corredoras · RF-19 Exportar calificaciones |

**No funcionales (Tabla 10):** RNF-01 Supabase Auth + segundo factor para administradores + RBAC · RNF-02 NUMERIC(18,8) y cálculo en PostgreSQL · RNF-03 vista previa de un CSV de 10.000 filas en menos de 3 s · RNF-04 RLS en todas las tablas · RNF-05 bitácora de solo inserción · RNF-06 HTTPS, bcrypt y cifrado en reposo · RNF-07 nombres oficiales del SII y errores con fila y columna · RNF-08 respaldo diario (pg_dump en GitHub Actions) y una prueba de restauración · RNF-09 pruebas del motor con el ejemplo del HDU y los casos borde · RNF-10 CSV en UTF-8; Chrome, Edge y Firefox.

La meta de 10.000 filas en menos de 3 s es una estimación del equipo: la cantidad real de filas por archivo sigue como pregunta abierta para el cliente.

## 6. Épicas, backlog y sprints

**Dos épicas (Tabla 11):**
- **E1. Acceso seguro y auditoría** (Sprint 2): RF-01, RF-02, RF-08, RF-15 a RF-17.
- **E2. Gestión e intercambio de calificaciones** (Sprint 3): RF-03 a RF-07, RF-09 a RF-14, RF-18, RF-19.

**Backlog MoSCoW (Tabla 12):**

| HU | Historia | Épica | Prioridad | Pts |
| --- | --- | --- | --- | --- |
| HU-01 | Iniciar sesión y operar según el rol | E1 | Must | 5 |
| HU-02 | Aislar la información de cada corredor | E1 | Must | 8 |
| HU-03 | Registrar los cambios en una bitácora | E1 | Must | 5 |
| HU-04 | Administrar las cuentas de usuario | E1 | Should | 3 |
| HU-05 | Consultar calificaciones con filtros | E2 | Must | 5 |
| HU-06 | Ingresar por montos y calcular factores | E2 | Must | 8 |
| HU-07 | Ingresar o corregir factores con validación | E2 | Must | 5 |
| HU-08 | Modificar y eliminar una calificación | E2 | Must | 5 |
| HU-09 | Ver el origen de cada calificación | E2 | Should | 2 |
| HU-10 | Copiar una calificación como base | E2 | Could | 3 |
| HU-11 | Carga masiva de factores por CSV | E2 | Must | 8 |
| HU-12 | Ver el formato del archivo de carga | E2 | Should | 2 |
| HU-13 | Carga masiva de montos (DJ 1948) | E2 | Should | 8 |
| HU-14 | Publicar las calificaciones oficiales de la Bolsa | E2 | Should | 5 |
| HU-15 | Consultar y exportar calificaciones como auditor | E2 | Could | 3 |
| HU-16 | Enviar la declaración directamente al SII | – | Won't | – |

Must: 49 pts · Should: 20 · Could: 6. Si la velocidad no alcanza se posterga una Should, nunca una Must. HU-10 y HU-15 se hacen solo si queda tiempo.

**Sprints (Tabla 17), cada uno cierra con una evaluación:**

| Sprint | Fechas | Épica | Contenido | Cierra con |
| --- | --- | --- | --- | --- |
| 1 | 26 oct – 12 nov | Sin épica (diagnóstico) | Informe diagnóstico, repositorio y tablero | EV1 |
| 2 | 13 – 27 nov | E1 | Diseño (4+1, modelo de datos, matriz RLS, Figma, plan de pruebas OWASP) + HU-01 a HU-04 | EV2 |
| 3 | 30 nov – 16 dic | E2 | HU-05 a HU-15, frontend en Docker, respaldo y restauración, plan de pruebas, borrador del manual | EV3 |
| 4 | 17 – 18 dic | Sin épica (cierre) | Ajustes, versión final del plan de pruebas y del manual, demostración | EV4 |

No hay Sprint 0 ni una tercera épica. **Definición de terminado:** la historia cumple sus criterios de aceptación, pasa sus pruebas, respeta las políticas RLS y otro integrante la revisó.

## 7. Metodología y stack

- **Metodología:** Scrum (cuatro sprints), con Kanban dentro de cada sprint (Por hacer, En curso, En revisión, Hecho), Design Thinking en el descubrimiento y DevSecOps (lint, npm audit y pruebas en cada cambio). Del modelo en V se toma la práctica de diseñar las pruebas desde los requisitos.
- **Stack (Tabla 18):**
  - Backend: **Supabase** (Auth, PostgREST, funciones y triggers en PL/pgSQL). La lógica crítica (cálculo, validación y bitácora) vive en la base.
  - Base de datos: **PostgreSQL** administrado por Supabase, con RLS por corredor.
  - Frontend: **React + TypeScript** con Vite, supabase-js y PapaParse (el CSV se lee en el navegador y se graba con una función SQL en una sola transacción).
  - Infraestructura: Supabase Cloud (plan gratuito: se pausa tras una semana sin uso, hay que reactivarlo antes de cada revisión), frontend en Docker publicado en un hosting estático y GitHub Actions para las pruebas, npm audit y el respaldo diario.
  - La clave de servicio de Supabase nunca va al frontend; las claves van en variables de entorno.
- Con React + Supabase no se hace diagrama de clases (opción 2 de la guía 4+1).

## 8. Seguridad, normativa y ética

- **Normativa (Tabla 6):** Ley 19.628 (vigente) y Ley 21.719. La 21.719 entra en vigencia el 1-dic-2026, salvo que termine la tramitación que la posterga al 15-oct-2027 (aprobada por el Senado el 28-oct y por la Comisión de Constitución de la Cámara el 5-nov; ahora está en la Comisión de Hacienda). El sistema se diseña cumpliéndola desde ya. Ley 21.663 Marco de Ciberseguridad; Decreto 7 de 2023 como referencia de buenas prácticas; CMF NCG 571, 508 y 510; instrucciones del SII para las DJ 1948, 1949 y 1922; ISO/IEC 27001 y 25010; OWASP Top 10 2021 y ASVS.
- **Datos personales:** solo se guardan nombre, RUT, correo y corredora. Se pide consentimiento en el primer ingreso. Las cuentas se desactivan, no se borran, y la bitácora se conserva.
- **Controles (Tabla 19, OWASP A01–A09):** RBAC + RLS en todas las tablas, HTTPS, límite de intentos de inicio de sesión, segundo factor solo para administradores, carga en dos pasos en una sola transacción, revisión de dependencias, bitácora de solo inserción y registro de auditoría de Supabase Auth.
- **Ética (ACM 2018):** privacidad por diseño, solo datos ficticios en el desarrollo, accesibilidad WCAG 2.1, reportar los incidentes en vez de ocultarlos y consultar las contradicciones del HDU en vez de suponer.

## 9. Hallazgos del HDU y su resolución provisional (Tabla 21)

| N° | Hallazgo | Propuesta del equipo |
| --- | --- | --- |
| 1 | Validación "8 al 16" vs "8 al 19" | Validar 8 al 16 |
| 2 | Montos 8–19 que suman cero | Bloquear el cálculo con un mensaje de error |
| 3 | No hay llave para actualizar registros | Ejercicio, mercado, instrumento, fecha de pago, secuencia y corredor |
| 4 | Mercado de 3 ("ACN") o 2 ("AC") caracteres | Código de 2 caracteres del mockup |
| 5 | Montos con 4 decimales y factores con 8 | Mantener ambos y documentarlos |
| 6 | Escenarios con saltos y repetidos | Backlog propio HU-01 a HU-16 |
| 7 | F26 apunta a Q9 en vez de T9; F34–F37 sin descripción | Corregir y pedir las descripciones |
| 8 | El log "detallado al final" no existe | Usar los campos de HU-03 |
| 9 | Calificación pendiente, Copiar, Opciones y 19A/19B sin historia | Copiar como Could (HU-10); pedir definición del resto |
| 10 | No hay usuarios ni roles | Tres actores y HU-01 como Must |

**Preguntas abiertas para el cliente (Anexo A):** las diez de la tabla, más la regla de redondeo del octavo decimal, la cantidad de filas de un archivo de carga y el tiempo de retención de la bitácora y de las versiones anteriores.

## 10. Estado al 13-nov-2026

- **EV1 entregada** (12-nov). El docente pidió RF por actor y la jerarquía Épica ⊃ Sprint ⊃ HU ⊃ Tareas con fechas reales; ya está aplicado en el informe.
- **Diseño EV2 avanzado** en `docs/02_diseno/`: diagramas 4+1 (casos de uso en PlantUML desde la Tabla 9), modelo SQL con RLS y bitácora, pruebas del modelo (P1–P8), de seguridad (S0–S7) y de rendimiento (R1–R5), prototipo en Figma y prueba de un CSV de 10.000 filas en el navegador.
- **Pendiente para la EV2:** las filas 2 y 3 de la Tabla 12 del informe EV2, que requieren una sesión real con usuarios.
- **Siguiente:** implementación de E2 en el Sprint 3 (30-nov al 16-dic).
