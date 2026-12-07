# Plan de cierre: EVA 3 y EVA 4, ítem por ítem

Tech Lead · 7-dic-2026 · base: decisión D32 de `docs/02_decisiones.md`

| Evaluación | Peso | Fecha | Qué se evalúa |
|---|---|---|---|
| **EVA 3** | 30 % | 16-dic | El producto mínimo **100 % terminado y en producción**. La pauta dice «NO SE ACEPTARÁN DESARROLLOS PARCIALES». |
| **EVA 4** | 35 % | 18-dic | Un ZIP con el sistema y el informe final, y además la demostración y la defensa. |

Ambas pautas usan escala de 1,0 a 7,0 con 60 % de exigencia, y ambas evalúan la colaboración y que **los tres** dominen el proyecto.

---

## 1. Reglas de colaboración (desde hoy)

El historial muestra 218 commits de Luis, 0 de Matías Cerda y 0 de Matías Soto. **No se reescribe el historial ni se inventa autoría.** La colaboración se demuestra con trabajo real desde ahora.

1. **Nadie hace commit directo a `main`, incluido Luis.** Todo entra por una rama y un Pull Request (PR), **uno por historia o por bloque grande**, no uno por commit. GitHub no permite proteger ramas en un repositorio privado gratuito, así que es una regla del equipo.
2. **La aprobación no bloquea** (acordado con el usuario el 7-dic). Luis abre su PR, pide la revisión y sigue trabajando. Si en unas horas nadie revisó, Luis hace el merge él mismo. Soto y Cerda revisan y comentan cuando pueden, incluso después del merge, y eso también queda como colaboración visible. Los PR de Soto y Cerda los revisa y aprueba Luis.
3. **Cada uno hace commit con el correo de su cuenta de GitHub** (`git config user.email`). Si no coincide, el commit no aparece como suyo.
4. **Nombre de la rama:** `nombre/tema`, por ejemplo `cerda/despliegue`, `soto/modelo-datos` o `luis/hu13-pantalla`.
5. **Cada commit lleva su clave de Jira** (`NUAM-xx`) y cada tarea de Jira tiene a su responsable asignado.
6. **`Co-authored-by` solo si la persona de verdad participó** en ese commit (por ejemplo, programando en pareja). Nunca para una IA.
7. **Cada integrante escribe y sube sus propios capítulos del informe**, y debe poder explicarlos.

---

## 2. EVA 3: pauta ítem por ítem (100 pts)

| Ítem | Pts | Hoy | Qué falta para el máximo | Responsable |
|---|---|---|---|---|
| 1.1 Backlog e historias completas, sin desarrollos parciales | 8 | Hechas: HU-01 a HU-12 y HU-14. La HU-13 tiene la base lista pero le falta la pantalla. La HU-15 no ha empezado. La HU-16 es «Won't» y está justificada. | Cerrar la **HU-13** y la **HU-15**. En la demostración, mostrar el backlog en Jira con todo en «Hecho» y explicar por qué la HU-16 queda fuera: el envío al SII está fuera del alcance acordado. | Luis (HU-13), Soto (HU-15) |
| 1.2 Gestión manual (DJ 1948/1922, F8–F37) y conversión de montos a factores | 8 | Hecho (HU-06, HU-07, HU-08) | Que funcione en producción. La Z-12 ya está aplicada (7-dic) y `test:api` volvió a verde. | Luis |
| 1.3 Carga CSV con vista previa y validación de la suma F8–F16 ≤ 1 | 8 | Hecha la de factores (HU-11). La de montos (HU-13) espera su pantalla. | Cerrar la HU-13 y demostrar en vivo un CSV rechazado por la regla F8–F16. | Luis |
| 1.4 Bitácora por corredora | 6 | Hecho (HU-03) | En la demostración, hacer un cambio y mostrarlo en la bitácora con usuario, corredora, fecha y tipo de acción. | Todos |
| 2.1 React con componentes modulares | 7 | Hecho (React 19 + TS) | Mostrar la estructura de `app/src/` en la defensa y en el capítulo 4.3. | Luis |
| 2.2 Coherencia con Figma, responsive y navegación por perfil | 7 | Hay prototipo Figma del EV2, pero **no se ha revisado el responsive** en todas las pantallas. | Revisar cada pantalla en celular y en tablet, y corregir lo que se rompa. Comparar 3 o 4 pantallas con Figma. | Cerda (revisión), Luis (correcciones) |
| 2.3 Validaciones, mensajes, estados de carga y errores | 6 | Hecho, con break-ui por HU | La HU-13 y la HU-15 deben pasar break-ui igual que las demás. | Luis, Soto |
| 3.1 Esquema Supabase completo | 7 | Hecho | Modelo de datos actualizado: sirve también para el ítem 4 de la EVA 4. | Soto |
| 3.2 RLS activa y probada por rol y corredora en todas las tablas | 10 | Hecho; `db:test` tiene más de 196 pruebas, con la matriz RLS. | En la demostración, entrar como analista de la corredora X y mostrar que no ve los datos de Y. Tener la evidencia de `db:test` a mano. | Todos |
| 3.3 Autenticación segura, RBAC, OWASP, Ley 19.628 y Ley 21.663 | 8 | Hecho: roles, TOTP del administrador, consentimiento y OWASP en el informe. | Saber explicar qué parte del sistema cumple cada ley: consentimiento y datos mínimos (19.628); bitácora, RLS y TOTP (21.663 y Decreto 7). | Todos |
| 4.1 Desplegado en Vercel o similar, sin errores de consola | 8 | Publicado el 7-dic en https://nuam-calificaciones-tributarias.vercel.app (proyecto de Luis, Root Directory `app`). Falta la regla de rutas: recargar `/login` da 404. Faltan la CSP y el favicon de nuam. La función que crea cuentas solo acepta localhost. | PR de Cerda (`vercel.json`, CSP, favicon) y PR del programador (`luis/origen-produccion`). Revisar que la consola quede limpia en todas las pantallas, también con la CSP. Reactivar Supabase el día antes, porque el plan gratuito se pausa. | Cerda |
| 4.2 GitHub actualizado, commits colaborativos, sin `.env` y README | 7 | Hay README y CI con gitleaks. **Ellos dos no tienen commits.** | Aplicar la sección 1, poner la URL de producción en el README y dar acceso al docente. | Todos |
| 5.1 Demostración fluida y pruebas | 5 | — | Guion de demostración de 10 minutos, ensayado 2 veces. | Todos |
| 5.2 Dominio técnico individual | 5 | — | Guía de estudio y ensayo de preguntas (sección 5). | Todos |

---

## 3. EVA 4: pauta ítem por ítem (100 pts)

**Estructura del ZIP**, que se arma en `docs/04_entrega_final/`:

```
EntregaFinal_Grupo<X>_TIH?43.zip
├── 01_Sistema/
│   ├── enlace_github.txt
│   ├── proyecto.zip           (sin node_modules, dist ni .env)
│   ├── modelo_datos.png / .pdf
│   └── script_bd_nuam.sql
└── 02_Informe_Final/
    └── Informe_Final_nuam.pdf (y .docx)
```

| Ítem | Pts | Qué hay que entregar | Responsable |
|---|---|---|---|
| 1 Un solo archivo comprimido | 3 | El ZIP con exactamente las 2 carpetas. Hay que confirmar con el docente el nombre: TIHI43 o TIHV43. | Cerda |
| 2 Enlace a GitHub con acceso y commits colaborativos | 5 | `enlace_github.txt`, el docente agregado como colaborador y la sección 1 aplicada. | Cerda (archivo), Luis (acceso) |
| 3 Proyecto comprimido listo para ejecutar | 7 | El código completo, con instrucciones del README probadas en un clon limpio. | Cerda |
| 4 Modelo de datos en un archivo aparte | 5 | PNG y PDF de alta resolución, coherentes con las migraciones. | Soto |
| 5 Script `.sql` con DDL y DML | 5 | `script_bd_nuam.sql` (migraciones en orden + datos ficticios), regenerable con un comando. | Soto |
| 6 Portada | 3 | Logo INACAP, sede Santiago Sur, asignatura, sección, título, docente (Helton Smith Bustos Sáez), fecha, y **nombre completo y RUT de los tres**. | Cerda |
| 7 Índice y formato | 3 | Índice paginado, índice de figuras y tablas, formato homogéneo y ortografía revisada. | Luis (integración) |
| 8 Introducción | 3 | Contexto, objetivo general, objetivos específicos y alcance. | Cerda |
| 9 Conclusión | 3 | Logros, cumplimiento de requisitos, dificultades (por ejemplo, el incidente de safeupdate y cómo se resolvió) y aprendizajes. | Luis |
| 10 Bibliografía APA | 3 | Documentación de React, Supabase, PostgreSQL, OWASP, Leyes 19.628 y 21.663, Decreto 7 y SII (DJ 1948/1922). | Cerda |
| 11 4.1 Modelo (imagen y explicación) | 7 | Tablas, llaves, relaciones, cardinalidad y normalización. | Soto |
| 12 4.2 Script (captura y explicación) | 7 | Captura del script ejecutado en **un proyecto Supabase gratis propio de Soto** (así demuestra que el script regenera la base desde cero, sin acceso a la nube del equipo; adenda 14 de D31) y explicación de los tipos, CHECK, FK y la RLS. | Soto |
| 13 4.3 Códigos importantes | 8 | Capturas y explicación de: inicio de sesión y roles, RLS, regla F8–F16 con mayor resto, bitácora y carga CSV. | Luis |
| 14 4.4 Pruebas (mínimo 4) | 8 | Entre 6 y 8 casos con Vitest, `test:api` y `db:test`. Cada uno con caso, entrada, resultado esperado, resultado obtenido y captura. Al menos uno de seguridad (RLS entre corredoras) y uno de la regla F8–F16. | Luis, con un caso cada uno |
| 15 4.5 Manual de usuario | 10 | **Una captura por función** y una explicación, separadas por perfil: analista, administrador y auditor. | Analista: Luis · Administrador: Soto · Auditor: Cerda |
| 16 Operatividad en vivo | 12 | Producción estable, con datos persistidos y la demostración ensayada. | Todos |
| 17 Dominio técnico de todos | 8 | Guía de estudio y ensayo (sección 5). | Todos |

---

## 4. Calendario

| Día | Luis | Soto | Cerda |
|---|---|---|---|
| **Lun 7 – mar 8** | Z-12 aplicada; diagnóstico Z-13 y pantalla de la HU-13; despliegue en Vercel publicado | Revisó el PR #10; modelo de datos (PR #11) | Configura git; despliegue en Vercel (PR) |
| **Mié 9 – jue 10** | Cierra la HU-13 (pruebas, break-ui, auditoría). Revisa los PR. | Script SQL y preparación de la HU-15 | Revisa un PR de Soto; revisión de responsive |
| **Vie 11 – dom 13** | Correcciones de responsive; pruebas documentadas (4.4) | **Programa la HU-15** (PR) | Introducción y bibliografía |
| **Lun 14 – mar 15** | Revisa y aprueba el PR de la HU-15; códigos importantes (4.3) | Cierra la HU-15 (pruebas y break-ui) | Revisa un PR de Luis; portada |
| **Mié 16 · EVA 3** | Demostración | Demostración | Demostración |
| **Mié 16 – jue 17** | Integración del informe y conclusión | 4.1 y 4.2, y capturas del perfil administrador | Capturas del perfil auditor, ZIP y `enlace_github.txt` |
| **Vie 18 · EVA 4** | Entrega y defensa | Entrega y defensa | Entrega y defensa |

---

## 5. Defensa: lo que cada uno debe poder responder

Preguntas probables (cada uno las ensaya en voz alta):

1. ¿Cómo se impide que la corredora X vea los datos de la Y? Respuesta: RLS en Postgres con `mi_corredor()`, y por qué no basta con filtrar en el frontend.
2. ¿Dónde se valida que la suma de F8 a F16 sea ≤ 1, y por qué en la base y no solo en la pantalla?
3. ¿Cómo se convierten los montos en factores? Respuesta: división por la suma de las columnas 8 a 19, mayor resto a 8 decimales.
4. ¿Qué registra la bitácora y por qué nadie puede borrarla?
5. ¿Qué es la clave publicable y por qué puede estar en el navegador?
6. ¿Qué partes cumplen la Ley 19.628 y cuáles la Ley 21.663?
7. Muéstrame el código de tu parte y explícalo. Cerda: el despliegue y la CSP. Soto: el modelo, el script y la HU-15. Luis: la carga CSV y la HU-13.
8. ¿Qué pruebas hicieron y qué encontraron? Ejemplo real: el incidente de safeupdate del 7-dic.

El Tech Lead prepara una guía de estudio de una página con estas respuestas.

---

## 6. Riesgos

| Riesgo | Mitigación |
|---|---|
| Rendimiento de la HU-13: por la API el grabado de 10.000 filas tardó 61,1 s (meta 45 s) y una corrida reinició Postgres (Z-13) | Diagnóstico liviano sin cargas grandes; si la meta no se alcanza en el plan Free, se reabre C-9 con el usuario (adenda 13 de D31) |
| Vercel Hobby no despliega commits de autores que no son del team (los PR de Soto y Cerda salen con el check «Vercel» en rojo) | Producción se despliega desde los merges de Luis; las vistas previas de sus PR las revisa Luis |
| Supabase gratuito se pausa o se acerca al límite de 500 MB | Reactivarlo el día anterior; nada de pruebas pesadas desde el 14-dic |
| La HU-15 no alcanza a cerrarse antes del 16-dic | Soto parte con la preparación desde ya; es una HU de 3 puntos |
| Cerda tiene poco tiempo | Solo tareas cortas; el despliegue va primero, porque bloquea la demostración |
| Duda sobre el código del ramo en la portada (TIHI43 o TIHV43) | Preguntar al docente esta semana |
