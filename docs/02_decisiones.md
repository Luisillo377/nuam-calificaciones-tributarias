# Registro de decisiones

Actualizado el 13-nov-2026 para que coincida con el **Informe Diagnóstico entregado** (`Informe_Diagnostico_nuam_ready_v2.pdf`).

Todo agente debe leer este archivo antes de escribir requisitos, diseño o código. Este registro **no crea reglas propias**: resume las decisiones del informe y dice dónde están. Si aparece un conflicto nuevo, se agrega como **Pendiente** al final, se consulta al docente (Product Owner) y, cuando se resuelve, se lleva al informe.

## Orden de autoridad de las fuentes

1. **Informe Diagnóstico** (`Informe_Diagnostico_nuam_ready_v2.pdf` y su `.docx`). Manda sobre todo lo demás.
2. **Entregables del diseño (EV2)** en `docs/02_diseno/`, que implementan el informe.
3. **Feedback del docente:** `00_fuentes/audio_docente_2026-11-12_transcripcion.md` y `01_diagnostico/auditoria_feedback_docente_2026-11-12.md`.
4. **Fuentes del cliente:** `HDU_Inacap.xlsx` (Eduardo Leiva, nuam) y el [video de Eduardo Leiva](00_fuentes/video_eduardo_leiva_transcripcion.md). Dentro del Excel, la hoja **3.2 Homologación columnas** manda sobre las etiquetas de los mockups.
5. **Planificación Académica TIHV43:** define qué se entrega, cuándo y cómo se evalúa. No define reglas de negocio.
6. **Guía y Ejemplo Modelo de Desarrollo:** es solo un ejemplo del docente, no una especificación.

## Decisiones

### D1: validación de la suma de factores · Decidida (informe, Tabla 21 n.° 1; RF-06; HU-07)
**Conflicto:** la HDU dice "8 al 16" en los escenarios y "8 al 19" en el flujo de pruebas (hoja 4).

**Decisión:**
- No se puede grabar si **Σ F8–F16 > 1**, como dicen los escenarios del HDU y la planificación del curso. Ejemplo: 1,05000000 se rechaza y 1,00000000 se graba.
- Cada factor se calcula como Monto_i / Σ montos 8..19 y se **redondea a 8 decimales**, sin ajuste por mayor resto. Los factores 8 a 19 calculados desde montos siempre suman uno, así que la validación importa sobre todo en el ingreso directo y en la carga de factores.
- Un factor ingresado con más de 8 decimales se redondea a 8 (HU-07, escenario 3).
- Si los montos 8 a 19 suman cero, se bloquea el cálculo con un mensaje de error (Tabla 21 n.° 2; HU-06, escenario 2).
- La regla exacta de redondeo del octavo decimal sigue como pregunta para el cliente (Anexo A n.° 6).

**Implementado en:** `02_diseno/sql/02_logica.sql` (`calcular_factores` y el trigger de validación de F8–F16).

**Adenda del 5-dic-2026 (HU-13, D31 Z-3): el redondeo pasa a mayor resto. Lo decidió el usuario.**
- **El hecho que cambia:** la frase «los factores 8 a 19 calculados desde montos siempre suman uno» es **falsa**.
  - Con montos 8 a 13 iguales a 1, cada factor es 0,16666667 y la suma da 1,00000002.
  - Con 20.000 filas de montos ficticios al azar en 3, 4, 6 y 9 columnas entre la 8 y la 16, la suma de los factores redondeados pasó de 1 en el 12,5 %, 16,5 %, 23,1 % y 27,9 % de las filas.
  - Esas filas no se pueden grabar: el trigger las rechaza con `SUMA_FACTORES` (23514). La HU-06 ya rechaza declaraciones válidas, y la HU-13 las rechazaría igual. Es un defecto de correctitud, no un riesgo.
- **Regla nueva (reemplaza «sin ajuste por mayor resto»):**
  1. Para F8 a F19, cada factor se trunca a 8 decimales.
  2. Las unidades de 0,00000001 que faltan para sumar 1 se reparten, una por columna, a las de mayor resto. Si dos restos empatan, va primero la columna de número menor.
  3. Así, F8 a F19 suman **exactamente 1** y F8 a F16 nunca pasan de 1.
  4. F20 a F37 (créditos) se siguen redondeando a 8 decimales por separado, porque no entran en esa suma.
- **Lo que no cambia:**
  - la validación Σ F8–F16 ≤ 1 y el trigger, que queda como última barrera;
  - el ejemplo del HDU, que ya sumaba 1: F8 0,52277431, F9 0,17400052 y F11 0,30322517;
  - la carga y el ingreso directo de factores, que no se calculan.
- **Evidencia:**
  - En la nube, con SQL de solo lectura y 80.000 filas al azar, todas suman 1,00000000.
  - Cada factor difiere a lo más en 0,00000001 del redondeo simple.
  - Con montos 8 a 13 iguales a 1, los factores son 0,16666667 en la 8, 9, 10 y 11, y 0,16666666 en la 12 y 13.
- **Fuente:** la versión antigua del informe ya traía el mayor resto como mitigación de R-01. La nota de vigencia del informe dice «redondeo simple» y se corrige en el próximo informe. La pregunta al cliente (Anexo A n.° 6) sigue abierta: si el cliente fija otra regla, se cambia en un solo lugar, `privado.factores_de_montos`.

### D2: ingreso "directamente desde una declaración jurada" · Decidida (RF-12; HU-13)
**Decisión:** significa una **carga CSV con los montos de la DJ 1948** (botón "Carga x Monto"), con vista previa de los factores calculados antes de grabar. Leer archivos PDF queda fuera del alcance. El envío de la declaración al SII también queda fuera (HU-16, Won't).

### D3: eliminación y bitácora · Decidida (RF-09, RF-17, RNF-05; HU-03, HU-08)
**Decisión:**
- Se elimina **una calificación a la vez**, con confirmación. Antes de borrarla, un trigger guarda en la bitácora la foto completa del registro.
- La bitácora es **de solo inserción**: la llenan triggers de la base y ningún rol puede modificarla ni borrarla. Guarda la fecha y hora, el usuario, el corredor, la acción, el origen, el valor anterior y el valor nuevo.
- Las cuentas de usuario se **desactivan**, no se borran, para conservar su historial (RF-16).
- El tiempo de retención de la bitácora y de las versiones anteriores sigue como pregunta para el cliente (Anexo A n.° 10).

**Implementado en:** `02_diseno/sql/02_logica.sql` (`tg_bitacora_*`, `tr_bitacora_inalterable`).

### D4: código de mercado · Decidida (Tabla 21 n.° 4)
**Decisión:** se usa el **código de 2 caracteres del mockup**: `AC` para Acciones (DJ 1949). Los mercados CFI y Fondos Mutuos (DJ 1922) aparecen en el filtro, pero el HDU no da su código de 2 caracteres; se definen junto con la pregunta al cliente. El cálculo automático solo se implementa para acciones; CFI y fondos mutuos admiten el ingreso y la carga directa de factores. Que el mercado tenga 2 o 3 caracteres sigue como pregunta para el cliente (Anexo A n.° 8).

**Implementado en:** `02_diseno/sql/01_modelo.sql` (tabla `mercados`, `char(2)`).

### D5: carga masiva y formato del CSV · Decidida (RF-11 a RF-13, RNF-03, RNF-07, RNF-10; Tabla 21 n.° 3 y 5)
**Decisión:**
- Campos del HDU: EJERCICIO, MERCADO, NEMO, FEC_PAGO (DD-MM-AAAA), SEC_EVE, DESCRIPCION y F8…F37. Los montos van con 4 decimales y los factores con 8.
- El archivo va en UTF-8 con el separador definido, y se acepta un CSV exportado desde Excel.
- La carga se hace en **dos pasos**: vista previa con los errores marcados por fila y columna, y luego confirmación. Se graba todo en una sola transacción.
- **Llave de negocio** para actualizar registros existentes: ejercicio + mercado + instrumento + fecha de pago + secuencia de evento + corredor. Cargar dos veces el mismo archivo no crea duplicados.
- El botón "Ver formato" muestra cada campo con su tipo, largo, decimales y un ejemplo.

**Implementado en:** `02_diseno/sql/01_modelo.sql` (`uq_calificacion_llave`).

### D6: nombres de los factores · Decidida (RNF-07; Tabla 21 n.° 7 y 9)
**Decisión:** se usan los **nombres oficiales del SII de la hoja 3.2**. Se corrige la referencia de F26 (Q9 → T9) y se piden al cliente las descripciones que faltan de F34–F37. "Calificación pendiente", el botón Opciones y los factores 19A/19B no tienen historia asociada: quedan pendientes de definición del cliente. Copiar es la HU-10 (Could).

### D7: rendimiento de la carga masiva · Decidida (RNF-03)
**Decisión:** la vista previa de un CSV de 10.000 filas tiene que estar en menos de 3 segundos. Es una meta del equipo: la cantidad real de filas por archivo sigue como pregunta para el cliente (Anexo A n.° 9).

**Medido en:** `02_diseno/pruebas/prueba_rendimiento_csv.html` y `02_diseno/sql/08_pruebas_rendimiento.sql`.

### D8: el esquema EV2 pasa a Supabase en la nube, con endurecimiento · Decidida (13-nov-2026; RNF-01, RNF-04, RNF-05)
**Contexto:** el SQL del EV2 (`02_diseno/sql/01`, `02`, `03`, `05`) se probó en un PostgreSQL local con un stub de `auth`. El equipo decidió no usar Supabase local: todo vive en un único proyecto compartido en la nube (`nuam-calificaciones-tributarias`).

**Decisión:**
- Los scripts se copian sin cambios de lógica a `supabase/migrations/`. Los catálogos (mercado AC y columnas SII 8–37) van en una migración porque también los necesita producción. Corredoras, usuarios y calificaciones de prueba van en `supabase/seed.sql`, que enlaza los usuarios creados en el dashboard por correo y no guarda contraseñas.
- Ajustes obligados por Supabase real: se quita `ALTER TABLE storage.objects ENABLE RLS` (ya viene activa) y se crea el bucket privado `cargas-csv`.
- Endurecimiento según los advisors de Supabase (`..._endurecimiento_advisors.sql`):
  - Ningún rol de la API (`anon`, `authenticated`) puede llamar funciones internas o de trigger; solo se conceden las funciones de rol y `calcular_factores` / `ingresar_por_montos` a `authenticated`. Los triggers siguen funcionando porque Postgres no revisa EXECUTE al dispararlos.
  - `search_path` fijo en todas las funciones.
  - La política `fact_write` (FOR ALL) se separa en INSERT, UPDATE y DELETE con el mismo predicado. **La matriz RLS (Figura 4) no cambia**: solo deja de evaluarse dos veces en cada SELECT.
  - Índices en las claves foráneas que usan las pantallas y las políticas.
- Advertencia aceptada: las funciones de rol (`es_admin`, `mi_corredor`, …) son ejecutables por `authenticated` porque las necesitan las políticas RLS; solo devuelven datos del propio usuario.

**Verificado en:** `supabase/pruebas/pruebas_nube.sql` (`npm run db:test`), que porta P1–P8 y S0–S7 al proyecto real: 38 de 38 pruebas OK, auto-revertidas.

**Qué la cambiaría:** si el esquema crece, mover las funciones de rol a un esquema no expuesto por la API.

### D9: la clave publicable va en el repositorio · Decidida (13-nov-2026; RNF-06)
**Decisión:** `app/.env.example` trae la URL y la clave **publicable** del proyecto para que cada integrante clone y conecte sin pasos manuales. Es pública por diseño (va en el navegador) y la seguridad la da la RLS. La secret key / `service_role`, la contraseña de la base y las contraseñas de los usuarios de prueba **nunca** van al repositorio; la app se niega a arrancar si detecta una clave secreta.

**Qué la cambiaría:** que el repositorio se vuelva público (no por seguridad de los datos, sino para no exponer el cupo gratuito del proyecto).

### D10: cerrar sesión invalida el token en la base · Decidida (13-nov-2026; RF-02, HU-01)
**Contexto:** la métrica de RF-02 dice «tras cerrar sesión, una consulta con el token anterior es rechazada». Un JWT de Supabase sigue siendo válido hasta que expira (1 h), aunque la sesión se haya cerrado. La prueba S8 lo demostró: el token anterior seguía leyendo datos y podía insertar calificaciones.

**Opciones:** (a) exigir en la base que la sesión del JWT exista en `auth.sessions`; (b) bajar la duración del JWT a pocos minutos (achica la ventana, no la cierra); (c) documentarlo como limitación.

**Decisión:** (a). `sesion_vigente()` se agrega a `mi_rol()`, `mi_corredor()` y a la política `usuarios_select`, así que todas las políticas RLS la heredan. Es la recomendación de Supabase para garantías estrictas; cuesta una búsqueda por clave primaria por consulta (no por fila, por el patrón `(SELECT f())`). La matriz RLS (Figura 4) no cambia: solo exige además una sesión viva.

**Verificado en:** `supabase/pruebas/pruebas_nube.sql`, pruebas S8.

### D11: consentimiento del primer ingreso · Decidida (13-nov-2026; Ley 19.628, prototipo pantalla 04)
**Decisión:** antes de operar, cada usuario acepta que sus acciones quedan en la bitácora. Lo registra la función `registrar_consentimiento()`, que solo modifica `consentimiento_en` de la propia fila, no reescribe una fecha ya registrada y exige sesión vigente y cuenta activa. El administrador pasa primero el segundo factor y después el consentimiento.

**Verificado en:** `supabase/pruebas/pruebas_nube.sql`, pruebas C1–C5.

### D12: una sola sesión a la vez y cierre tras 30 minutos sin actividad · Decidida por el usuario (13-nov-2026; amplía RF-02, HU-01)
**Contexto:** durante la prueba de HU-01, María quedó con dos sesiones vivas (Chrome y el navegador de pruebas). En un sistema tributario con bitácora conviene que cada cuenta opere desde un solo lugar a la vez. El riesgo opuesto es que una sesión «pegada» (navegador caído con la sesión abierta) deje al usuario fuera.

**Opciones evaluadas:** (a) al iniciar sesión se cierran las demás; (b) se bloquea el nuevo ingreso mientras exista otra sesión activa; (c) solo un botón «cerrar sesión en todos los dispositivos».

**Decisión del usuario:** (b), con cierre automático tras **30 minutos sin actividad** para resolver la sesión pegada. El cierre de sesiones desde el panel del administrador se verá en **HU-04**.

**Cómo funciona:**
- La tabla `sesiones_actividad` guarda, por cada sesión de Supabase Auth, la última actividad real del usuario (no la renovación automática del token).
- `registrar_actividad()` registra la sesión al entrar. Si el usuario ya tiene otra con actividad en los últimos 30 minutos, responde `otra_sesion` y la app cierra la sesión nueva con el aviso «Ya tienes una sesión abierta en Chrome en Windows desde las 10:15…». Si no, elimina las sesiones abandonadas del usuario y la nueva pasa a ser la única.
- `sesion_vigente()` (D10) exige además actividad en los últimos 30 minutos, así que la regla se aplica en la RLS y no se puede saltar desde el navegador.
- La app informa actividad (mouse, teclado, toques) como máximo una vez por minuto, comparte la última actividad entre pestañas del mismo navegador y cierra la sesión a los 30 minutos sin actividad con el aviso correspondiente.
- El límite vive en un solo lugar en la base (`limite_inactividad()`) y en la app (`INACTIVIDAD_MS`).

**Salida manual mientras no exista HU-04:** el dueño del proyecto puede cerrar las sesiones de un usuario desde el *SQL Editor* de Supabase (README, sección «Sesiones»).

**Riesgos aceptados:** quien entra primero gana; si alguien entra con la contraseña de otro, el dueño de la cuenta queda bloqueado hasta 30 minutos o hasta que el administrador cierre esa sesión (por eso HU-04 debe incluir ese botón).

**Verificado en:** `supabase/pruebas/pruebas_nube.sql`, pruebas U1–U7; `app/src/auth/sesionUnica.test.ts` y `estado.test.ts`.

### D13: límite de intentos de inicio de sesión · Decidida por el usuario (13-nov-2026; HU-01 esc. 2, RNF-01)
**Contexto:** en la prueba manual, 10 intentos fallidos no activaron el bloqueo. Según la documentación de Supabase (*Auth → Rate limits*), el ingreso con contraseña usa el endpoint `/auth/v1/token`, limitado **por IP** a 150 solicitudes cada 5 minutos con ráfagas de hasta 30 (balde de fichas). Ese mismo límite cubre la renovación de sesiones. El campo «Sign-ups and sign-ins» del dashboard **no** se aplica al login con contraseña. El bloqueo **por cuenta** (*Password Verification Hook*) solo existe en los planes Team y Enterprise.

**Opciones:** (A) usar el límite nativo y documentarlo; (B) bajar el límite del endpoint `/token` (no cambia la ráfaga de 30 y arriesga la renovación de sesiones en oficinas que comparten IP); (C) bloqueo propio por cuenta con Edge Function y hook de token (≈1 día, eludible llamando directo a la API).

**Decisión del usuario:** **(A)**. Tras unos 30 intentos seguidos desde la misma IP, Supabase responde `429` y luego deja pasar aproximadamente un intento cada 2 segundos; la app muestra «Por seguridad, bloqueamos temporalmente el inicio de sesión desde este equipo… Espera unos minutos». Cada intento fallido queda en los registros de Auth. Es lo que define el informe (Tabla de seguridad: «límite de intentos de inicio de sesión de Supabase Auth»).

**Bloqueo visible en la app (agregado tras la prueba manual):** después del `429`, Supabase vuelve a dejar pasar ~1 intento cada 2 s, así que la pantalla parecía desbloquearse sola enseguida, contradiciendo el mensaje. Ahora, al recibir el `429`, el formulario queda deshabilitado **5 minutos** en ese navegador (persiste al recargar), con la hora de desbloqueo y una cuenta regresiva en el botón (`app/src/auth/bloqueoLogin.ts`). Es una capa de experiencia de usuario: la protección real sigue siendo el límite del servidor.

**Corrección:** una primera versión de esta decisión fijaba «10 por IP cada 5 minutos» en el campo «Sign-ups and sign-ins»; se descartó al verificar en la documentación que ese campo no controla el login con contraseña.

**Qué la cambiaría:** que el docente exija bloqueo por cuenta (opción C) o que el proyecto pase al plan Team (hook nativo).

### D14: ajuste local de una calificación oficial · Decidida (14-nov-2026; RF-08, HU-02)
**Contexto:** el escenario 1 de HU-02 pide que, cuando la corredora X modifica una calificación publicada por la Bolsa, X vea su propia versión con origen «Manual» y la corredora Y siga viendo la de la Bolsa. RF-08 agrega que la versión de la corredora «prima sobre la oficial solo para ella». El modelo ya tenía `calificacion_oficial_id`, pero no había forma de crear el ajuste y la grilla mostraba ambas filas a la corredora.

**Opciones:** (A) función y vista en la base; (B) resolverlo en el frontend ocultando la oficial.

**Decisión:** (A), aprobada por el usuario. `ajustar_calificacion_oficial(oficial, factores, descripción)` crea (o actualiza) la versión de la corredora con origen MANUAL, copiando la oficial y aplicando los factores que cambian; la oficial nunca se modifica. `v_calificaciones_vigentes` muestra a cada corredora su versión en lugar de la oficial; auditor y administrador no tienen corredora y ven todo lo que la RLS les permite. Ambas son `SECURITY INVOKER`: la matriz RLS no cambia. La pantalla para modificar es HU-08; la grilla, HU-05 (usará esta vista).

**Verificado en:** `supabase/pruebas/pruebas_nube.sql` H1–H12; `app/src/api/aislamiento.apitest.ts` (API real).

### D15: revisión de pares agrupada por épica · Decidida por el Tech Lead (13-nov-2026; DoD del informe)
**Contexto:** HU-01 y HU-02 cumplen sus criterios con evidencia, pero el DoD exige la revisión de otro integrante (P-4 de HU-01, P-2 de HU-02). Si esperamos esa revisión para cada HU, el Sprint 2 se detiene, y el Sprint 3 ya trae 54 puntos.

**Opciones:** (A) bloquear cada HU hasta que alguien del equipo la revise; (B) cerrar cada HU técnicamente (criterios, pruebas, RLS, auditoría) y hacer **una sola revisión de pares de toda la E1** (HU-01 a HU-04) antes de la EV2; (C) contar la revisión de un agente como revisión de pares.

**Decisión:** (B). La (C) se descarta: un agente no es un integrante, y en la defensa individual el docente le pregunta a una persona. Una HU queda **«cerrada técnicamente»** y la siguiente puede empezar. La revisión de pares queda abierta y es explícita en cada auditoría. Fecha límite: **25-nov**. Revisores propuestos según los roles del informe EV2: Matías Soto (datos y seguridad) para HU-02 y HU-03, y Matías Cerda (integración y calidad) para HU-01 y HU-04.

**Qué la cambiaría:** que el docente exija la revisión de pares por historia, o que la revisión de la E1 encuentre un defecto de seguridad. En ese caso se vuelve a (A) desde ese momento.

**Adenda (16-nov-2026).** La **T05** (plan de pruebas y matriz OWASP, NUAM-14) la revisa **Matías Soto**, junto con HU-02 y HU-03. Lo confirmó el usuario. Según la Tabla 3 del informe EV2, Matías Cerda es el responsable de T05, así que no puede revisar su propio entregable. Vale lo dicho en (C): Matías puede apoyarse en su IA, pero la revisión cuenta solo si él la hace, la firma y puede defenderla.

**Adenda 2 (16-nov-2026): autoría real y revisor de toda la E1.** El usuario aclaró que **HU-01, HU-02, HU-03 y HU-04 las construyó Luis Muñoz**. La T05 también la redactó Luis, con el programador. Así se corrige la confirmación del 15-nov, que nombraba como responsable de HU-01 a HU-03 a Matías Soto, según el plan de la Tabla 3 del EV2. Por eso **Matías Soto revisa HU-01, HU-02, HU-03, HU-04 y T05**, y Luis Muñoz no revisa ninguna, porque son suyas. Esto reemplaza la asignación de revisores de la Decisión y de la Adenda 1, que no cambian en lo demás. En Jira, las cinco tarjetas quedan asignadas a Luis Muñoz. La diferencia con el responsable del plan se explica en el informe y en la defensa como una desviación registrada.

**Adenda 3 (5-dic-2026): revisión de la E2 en una sola tanda, al final.** El usuario eligió una sola revisión de pares de la E2, cuando terminen las 11 historias (HU-05 a HU-15). Quedan esperando en *En revisión* las HU-05 a HU-11 y la HU-14. Se hace igual que en la E1: un revisor que no haya construido las historias, hallazgos corregidos antes de cerrar, una sesión guiada con `db:test`, `test:api` y pruebas manuales, y después el paso a *Hecho*. Tiene que hacerse antes del fin del S3 (16-dic). El revisor queda por definir.

### D16: diseño de la consulta de la bitácora · Decidida por el Tech Lead (13-nov-2026; RF-17, RNF-05, HU-03)
**Contexto:** las tareas T1 (tabla de solo inserción) y T2 (triggers) de HU-03 ya existen desde la EV2 (`20261113202944_modelo.sql`, `20261113202950_logica.sql`). Falta la T3, la pantalla de consulta. Encontramos un problema: si la vista de la bitácora se une con `calificaciones`, la RLS (`calif_select`) le oculta al **administrador** las calificaciones de las corredoras, porque solo ve las oficiales. Además, una calificación eliminada ya no existe en esa tabla. En ambos casos, la bitácora mostraría filas sin instrumento.

**Opciones:** (A) vista unida con `calificaciones`, que pierde datos en los dos casos anteriores; (B) vista `SECURITY DEFINER`, que salta la RLS y que descartamos; (C) vista `security_invoker` que toma el instrumento, el mercado y el ejercicio de la **propia bitácora**: la foto del INSERT, o la del DELETE si la calificación se eliminó, de la misma `calificacion_id`.

**Decisión:** (C). La bitácora es autosuficiente, respeta la RLS (solo administrador y auditor la leen) y sobrevive a la eliminación. Los nombres de usuario y de corredora se toman de `usuarios` y `corredores`, que el auditor y el administrador ya pueden leer. Cuando `usuario_id` es nulo (un cambio hecho fuera de la API, por ejemplo desde el SQL Editor), la pantalla muestra «Sistema». También se agrega un trigger `BEFORE TRUNCATE` sobre `bitacora`: hoy `TRUNCATE` solo está cubierto por el `REVOKE`, y el dueño de la tabla podría vaciarla.

**Fuera de alcance:** exportar (HU-15), plazo de retención (Anexo A n.° 10, pregunta al cliente), bitácora de cuentas y sesiones (HU-04).

**Qué la cambiaría:** que el volumen de la bitácora haga lenta la subconsulta del instrumento. En ese caso, guardar el instrumento como columna de la bitácora en el trigger.

### D17: contradicciones de la pantalla de la bitácora · Decidida por el Tech Lead (13-nov-2026; HU-03)
Durante la construcción, el programador reportó seis contradicciones (X-1 a X-6 en la auditoría de HU-03). Las decido así:

| # | Contradicción | Decisión | Por qué |
|---|---|---|---|
| X-1 | El prototipo tiene «Exportar CSV» | **No se incluye.** | Ningún RF pide exportar la bitácora; RF-19 exporta calificaciones (HU-15, Could). Se anota como desviación del prototipo. |
| X-2 | INGRESAR/MODIFICAR/ELIMINAR vs. Creó/Modificó/Eliminó | **Creó / Modificó / Eliminó.** | Es el lenguaje de la propia HU-03 («quién creó, modificó o eliminó»); los verbos en mayúscula eran nombres técnicos. |
| X-3 | Columnas Campo/Anterior/Nuevo vs. detalle expandible | **Detalle expandible.** | Un INSERT trae la foto con hasta 30 factores; como columnas de la tabla no se pueden leer, menos a 320 px. |
| X-4 | B7 esperaba «F8 0 → 0,60» | **Se corrige la prueba, no el diseño.** | El error estaba en el encargo: el ajuste de HU-02 crea una versión nueva (INSERT) y la oficial nunca se toca (D14). Mostrar «0 → 0,60» sería inventar un UPDATE que no ocurrió. |
| X-5 | Los valores llegan como texto JSON | **Se reemplaza (revisión del 14-nov).** | La base convierte cada número a texto exacto dentro del JSON; la app usa el JSON normal y se elimina el lector propio. Ver «Revisión del 14-nov». |
| X-6 | El subtítulo del prototipo usa la numeración antigua | **La app no muestra códigos de requisito.** | Es el mismo criterio que la HU-01; el prototipo se corrige cuando se actualice Figma. |

**Revisión del 14-nov (regla del proyecto: cero deuda técnica).** La primera versión de D17 dejaba una deuda técnica y un defecto residual. Las dos se corrigen antes del `db push`, en la misma migración, porque todavía no está aplicada:

1. **Valor vigente de la llave (corrige Y-1 e Y-2).** Para cada fila de `v_bitacora`, los cuatro campos de la llave (`instrumento`, `mercado`, `ejercicio`, `secuencia_evento`) muestran **el valor vigente en el momento de ese cambio**. Para cada campo se usa el primero que exista:
   - `valor_nuevo` de la propia fila;
   - `valor_anterior` de la propia fila (cubre el DELETE);
   - el valor del registro **anterior más reciente** de la misma calificación cuyo `valor_nuevo` contiene ese campo.

   Así queda bien el caso en que un UPDATE cambia el instrumento y uno posterior solo la descripción. El lookup vive en una función SQL `STABLE` con `SECURITY INVOKER`, y la reemplaza un índice completo `(calificacion_id, id)` en lugar del parcial. Descartamos agregar columnas a `bitacora`: es inalterable, así que las filas existentes no se pueden rellenar sin desactivar su protección.
2. **Números exactos sin lector propio (elimina la antigua DT-1).** La vista entrega `valor_anterior` y `valor_nuevo` como `jsonb`, después de pasarlos por una función SQL recursiva `IMMUTABLE` que convierte cada número JSON en un string con su texto exacto (`0.60000000` → `"0.60000000"`). La app recibe JSON estándar, sin `parseFloat` ni lector hecho a mano, y formatea los factores y montos como texto. Se elimina `leerJsonExacto`.

**No queda deuda técnica de la HU-03.**

### D18: tablero Kanban del proyecto · Decidida por el Tech Lead (14-nov-2026; informe §7.2)
**Contexto:** el informe elige Scrum con un tablero Kanban para el seguimiento diario, con las columnas Por hacer → En progreso → En revisión → Hecho, y menciona «Trello o Jira». El tablero nunca se armó. El seguimiento se ha hecho con encargos y auditorías en el repo. En la revisión del 12-nov, el docente preguntó qué herramienta usaba el equipo y quién organizaba el trabajo.

**Opciones:** (A) Trello; (B) Jira; (C) GitHub Projects en el mismo repositorio.

**Decisión:** (B) **Jira Cloud, plan Free** (gratis y sin plazo hasta 10 usuarios; el equipo son 3). Corrige la primera versión de esta D18, que había elegido (C). Razones:
- es la herramienta que nombra el informe, así que no hay desviación;
- su proyecto tipo Scrum trae sprints, épicas y puntos de historia de forma nativa;
- el Tech Lead lo actualiza a través del conector de Atlassian: cuando revisa un reporte del programador, mueve la tarjeta.

La trazabilidad con el código se logra poniendo la clave del issue en cada commit (p. ej. `NUAM-3`).

Estructura (proyecto Jira tipo Scrum, con el tablero configurado así):
- **Columnas (Status):** exactamente las del informe: Por hacer, En progreso, En revisión y Hecho. Límite WIP: 1 en *En progreso* por integrante (regla de una HU a la vez).
- **Ítems:** un *issue* por HU (HU-01 a HU-15). La HU-16 es Won't y queda fuera. Las tareas T1, T2, … de cada HU van como sub-issues o como lista de verificación.
- **Campos:** Épica (E1, E2), Sprint (iteraciones S2 13–27 nov, S3 30 nov–16 dic, S4 17–18 dic), MoSCoW, Puntos y Responsable.
- **Significado de las columnas:**
  - *En revisión* = la HU está cerrada técnicamente y espera la revisión de pares (D15);
  - *Hecho* = DoD completa, incluida la revisión de pares.
- **Carga inicial:**
  - HU-01, HU-02 y HU-03 van a *En revisión*;
  - HU-04 va a *Por hacer* en el S2;
  - las demás van al S3.
- **Honestidad:** en la descripción del tablero queda escrito que se creó el 14-nov y que el S1 y el S2 se cargaron hacia atrás. No se inventan fechas de movimiento.
- Desde ahora, cada commit referencia la clave Jira de su HU.

**Registro histórico (lo que ya se hizo también queda en el tablero).** Fuente: la Tabla 3 y la carta Gantt del Informe EV2, con las 25 tareas T00–T24.
- **Épicas:** solo E1 y E2, como en la Tabla 11. Los sprints S1 y S4 quedan sin épica, como dice el informe. No se crea una tercera épica.
- **Sprints con sus fechas reales:**
  - S1 (26 oct–12 nov), objetivo «Diagnóstico y EV1»: se carga y se **completa**;
  - S2 (13–27 nov) queda **activo**;
  - S3 y S4 quedan planificados.
- **Ítems:**
  - una **Historia** por HU (HU-01 a HU-15), con sus puntos, su MoSCoW y su número de tarea del cronograma (p. ej. HU-02 = T07);
  - las tareas internas T1, T2, T3 de la Tabla 17 van como **subtareas**;
  - las tareas del cronograma que no son HU (T00–T05, T10, T20–T24) van como **Tareas**;
  - la HU-16 queda en el backlog resuelta como «Won't», para que se vea la priorización.
- **Fechas:** *Start date* y *Due date* toman las fechas planificadas del cronograma, así la línea de tiempo de Jira reproduce la Gantt. La fecha real de término se registra en un comentario, con el commit o el documento que lo prueba (p. ej. «HU-02 cerrada técnicamente el 13-nov, commit 3814077, auditoría HU-02»).
- **Lo que Jira no permite falsear, no se falsea:** la fecha de creación de los ítems y la de cada movimiento serán las del 14-nov en adelante. La descripción del proyecto lo dice.
- **Ceremonias:** solo se registra lo que existió. La revisión del S1 es la retroalimentación del docente del 12-nov (`docs/00_fuentes/audio_docente_2026-11-12_transcripcion.md` y su auditoría). Las retrospectivas que no se hicieron no se inventan; la primera se hace al cerrar el S2.
- **Hallazgo honesto:** el S1 incluía «repositorio y tablero». El tablero no se hizo a tiempo, así que la tarea pasa del S1 al S2 y se cierra el 14-nov. Esto se lleva a la retrospectiva.
- **Responsable:** es quien hizo el trabajo realmente. Si difiere del responsable planificado en la Tabla 3, se anota en el ítem.

El detalle ítem por ítem está en `docs/03_construccion/tablero/carga_inicial.md`.

**Qué la cambiaría:** que el conector de Atlassian no se pueda autorizar o falle. En ese caso, el mismo tablero se arma en GitHub Projects, opción (C).

### D19: diseño de la administración de cuentas · Decidida por el Tech Lead (15-nov-2026; RF-15, RF-16, HU-04, D12)
**Contexto:** la HU-04 pide registrar y desactivar cuentas. El informe EV2 fija tres cosas: el registro público está cerrado, las cuentas se crean con la Edge Function `admin-crear-usuario` (porque crear un usuario en Auth exige la clave `service_role`, que nunca llega al navegador) y las cuentas se desactivan, no se borran. D12 además dejó comprometido para esta HU un botón del administrador para cerrar las sesiones de un usuario. Hoy la RLS ya permite al administrador (aal2) hacer `INSERT` en `usuarios` y `UPDATE` de `rol`, `corredor_id` y `activo`, y `mi_rol()` ya deja sin acceso a una cuenta inactiva.

**Decisiones:**
1. **Registrar (RF-15): Edge Function `admin-crear-usuario` con invitación por enlace.**
   - La función valida al que llama con **su propio token**: llama a `es_admin()`, que ya exige rol administrador, segundo factor (aal2) y sesión vigente.
   - Crea el usuario en Auth con `auth.admin.generateLink({ type: 'invite' })`, **sin contraseña**.
   - Inserta la fila de `usuarios` con el **cliente del administrador**, así la RLS `usuarios_insert` sigue siendo la que autoriza. Si ese INSERT falla, borra el usuario recién creado en Auth, para no dejar cuentas huérfanas.
   - Devuelve el enlace de activación **una sola vez**. El administrador lo entrega por un canal seguro.
   - Se descartan dos alternativas:
     - El correo de invitación de Supabase: su SMTP por defecto solo envía a los integrantes del proyecto.
     - Que el administrador fije la contraseña: conocería la clave del usuario.
2. **Activar la cuenta:** la nueva ruta pública `/activar-cuenta` recibe el enlace. El usuario define su contraseña con la política del informe (Tabla 17: 12 caracteres o más, con mayúsculas, minúsculas y números), la sesión del enlace se cierra y el usuario entra por el login normal, que incluye el consentimiento y, si es administrador, el segundo factor.
3. **Desactivar (RF-16): función SQL `admin_desactivar_usuario(p_usuario uuid)`.** Hace todo en una transacción:
   - exige `es_admin()`;
   - impide desactivarse a sí mismo y desactivar al último administrador activo;
   - pone `activo = false` y registra `desactivado_en` y `desactivado_por`;
   - borra las sesiones del usuario en `auth.sessions`, con lo que el token que ya tenía deja de servir (D10).

   No se banea en Auth: el usuario puede autenticarse, pero la app lo rechaza con «cuenta desactivada» y la RLS no le entrega nada. Es la regla «Cuentas inactivas» de la Tabla 17. La bitácora no se toca.
4. **Cerrar sesiones (cumple D12): función SQL `admin_cerrar_sesiones(p_usuario uuid)`.** Exige `es_admin()`, borra las sesiones del usuario en `auth.sessions` (la limpieza llega en cascada a `sesiones_actividad`) y devuelve cuántas cerró. Reemplaza el SQL manual del README.
5. **Superficie mínima:**
   - Se **revoca** el `UPDATE` directo sobre `usuarios` a `authenticated`: el estado de una cuenta solo cambia por las funciones de arriba.
   - Las dos funciones son `SECURITY DEFINER`, como `sesion_vigente()` y `registrar_actividad()`, porque tocan el esquema `auth`. Llevan `SET search_path = ''`, `REVOKE` a `PUBLIC` y `anon`, y la comprobación de administrador dentro de la propia función.
6. **Trazabilidad de cuentas:** `usuarios` suma `creado_por`, `desactivado_en` y `desactivado_por`. Una bitácora completa de cuentas no la pide ningún RF: la `bitacora` del informe es la de calificaciones.

**Fuera de alcance de HU-04 (no es deuda: ningún RF lo pide):** reactivar una cuenta y editar el rol o la corredora de una cuenta existente. Si el cliente lo pide, se agrega como historia nueva.

**Qué la cambiaría:** que el proyecto configure un SMTP propio. En ese caso la invitación se envía por correo y el enlace deja de mostrarse al administrador.

**Adenda del 15-nov: RUT de prueba inválidos.** El programador encontró RUT con el dígito verificador mal: 3 de las 4 cuentas (María `15.234.567-8`, Andrés `16.345.678-9` y Paula `13.567.890-1`) y las 2 corredoras (`76.000.001-1` y `76.000.002-2`). El Tech Lead recalculó los dígitos con módulo 11 y coinciden con lo reportado.

**Decisión:** opción (a). Se corrige **solo el dígito verificador**: María `-4`, Andrés `-8`, Paula `-2`, Corredora X `76.000.001-9` y Corredora Y `76.000.002-7`.
- La corrección va en la misma migración `_cuentas.sql`, como un `UPDATE` anterior a los CHECK. También se corrige en `supabase/seed.sql` y en `docs/02_diseno/sql/03_datos_prueba.sql`.
- El CHECK de RUT se aplica a `usuarios.rut` **y a `corredores.rut`**, con la misma función.
- No se usa `NOT VALID`: dejaría filas fuera de la regla, y eso sería deuda técnica.

Son datos de prueba ficticios. Si el prototipo o el informe muestran esos números, se anota como desviación de datos de ejemplo y no se rehace lo entregado.

**Adenda del 15-nov: contradicciones Z-1 a Z-7 de la auditoría HU-04.**

| # | Decisión | Por qué |
|---|---|---|
| Z-1 | **Se acepta.** La cuenta desactivada lee **solo su propia fila**, con `activo = false`, y nada más (0 filas en calificaciones, bitácora y otros usuarios). La RLS no cambia. | El error estaba en el encargo: la app necesita esa fila para decir «Tu cuenta está desactivada», y la Tabla 17 habla de no ver datos del negocio. |
| Z-2 | **Se acepta.** La regla del último administrador queda como protección ante concurrencia, con el bloqueo advisory, y se documenta como inalcanzable por un solo llamador. | Es un guardián barato y correcto. A4 prueba lo alcanzable. |
| Z-3 | **1 hora** (`otp_expiry = 3600`, sin cambio). | Más corto es más seguro. El «24 horas» del encargo era un supuesto que no estaba verificado. |
| Z-4 | **Se aprueban** los cambios de Auth de la §5.3 de la auditoría: mínimo 12, la *Redirect URL* `/activar-cuenta` y la *Site URL* `http://localhost:5173`. Los aplica el usuario en el dashboard. | Tabla 17 y README. |
| Z-5 | **Se cambia el enlace a `token_hash` + `verifyOtp`.** La función devuelve `/activar-cuenta?token_hash=…&type=invite` y la página verifica **solo cuando la persona pulsa «Activar mi cuenta»**, no al cargar. | Es el patrón que Supabase recomienda contra la vista previa de los chats, que consumiría el enlace. Modifica el punto 1 de D19 sin cambiar su intención. |
| Z-6 | **Opción (b).** Camila hace el ajuste local por la API **con su propio inicio de sesión**. El script, como los de `test:api`, lee sus credenciales de `app/.env.test.local`; el usuario las escribe ahí y nadie más las maneja. Se corre con el navegador de Camila cerrado (sesión única, D12). | Prueba el escenario 2 de punta a punta sin adelantar HU-08 ni desactivar a María, que las pruebas siguen necesitando. |
| Z-7 | **Se mantiene lo implementado:** «Registrar usuario» (el verbo de la HU), roles neutros, «Bolsa» y sin «Activar», «Editar» ni «Segundo factor» (fuera de alcance según D19). La persona de M1 y M2 pasa a llamarse **Camila Reyes**, como en el prototipo. El resto se anota como desviación del prototipo. | Lenguaje de la HU y alcance de D19. |

**Defecto adicional encontrado en la revisión (se corrige):** `rut_valido()` solo acepta RUT de 7 u 8 dígitos (`^[1-9][0-9]?\.`) y rechaza RUT válidos menores de 1.000.000 (p. ej. `999.999-K`). Se amplía a `^[1-9][0-9]{0,2}(\.[0-9]{3}){1,2}-[0-9K]$` y se agregan pruebas para ese caso.

### D20: brechas entre el informe EV2 y el proyecto · Decidida por el Tech Lead (15-nov-2026; T05, matriz OWASP)

**Contexto.** Al redactar el plan de pruebas y la matriz OWASP (`56a7c53`) el programador encontró que el Informe EV2 promete controles que el proyecto no tiene o no demuestra. Regla aplicada: cero deuda técnica, así que lo que el informe promete se implementa; solo se corrige el texto del informe cuando cumplir la promesa empeora la seguridad.

| # | Brecha | Decisión |
|---|---|---|
| G-1 | La matriz cita «Informe Diagnóstico §8.3», que solo existe en el borrador antiguo. | Se cita el informe vigente: **§4.4, Tabla 19**. |
| G-2 | A03: la prueba de «texto malicioso rechazado» quedó en el script de Docker y se rechazaba por largo, no por parametrización. | **Se implementa ahora**: prueba en `pruebas_nube.sql` y en la API real con cargas de inyección SQL **dentro del largo permitido**, que se guardan literalmente y no alteran nada. |
| G-3 | El informe dice que S0 (`db:test`) corre en el CI; no corre porque necesita credenciales de administración de la nube. | **No se ponen credenciales de la nube en GitHub.** El token de Supabase da control total de la cuenta; ponerlo en un tercero empeora A05/A07. `db:test` se ejecuta contra la nube en cada cierre de HU y queda en la auditoría. Se **corrige el texto del informe EV2** (T10). |
| G-4 | Dependabot prometido y no configurado. | **Se implementa**: `.github/dependabot.yml` para npm (raíz y `app/`) y GitHub Actions. |
| G-5 | Escaneo de secretos prometido; el repositorio es privado y el escaneo nativo de GitHub no está disponible en el plan gratuito. | **Se implementa con gitleaks en el CI**, sobre el historial completo. |
| G-6 | El informe nombra la regla de ESLint `react/no-danger`; el proyecto usa oxlint y no la tiene activa. | **Se activa `react/no-danger` en oxlint** y el informe pasa a nombrar oxlint. |
| G-7 | No está definido cómo acceden los revisores de pares a las cuentas de prueba. | **Las credenciales no salen del `.env.test.local` del dueño.** Los revisores corren solos lo que no necesita credenciales (código, `npm test`, lint, typecheck, build). Las pruebas con credenciales (`db:test`, `test:api` y las manuales) se hacen en una **sesión guiada**: las ejecuta el dueño mientras el revisor observa y verifica. |
| G-8 | La auditoría de HU-01 dice «Cerrada». | Se corrige a «cerrada técnicamente (D15)», como las demás. |

CSP queda **planificada en T20** (la define el servidor de despliegue de Docker): pertenece a otra tarea por alcance y no es deuda.

**Adenda G-9 (16-nov-2026): versión del Informe Diagnóstico.** En la EV1 se entregó al docente una versión anterior del Informe Diagnóstico (26 páginas). En esa versión, la tabla de riesgos OWASP era la Tabla 18 y la bitácora se describía con **hash encadenado** (RNF-05 y A08). El usuario confirmó que esa versión quedó reemplazada por la que está en el repositorio (`Informe_Diagnostico_nuam_ready.docx` y `_v2.pdf`): ahí la tabla de riesgos es la **Tabla 19** y la bitácora solo se define como **inalterable** (RNF-05, escenario 2). **El proyecto se basa en la versión del repositorio.** La bitácora inalterable se implementa con triggers y `REVOKE` (HU-03), sin hash encadenado, y no es deuda. Como el docente evaluó la versión anterior, **el informe EV2 (T10) debe decir explícitamente** que el diagnóstico se actualizó y que la bitácora pasó de hash encadenado a inalterabilidad por triggers y permisos. Así no se lee como una omisión.

**Adenda G-10 (19-nov-2026): correcciones al informe EV2 (T10) y regla de capas.** Se aplicaron al `.docx` del informe EV2 las correcciones G-3 (S0 se corre al cerrar cada HU, no en el CI), G-5 (gitleaks reemplaza al escaneo de secretos de GitHub, y la clave secreta vive solo en los secretos de la Edge Function), G-6 (oxlint en vez de ESLint) y G-9 (párrafo sobre la versión del diagnóstico). G-1 no aplicaba al informe: ya citaba la Tabla 19. Al revisarlo apareció una brecha nueva en §2.3, Figura 7: el informe promete que **las páginas no acceden a la base directamente y que una regla de lint lo controla**. Hoy tres páginas (`ActivarCuentaPage`, `BitacoraPage`, `CalificacionesPage`) importan `lib/supabase` y no hay regla que lo impida. **Decisión: se implementa**, porque mejora la arquitectura. Las llamadas pasan a los módulos de datos y oxlint prohíbe importar `lib/supabase` desde `src/paginas/` (con `no-restricted-imports` o equivalente). El párrafo de §2.3 ya describe el estado final: `lib/supabase.ts`, migraciones con marca de tiempo, `pruebas_nube.sql` y el respaldo en T20. El encargo debe estar terminado antes de entregar la EV2 (27-nov).

### D21: acceso de Matías Soto al proyecto Supabase · Decidida por el Tech Lead (16-nov-2026; pedido del usuario, D15, D20 G-7)

**Contexto.** El usuario quiere delegarle trabajo a Matías Soto y que vea los datos reales del proyecto en la nube. Se mantiene **una HU a la vez** para todo el equipo: Matías no abre una HU en paralelo. Su trabajo es revisar y probar lo que está en curso y preparar la siguiente HU de su plan. Hoy eso es la revisión de pares de HU-02 y HU-03 (D15).

**Hecho verificado (documentación de Supabase, 16-nov).** El rol de organización *Read-Only* existe solo en los planes Team y Enterprise. En el plan gratuito, el rol más bajo es **Developer**. Ese rol tiene acceso al contenido del proyecto (Table Editor, SQL Editor, Auth y Storage) y puede ver las claves de la API, incluida la `service_role`, pero no puede cambiar la configuración del proyecto.

| # | Tema | Decisión |
|---|---|---|
| A-1 | Rol | Matías entra como miembro de la organización con rol **Developer**, nunca *Administrator* ni *Owner*. La invitación la hace el dueño desde el panel (*Organization settings → Team*). |
| A-2 | Cuenta | Usa su propia cuenta de Supabase con **MFA activado** antes de aceptar la invitación. Nunca se comparte una cuenta, una contraseña ni un token. |
| A-3 | Uso permitido | Leer datos y esquema en el panel (Table Editor y SQL Editor, **solo `SELECT`**) y revisar los logs y los Advisors. |
| A-4 | Uso prohibido | Escribir datos o esquema desde el panel. Copiar, mostrar o usar la `service_role`, la contraseña de la base de datos o los secretos de las Edge Functions. Ejecutar `db push`, `functions deploy` o cambiar la configuración de Auth. Todo cambio se hace con migraciones en una rama, se revisa en una pull request y lo aplica el dueño con el OK del Tech Lead. |
| A-5 | App | Además tiene su propia cuenta en la app, creada por el admin desde HU-04 con un rol distinto de admin. Él la activa y configura su TOTP. |
| A-6 | Credenciales de prueba | No cambia D20 G-7: las contraseñas y los TOTP de los usuarios de prueba siguen solo en el `.env.test.local` del dueño. `db:test` y `test:api` se corren en una sesión guiada. |
| A-7 | Retiro | Al cierre del ramo (EV4), o si se incumple A-4, el dueño lo quita de la organización y rota la `service_role` y la contraseña de la base de datos. |

**Riesgo aceptado por el usuario.** El rol Developer permite técnicamente escribir datos y ver la `service_role`. Las reglas A-3 y A-4 son un acuerdo de equipo: la plataforma no las impone en el plan gratuito. Si se pasa al plan Team, Matías se cambia a *Read-Only*. Esto es un límite de la plataforma, no deuda técnica.

### D22: diseño de la consulta de calificaciones y adelanto de la HU-05 · Decidida por el Tech Lead (22-nov-2026; RF-03, RNF-07, HU-05, D6, D14)

**Contexto.** En Jira, HU-01 a HU-04 están en *Hecho* y del S2 solo queda el informe EV2 (NUAM-15), que el usuario entrega y defiende el 27-nov. El equipo tiene capacidad libre. La HU-05 es la primera historia del S3 (T12, 30-nov a 2-dic) y la grilla que construye la reutilizan HU-06 a HU-09.

**Verificado en la base (22-nov).**
- `v_calificaciones_vigentes` ya da la prioridad de la versión local (D14).
- `fecha_pago` sale como texto `DD-MM-YYYY`, así que no sirve para ordenar.
- `calificaciones` no está en la publicación `supabase_realtime`.
- El catálogo `mercados` tiene solo `AC`.
- `ejercicio` admite de 2000 a 2100.

| # | Tema | Decisión |
|---|---|---|
| C-1 | Sprint | La HU-05 **sigue siendo del Sprint 3** (E2). Se adelanta su inicio al 22-nov por capacidad libre. En Jira queda en el S3 y pasa a *En progreso* con un comentario que lo explica. Una HU a la vez: ninguna otra HU de la E2 parte hasta que la HU-05 esté en *Hecho*. La defensa del 27-nov tiene prioridad sobre la HU-05. |
| C-2 | Fuente de la grilla | **`v_calificaciones_vigentes`** (escenario 2: el analista ve su versión local y no la oficial). No se crea otra vista. La matriz RLS no cambia. |
| C-3 | Orden | Una migración agrega **al final** de `v_calificaciones_vigentes` la columna `fecha_pago_orden date` (la `fecha_pago` real). Se usa `CREATE OR REPLACE`, que solo permite agregar columnas al final. La vista sigue `security_invoker`. Orden fijo: ejercicio descendente, mercado, instrumento, `fecha_pago_orden`, secuencia y `id`; el `id` va al final para que la paginación sea estable. |
| C-4 | Filtros | **Mercado:** las opciones salen de la tabla `mercados`, sin códigos escritos en el código; por defecto `AC`. **Origen:** Todos, Sistema, Manual o Archivo (HU-09 y hallazgo del prototipo); por defecto Todos. **Período:** el ejercicio comercial, del año actual a 2000; por defecto el **año actual − 1**, que es el que se declara en la DJ 1949 de la temporada. Los filtros se aplican al pulsar **Buscar**. **Limpiar** vuelve a esos valores por defecto y busca de nuevo (escenario 3). |
| C-5 | Paginación | En el servidor, con `range()`, 50 filas por página y `count: 'exact'`. Criterio del informe (R4): la primera página en menos de 1 s con 10.000 filas. Si no se cumple, se reporta con la medición; no se cambia el conteo por cuenta propia. |
| C-6 | Columnas | Ejercicio, mercado, instrumento, fecha de pago, descripción, secuencia, ISFUT, origen, factor de actualización y F8 a F37. Los factores llevan 8 decimales con coma (RNF-07), en un formateador `app/src/lib/formato.ts` con pruebas. El encabezado muestra el número de la columna y su nombre oficial de `columnas_sii` (D6). El auditor ve además la **corredora** («Bolsa» si es oficial). La columna Instrumento queda fija al desplazarse en horizontal. |
| C-7 | Realtime | Se agrega `calificaciones` a `supabase_realtime`. La grilla se suscribe a `postgres_changes` y, ante un cambio, vuelve a pedir la página actual (con 500 ms de espera para agrupar cambios), sin perder los filtros ni la página, y lo anuncia con `aria-live`. Realtime aplica la RLS del que se suscribe: un analista no recibe cambios de otra corredora, y eso se prueba. |
| C-8 | Alcance | La HU-05 incluye la columna y el filtro de origen porque el escenario 1 los exige. **No incluye** el detalle del origen (HU-09) ni las acciones de ingresar, modificar, eliminar o copiar (HU-06 a HU-10): no se muestran botones deshabilitados. El inicio provisorio de HU-01 (`resumen.ts`) se reemplaza; si queda sin uso, se borra junto con su prueba, verificando que el aislamiento de HU-01 sigue probado por las pruebas de la grilla. |
| C-9 | Celular | Se respeta la Figura 14 del informe en lo que corresponde a esta HU: en pantallas angostas, los filtros van en una hoja que sube desde abajo y la grilla se desplaza en horizontal con el instrumento fijo. La vista de detalle por fila del prototipo queda para HU-08 y se anota como desviación. |

**Qué la cambiaría:** que el cliente defina los códigos de CFI y Fondos Mutuos (Anexo A, n.° 8). Esos mercados aparecerán en el filtro cuando existan en el catálogo, sin tocar el código.

**Adenda del 22-nov: C-7 cambia de *Postgres Changes* a *Broadcast* privado.** En la revisión de la migración `20261122150000_consulta_calificaciones.sql`, antes del `db push`, el Tech Lead verificó en la documentación de Supabase (Realtime, «Receiving old records») que **la RLS no se aplica a los eventos `DELETE`**. Esos eventos se envían a todos los suscriptores de la tabla con la llave primaria, incluido quien se suscribe solo con la clave publicable, sin iniciar sesión. Con `calificaciones` en `supabase_realtime`, Andrés (Corredora Y), o cualquiera sin cuenta, recibiría el `id` y el momento de cada eliminación de la Corredora X. Es una fuga pequeña, pero contradice C-7 y el aislamiento de HU-02, así que no se acepta (cero deuda).

| # | Decisión |
|---|---|
| C-7a | **`calificaciones` no entra a `supabase_realtime`.** Se quita el `ALTER PUBLICATION` de la migración antes de aplicarla. |
| C-7b | **Un trigger** `AFTER INSERT OR UPDATE OR DELETE` en `calificaciones` llama a `realtime.send()` con un mensaje **privado** (`private => true`). El contenido es mínimo: `{ "op": TG_OP, "id": … }`, sin datos del negocio. El tema depende de la fila: `calificaciones:oficial` si `corredor_id` es nulo, y `calificaciones:corredor:<corredor_id>` si no. La función del trigger es `SECURITY DEFINER` con `SET search_path = ''`, `REVOKE` a `PUBLIC`, `anon` y `authenticated`, y nombres calificados. Si el envío falla, no debe abortar la transacción del negocio. |
| C-7c | **RLS en `realtime.messages`**, solo `SELECT` para `authenticated`: `calificaciones:oficial` para cualquier usuario activo (`mi_rol()` no nulo); `calificaciones:corredor:<n>` solo si `n = mi_corredor()` o si es auditor. Nadie puede publicar desde el cliente: no hay política de `INSERT`. `anon` no tiene política. Es una política nueva en el esquema `realtime`; la matriz RLS de las tablas del negocio no cambia y se documenta en la auditoría. |
| C-7d | **El cliente** se une con `supabase.channel(tema, { config: { private: true } })`, llama antes a `realtime.setAuth()` y, ante cualquier mensaje, vuelve a pedir la página actual como dice C-7. El analista se une a `oficial` y a su corredora; el administrador, solo a `oficial`; el auditor, a `oficial` y a cada corredora del catálogo. |

**Qué la cambiaría:** que Supabase aplique la RLS a los `DELETE` de *Postgres Changes*.

**Adenda del 22-nov (noche): contradicciones Z-1 a Z-7 de la auditoría HU-05.** El Tech Lead revisó los commits `b9d285b`, `e2adb3e` y `2dbee04` y los dos `EXPLAIN ANALYZE` de la evidencia.

| # | Decisión | Por qué |
|---|---|---|
| Z-1 | **Se corrige con una migración nueva, por pivote por fila (`LEFT JOIN LATERAL`).** Primera opción: **redefinir `v_grilla_calificaciones`** con `CREATE OR REPLACE`, mismas columnas, mismo orden, mismos tipos y `security_invoker`. `v_calificaciones_vigentes` no cambia y la mejora llega a las dos vistas. Solo si R4 no baja de 1 s así, se redefine `v_calificaciones_vigentes` sin depender de la grilla, como propone el programador. En ambos casos: ensayo revertido, G1 a G4, R4 con conteo y página, y advisors, antes de pedir el `db push`. | El informe (§2.3, Código 1) describe `v_grilla_calificaciones` como la vista que junta los factores. Corregirla en su origen mantiene el informe verdadero y evita dejar una vista lenta sin usar. La alternativa medida bajó de ~1.200 ms a ~21 ms con las mismas filas y la misma RLS. |
| Z-2 | **Se acepta.** Tabla semántica y `<dialog>` nativo, sin dependencias nuevas. | Es lo que pedía el encargo si una `<table>` cumplía. La skill no está en el entorno; se anota en la auditoría. |
| Z-3 | **Se cambia a redondeo** (`roundingMode: 'halfExpand'`, el valor por defecto de `Intl`) en `lib/formato.ts`. | Antes de HU-05, la bitácora redondeaba; truncar cambia en silencio el comportamiento de HU-03. D1 y el plan de pruebas (HU-07) dicen «9 decimales se redondean a 8». La base guarda `NUMERIC(18,8)`, así que en la práctica no llegan 9 decimales, y el redondeo solo protege contra entradas fuera de la base. |
| Z-4 | **Se acepta `AC` por defecto**, con una salvaguarda: si `AC` no está en el catálogo, el valor por defecto es el primer mercado del catálogo. | D22 C-4 fija `AC`. La salvaguarda evita un filtro vacío si cambia el catálogo. |
| Z-5 | **Se acepta**: 4 registros de bitácora por ejecución de G7, documentados. | La bitácora es inalterable; probar el `DELETE` exige crear y borrar un ajuste. |
| Z-6 | **Se acepta**: el auditor se suscribe a las corredoras que existen al abrir la pantalla, y una corredora nueva aparece al volver a entrar. Va como limitación conocida en el manual. | Crear una corredora es una operación rara del administrador, y la grilla igual se actualiza al buscar. |
| Z-7 | **Entra obligatoriamente al encargo de HU-11**: el aviso de una carga masiva debe ser **uno por sentencia y tema** (trigger `FOR EACH STATEMENT` con tablas de transición), no uno por fila. Dato medido: 10.000 filas en 28,3 s con 10.000 avisos. En la HU-05 no hay carga masiva, así que no es deuda de esta HU. | La HU-11 es la que inserta en bloque. Allí se diseña con su prueba de rendimiento (grabado en menos de 60 s). |

**Z-8 (23-nov): privilegios de más en las vistas.** Verificado por el Tech Lead en la nube: `authenticated` tiene `SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER` en **`v_calificaciones_vigentes` (HU-02)** y también en **`v_bitacora` (HU-03)**. El programador reportó solo la primera. `v_grilla_calificaciones` tiene solo `SELECT` y `anon` no tiene nada en ninguna. Viene de los privilegios por defecto del esquema `public` en Supabase. Hoy no hay explotación: las vistas son `security_invoker` y las tablas de debajo tienen RLS, `REVOKE` y triggers que impiden modificar la bitácora. Aun así, no cumple el mínimo privilegio (A01) y se corrige ahora, dentro de la HU-05 (cero deuda).
- Migración nueva: `REVOKE ALL` sobre las dos vistas a `authenticated`, `anon` y `PUBLIC`, y `GRANT SELECT` solo a `authenticated`.
- Prueba nueva en `pruebas_nube.sql` que recorre **todas las vistas del esquema `public`**: `authenticated` debe tener solo `SELECT` y `anon` nada. Así, una vista futura con privilegios de más hace fallar `db:test`.
- No se cambian los privilegios por defecto del esquema, porque Supabase los administra. La prueba es la barrera.

**Z-9 (23-nov): defecto encontrado por el usuario en M1.** El nombre oficial de F8 se vio una vez y después no volvió a aparecer. Causa (revisada en `CalificacionesPage.tsx`): el nombre depende solo del atributo nativo `title`, que además está duplicado en el `<th>` y en el `<abbr>`. El navegador decide cuándo muestra ese globo: no lo vuelve a mostrar si el puntero no sale del todo, no funciona con el teclado ni en pantallas táctiles, y no lo leen bien los lectores de pantalla. Eso incumple RNF-07 y la accesibilidad del encargo. **Se corrige en la HU-05:**
- Un **componente propio de ayuda emergente** (`<Ayuda>`), sin dependencias nuevas. Se abre al pasar el puntero, con el foco del teclado y con un toque en pantallas táctiles, y se cierra con `Esc` o al salir. Usa `role="tooltip"` y `aria-describedby`, y debe poder **mostrarse cuantas veces se quiera**.
- Se usa en los encabezados F8 a F37 y en los textos recortados (descripción y corredora), que hoy también dependen de `title`. Se quitan los `title` duplicados.
- Pruebas: una unitaria del componente (abre, cierra y vuelve a abrir con puntero, teclado y toque) y repetir el paso 3 de M1 en escritorio y en la emulación de celular.

**Z-10 (23-nov): evidencia de M1 a M3, a pedido del usuario.** El usuario hizo M1 a M3 sin tomar capturas: M2 y M3 pasaron, y en M1 encontró el defecto Z-9. Pidió que el programador inicie sesión y tome las capturas. **Se acepta con estas condiciones**, compatibles con D20 G-7:
- Las capturas se toman con un script o con el navegador integrado, que lee las credenciales **solo desde `app/.env.test.local`**, como `test:api`. Las contraseñas no se muestran, no se escriben en el chat, no van en los registros ni en un commit, y no salen del archivo.
- Inicio de sesión real por la pantalla de login. Nada de tokens copiados ni `service_role`. Una cuenta a la vez, con cierre de sesión al terminar, y al final se verifica que no queden sesiones.
- Las capturas se toman **después** de corregir Z-9 y de aplicar Z-8, sobre la versión final.
- La auditoría registra que M2 y M3 los verificó el usuario el 23-nov sin capturas, y que las capturas las tomó el programador por pedido del usuario. El paso 3 de M1 lo vuelve a comprobar el usuario.

**Partición de `realtime.messages`:** se acepta que G4 avise en claro si falta la partición del día. Realtime la crea mientras está activo; está documentado en el README.

### D23: diseño del ingreso por montos · Decidida por el Tech Lead (23-nov-2026; RF-04, RF-05, RNF-02, RNF-09, HU-06)

**Contexto.** La HU-05 está cerrada técnicamente (D22) y la HU-06 es la siguiente de la ruta crítica del Sprint 3 (T11 → T13). Sigue la regla de una HU a la vez. Escenarios del informe diagnóstico:
1. Cálculo correcto con el ejemplo del HDU: F8 0,52277431, F9 0,17400052 y F11 0,30322517.
2. Montos 8 a 19 en cero: se informa y no se habilita Grabar.
3. Instrumento no inscrito: secuencia mayor a 10.000 que no se repite (RF-04).

**Verificado en la base (23-nov).**
- `calcular_factores(jsonb)` e `ingresar_por_montos(jsonb, jsonb)` ya existen. Son `SECURITY INVOKER`, con `search_path=public`, ejecutables por `authenticated` y no por `anon`.
- `seq_evento_no_inscrito` parte en 100.000.809.
- La RLS `calif_insert` exige analista de su corredora o administrador con aal2, y `instr_insert` deja al analista crear instrumentos no inscritos.
- `ingresar_por_montos` no valida su entrada. Un campo vacío o mal escrito termina en errores técnicos de PostgreSQL (`22P02`, `23502`, `23505`).
- Si el instrumento ya existe pero no está inscrito, la función usa la secuencia que manda el cliente en vez de asignarla.
- La función no exige que el mercado tenga `calculo_automatico`, ni que quien llama sea analista.

| # | Tema | Decisión |
|---|---|---|
| M-1 | Quién | Solo el **analista**, para su corredora. La función exige `es_analista()` y, si no, responde `42501`. La corredora sale del usuario de la sesión, nunca de la cabecera. La versión oficial la publica el administrador en HU-14. |
| M-2 | Cálculo | Siempre en la base (RNF-02, RNF-09). **Calcular** llama a `calcular_factores` por RPC y muestra los 30 factores. **Grabar** llama a `ingresar_por_montos`, que vuelve a calcular dentro de la misma transacción. JavaScript no calcula factores, ni siquiera como vista previa. |
| M-3 | Validación en la base | Una migración endurece las dos funciones con `CREATE OR REPLACE`, la misma firma y sin cambiar `SECURITY INVOKER`. Ambas usan una función auxiliar `validar_montos(jsonb)`. Cada rechazo lleva un código propio con prefijo (`CABECERA_INCOMPLETA:<campo>`, `MERCADO_SIN_CALCULO`, `MONTO_INVALIDO:<columna>`, `INSTRUMENTO_OTRO_MERCADO`, `CALIFICACION_DUPLICADA`), y el módulo de datos lo traduce a un mensaje humano. Reglas: <br>• Cabecera obligatoria: mercado, ejercicio (de 2000 al año actual), instrumento (`^[A-Z0-9]{1,20}$`, en mayúsculas), fecha de pago `DD-MM-YYYY` válida y descripción (largo de la tabla). <br>• ISFUT es opcional y por defecto `false`. El factor de actualización es opcional, ≥ 0 y con 8 decimales como máximo. <br>• El mercado debe existir y tener `calculo_automatico = true`. <br>• Los montos van solo en las claves 8 a 37, como texto decimal ≥ 0, con 8 decimales como máximo y dentro de `NUMERIC(18,8)`. Una clave ausente vale 0. |
| M-4 | Secuencia (RF-04) | Si el instrumento **no está inscrito**, sea nuevo o registrado antes por un analista, la secuencia **siempre** la asigna `seq_evento_no_inscrito` (mayor a 10.000 y sin repetirse) y se ignora la que mande el cliente. Si está inscrito, la secuencia la ingresa el analista (entero > 0). Un instrumento existente de otro mercado se rechaza. Una llave de negocio repetida responde `CALIFICACION_DUPLICADA` en vez del `23505`. |
| M-5 | Pantalla | Ruta `/calificaciones/nueva`, solo para el analista (`SoloRoles ['analista']`). La grilla de la HU-05 muestra el botón **«Ingresar calificación»** solo al analista. Formulario: cabecera, los montos de las columnas 8 a 37 con su nombre oficial (`<Ayuda>` de la HU-05), **Calcular** y la tabla de factores. **Grabar** se habilita solo después de un Calcular exitoso, y cualquier cambio en la cabecera o en los montos lo vuelve a deshabilitar. Si es un instrumento no inscrito, el campo secuencia dice «Se asigna al grabar» y no se edita. Al grabar, vuelve a la grilla con el aviso «Calificación grabada · secuencia N», y Realtime la actualiza. Prototipo: pantallas 08 a 10 y 12, y Figura 11. Sin pestaña de factores (HU-07). |
| M-6 | Números | Los montos se escriben en formato chileno (`192.770.580` o `1.234,5`) y se convierten a **texto decimal exacto** (`"192770580"`) **sin pasar por `Number`**, para no perder precisión (RNF-02). Los factores se muestran con `lib/formato.ts` (8 decimales con coma). |
| M-7 | Catálogo | Un instrumento no inscrito creado por un analista queda en `instrumentos` con `inscrito = false` y visible para todos, como dice RF-04. La inscripción oficial es tarea del administrador y queda fuera de esta HU. |

**Adenda del 23-nov: códigos nuevos en la migración `20261123180000_ingreso_por_montos.sql`.** El Tech Lead revisó la migración antes del `db push`.

| # | Decisión | Por qué |
|---|---|---|
| Z-1 | **Se acepta `FACTOR_FUERA_DE_RANGO:<columna>`.** Un monto de las columnas 20 a 37 mayor que la suma de las columnas 8 a 19 daría un factor mayor que 1, que la tabla rechaza (`factores_factor_check`, entre 0 y 1). Se rechaza antes de grabar, con un mensaje que indica la columna. | Sin este código, el cliente recibiría un `23514` técnico. La regla de 0 a 1 es la del informe (Tipos exactos, RNF-02). |
| Z-2 | **Se acepta `SOLO_ANALISTA`** como prefijo del `42501` de D23 M-1. | Permite que el módulo de datos muestre un mensaje claro. El código SQL sigue siendo `42501`. |

Verificado además:
- Los largos coinciden con la tabla (descripción 200, instrumento 20, nombre del instrumento 120).
- Un rechazo posterior al registro de un instrumento nuevo deshace todo, porque la RPC es una sola transacción. Los números consumidos de `seq_evento_no_inscrito` dejan huecos, pero no se repiten (RF-04 se cumple).

**Adenda del 23-nov (noche): contradicciones Z-1 a Z-7 de la auditoría HU-06.** El Tech Lead revisó los commits `882beec` a `70f7d3f`. Repitió lint, tipos, `npm test` (207/207) y el build, y verificó en la nube las tres funciones (`SECURITY INVOKER`, `search_path=public`, `anon` sin `EXECUTE`), la calificación `70876` (Manual, Corredora X, secuencia 100000897, 30 factores con F8 0,52277431, F9 0,17400052 y F11 0,30322517) y 0 sesiones abiertas.

| # | Decisión | Por qué |
|---|---|---|
| Z-1 | **Se acepta.** El instrumento con inyección se rechaza (`CABECERA_INCOMPLETA:instrumento`) y la inyección se sigue probando en la descripción, que se guarda tal cual. D20 G-2 queda cubierta. | D23 M-3 es más estricta que D20 G-2: rechazar es más seguro que guardar. Lo que G-2 exige es que no se arme SQL con el texto, y eso se sigue probando. |
| Z-2 | Informativa. Prefijo `HU06-` en `pruebas_nube.sql`. | Evita choques de nombres con las pruebas I1 a I3 de inyección. |
| Z-3 | **Se acepta** `CABECERA_INCOMPLETA:<campo>` también para un campo **inválido**. El código significa «el campo `<campo>` de la cabecera falta o no es válido». No se crea `CABECERA_INVALIDA`. | El usuario ve el mensaje del campo, no el código. Renombrarlo exigiría otra migración sin ningún cambio para el usuario. |
| Z-4 | **Se acepta** que `validar_montos` reciba números JSON además de texto. La app siempre manda texto (M-6). | `jsonb` guarda los números como `numeric` exacto y luego se aplica la misma expresión regular de 10 enteros y 8 decimales. La pérdida de precisión de M-6 está en JavaScript, no en la base. |
| Z-5 | **Se acepta.** Grabar se vuelve a habilitar si el formulario vuelve exactamente a los valores calculados. | M-5 busca que nunca se grabe un cálculo que no corresponda al formulario. La firma del formulario lo asegura, que era la intención de la regla. |
| Z-6 | Informativa. Sin librerías: componentes nativos. | Igual que la HU-05. |
| Z-7 | **Se corrige antes del cierre.** En la sección de montos, `<Ayuda>` deja de ser una parada de tabulación (`tabIndex=-1` o una prop equivalente): el nombre oficial sigue al pasar el mouse o tocar, y el `input` lo anuncia con `aria-describedby` (nombre de la columna y, si hay, el error). La tabla de factores mantiene `<Ayuda>` enfocable. | 30 paradas extra duplican el recorrido con teclado de un formulario que se llena con teclado. Con `aria-describedby`, el lector de pantalla anuncia el nombre al entrar al campo, así que no se pierde información. |

**Otro hallazgo del Tech Lead (H-5, se corrige antes del cierre):** en la captura M1 la tabla «Factores calculados» no ocupa todo el ancho de su tarjeta y deja una franja vacía a la derecha del encabezado. **Corrección:** la tabla ocupa el 100 % del ancho, o bien el sobrante queda dentro del contenedor con desplazamiento. Además, como M1 a M3 abrieron el formulario por la URL, se agrega **M4**: María entra por el botón «Ingresar calificación» de la grilla, repite los montos del HDU con otro instrumento y pulsa **Calcular**, sin Grabar. Se toman dos capturas: la tabla corregida y el recorrido con Tab por la sección de montos.

**Fuera de alcance (no es deuda; son otras HU):** el ingreso directo de factores (HU-07), modificar y eliminar (HU-08), copiar (HU-10) y la publicación oficial (HU-14).

### D24: diseño del ingreso directo de factores · Decidida por el Tech Lead (25-nov-2026; RF-06, D1, RNF-02, HU-07)

**Contexto.** La HU-06 está cerrada técnicamente y subida (`e079cf7`, CI en verde). La HU-07 es la siguiente del Sprint 3 (T14). Sigue la regla de una HU a la vez. Del informe diagnóstico:
- *«Como analista tributario, quiero editar los factores calculados o ingresarlos directamente, para reflejar una calificación que ya tengo validada.»*
- Escenarios:
  1. Factores 8 al 16 que suman 1,00000000: se graban con origen «Manual».
  2. Factores 8 al 16 que suman 1,05000000: se muestra un error y no se puede grabar.
  3. Un factor con nueve decimales se redondea a ocho al salir del campo.
- RF-06: *«validando que la suma de los factores 8 al 16 no supere uno»*.
- Tareas del informe:
  - T1: validación de la suma en la base (NUAM-53);
  - T2: pestaña de factores con redondeo a ocho decimales (NUAM-54).

**Verificado en la base (25-nov).**
- La suma ya se valida en la base: el trigger diferido `ct_validar_suma_factores` (`AFTER INSERT OR UPDATE` en `factores`, columnas 8 a 16, solo las que tienen `en_suma_validacion`) responde `23514` con el mensaje `SUMA_FACTORES: …` si la suma supera 1. El rango 0 a 1 lo controla `factores_factor_check`. P3 ya prueba ambas cosas.
- No existe una RPC para ingresar factores directamente; solo `ingresar_por_montos` (HU-06) y `ajustar_calificacion_oficial` (ajuste de una oficial).
- En `factores`, `monto` acepta null.
- Solo existen los esquemas de Supabase y `public`; la API expone `public` y `graphql_public`.

| # | Tema | Decisión |
|---|---|---|
| F-1 | Alcance | La HU-07 agrega una **pestaña «Factores»** al formulario de la HU-06 (`/calificaciones/nueva`), con dos usos: (a) **ingresar** los factores 8 a 37 directamente y (b) **corregir** los factores calculados en la pestaña «Montos». Siempre crea una calificación **nueva**. Editar una calificación ya grabada es la HU-08, y la carga por archivo es la HU-11. |
| F-2 | Una sola lógica de cabecera | La validación de la cabecera, la creación del instrumento no inscrito, la secuencia (D23 M-4) y la llave duplicada se sacan de `ingresar_por_montos` a una función compartida `privado.preparar_calificacion(p_cabecera jsonb, p_exige_calculo boolean)`. Vive en un esquema nuevo **`privado`**, que la API **no** expone, y es `SECURITY INVOKER` con `search_path=public`. Se dan `USAGE` del esquema y `EXECUTE` a `authenticated` (lo exige la cadena INVOKER) y se revoca a `PUBLIC` y `anon`. `ingresar_por_montos` la usa **sin cambiar su firma ni su comportamiento**: los códigos, mensajes y pruebas HU06-I1 a I5 deben seguir iguales. No se duplica código. |
| F-3 | RPC nueva | `ingresar_por_factores(p_cabecera jsonb, p_factores jsonb) RETURNS bigint`, con `SECURITY INVOKER` y `search_path=public`. Se revoca a `PUBLIC` y `anon` y se da `EXECUTE` a `authenticated`. Solo el analista puede llamarla (`42501 SOLO_ANALISTA`), y la corredora sale de la sesión, igual que en D23 M-1. Graba la calificación con origen `MANUAL` y las 30 filas de `factores` con **`monto` en null**: los factores son el dato y no hay montos que los respalden. Devuelve el `id`. A diferencia de los montos, el mercado **no** necesita `calculo_automatico`, porque los factores se escriben directamente: `p_exige_calculo=false`. |
| F-4 | Validación de factores | Una función `validar_factores(p_factores jsonb)` (IMMUTABLE, INVOKER) aplica estas reglas: <br>• Debe ser un objeto JSON con claves de la `8` a la `37`, sin ceros a la izquierda; una clave ausente vale 0. <br>• Cada valor es texto o número JSON (como D23 Z-4), entre 0 y 1, con 8 decimales como máximo (`^(0(\.[0-9]{1,8})?\|1(\.0{1,8})?)$`); si no, `FACTOR_INVALIDO:<columna>`. La base **no redondea**: el redondeo es de la pantalla (F-6), así que 9 decimales en la base son un error del cliente. <br>• Si todos son cero, `FACTORES_EN_CERO`. <br>• Si la suma de las columnas con `en_suma_validacion` (8 a 16) supera 1, `SUMA_FACTORES_EXCEDE:<suma con 8 decimales>`. Se valida **antes** de insertar, y el trigger `ct_validar_suma_factores` queda como última barrera. <br>Una suma menor que 1 se acepta, porque D1 y RF-06 solo prohíben superarla. |
| F-5 | Pantalla | Pestañas **«Montos»** (la HU-06, sin cambios) y **«Factores»**, con roles ARIA de pestañas y uso completo con teclado. <br>• **Factores:** 30 campos F8 a F37, cada uno con su nombre oficial (`CampoMonto` generalizado o un `CampoFactor` con el mismo patrón Z-7 de D23). Una línea en vivo dice **«Suma de factores 8 a 16 = X»**, como la Figura 11; si X > 1, la línea está en error y Grabar se deshabilita (escenario 2). <br>• **Corregir:** después de un Calcular exitoso, la pestaña Montos ofrece **«Corregir factores»**, que copia los 30 factores calculados a la pestaña Factores y la abre. <br>• **Grabar** sigue a la pestaña activa: en Montos llama a `ingresar_por_montos` (D23 M-5 sin cambios) y en Factores a `ingresar_por_factores`. En Factores, Grabar se habilita cuando la cabecera es válida, todos los factores son válidos, no todos son cero y la suma no supera 1. <br>• Al entrar a Factores con montos escritos, un aviso dice que **los montos no se guardan** al grabar por factores. <br>• El selector de mercado muestra todos los mercados. Si el mercado elegido no tiene cálculo automático, la pestaña Montos lo explica y no deja calcular. <br>• Al grabar, vuelve a la grilla con «Calificación grabada · secuencia N», como en la HU-06. |
| F-6 | Redondeo (escenario 3) | Al **salir** del campo, un factor con más de 8 decimales se redondea a 8 (`halfExpand`, como D22 Z-3 y el cast de `NUMERIC`), y el campo muestra el valor redondeado. Se hace **solo con texto**, sin `Number` ni `parseFloat` (RNF-02): una función en `lib/formato.ts` convierte un factor chileno («0,123456789») a texto decimal exacto de 8 decimales («0.12345679»). La suma de la línea en vivo también se calcula sin `Number`: el texto se escala a entero con `BigInt` (× 10⁸). |
| F-7 | Pruebas manuales | Por la defensa de la EV2 (27-nov), las pruebas manuales que requieren el inicio de sesión del usuario van **después del 27-nov**. El programador puede avanzar con todo lo demás antes. |

**Adenda del 25-nov: revisión de la migración `20261125120000_ingreso_por_factores.sql` (commit `bffe0fd`) antes del `db push`.** El Tech Lead la leyó completa y comprobó tres cosas:
- `pruebas_nube.sql` solo suma líneas, ninguna se borra;
- las cuatro funciones son `SECURITY INVOKER` con `search_path=public`, y solo `authenticated` puede ejecutarlas;
- `privado` tiene `USAGE` solo para `authenticated`.

El ensayo revertido informado dio 155/155. **Se aprueba el `db push`.**

| # | Decisión | Por qué |
|---|---|---|
| Z-1 | **Se acepta** que los montos o factores se validen después de la cabecera, el instrumento y la secuencia. | Si hay un solo error, el código es el mismo. Si hay varios, solo cambia cuál se informa. El instrumento creado se deshace con el rechazo, porque la RPC es una transacción. El número de secuencia consumido deja un hueco sin repetirse, lo que ya aceptó la adenda de D23. Validar antes obligaría a duplicar la comprobación de analista en cada RPC. |
| Z-2 | **Se acepta `STABLE`.** | Lee `columnas_sii`, así que `IMMUTABLE` sería incorrecto. El error es de D24 F-4. |
| Z-3 | **Se acepta** `CABECERA_INCOMPLETA:mercado` para un mercado que no existe. | Es coherente con D23 Z-3: el código significa «el campo falta o no es válido». |
| Z-4 | **Se acepta.** HU07-J5 revisa los permisos en la base, y J6 comprueba por la API que `privado` no está expuesto: con `Accept-Profile: privado`, la API debe responder con el error de esquema no expuesto. En la fila J5 del encargo, «I6» es una errata por **J6**. | Los esquemas expuestos son configuración de la API, no de PostgreSQL. |
| Z-5 | **Se acepta `22023`** para `FACTOR_INVALIDO`, `FACTORES_EN_CERO` y `SUMA_FACTORES_EXCEDE`. | Es el mismo SQLSTATE de los demás errores de entrada de D23. La app traduce por el prefijo, no por el SQLSTATE. |
| Z-6 | **Se acepta.** `t_codigo` corta en el punto decimal, y J2 compara el mensaje completo `SUMA_FACTORES_EXCEDE:1.05000000`. | Cambiar `t_codigo` tocaría las 148 pruebas anteriores sin necesidad. En la app, el código se separa en el primer `": "` y no en el punto (J8). |

**Adenda del 26-nov: revisión de T2 (commits `d9eff73`, `ab51e65` y `e31f4ef`).**

Lo que revisó el Tech Lead:
- Repitió lint, tipos, `npm test` (236/236) y el build.
- Leyó `factorChilenoATexto`, que solo usa texto y `BigInt`. El redondeo `halfExpand` depende solo del noveno decimal, y el acarreo a 1 está cubierto («0,999999995» → 1).
- Verificó en la nube:
  - la última migración es `20261125120000`;
  - las 4 funciones son `INVOKER` y `anon` no las puede ejecutar;
  - `privado` tiene `USAGE` solo para `authenticated`;
  - siguen las 7 calificaciones y no hay sesiones abiertas.

| # | Decisión | Por qué |
|---|---|---|
| Z-7 | **Se acepta:** Enter no graba en la pestaña Factores. Para grabar hay que pulsar el botón. | Con 30 campos, un Enter por costumbre grabaría por accidente. Es una escritura que el usuario debe confirmar. |
| Z-8 | Informativa. Componentes nativos, igual que en la HU-05 y la HU-06. | `pick-ui-library` no existe en el entorno. |

**Estado:** T1 (NUAM-53) queda cerrada. T2 (NUAM-54) queda construida, pero no se cierra hasta tener M1 a M3, con la sesión del usuario y después del 27-nov (F-7).

**Adenda del 26-nov (cierre):** a pedido del usuario, M1 a M3 se hicieron antes de la defensa (`9ffc769`). La HU-07 queda cerrada técnicamente y *En revisión*.

**Fuera de alcance (no es deuda; son otras HU):** editar una calificación grabada (HU-08), la carga de factores por CSV (HU-11, que reutilizará `validar_factores`) y la publicación oficial (HU-14).

### D25: diseño de modificar y eliminar una calificación · Decidida por el Tech Lead (27-nov-2026; RF-07, RF-08, RF-09, RF-10, HU-08)

**Contexto.** Las HU-05 a HU-07 están cerradas técnicamente y subidas (`467f77a`, CI en verde). La HU-08 es la siguiente del Sprint 3 (T15). Sigue la regla de una HU a la vez.

Del informe diagnóstico:
- **Historia (Anexo B):** *«Como analista tributario, quiero modificar o eliminar una calificación de mi corredora, para corregir errores.»*
- **Criterios:**
  1. si cambia los montos y graba, se recalculan los factores y se guarda la fecha de última modificación;
  2. si elimina un registro y confirma, se elimina solo ese registro y la acción queda en la bitácora.
- **Requisitos:**
  - RF-07: modificar montos o factores, con recálculo y fecha de modificación;
  - RF-08: ajustar una oficial creando una versión de la corredora;
  - RF-09: eliminar una a la vez, con confirmación y registro en la bitácora.
- **Tareas:** T1, edición con recálculo y fecha (NUAM-55), y T2, eliminación con confirmación (NUAM-56).

Del informe EV2:
- La Tabla 8 asigna a la HU-08 (junto con la HU-02) la regla *«Modificar una oficial crea una versión de la corredora; las oficiales no se eliminan»* (pantallas 13 a 17 y 15b).
- La prueba P6 define la eliminación como física, con cascada de factores y la foto completa en la bitácora.
- La eliminación lógica de la versión U1 quedó reemplazada por el informe (ver *Historial*).

**Verificado en la base (27-nov).**
- **RLS:** `calif_update` y `calif_delete` permiten al analista solo las filas de su corredora y al administrador solo las oficiales; `fact_update` y `fact_delete` siguen la misma regla.
- **Triggers:**
  - `tr_calificacion_update` pone `modificado_en = now()` y registra en la bitácora los campos cambiados, con su valor anterior y el nuevo;
  - `tr_bitacora_factor_update` registra cada factor o monto cambiado y actualiza `modificado_en` (RF-07);
  - `tr_bitacora_delete` guarda la foto completa antes de borrar (`fn_foto_calificacion`);
  - `factores` se borra en cascada;
  - `tr_calificaciones_aviso` avisa por Realtime en UPDATE y DELETE.
- **Llaves externas:** `calificacion_oficial_id` tiene `ON DELETE RESTRICT`, así que una oficial ajustada no se puede borrar. `ck_ajuste_local` exige corredora en un ajuste.
- `ajustar_calificacion_oficial(bigint, jsonb, text)` ya existe (HU-02, P4): crea o actualiza el ajuste de la corredora, pero solo con factores, y conserva los montos de la oficial.
- **Datos de demostración:** las oficiales 41 a 44, los ajustes 170 y 432 de Corredora X, PRUEBAHU06 (70876) y PRUEBAHU07 (70951).
- La grilla de la HU-05 no tiene selección de filas.

| # | Tema | Decisión |
|---|---|---|
| E-1 | Alcance | **Solo el analista**, sobre lo que ve en la grilla: <br>(a) **modificar** una calificación de su corredora; <br>(b) **modificar una oficial**, lo que crea o actualiza **el ajuste de su corredora** (RF-08) sin tocar la oficial; <br>(c) **eliminar** una calificación de su corredora. <br>Las oficiales no se eliminan desde aquí. Mantener las oficiales es tarea del administrador (HU-14), y copiar es la HU-10. |
| E-2 | Qué se edita | La **llave de negocio** (ejercicio, mercado, instrumento, fecha de pago y secuencia) **no se edita**: para cambiarla se elimina y se ingresa de nuevo, o se copia (HU-10). Así un ajuste no puede quedar con otra llave que su oficial. <br>Se editan la **descripción, ISFUT, el factor de actualización y los montos o los factores**, con las mismas pestañas Montos y Factores de la HU-06 y la HU-07 y las mismas reglas: <br>• por montos, se recalcula en la base y se guardan montos y factores; <br>• por factores, los montos quedan en null (D24 F-3). |
| E-3 | RPC de modificación | `modificar_por_montos(p_id bigint, p_cambios jsonb, p_montos jsonb)` y `modificar_por_factores(p_id bigint, p_cambios jsonb, p_factores jsonb)`. Ambas son `SECURITY INVOKER` con `search_path=public`, se revocan a `PUBLIC` y `anon` y se dan a `authenticated`. Devuelven el `id` de la fila modificada: la misma, o el ajuste creado. Reglas: <br>• Solo el analista (`42501 SOLO_ANALISTA`). <br>• `p_cambios` acepta solo `descripcion`, `isfut`, `factor_actualizacion` y `version`. Cualquier otra clave responde `CAMPO_NO_EDITABLE:<campo>`. Las reglas de cada campo son las de D23 M-3, con el código `CABECERA_INCOMPLETA:<campo>`. <br>• **Control de concurrencia:** `version` es el texto exacto de `coalesce(modificado_en, creado_en)` que leyó la pantalla. Si la fila cambió desde entonces, `CALIFICACION_DESACTUALIZADA`. Sin `version`, `CABECERA_INCOMPLETA:version`. <br>• Si `p_id` no existe o el usuario no lo ve, `CALIFICACION_NO_ENCONTRADA`. <br>• Si es de **otra corredora**, `CALIFICACION_NO_ENCONTRADA`, porque la RLS ya la oculta. <br>• Si es una **oficial**, se obtiene o crea el ajuste de la corredora y se modifica ese ajuste. La `version` se compara contra la oficial que vio la pantalla. <br>• Los montos y factores se validan con `validar_montos`/`calcular_factores` o con `validar_factores`, y con los mismos códigos de D23 y D24. <br>• Los cambios se aplican con **`UPDATE`** de `calificaciones` y de cada fila de `factores` que cambió, nunca con DELETE + INSERT. Así los triggers existentes registran en la bitácora cada valor anterior y nuevo y actualizan `modificado_en` (RF-07, RF-10). <br>• Si nada cambió, no se escribe nada y se devuelve el `id`. La pantalla igual deshabilita Grabar sin cambios. |
| E-4 | Una sola lógica de ajuste | La búsqueda o creación del ajuste (copiar la cabecera de la oficial con la corredora, origen `MANUAL` y `calificacion_oficial_id`) se saca a `privado.obtener_ajuste(p_oficial_id bigint) RETURNS bigint`. La usan las RPC de E-3 y `ajustar_calificacion_oficial`, que **mantiene su firma y su comportamiento**: P4 y las pruebas de las líneas 542 a 601, 842 y 1226 de `pruebas_nube.sql` pasan sin cambios. Un ajuste nuevo se crea con los factores y montos de la oficial y en la misma transacción se le aplican los cambios, de modo que la bitácora registra el INSERT del ajuste y luego los UPDATE. |
| E-5 | Eliminar | `eliminar_calificacion(p_id bigint, p_version text) RETURNS void`, `SECURITY INVOKER`, con los mismos permisos. <br>• Solo el analista. <br>• Si no existe o no la ve, `CALIFICACION_NO_ENCONTRADA`. <br>• Si es oficial, `OFICIAL_NO_SE_ELIMINA`. <br>• `version` funciona como en E-3 (`CALIFICACION_DESACTUALIZADA`). <br>• Hace un `DELETE` físico: los factores se borran en cascada y la bitácora guarda la foto (P6). <br>• Si se elimina un **ajuste**, la corredora vuelve a ver la oficial, y el diálogo de confirmación lo dice. |
| E-6 | Grilla | Para el analista, la grilla de la HU-05 permite **seleccionar una fila a la vez**, con una columna de selección, clic en la fila y teclado. La barra tiene **«Modificar»** y **«Eliminar»** junto a «Ingresar calificación»: <br>• sin selección, ambos están deshabilitados (escenario 3 de la versión U1); <br>• con una oficial seleccionada, «Eliminar» se deshabilita y explica que las oficiales no se eliminan, y «Modificar» dice que se creará un ajuste de su corredora; <br>• si la fila seleccionada desaparece (otro usuario la eliminó y llega el aviso de Realtime), la selección se limpia. <br>El auditor y el administrador no ven estos botones ni la columna de selección. |
| E-7 | Pantalla de modificación | Ruta `/calificaciones/:id/modificar`, solo para el analista. Reutiliza el formulario de la HU-06 y la HU-07: <br>• la llave se muestra en modo lectura; <br>• **«Última modificación: DD-MM-AAAA HH:MM»** (o «Sin modificaciones»); <br>• la pestaña Montos parte con los montos guardados, o vacía si la fila no tiene montos, con su aviso; <br>• la pestaña Factores parte con los factores guardados; <br>• si es una oficial, un aviso dice que se grabará como ajuste de la corredora y que la oficial no cambia. <br>Grabar se habilita solo si hay un cambio válido; por montos exige un Calcular vigente (D23 M-5). Al grabar, vuelve a la grilla con «Calificación modificada · secuencia N». Con `CALIFICACION_DESACTUALIZADA`, la pantalla explica que otra persona la cambió y ofrece recargarla. |
| E-8 | Confirmación de eliminación | Diálogo nativo (`<dialog>`, como los de la HU-05) que muestra instrumento, fecha de pago y secuencia, y dice que **«no se puede deshacer y queda registrada en la bitácora»**. El foco inicial va en **Cancelar**. Al confirmar, la grilla muestra «Calificación eliminada · secuencia N». |
| E-9 | Datos de demostración | M1 a M3 usan PRUEBAHU06 (70876), PRUEBAHU07 (70951) y la oficial AGG (43), que hoy no tiene ajuste de Corredora X. Al terminar la HU-08, PRUEBAHU07 queda eliminada por M3, y PRUEBAHU06 y el ajuste nuevo de AGG quedan como demostración. |

**Adenda del 27-nov: revisión de la migración `20261127120000_modificar_eliminar.sql` (commit `fd764f6`) antes del `db push`.**

El Tech Lead leyó las 520 líneas. Conclusiones:
- Todo es `SECURITY INVOKER` con `search_path=public`, solo para `authenticated`, y la RLS no cambia.
- `pruebas_nube.sql` solo suma líneas.
- El ensayo informado dio 159/160.

**La migración no se aprueba todavía:** hay dos defectos, H-1 y H-2, que se corrigen antes del `db push`.

| # | Decisión | Por qué |
|---|---|---|
| Z-1 | **Se aprueba cambiar HU07-J5**, que es la única línea de pruebas anteriores que se modifica. En vez de contar las funciones de `privado`, debe comprobar que **ninguna** función de `privado` es ejecutable por `anon` ni `PUBLIC`, y que `anon` no tiene `USAGE` sobre el esquema. La comprobación por la API se mantiene en J6. | Lo que J5 protegía es que `privado` no quede expuesto, no cuántas funciones tiene. Contarlas obligaría a tocar la prueba en cada HU. |
| Z-2 | **Se acepta.** La primera vez, `ajustar_calificacion_oficial` deja el INSERT del ajuste y además un UPDATE por cada valor que cambia, y el ajuste queda con `modificado_en`. | Es lo que pide D25 E-4, y la bitácora queda más completa. El resultado final y sus pruebas no cambian. |
| Z-3 | **Se acepta** comparar la versión como instante con microsegundos. | El formato de PostgREST y el de PostgreSQL difieren, pero el instante es el mismo. La pantalla manda el texto que recibió, sin pasarlo por `Date` (K7). |
| Z-4 | **Se aceptan los SQLSTATE:** `P0002` para `CALIFICACION_NO_ENCONTRADA`, `42501` para `OFICIAL_NO_SE_ELIMINA` y `22023` para `CALIFICACION_DESACTUALIZADA` y `CAMPO_NO_EDITABLE`. | Siguen la convención de D23 y D24. |
| Z-5 | **Se acepta.** ISFUT null cuenta como «no», un factor de actualización vacío vale 0 y, por factores, la pantalla envía las 30 columnas. | Son las mismas reglas del ingreso (D23 y D24). |
| Z-6 | **Se acepta.** En K4 la versión antigua es una fecha fija, y la concurrencia real se prueba en K6. | Dentro de una transacción `now()` no avanza. |

**Defectos que encontró el Tech Lead (se corrigen antes del `db push`):**

| # | Severidad | Defecto | Corrección |
|---|---|---|---|
| H-1 | **Alta** (se pierde una actualización) | Si `p_id` es una oficial y la corredora **ya tiene** un ajuste, `modificar_por_*` compara la `version` contra la oficial y luego modifica el ajuste existente **sin compararlo**. Caso: A abre la oficial, B crea el ajuste y lo cambia, A graba → los cambios de B se pisan sin aviso. | En `modificar_por_*`, si `o_es_oficial` y ya existe el ajuste de la corredora, responder `CALIFICACION_DESACTUALIZADA` sin escribir nada. La pantalla debe abrir el ajuste, que es lo que muestra la grilla (`v_calificaciones_vigentes`). Agregar el caso a K3. |
| H-2 | **Alta** (falla en silencio) | En `privado.obtener_ajuste`, si el `INSERT` choca con la llave única porque la corredora ya tiene **una calificación propia con la misma llave que no es ajuste** (`calificacion_oficial_id` null, por ejemplo un ingreso manual), el `SELECT` del manejador no encuentra nada y devuelve **null**. `modificar_por_*` y `ajustar_calificacion_oficial` siguen con id null, no actualizan nada y responden «éxito». Antes era un `23505` visible. | Si después del `unique_violation` el ajuste no aparece, responder `CALIFICACION_DUPLICADA` («tu corredora ya tiene una calificación propia con la misma llave»). Agregar el caso a K3 y uno a las pruebas de `ajustar_calificacion_oficial` como **línea nueva**. |

**Segunda revisión (30-nov, commit `84d776e`): se aprueba el `db push`.**
- **H-1 corregido.** `preparar_modificacion` responde `CALIFICACION_DESACTUALIZADA` si la corredora ya tiene el ajuste de esa oficial. Para la carrera entre la lectura y el `INSERT`, `privado.exigir_ajuste_nuevo` bloquea el ajuste y exige que se haya creado en la misma transacción (`creado_en = now()`). El Tech Lead verificó que el valor por defecto de `creado_en` es `now()`, la hora de inicio de la transacción, así que la comparación es correcta. Esa carrera se prueba en K6.
- **H-2 corregido.** `obtener_ajuste` responde `CALIFICACION_DUPLICADA` en vez de devolver null.
- **Pruebas.** HU07-J5 cambió según Z-1. Las únicas otras líneas que cambiaron son de K3, que es una prueba nueva de la HU-08, y se agregó H13. El ensayo informado dio 163/163.

**Cierre (30-nov, commits `178004a`, `856e730` y `fd3e1f4`).**

Lo que revisó el Tech Lead:
- Repitió lint, tipos, `npm test` (260/260) y el build.
- Revisó las capturas de M2 (la oficial seleccionada, con el aviso de ajuste y Eliminar deshabilitado) y de M3 (el diálogo con los datos y el foco en Cancelar).
- Verificó en la nube:
  - PRUEBAHU06 está modificada (F11 = 0,30322516, con la nueva descripción);
  - el ajuste 71156 de AGG está enlazado a la oficial 43, con F8 = 0,5;
  - la oficial 43 sigue en cero;
  - PRUEBAHU07 fue eliminada;
  - hay 0 sesiones abiertas.

| # | Decisión | Por qué |
|---|---|---|
| Z-7 | **Se acepta.** Una calificación con todos los factores en cero no se puede grabar cambiando solo la descripción: hay que ingresar factores o montos válidos. | Una calificación sin factores no se puede informar al SII. Si se modifica, se exige corregirla, con las mismas reglas de D23 y D24. Las oficiales en cero (41 a 44) son datos de prueba del modelo, y el ajuste 432 es de la HU-04. |
| Z-8 | Informativa. Componentes nativos. | Igual que en las HU-05 a HU-07. |
| Z-9 | **Se acepta.** `IngresoCalificacionPage` recibe el modo `edicion`, y `ModificarCalificacionPage` solo carga la fila. | No hay duplicación, que era lo que pedía el encargo. Partir el formulario en más componentes cambiaría el ingreso sin necesidad. |
| Z-10 | Informativa. Al pasar de montos a factores, la bitácora registra un UPDATE por columna, porque cada monto pasa a null. | Es la trazabilidad completa que pide RF-10 (D25 E-3). |

Los advisors bajaron de 23 a 22, sin ninguno nuevo. **La HU-08 queda cerrada técnicamente y *En revisión*.**

**Observación, no es defecto:** `modificar_por_montos` llama dos veces a `calcular_factores`, una para validar y otra para actualizar. Se acepta, porque es una función pura sobre 30 filas; si el programador prefiere guardar el resultado en una variable, también vale.

**Fuera de alcance (no es deuda; son otras HU):** copiar (HU-10), publicar o mantener oficiales como administrador (HU-14) y la carga por CSV (HU-11).

### D26: diseño de ver el origen de cada calificación · Decidida por el Tech Lead (30-nov-2026; RF-03, HU-09)

**Contexto.** Las HU-05 a HU-08 están cerradas técnicamente y subidas (`b948996`, CI en verde). La HU-09 es la siguiente del Sprint 3 (Should, 2 puntos). Sigue la regla de una HU a la vez.

Del informe diagnóstico:
- **Historia (Anexo B):** *«Como analista tributario, quiero ver el origen de cada calificación en la grilla, para saber si el dato viene de la Bolsa, de un archivo o de un ingreso manual.»*
- **Criterio:** *Dado que el usuario realiza una búsqueda, cuando se muestra la grilla, entonces la columna Origen indica Sistema, Archivo o Manual en cada fila.*
- **Tarea:** T1, columna Origen en la grilla (NUAM-57).
- **Plan de pruebas:** pruebas unitarias y manual.

**Verificado (30-nov).**
- La HU-05 ya muestra la columna **Origen**, con las etiquetas Sistema, Manual y Archivo (`ETIQUETA_ORIGEN`), y el filtro de origen (D22 C-4). D22 C-8 dejó **el detalle del origen** para la HU-09.
- `v_grilla_calificaciones` no expone si una fila es un **ajuste local**. `v_calificaciones_vigentes` sí lo hace (`es_ajuste_local` y `calificacion_oficial_id`).
- Por eso un ajuste de la corredora sobre la oficial, como AGG 71156 o ADP 170, aparece solo como «Manual», sin que el analista sepa que reemplaza la versión de la Bolsa únicamente para su corredora. Esa es la confusión que el diagnóstico identifica como causa raíz (*«el modelo de datos no distingue el origen de cada calificación»*).
- En la nube no hay filas con origen `ARCHIVO`, porque la carga por CSV es la HU-11.

| # | Tema | Decisión |
|---|---|---|
| O-1 | Alcance | El criterio ya se cumple desde la HU-05. La HU-09 **completa el detalle del origen** (D22 C-8) y **demuestra el criterio con pruebas**, incluido `ARCHIVO`. <br>No se agregan filtros nuevos: un ajuste es `MANUAL` y sale con el filtro Manual. |
| O-2 | Base | `v_grilla_calificaciones` agrega **al final** la columna `es_ajuste_local boolean`, que es verdadera cuando `calificacion_oficial_id` no es null, con `CREATE OR REPLACE VIEW` y sin cambiar las columnas anteriores. <br>Se mantienen `security_invoker` y los permisos de Z-8 de D22: `authenticated` solo SELECT y `anon` nada (la prueba V1 debe seguir en verde). <br>El rendimiento de R4 no debe empeorar: se repite el `EXPLAIN ANALYZE` de la HU-05. |
| O-3 | Grilla | En la columna Origen, cada fila muestra su etiqueta con texto, no solo color. Un ajuste muestra **«Manual»** y, al lado, una segunda etiqueta **«Ajuste»**. Nada se explica solo con color (WCAG 1.4.1). |
| O-4 | Leyenda | Sobre la grilla va una **leyenda visible** y compacta (`<dl>`) con el significado de cada origen. No se usan globos de ayuda en cada fila, para no agregar decenas de paradas de tabulación (lección de la Z-7 de D23). Los textos son: <br>• **Sistema:** versión oficial publicada por la Bolsa. <br>• **Manual:** ingresada por tu corredora; para el auditor, «por una corredora». <br>• **Ajuste:** cambio de tu corredora sobre la versión oficial; solo lo ve tu corredora y la oficial no cambia. <br>• **Archivo:** cargada desde un archivo CSV. <br>La leyenda se puede ocultar, y esa preferencia se guarda solo en el navegador del usuario, con `try/catch`. |
| O-5 | Pruebas | Se crea una fila `ARCHIVO` **dentro de una transacción revertida**, con su registro en `cargas_masivas`, para demostrar el criterio en la base sin dejar datos. En pantalla, Archivo se demuestra con los datos de prueba de `/_dev/peores-casos`, y eso se anota como tal: los datos reales llegan con la HU-11. |

**Adenda del 30-nov: Z-1 de la revisión de la migración `20261130120000_grilla_origen_ajuste.sql` (commit `563bdb8`). Se descarta la migración.**

El programador tiene razón y el error es de D26:
- La grilla de la app no lee `v_grilla_calificaciones`, sino `v_calificaciones_vigentes`, que ya expone `es_ajuste_local`. El Tech Lead lo verificó en `consulta.ts`: `.from('v_calificaciones_vigentes')`, con `esAjusteLocal` desde la HU-05.
- `consulta.apitest.ts` ya comprueba que ADP es un ajuste para María.
- La migración no cambiaba nada visible y agregaba una columna sin uso, que es deuda en vez de valor. El ensayo (164/164) y el R4 (+4 ms, con el mismo plan) estaban bien, pero no justifican aplicarla.

**Decisión:**
- **O-2 se reemplaza:** la HU-09 **no cambia la base**. La migración `20261130120000` se borra del repositorio en un commit nuevo. Nunca se aplicó, así que no hay nada que revertir en la nube.
- **HU09-N1 se conserva**, pero contra **`v_calificaciones_vigentes`**, la vista que usa la app. Se crean dentro de la transacción revertida una carga con su fila `ARCHIVO`, un ajuste y una oficial, y se comprueban `origen` y `es_ajuste_local` en esa vista. Se quitan las comprobaciones de la columna nueva de `v_grilla_calificaciones`.
- **O-3, O-4 y O-5 se mantienen**: la etiqueta «Ajuste», la leyenda y Archivo con datos de prueba.
- El paso del encargo «agregar `esAjusteLocal` a `consulta.ts`» ya estaba hecho y queda cumplido.

**Cierre (30-nov, commits `14050cf`, `b6be7dc`, `b123faa` y `3c4fa22`).**

Lo que revisó el Tech Lead:
- Repitió lint, tipos, `npm test` (269/269) y el build.
- Revisó la captura M1: la leyenda está visible y ADP, ADPCL y AGG aparecen como «Manual» + «Ajuste».
- Verificó en la nube:
  - la última migración sigue siendo `20261127120000`, así que no hay cambio en la base;
  - hay 8 calificaciones;
  - hay 0 cargas y 0 filas `ARCHIVO`;
  - no quedan sesiones abiertas.

| # | Decisión | Por qué |
|---|---|---|
| Z-2 | **Se acepta** el texto de «Ajuste» para el auditor y el administrador: «Cambio de una corredora sobre la versión oficial; solo lo ve esa corredora y la oficial no cambia». | «Tu corredora» no aplica a roles que no tienen corredora. |
| Z-3 | **Se acepta** quitar de G5 la línea que esperaba AGG como oficial para María. | AGG tiene su ajuste desde M2 de la HU-08 (D25 E-9), que es un cambio de los datos de demostración, no del código. N2 cubre justo ese caso. |
| Z-4 | Informativa. Componentes nativos. | Igual que en las HU anteriores. |

**La HU-09 queda cerrada técnicamente y *En revisión*.**

### D27: orden HU-11 → HU-10 y diseño de la carga de factores por CSV · Decidida por el Tech Lead (30-nov-2026; RF-11, D5, D7, RNF-03, HU-11)

**Orden.** El usuario pidió diseñar la HU-10 y luego dijo que quiere hacer la HU-10 y la HU-11. El Tech Lead decide hacer **primero la HU-11 y después la HU-10**, una a la vez:
- La HU-11 es **Must** (8 puntos), y el propio informe diagnóstico establece que las historias Could (HU-10) se toman solo si queda capacidad y que nunca se posterga una Must.
- La regla de Copiar **sigue pendiente del cliente**: es el hallazgo 9 y la pregunta del Anexo A. El informe EV2 (Tabla 12, retroalimentación n.° 1) dejó el botón Copiar deshabilitado hasta que el cliente la defina.
- La HU-10 se diseñará al cerrar la HU-11, con una regla propuesta por el equipo, que quedará anotada como supuesto para el cliente.

**Contexto de la HU-11.** Del informe diagnóstico:
- **Historia:** *«Como analista tributario, quiero subir un archivo con muchas calificaciones y revisarlas antes de grabar, para no tener que ingresarlas una por una.»*
- **Escenarios:**
  1. Con «Carga x Factor» y un archivo con el formato oficial, se muestra una vista previa con todas las filas y Grabar queda habilitado.
  2. La fecha 31-02-2025 en la fila 15 se marca en la fila 15, columna FEC_PAGO, y no se puede grabar hasta corregirla.
  3. Una fila con la llave de una calificación existente de la corredora actualiza el registro, y queda guardada la fecha y la forma de actualización «Archivo».
- **RF-11:** subir un CSV de factores, revisar la vista previa y grabar; los existentes se actualizan por la llave de negocio.
- **Tareas:** T1, lectura y vista previa (NUAM-59); T2, validación por fila y columna (NUAM-60); T3, función SQL que graba en una transacción (NUAM-61).

Del informe EV2:
- **Figura 5:** el archivo se lee en el navegador con PapaParse, se guarda en Storage y sus filas se envían a una función SQL que valida y devuelve los errores por fila y columna. Si es válido, una segunda función graba todo en una transacción, el trigger registra la bitácora y Realtime avisa a la grilla.
- **Ruta en Storage:** `{corredora}/{fecha}_{archivo}`, registrada en `cargas_masivas`.
- **Matriz OWASP:** solo `.csv`, bucket privado, 10 MB, 10.000 filas y el CSV se lee como texto, sin evaluar fórmulas.
- Las pruebas **P5** (recarga sin duplicar) y **S1** (archivo no CSV rechazado).

Además:
- **D5:** campos EJERCICIO, MERCADO, NEMO, FEC_PAGO, SEC_EVE, DESCRIPCION y F8…F37; UTF-8; dos pasos; llave de negocio.
- **D7:** vista previa de 10.000 filas en menos de 3 s.
- **D22 Z-7:** el aviso de Realtime de una carga debe ser **uno por sentencia**, y el grabado de 10.000 filas debe tomar **menos de 60 s**.

**Verificado (30-nov).**
- **Bucket `cargas-csv`:** es privado, con 10 MB y los tipos `text/csv` y `application/vnd.ms-excel`. Las políticas `csv_insert` y `csv_select` limitan al analista a la carpeta `{mi_corredor}` y exigen `.csv`. No hay políticas de UPDATE ni DELETE.
- **`cargas_masivas`:** tiene `tipo` FACTOR o MONTO, `estado` VALIDADA, GRABADA o RECHAZADA, y RLS de INSERT y SELECT, sin UPDATE ni DELETE.
- `ck_origen_archivo` exige que el origen `ARCHIVO` tenga `carga_id`.
- **Rendimiento:** la prueba R2 del diseño grabó 10.000 calificaciones en unos 27 s (6,8 s + 20,5 s), por encima del límite de **8 s** que tiene `authenticated` en la API. Según la documentación de Supabase («Timeouts»), una función puede fijar su propio `statement_timeout`, de **hasta 60 s** para la API.
- PapaParse no está instalado. La prueba de rendimiento del diseño usó separador `;` y decimales con coma.

| # | Tema | Decisión |
|---|---|---|
| A-1 | Alcance | **Solo el analista**, para su corredora, con el botón **«Carga x Factor»** en la grilla. <br>Quedan fuera: la carga de montos (HU-13), el modal «Ver formato» (HU-12) y la carga de oficiales por el administrador (HU-14). La pantalla trae un ejemplo mínimo del encabezado; el formato completo lo muestra la HU-12. |
| A-2 | Formato | • UTF-8, con o sin BOM, y **separador `;`**, que es el que usa Excel en Chile. <br>• Primera línea de encabezado con `EJERCICIO;MERCADO;NEMO;FEC_PAGO;SEC_EVE;DESCRIPCION;F8;…;F37`. No distingue mayúsculas e ignora espacios; las columnas faltantes, repetidas o desconocidas dan error de archivo. <br>• Los factores van con **coma decimal**, de 0 a 1 y con hasta 8 decimales. Un factor vacío vale 0. **No se redondea**: 9 decimales son un error de la fila. A diferencia de la pantalla de la HU-07, en un archivo no hay quien vea un redondeo silencioso. <br>• FEC_PAGO va como `DD-MM-AAAA` y debe ser una fecha real. SEC_EVE es un entero mayor que 0, y DESCRIPCION tiene hasta 200 caracteres. <br>• **Límites:** 10 MB y 10.000 filas de datos. <br>• Todo se lee **como texto**: una celda que empieza con `=`, `+`, `-` o `@` se guarda tal cual y nunca se evalúa. |
| A-3 | Numeración de filas | «Fila N» es el **número de línea del archivo, como lo muestra Excel**: el encabezado es la fila 1. El escenario 2 se demuestra con la fecha errónea en la línea 15 del archivo. |
| A-4 | Validación | **Dos capas con las mismas reglas.** <br>• **En el navegador** (vista previa, D7): formato de cada celda, suma F8–F16 ≤ 1, todo en cero y llaves repetidas dentro del archivo. <br>• **En la base**, con `validar_carga_factores(p_filas jsonb)`: devuelve la lista de errores `{fila, columna, codigo}` sin escribir nada. Repite las reglas de formato con `validar_factores` y las de cabecera de D23 M-3, y además revisa lo que solo sabe la base: el **NEMO debe existir** en `instrumentos` para ese mercado (`INSTRUMENTO_NO_EXISTE`; la carga no crea instrumentos) y el mercado debe existir. <br>La vista previa muestra **todas las filas**, con cada error marcado en su fila y columna. Grabar se habilita solo con cero errores de ambas capas (escenarios 1 y 2). |
| A-5 | Grabado | `grabar_carga_factores(p_nombre_archivo text, p_ruta text, p_filas jsonb) RETURNS jsonb`: `SECURITY INVOKER`, `search_path=public` y **`SET statement_timeout = '60s'`**. Devuelve `{carga_id, insertadas, actualizadas}`. <br>• Solo el analista. <br>• `p_ruta` debe empezar con `{mi_corredor}/`, terminar en `.csv` y **existir** en `storage.objects` (bucket `cargas-csv`), visible por la RLS. Si no, `ARCHIVO_NO_ENCONTRADO`. <br>• Vuelve a validar todo. Si hay algún error, `CARGA_CON_ERRORES` y **nada se graba**. <br>• Inserta `cargas_masivas` con `tipo FACTOR`, `estado GRABADA`, `filas_total` y `filas_error = 0`. <br>• **Por cada fila, según la llave de negocio de la corredora:** <br>&nbsp;&nbsp;– si no existe, **INSERT** con origen `ARCHIVO`, `carga_id` y montos en null; <br>&nbsp;&nbsp;– si existe una propia (o un ajuste), **UPDATE** de la descripción y de los factores que cambian, con montos en null, `origen = 'ARCHIVO'` y `carga_id` de esta carga. `modificado_en` y la bitácora quedan por los triggers (escenario 3). <br>&nbsp;&nbsp;– si la llave coincide con una **oficial** y la corredora no tiene ajuste, se crea **el ajuste** (RF-08), con `calificacion_oficial_id`, origen `ARCHIVO` y `carga_id`. <br>• **Todo en una transacción:** cualquier fallo deshace la carga completa. <br>• Cargar dos veces el mismo archivo no duplica nada (P5). |
| A-6 | Realtime (D22 Z-7) | El aviso `tr_calificaciones_aviso` por fila se reemplaza por **triggers `FOR EACH STATEMENT` con tablas de transición** (INSERT, UPDATE y DELETE). Envían **un aviso por sentencia y por tema**: la oficial y cada corredora afectada. El aislamiento de C-7 de D22 se mantiene. La grilla ya recarga con un aviso, así que no necesita el detalle de cada fila; si hoy usa el `{op,id}` de una fila, se adapta (por ejemplo, la selección de la HU-08). Las pruebas de Realtime de las HU-05 y HU-08 deben seguir en verde. |
| A-7 | Flujo en la pantalla | Diálogo o página **«Carga x Factor»**: <br>1. Elegir el archivo; se rechaza si no es `.csv` o pasa de 10 MB. <br>2. Lectura con **PapaParse**, con versión exacta, sin `^`, y `npm audit` limpio. <br>3. Vista previa con todas las filas (virtualizada si hace falta para 10.000 filas), los errores marcados en su celda, un resumen «N filas · M con errores» y el botón «Ir al primer error». <br>4. Con cero errores en el navegador, se llama a `validar_carga_factores`. <br>5. Con cero errores en la base, Grabar sube el archivo a `cargas-csv/{corredor}/{AAAA-MM-DD}_{uuid8}_{nombre}` (sin sobrescribir) y llama a `grabar_carga_factores`. <br>6. Muestra «Carga grabada · N nuevas · M actualizadas» y vuelve a la grilla. <br>Si el grabado falla después de subir el archivo, el archivo queda en Storage sin carga, porque el analista no puede borrar. Se informa al usuario y se acepta como rastro del intento: el nombre es único y no afecta a los datos. |
| A-8 | Rendimiento | • **Vista previa de 10.000 filas en menos de 3 s** en el navegador (D7). <br>• **Grabado de 10.000 filas en menos de 60 s** por la API (D22 Z-7), medido de punta a punta. <br>Si no se cumple, se reporta como Z antes de bajar los límites. |

**Fuera de alcance (no es deuda; son otras HU):** carga de montos (HU-13), «Ver formato» (HU-12), oficiales por CSV (HU-14), exportar (HU-15) y copiar (HU-10, a continuación).

**Adenda (30-nov): contradicciones Z-1 a Z-4 reportadas por el programador antes de escribir la migración.**

También se borra de D27 una línea «Fuera de alcance» duplicada que se había copiado de D26 por error.

| # | Reporte | Decisión del Tech Lead |
|---|---|---|
| Z-1 | El `SET statement_timeout = '60s'` de una función no alarga el límite de la sentencia que ya corre. Lo probó en SQL directo: se cortó en 1 s. `authenticated` tiene 8 s, y `authenticator` tiene 8 s de `statement_timeout` y 8 s de `lock_timeout` (verificado por el Tech Lead en `pg_roles`). | **Se mantiene A-5 sin cambios.** La observación es correcta para SQL directo, pero no para la API: <br>• PostgREST, desde la v12, lee los `SET` de la función y los aplica **antes de llamarla**, como ajuste local de la transacción (`db-hoisted-tx-settings`, que por omisión incluye `statement_timeout`). <br>• La guía «Timeouts» de Supabase (nivel de función) lo confirma: el límite propio de la función funciona por la API REST cuando se llama desde las librerías cliente. <br>• El ensayo en el editor SQL no pasa por PostgREST, así que no puede reproducirlo. <br>• Al ser un ajuste local de la transacción, también cubre el COMMIT y los triggers diferidos. <br>• El `lock_timeout` de 8 s no se eleva, y se acepta: una carga no debe esperar bloqueos tanto tiempo. Si los espera, falla entera y se reintenta. <br>No se adopta ninguna de las opciones 1 a 3: no se sube el límite del rol, no se graba por lotes y no se bajan las 10.000 filas. <br>**Cómo se demuestra:** <br>• Q5 mide en la base el tiempo total (sentencia + COMMIT) de 10.000 filas, ya hechas por conjuntos. <br>• Si Q5 da **menos de 8 s**, el límite de 60 s queda solo como margen, y Q6 verifica por la API una carga chica con la función ya declarada. <br>• Si Q5 da **8 s o más**, el programador lo reporta y se hace **una** medición por la API de 10.000 filas en una corrida acordada, con limpieza posterior que decido yo. No se adelanta esa medición. |
| Z-2 | Con avisos por sentencia, G4 (HU-05) deja de servir porque espera `{op,id}` por fila. Además, el trigger de factores actualiza `modificado_en` una vez por factor, lo que podría enviar hasta 300.000 avisos. | **Se acepta la propuesta, con estos agregados:** <br>• **El cliente no usa el detalle del aviso.** Verificado: `consulta.ts:291` solo recarga, con espera, ante cualquier evento `cambio`. El aviso queda como `{op, tabla, n}`, sin `id`. <br>• **Se ignoran los cambios hechos desde otro trigger** (`pg_trigger_depth() > 1`). <br>• **Triggers por sentencia también en `factores`**, para INSERT, UPDATE y DELETE: si una modificación solo inserta o borra factores, igual tiene que avisar. Como PostgreSQL no permite tablas de transición en un trigger con varios eventos, va **un trigger por evento**, y todos usan la misma `tg_calificaciones_aviso` (ya `SECURITY DEFINER`), que distingue `TG_TABLE_NAME` y `TG_OP`. No se agrega otra función `SECURITY DEFINER`. Los temas y el aislamiento de C-7 no cambian. <br>• **G4 se reescribe** para que cuente avisos por sentencia y tema, y la auditoría lo deja anotado como cambio de D27 Z-2, sin debilitar lo que prueba: el tema correcto, que la otra corredora no reciba nada y que el DELETE avise. <br>• **Q4 queda así:** el número de avisos por tema es **constante**, es decir, el mismo para una carga de 3 filas y una de 100, y como máximo uno por tabla, operación y tema. |
| Z-3 | `privado.obtener_ajuste` trabaja de a una fila. Propone crear los ajustes con el mismo `INSERT … SELECT`, repitiendo la regla de copia de la cabecera. | **Se acepta trabajar por conjuntos, pero sin duplicar la regla** (cero deuda): <br>• Se crea `privado.crear_ajustes`, que recibe los ids de las oficiales y crea por conjuntos los ajustes de `mi_corredor()`. Es la **única** definición de qué se copia de la oficial. <br>• `obtener_ajuste` pasa a llamarla con un solo id, y mantiene su bloqueo y su manejo de CALIFICACION_DUPLICADA (D25 H-1). <br>• `grabar_carga_factores` la llama con todas las llaves oficiales del archivo que aún no tienen ajuste. Si la corredora ya tiene el ajuste, se **actualiza** como un registro propio (A-5). <br>• Las pruebas de la HU-08 siguen en verde, y se agrega a Q1 una comparación de paridad: un ajuste creado por la carga y otro creado por `modificar_por_montos` tienen iguales todas las columnas copiadas. |
| Z-4 | Para devolver un error por celda sin duplicar reglas, propone sacar a `privado` una función por campo, que `preparar_calificacion` llamaría en el mismo orden. `validar_factores` informa solo el primer factor con error. | **Se acepta extraer una función por campo, con un cambio:** los validadores **devuelven** el texto del error ya formado (`CODIGO:campo: mensaje`) o `NULL`, en vez de lanzarlo. <br>• `preparar_calificacion` los llama en el mismo orden y lanza el primero que no sea `NULL`, con el mismo SQLSTATE 22023 y el mismo texto, así que los mensajes de las HU-06 a la HU-08 no cambian. <br>• `validar_carga_factores` los evalúa **por conjuntos** (`jsonb_to_recordset` + LATERAL), sin bloques `EXCEPTION`: 10.000 filas × 6 campos serían unas 60.000 subtransacciones, que son lentas y pueden desbordar la caché de subtransacciones. <br>• **Se acepta el límite** de un error de factor por fila en la base: la base es la guarda y no la experiencia de uso; el navegador marca todas las celdas, y Grabar queda bloqueado igual. La vista previa une los errores de las dos capas sin repetir pares (fila, columna). <br>• Las pruebas de las HU-06 a HU-08 que verifican códigos y mensajes siguen en verde. |

**Adenda 2 (1-dic): revisión de la migración `20261201120000_carga_factores_csv.sql` (commit 5deddba), Q5 y Z-5 a Z-8.**

Ensayo revertido: 168 de 168.

Q5 con 10.000 filas, sentencia más COMMIT:

| Caso | Total |
|---|---|
| Filas nuevas | **39,1 s**: 24,0 s de sentencia (11,3 s de validación) y 15,0 s de triggers diferidos en el COMMIT |
| Recarga con otros factores | **36,0 s** |

**Revisión del Tech Lead:**
- **Correcto:** Z-3 y Z-4 están aplicados como se decidieron. La ruta se verifica bien: carpeta de la corredora, `.csv`, sin `..` y existente según la RLS. El upsert por llave busca primero la calificación propia o el ajuste, y después la oficial. Los ajustes se crean con `crear_ajustes`. Las propias sin cambios en los factores no reescriben nada. Los permisos están bien y no hay ningún `SECURITY DEFINER` nuevo.
- **Etiqueta de un ajuste cargado:** un ajuste cargado por archivo queda con origen `ARCHIVO` y conserva `calificacion_oficial_id`. La grilla ya lo muestra como «Archivo» + «Ajuste», porque `etiquetasOrigen` (`origen.ts:21`) agrega «Ajuste» sin mirar el origen. O-3 de D26 se lee así: «Ajuste» va junto a la etiqueta de su origen.
- **No se aprueba el `db push` todavía:** faltan los cambios de Z-5 y Z-6.

| # | Reporte | Decisión del Tech Lead |
|---|---|---|
| Z-5 | Para cumplir «como máximo uno por tabla, operación y tema», la función de aviso guarda en `nuam.avisos_enviados` (clave con `statement_timestamp()`) los avisos que ya envió. Las pruebas tienen que limpiar esa marca. | **Se rechaza la marca; el error fue de mi redacción de Q4.** <br>• `realtime.send` entrega al hacer COMMIT, y el cliente recarga una sola vez con espera (`consulta.ts`). Un aviso repetido en la misma transacción no cambia nada para el usuario. <br>• La marca agrega estado oculto en una función `SECURITY DEFINER` y obliga a limpiar en las pruebas: es complejidad sin beneficio. <br>• **Se quita la marca.** Q4 queda: el número de avisos por tema es **constante**, el mismo con 3 y con 100 filas, y **no crece con N**. El total esperado de una carga se anota en la auditoría. <br>• G4 y Q4 dejan de limpiar la marca. |
| Z-6 | Validar 10.000 filas toma 11,3 s, y `validar_carga_factores` no tiene el ajuste de 60 s, así que por la API se cortaría en 8 s. | **Se hacen las dos cosas, sin duplicar reglas:** <br>• `validar_carga_factores` también lleva `SET statement_timeout = '60s'`, porque el cliente la llama directo en la vista previa. <br>• `privado.error_factores` se reescribe **por dentro**, en una sola pasada, con los mismos códigos, textos y orden de detección. <br>&nbsp;&nbsp;– Hoy hace un ciclo y dos consultas por fila: 30.000 consultas en una carga. Debe quedar en una consulta por fila, que valide, sume F8–F16 (con `columnas_sii.en_suma_validacion`) y detecte todo en cero de una vez. <br>&nbsp;&nbsp;– No es duplicación: sigue siendo la única definición, y `validar_factores` y la carga la usan igual. <br>• Las pruebas de las HU-07 y HU-08 de factores siguen en verde, con los mismos textos. <br>• **Metas en la base:** validación de 10.000 filas **≤ 5 s** y Q5 **≤ 35 s**. Si no se alcanzan, se reporta sin bajar los límites. |
| Z-7 | Q4 da 2 avisos por tema: el INSERT de calificaciones y el de factores. | **Correcto y aceptado.** Con Z-5 puede ser alguno más, porque la carga hace dos INSERT en calificaciones. Lo que se exige es que sea constante. |
| Z-8 (del Tech Lead) | En el ingreso manual, si el instrumento no está inscrito, se ignora la secuencia del cliente y se usa `seq_evento_no_inscrito` (D23 M-4). La carga, en cambio, usa siempre el SEC_EVE del archivo, y la validación exige que sea mayor que 0. | **Se acepta y queda escrito:** en la carga, la llave sale completa del archivo, también para instrumentos no inscritos. <br>• Si se usara la secuencia automática, recargar el mismo archivo crearía filas nuevas y rompería P5. <br>• La carga no crea instrumentos, así que solo afecta a instrumentos no inscritos que ya existen. <br>• Q1 agrega un caso: una fila con un instrumento no inscrito, cargada dos veces, no se duplica. |

**Medición única por la API (Z-1).**

Q5 dio 8 s o más, así que corresponde la medición por la API. Va **después** del `db push`, que el usuario autoriza, y con la migración ya corregida por Z-5 y Z-6.
- **Prueba:**
  - archivo aparte, `app/src/api/rendimiento_hu11.apitest.ts`, que se omite salvo con `NUAM_RENDIMIENTO_HU11=1`;
  - usa el token de María desde `app/.env.test.local`; el usuario corre el comando y nadie copia credenciales;
  - 10.000 filas **ficticias**, con instrumentos existentes y llaves distintas por fecha y secuencia, y la descripción `PRUEBAHU11_RENDIMIENTO`.
- **Mide de punta a punta, desde el cliente:**
  - (a) subir el archivo, validar y grabar 10.000 filas nuevas;
  - (b) recargar las mismas filas con otros factores.
- **Umbral:** grabar ≤ **45 s**, que es el 75 % del límite. Si no se cumple, se reporta como Z antes de seguir.
- **Limpieza en la misma corrida:**
  - María elimina sus filas con `eliminar_calificacion`, el mismo camino de la HU-08, con una concurrencia de 8 como máximo;
  - sin SQL directo, sin `service_role` y sin borrar la bitácora.
- **Quedan por diseño y se anotan en la auditoría:**
  - 2 registros en `cargas_masivas`;
  - 2 objetos en Storage;
  - las entradas de bitácora, que se distinguen por la descripción.

**Adenda 3 (1-dic): migración aprobada para el `db push` (commit 25c1a23).**

Revisé el diff `5deddba..25c1a23` de la migración y de `pruebas_nube.sql`. Ensayo revertido: 168 de 168.

- **Z-5:** la marca se quitó de la función y de G4 y Q4. Q4 exige el mismo número de avisos, al menos uno, con 3 y con 100 filas, y nada a la oficial ni a la otra corredora. Una carga envía 2 avisos al tema de la corredora.
- **Z-6:** `validar_carga_factores` lleva su límite de 60 s, y `error_factores` es una sola consulta. Revisé que conserve el orden de detección: primero el formato, en el orden de `jsonb_each`; después todo en cero, incluido el objeto vacío; y al final la suma. Ninguna conversión a número se hace antes de validar el formato.
- **Hallazgo del programador, aceptado:** el costo real estaba en la RLS de `columnas_sii` y `mercados`, que se evaluaba en cada fila.
  - La corrección no duplica reglas. `error_factores` acepta como parámetro opcional las columnas de la suma, que la carga lee una sola vez; si no vienen, la función las lee como antes. El mercado se valida una vez por cada mercado distinto del archivo.
  - Envolver `mi_rol()` en un `SELECT` en las políticas no resolvería esto, porque cada validador ejecuta su propia consulta.
  - Las políticas no cambian.
- **Z-8:** Q1 carga dos veces la fila de un instrumento no inscrito; no se duplica y conserva la secuencia del archivo.
- **Tiempos en la base, con 10.000 filas como María:**

| Medición | Tiempo | Meta |
|---|---|---|
| Validar | 3,0 s | 5 s o menos |
| Q5 (a), filas nuevas | 31,7 s | 35 s o menos |
| Q5 (b), recarga | 30,1 s | 35 s o menos |

  Las tres metas se cumplen. Como Q5 sigue sobre 8 s, se mantiene la medición única por la API, con umbral de 45 s.
- **Para subir a Supabase:**
  - primero `npx supabase db push --remote --dry-run`, que debe listar **solo** `20261201120000`;
  - después `npm run db:push`, solo con el OK explícito del usuario;
  - luego: advisors sin hallazgos nuevos (hoy hay 22), tipos regenerados y `db:test` en la nube.

**Adenda 4 (1-dic): migración aplicada y medición única por la API (Z-1 cerrada).**

**Migración.** `20261201120000` quedó aplicada (commit 8e7c1bc). El Tech Lead lo verificó con SQL de solo lectura:
- las dos funciones tienen `statement_timeout=60s`;
- están los 6 triggers de aviso.

Advisors: bajaron de 22 a 19, sin hallazgos nuevos. Pruebas: `db:test` 168/168, `test:api` 45/45 y `npm test` 269/269.

**Medición.** La corrió el usuario con `rendimiento_hu11.apitest.ts` (commit f4a5dfd), con el token de María desde su `.env.test.local`:

| Caso | Subir | Validar | Grabar | Total | Umbral de grabar |
|---|---|---|---|---|---|
| (a) 10.000 nuevas, 1,38 MB | 1,5 s | 3,7 s | **34,0 s** | 39,2 s | 45 s ✓ |
| (b) recarga | 0,9 s | 2,7 s | **24,7 s** | 28,3 s | 45 s ✓ |

- **El límite de 60 s funciona por la API.** Los dos grabados pasaron de 8 s y terminaron, lo que confirma lo que se decidió en Z-1.
- **Límite de 8 s del rol:** sigue igual, sin cambios.
- **Validar** tarda menos de 4 s.
- **La limpieza la hizo María** con `eliminar_calificacion`: 10.000 de 10.000 filas en 242,7 s, y quedaron 0.

**Estado de la nube después** (verificado):
- 8 calificaciones y 0 filas `PRUEBAHU11_RENDIMIENTO`;
- 0 sesiones abiertas, tanto en `auth.sessions` como en `sesiones_actividad`;
- **quedan por diseño:**
  - las cargas 44 y 45, con estado GRABADA;
  - 2 archivos en `cargas-csv`;
  - **60.000 registros nuevos en la bitácora**, que pasó de 195 a 60.195.

**Corrección del Tech Lead:** yo había estimado unas 30.000 entradas en la bitácora; fueron 60.000. La bitácora registra los cambios campo por campo y factor por factor (D3), así que la carga, la recarga y la eliminación dejan más de una entrada por fila. Todas se distinguen por la descripción `PRUEBAHU11_RENDIMIENTO` y por las cargas 44 y 45. No se borran, porque la bitácora es inmutable (RNF-05). La auditoría de la HU-11 lo deja anotado para el auditor y para la defensa.

**Adenda 5 (3-dic): decisiones Z-9 a Z-13 y B-4, con la HU-11 ya construida y M1 a M3 hechas.**

Estado verificado por el Tech Lead con SQL de solo lectura: 10 calificaciones. Las 3 que se agregan a las 8 del 1-dic son de la carga 47 de M1 a M3:
- PRUEBAHU06 (70876), actualizada por archivo;
- AIG 800001 (132080), nueva;
- ADP 800002 (132081), nueva.

| # | Reporte | Decisión del Tech Lead |
|---|---|---|
| B-4 | La prueba B4 de la HU-03 comparaba dos consultas sin límite. Con más de 1.000 registros en la bitácora, el máximo de PostgREST las cortaba en lugares distintos. Se corrigió en 6ac4751 con páginas de tamaño explícito. | **Se acepta.** Era un defecto de la prueba, no del cursor, y la prueba sigue comprobando lo mismo. Es válido corregir la prueba de una HU cerrada cuando el defecto es de la prueba; queda anotado en la auditoría. |
| Z-9 | Una carga dejó 31 UPDATE en la bitácora de PRUEBAHU06: 1 de la descripción y 30 de montos que pasan de 0 a null. | **(a) Se acepta como está.** <br>• A-5 dice que la carga por factores deja los montos en null. Pasar de 0 a null es un cambio real del dato, y D3 y RF-10 exigen registrar cada cambio. <br>• Registrar solo una parte haría la bitácora menos completa. <br>• Es el mismo criterio que Z-10 de la HU-08. |
| Z-10 | La skill `pick-ui-library` no existe en el entorno. | Informativa, igual que en las HU-05 a HU-09. La única dependencia nueva es PapaParse, que pide D27. |
| Z-11 | La vista previa no dice si cada fila será nueva o actualizará una existente. | **Se acepta así para la HU-11:** <br>• Los escenarios no lo piden. <br>• Al grabar, el resultado informa «N nuevas · M actualizadas» (A-7). <br>• Mostrarlo por fila exige cambiar `validar_carga_factores`. <br>Queda como **propuesta para el cliente**, no como deuda: no es un defecto ni falta nada del criterio. |
| Z-12 | La grilla no tiene la columna de fecha de modificación que menciona el escenario 3. | Informativa. La fecha queda guardada (`modificado_en`, verificado en la base) y se ve en «Modificar» como «Última modificación». La grilla de D22 no cambia. |
| Z-13 | Seis pruebas anteriores (HU-02, HU-05 G5 y G7, HU-08 K6) buscan la calificación de María por instrumento y esperan una sola. M3 dejó AIG 132080 y ADP 132081, así que `test:api` da 42/50. | **(b) Las pruebas se corrigen y los datos de M3 se quedan.** <br>• Es el mismo defecto que B-4: una prueba que supone que nadie más tiene datos. <br>• Borrar las filas (opción a) solo escondería el problema. <br>• Cada prueba busca por la **llave completa** (instrumento + fecha + secuencia) o por `calificacion_oficial_id` / id conocido, nunca solo por instrumento. <br>• Lo que prueba cada una no cambia; la auditoría lista cada prueba tocada con su antes y después. <br>• G7 (d) se revisa sola, una vez corregida G7 (a). Si sigue fallando, se reporta. <br>• Las filas 132080 y 132081 quedan como datos de demostración de la carga 47. |

**Cierre de la HU-11:** cuando `test:api` esté completo y en verde, se haya actualizado la auditoría y queden 0 sesiones abiertas, la HU-11 queda **cerrada técnicamente** y NUAM-31 pasa a *En revisión*. El `git push` se pide aparte, con el OK del usuario.

**Cierre (3-dic): la HU-11 queda cerrada técnicamente.** Se verificó en `1ff67a5` y `3e960c5`.
- Z-13 (b) está aplicada. HU-02 Escenario 1, G5 Escenario 1, G7 (a) y K6 buscan por instrumento + fecha + secuencia. Lo que comprueba cada prueba no cambia.
- G7 (d) no se tocó: fallaba solo por arrastre de G7 (a).
- **G5 Escenario 3: se acepta que ahora consulte Andrés.** El escenario es «origen Archivo sin datos devuelve 0 filas, sin error», y lo que importa es la forma de la respuesta vacía, no el usuario que consulta. Como María ya tiene filas Archivo, la Corredora Y es la que no tiene datos. Lo verifiqué en la nube: 0 filas ARCHIVO fuera de la Corredora X. Si alguna vez la Corredora Y carga un archivo, esta prueba deberá cambiar de filtro, igual que cambió aquí.
- La vista entrega `fecha_pago` como texto DD-MM-AAAA y la tabla como date. Las pruebas ya lo toman en cuenta.

Resultados:
- `test:api`: 48/50, con 2 omitidas por ser la medición única.
- `npm test`: 289/289. El Tech Lead lo repitió.
- `db:test`: 168/168.
- lint, typecheck y build: limpios.
- gitleaks: sin hallazgos.

Estado de la nube: 0 sesiones, 10 calificaciones, 7 cargas y 60.380 registros en la bitácora. NUAM-31 pasa a *En revisión*. El `git push` espera el OK del usuario.

**Adenda 6 del 10-dic-2026: la carga por factores también admite hasta 3.000 filas (misma regla que la adenda 16 de D31).**

**Lo que muestran los datos.** La medición de la adenda 4 (validar 3,7 s y grabar 34 s con 10.000 filas) usó solo 3 factores por fila, el caso liviano. El peor caso no estaba medido: 30 factores con 8 decimales, una descripción de 200 caracteres y un NEMO de 20.
- **Peso:** 8,44 MB por envío. La HU-11 manda el archivo dos veces (validar y grabar), así que son unos 17 MB por carga. El gateway lo acepta.
- **Validar por la API como María, sin grabar:** 11,5 s, 11,0 s y 17,4 s. La mediana es **10,3 s** en el servidor, contra una meta de 5 s, y **no cumple**. Dentro de la base toma 3,3 s; el resto es recibir y leer el JSON. No choca con el timeout de 8 s, porque `validar_carga_factores` lleva su propio `statement_timeout` de 60 s.
- **Grabar por SQL, dentro de BEGIN … ROLLBACK:** 24,2 s en total (sentencia 16,4 s y triggers 7,9 s), así que **cumple** la meta de 45 s. La base subió a 400 MB por la transacción revertida y bajó a 366 MB con VACUUM (ANALYZE).

**Decisión del Tech Lead:**
1. **Se descarta el patrón por lotes para la HU-11.** Antes del 16-dic el camino más corto es el mismo límite de montos, y **un solo límite de 3.000 filas** para las dos cargas es una regla más simple para el usuario y para la defensa. Es una restricción del plan Free de Supabase (instancia Nano).
2. **Migración `20261210160000_limite_carga_factores.sql`, revisada y aprobada:**
   - `privado.verificar_filas_carga` pasa de 10.000 a 3.000 filas, con el mismo mensaje de montos («la carga admite hasta 3.000 filas»). De ella dependen `validar_carga_factores` y `grabar_carga_factores`.
   - `preparar_lote_montos` se reescribe solo para corregir un comentario que dejaba de ser cierto. El Tech Lead verificó que conserva `SET statement_timeout = '60s'`: `CREATE OR REPLACE` conserva los permisos, pero **reemplaza los `SET`** por los de la nueva definición.
   - En la app queda una sola constante, `FILAS_MAXIMAS = 3000`, y se elimina el código que quedaba sin uso: `FILAS_MAXIMAS_MONTOS`, el parámetro `tipo` de `traducirErrorCarga`, `filasMaximas` y `maximo`.
3. **Aplicada el 10-dic con el OK del usuario** (PR #26). Medición de confirmación, 3 corridas de validar con 3.000 filas del peor caso por la API, sin grabar:

   | Corrida | Cliente | Servidor | Envío |
   |---|---|---|---|
   | 1 | 3,76 s | 2,25 s | 2,53 MB |
   | 2 | 3,38 s | 2,49 s | 2,53 MB |
   | 3 | 4,11 s | 2,33 s | 2,53 MB |
   | **Mediana** | **3,76 s ✓** | 2,33 s | |

   - db:test 218/218, test:api 61 más 3 omitidas y db:types sin cambios.
   - Verificación con SQL de solo lectura: el tope quedó en 3.000, `preparar_lote_montos` conserva `{search_path=public, statement_timeout=60s}` y los permisos no cambiaron. La base está en 353 MB.
4. **Fe de erratas:** la decisión se encargó como «adenda 3 de D27», pero D27 ya tenía una adenda 3 (1-dic). La correcta es **esta adenda 6**.
   - La cabecera de la migración ya aplicada se deja como está, porque una migración aplicada no se edita.
   - Las demás referencias de la app y de las pruebas se corrigen a «adenda 6» en el PR #26.
5. **B7 (HU-03) queda con margen.** Después de transacciones revertidas grandes, el conteo de la bitácora llegó a leer 5.185 bloques, sobre el máximo de 5.000, porque las páginas pierden la marca de visibilidad hasta el siguiente VACUUM. Con VACUUM vuelve a ~1.200. El tope de B7 sube a **10.000 bloques**: sigue detectando el defecto original, el conteo que leía la fila completa (~39.000 bloques), y deja de depender de cuándo corrió el autovacuum.

### D28: diseño de copiar una calificación como base · Decidida por el Tech Lead (3-dic-2026; HU-10, RF-04, RF-06, RF-09, D23, D24, D25)

**Contexto.**
- La HU-11 quedó cerrada técnicamente y subida el 3-dic, así que la HU-10 puede partir (D27).
- La HU dice: *«Como analista tributario, quiero copiar una calificación existente como base de una nueva, para no ingresar de nuevo los mismos datos.»* Es Could, de 3 puntos.
- El plan de pruebas (§4, fila HU-10) espera un «formulario con los datos copiados y secuencia nueva».
- El cliente no ha definido la regla de Copiar (hallazgo 9). En el informe EV2, el botón quedó visible pero deshabilitado mientras tanto.
- Por eso esta decisión usa una **regla propuesta por el equipo**. Queda anotada como **supuesto S-10 para el cliente** y debe confirmarse en la próxima revisión.

**Hallazgo del Tech Lead al diseñar (SQL de solo lectura del 3-dic):** el ingreso manual no rechaza una llave igual a la de una oficial.
- `privado.preparar_calificacion` solo busca la llave repetida dentro de la propia corredora (`corredor_id = mi_corredor()`).
- Si un analista ingresa a mano la misma llave de una oficial, se graba una fila **sin vínculo** (`calificacion_oficial_id` nulo).
- `v_calificaciones_vigentes` solo oculta la oficial cuando existe un ajuste vinculado. Por eso la grilla mostraría **las dos filas** con la misma llave, y eso rompe la prioridad de lo local sobre la Bolsa (RF-09).
- Hoy no hay ningún caso en la nube: la consulta de cruce dio 0 filas.
- Copiar lo haría probable, porque el formulario llega con la llave de la oficial ya escrita.
- La carga por CSV no tiene este problema: busca la oficial y crea el ajuste (D27, Z-3).
- Por cero deuda técnica, **se corrige dentro de esta HU** (C-6).

| # | Tema | Decisión |
|---|---|---|
| C-1 | Quién | Solo el **analista**, como Modificar y Eliminar (D25 E-6). El auditor y el administrador no ven el botón, y la base lo exige otra vez, porque se graba con `ingresar_por_montos` o `ingresar_por_factores`, que piden `es_analista()`. |
| C-2 | Qué se copia | **Cualquier fila que el analista ve en la grilla:** una propia, un ajuste o una oficial, de cualquier origen. Copiar necesita una fila seleccionada. Sin selección, el botón queda deshabilitado con la nota de siempre. Con selección, la nota dice «Copiar `<instrumento · fecha>` como base de una calificación nueva.». |
| C-3 | Resultado | Copiar **no graba nada**: abre el formulario de ingreso con los datos copiados. Recién al presionar Grabar se crea una **calificación nueva**:<br>• de la corredora del analista y con origen **MANUAL**;<br>• **sin vínculo con la fila copiada**: nunca es un ajuste;<br>• la fila copiada no cambia.<br>Para ajustar una oficial sigue existiendo Modificar (D25). |
| C-4 | Campos | **Se copian:** mercado, ejercicio, instrumento, fecha de pago, descripción, ISFUT y factor de actualización.<br>**Si la fila tiene montos** (algún monto no nulo), el formulario abre en la pestaña **Montos** con esos montos, y Grabar exige Calcular, igual que en D23 M-5.<br>**Si no tiene montos** (se ingresó por factores, viene de un archivo o es una oficial sin montos), abre en la pestaña **Factores** con los 30 factores (D24).<br>**No se copian:** id, secuencia, origen, corredora, `carga_id`, `calificacion_oficial_id`, la versión ni las fechas de creación y modificación. |
| C-5 | Secuencia | **Siempre llega vacía** («secuencia nueva», plan de pruebas).<br>• Instrumento **inscrito**: el analista escribe una secuencia, y es obligatoria.<br>• Instrumento **no inscrito**: el campo dice «Se asigna al grabar» y la base asigna una nueva (D23 M-4), así que nunca choca.<br>Cualquier campo de la cabecera se puede cambiar antes de grabar. |
| C-6 | Llave repetida (corrige el hallazgo) | Una migración cambia `privado.preparar_calificacion` con `CREATE OR REPLACE`, sin cambiar su firma ni su modo `SECURITY INVOKER`. Después de la búsqueda de duplicado en la propia corredora, que se mantiene igual, agrega otra:<br>• si existe una **oficial** (`corredor_id IS NULL`) con la misma llave, se rechaza con `CALIFICACION_OFICIAL_EXISTE` y SQLSTATE `22023`;<br>• el mensaje es: «Ya existe una calificación oficial de la Bolsa con ese ejercicio, instrumento, fecha de pago y secuencia. Para ajustarla, selecciónala en la grilla y usa Modificar.».<br>La regla vale para todo ingreso manual (HU-06, HU-07 y HU-10), porque las tres usan la misma función.<br>**No cambia:** `ingresar_por_*` (solo heredan la regla), la carga por CSV ni las funciones de modificar.<br>El programador debe verificar, y dejar escrito, que ninguna otra función llama a `preparar_calificacion`. |
| C-7 | Pantalla | Ruta **`/calificaciones/:id/copiar`**, solo para el analista (`SoloRoles ['analista']`).<br>• Igual que en D25 E-7, carga la fila con `cargarCalificacion` y **reutiliza el formulario** de `IngresoCalificacionPage`, sin duplicar la página. Se agrega un modo `copia` al formulario: los valores iniciales salen de C-4 y C-5, y Grabar usa el ingreso normal.<br>• Si `cargarCalificacion` devuelve `ajusteId`, se copia ese ajuste, que es lo que el analista ve en la grilla.<br>• Si el id no es válido, se vuelve a la grilla. Si la fila no existe o no se puede ver, aparece el aviso de siempre.<br>• **Título:** «Copiar calificación».<br>• **Bajo el título:** «Copia de `<instrumento · fecha · secuencia>`. Se grabará como una calificación nueva de tu corredora.».<br>• El botón **Copiar** va junto a Modificar y Eliminar.<br>• Al grabar o cancelar, el comportamiento es el mismo del ingreso. |
| C-8 | Bitácora | El alta queda en la bitácora como un INSERT normal, con origen MANUAL (RF-10 del informe U1). No se guarda de qué fila se copió, porque haría falta una columna nueva y la HU no lo pide. Queda como **propuesta para el cliente**, no como deuda. |
| C-9 | Datos de las pruebas manuales | Hoy ninguna calificación de la nube tiene montos (verificado el 3-dic), así que para probar la pestaña Montos, M1 primero ingresa una por montos. Todas las filas que se creen en M1 a M3 **se eliminan al final con Eliminar**, por María en la pantalla, y la eliminación se captura. Así no vuelve a pasar lo de Z-13 de D27. Las pruebas automáticas buscan por id o por la llave completa, nunca solo por instrumento. |

**Escenarios (propuestos por el equipo; supuesto S-10):**
1. **Copiar:** un analista selecciona una calificación y presiona Copiar. Se abre el formulario con los datos copiados y la secuencia vacía, o con «Se asigna al grabar» si el instrumento no está inscrito.
2. **Grabar la copia:** con una secuencia nueva, se crea una calificación nueva de origen Manual y la original no cambia.
3. **Llave repetida:** si la llave queda igual a la de una calificación propia o a la de una oficial, no se graba y se explica por qué.
4. **Permisos:** sin selección, Copiar queda deshabilitado. El auditor y el administrador no ven el botón.

**Fuera de alcance (no es deuda; son otras HU o propuestas para el cliente):** copiar varias filas a la vez, copiar para otra corredora, guardar el origen de la copia en la bitácora (C-8) y la publicación oficial (HU-14).

**Adenda 1 (3-dic): revisión de la migración `20261203120000` (commit `bfc7e16`).**

**Se aprueba la migración.** El Tech Lead la revisó completa:
- El cuerpo de la función es idéntico al que está desplegado en la nube, que leyó con `pg_get_functiondef` el mismo día. La única diferencia es el segundo `IF EXISTS` de C-6, que va después del duplicado propio.
- La firma, `SECURITY INVOKER`, el `search_path` y los permisos no cambian.
- La búsqueda de la oficial usa el índice `uq_calificacion_llave`, que es `NULLS NOT DISTINCT`, así que no agrega costo apreciable.
- Solo `ingresar_por_montos` e `ingresar_por_factores` llaman a la función.

**Ensayo revertido:** 173 de 173, es decir, las 168 previas más 5 de HU10-C1. Sin la migración, el mismo ensayo da 171 de 173, así que las pruebas sí detectan el problema.

| # | Reporte | Decisión del Tech Lead |
|---|---|---|
| Z-1 | HU08-K3 (H-2) y H13 armaban su escenario ingresando a mano la llave de una oficial, que C-6 ahora prohíbe. El programador cambió el orden: primero graba la fila propia y después publica la oficial. | **Se acepta.** <br>• Lo que comprueban las dos pruebas no cambia: con la llave ocupada por una fila propia, ajustar la oficial responde `CALIFICACION_DUPLICADA` y no crea nada. <br>• El nuevo orden es el único camino real que queda para llegar a ese estado. <br>• Es válido cambiar la preparación de una prueba de una HU cerrada si no se debilita lo que prueba (el mismo criterio de B-4 de D27). |
| Z-2 | El caso del orden inverso sigue siendo posible: la Bolsa publica una oficial con la misma llave que una fila que la corredora ya había ingresado. | **No es deuda de la HU-10.** Publicar oficiales es de la HU-14. **Su diseño deberá decidir qué hacer en ese caso:** vincular la fila como ajuste o avisar. Queda como entrada obligatoria para el encargo de la HU-14. |
| Z-3 | HU10-C1 usa la María ficticia del archivo de pruebas, y la «llave propia» de (c) es la fila que graba (e). El bloque va después de la HU-08 y usa variables propias. | **Se acepta.** Prueba lo mismo que pide el encargo, dentro de la transacción revertida. |

**Comandos para el usuario:**
1. `npx supabase db push --remote --dry-run`, que solo debe listar `20261203120000`;
2. `npm run db:push`;
3. `npm run db:test`, que debe dar 173 de 173.

**La pantalla (NUAM-58) puede empezar ya:** es la misma HU y no depende del push, salvo la prueba C2, que se corre después.

**Adenda 2 (3-dic): migración `20261203120000` aplicada.** El usuario dio su OK («Sí, autorizo») y el Tech Lead la aplicó:
1. El ensayo en seco listó solo `20261203120000`.
2. `npm run db:push` se detuvo porque el CLI pide confirmación en modo agente y no cambió nada. Con el OK ya dado, se aplicó con `npx supabase db push --remote --yes`.
3. `npm run db:test` dio **173 de 173 OK**, todo revertido.

Verificación en la nube con SQL de solo lectura:
- `preparar_calificacion` tiene la regla de C-6, sigue en `SECURITY INVOKER` y `anon` no la puede ejecutar;
- la última migración es `20261203120000`;
- hay 10 calificaciones y 0 sesiones abiertas.

NUAM-68 pasa a *Hecho*. La prueba C2 por la API real ya se puede correr.

**Adenda 3 (3-dic): pantalla construida y decisión de Z-4.** Commits revisados: `4551279`, `7711212` y `fa94c47`. Resultados: `npm test` 303/303, `test:api` 49 en verde, 3 en rojo y 2 omitidas, y advisors 19.

El Tech Lead verificó con SQL de solo lectura que las 4 oficiales de la nube (ADP, ADPCL, AGG y AIG) tienen sus 30 factores en 0. En cambio, el ajuste ADP 170 suma 1.

| # | Reporte | Decisión del Tech Lead |
|---|---|---|
| Z-4 | C2 (a) y M2 copian la oficial AIG, pero sus factores están en 0. La base responde `FACTORES_EN_CERO`, la pantalla deja Grabar deshabilitado, y C2 (a), (b) y (d) fallan. | **(a) María escribe un factor antes de grabar** (F8 = 1,00000000), además de la secuencia 900010. <br>• Es justo el uso de la HU: copiar como **base** y corregir lo que cambia. <br>• Se sigue probando la copia de una oficial (C-2), que es el caso más delicado. <br>• Antes de escribir el factor, C2 (a) comprueba que el formulario llegó con los 30 factores de la oficial: hoy son ceros. <br>• Después de grabar, comprueba que la oficial AIG no cambió. <br>• La opción (b) se rechaza, porque copiar un ajuste ya lo cubre M1 con una fila propia, y dejaría sin probar la copia de una oficial. |
| Z-4b | Que las oficiales de la nube tengan los factores en 0 | Informativa. Son datos de demostración de la carga inicial, y publicar oficiales con factores reales es de la HU-14. No es deuda de la HU-10, porque la regla `FACTORES_EN_CERO` (HU-07) funciona como debe. |
| Z-5 | K8 (HU-08) comparaba el objeto completo de botones y fallaba al agregar `copiar`; ahora usa `toMatchObject`. | **Se acepta.** Lo que revisa de Modificar y Eliminar no cambia, y `copiar` se prueba en `copia.test.ts`. |

El guion de M2 cambia igual que C2 (a): María escribe F8 = 1,00000000 y la secuencia 900010 antes de grabar.

**Adenda 4 (3-dic): C2 en verde y decisión de Z-6.** Commits revisados: `08fce9a` y `a4f5d54`. Resultados: `test:api` 52 en verde y 2 omitidas, y `npm test` 303/303. El Tech Lead verificó en la nube 10 calificaciones, ninguna fila con la secuencia 900010 y 0 sesiones.

| # | Reporte | Decisión del Tech Lead |
|---|---|---|
| Z-6 | El guion de M2 pedía ver el mensaje de C-6 antes de escribir F8. Pero con los factores en cero, Grabar está deshabilitado (HU-07), así que el mensaje no puede aparecer en la pantalla. | **Se acepta la propuesta del programador.** El error fue del orden que fijé en la adenda 3. El guion queda así: <br>1. María copia AIG y comprueba que el formulario abre en Factores con los factores de la oficial; <br>2. escribe F8 = 1,00000000 y la secuencia 134636, presiona Grabar y ve el mensaje de C-6, sin que se grabe nada; <br>3. cambia la secuencia a 900010 y graba. <br>Lo que se prueba no cambia: el mensaje de C-6 se ve en la pantalla, y C2 (c) ya lo prueba por la API. |

**Cierre (3-dic): la HU-10 queda cerrada técnicamente.** Commits revisados: `f1258d9` (10 capturas) y `c7c3571` (auditoría).
- **M1 a M3 en verde**, con el guion de la adenda 4.
  - El usuario solo inició sesión: dos veces como María y una como Jorge. El programador no leyó credenciales ni usó tokens.
  - El Tech Lead revisó las capturas de M2.2 (el mensaje de C-6) y de M3.2 (el auditor no tiene botón Copiar), y no muestran contraseñas ni códigos.
- **Resultados:**
  - `npm test`: 303/303, repetido por el Tech Lead;
  - `test:api`: 52 en verde y 2 omitidas;
  - `db:test`: 173/173;
  - gitleaks: sin hallazgos.
- **Nube** (SQL de solo lectura por el CLI, porque el MCP dio un 502 pasajero): 10 calificaciones, 0 restos de M1 y M2, 0 sesiones y 60.490 registros en la bitácora.
- **Queda para el cliente:** el supuesto S-10, que es la regla de Copiar, y la propuesta C-8, que es guardar en la bitácora de qué fila se copió.
- **Queda para la HU-14:** decidir qué pasa cuando la Bolsa publica una oficial sobre una fila propia que ya existe (Z-2).
- NUAM-30 pasa a *En revisión* y NUAM-58 a *Hecho*. El `git push` necesita el OK del usuario.

### D29: siguiente HU y diseño de publicar las calificaciones oficiales · Decidida por el Tech Lead (3-dic-2026; HU-14, RF-08, RF-09, RNF-01, D25 Z-2 de D28)

**Orden.** El usuario no puede hacer ahora la revisión de pares de la E2 (D15) y pidió seguir programando. Las Must están todas cerradas. Quedan:
- HU-12 (Should, 2 puntos), HU-13 (Should, 8), **HU-14 (Should, 5)** y HU-15 (Could, 3).

**Se elige la HU-14**, por tres razones:
- el plan la pone primero (7–8 dic, antes que HU-12 y HU-13);
- tiene entradas abiertas que la necesitan: Z-2 de D28 y las oficiales con los factores en cero (Z-4b);
- sin ella, el administrador no tiene cómo mantener la versión común de la que parten todas las corredoras.

La revisión de pares de la E2 sigue pendiente y no bloquea, porque las HU quedan en *En revisión* hasta que se haga.

**La historia:** *«Como administrador de la Bolsa, quiero publicar las calificaciones oficiales de cada evento de capital, para que todas las corredoras partan de la misma información.»* Subtareas: T1 (opción de publicación) y T2 (prueba de que se conservan los ajustes locales).

**Lo que ya existe (verificado el 3-dic con SQL de solo lectura):**
- La RLS de `calificaciones` y `factores` ya deja al administrador insertar, modificar y eliminar **solo** filas oficiales (`corredor_id IS NULL`).
- `es_admin()` exige segundo factor (`aal2`).
- La FK `calificacion_oficial_id` es `ON DELETE RESTRICT`: no se puede borrar una oficial que alguna corredora ajustó.
- Los avisos de Realtime por sentencia (D27 Z-2) ya publican en `calificaciones:oficial`.
- Las funciones de ingreso, modificar y eliminar están pensadas para el analista (`es_analista()`).

| # | Tema | Decisión |
|---|---|---|
| P-1 | Quién | **Solo el administrador**, con segundo factor. La base lo exige con `es_admin()`. En la grilla, el administrador ve solo las oficiales (eso no cambia) y tres botones nuevos: **Publicar calificación**, **Corregir** y **Retirar**. El analista y el auditor no ven ninguno. |
| P-2 | Publicar | Usa el **mismo formulario de ingreso** (pestañas Montos y Factores, D23 y D24) en un modo `oficial`, sin duplicar la página. <br>Hay dos RPC nuevas, `publicar_por_montos(p_cabecera, p_montos)` y `publicar_por_factores(p_cabecera, p_factores)`, ambas `SECURITY INVOKER` y con la misma validación que el ingreso. <br>La cabecera se valida en **un solo lugar**: `privado.preparar_calificacion` se generaliza, por ejemplo con un parámetro `p_oficial boolean` que tiene un valor por defecto para no romper a los dos que la llaman hoy. No se copia en otra función (D24 F-2). <br>La fila queda con `corredor_id` nulo, origen **SISTEMA** y `creado_por` igual al administrador. |
| P-3 | Instrumento y secuencia | El administrador publica **solo instrumentos inscritos**, con la secuencia que escribe. <br>• Si el instrumento no existe o no está inscrito, se rechaza con `INSTRUMENTO_NO_INSCRITO`. Inscribir instrumentos queda fuera de alcance (D23 M-7). <br>• Si la llave repite la de otra oficial, responde `CALIFICACION_DUPLICADA`. |
| P-4 | Filas propias con la misma llave (resuelve Z-2 de D28) | Al publicar, cada fila de una corredora que tenga **la misma llave y ningún vínculo** **queda vinculada como ajuste** de la oficial nueva: se le pone `calificacion_oficial_id`. <br>• Así la grilla de esa corredora muestra una sola fila, la suya (RF-09), y sus datos y su origen no cambian. <br>• Como la RLS no deja al administrador modificar filas de corredoras, el vínculo lo hace `privado.vincular_propias(p_oficial bigint)`. Esa función es `SECURITY DEFINER` con `search_path = ''` y vuelve a comprobar `es_admin()`. Solo toca filas con la llave exacta, `corredor_id` no nulo y sin vínculo, y no cambia nada más. <br>• Se le revoca a `PUBLIC` y `anon`. Si la cadena INVOKER lo exige, se le da a `authenticated`. <br>• La bitácora registra el UPDATE de cada vínculo. <br>• La RPC devuelve `{id, vinculadas}`, y la pantalla dice «Publicada.» y, si `vinculadas > 0`, agrega «N corredoras ya la tenían y la conservan como su ajuste.». |
| P-5 | Corregir una oficial (T2) | El administrador corrige **en el mismo registro** la descripción, ISFUT, el factor de actualización y los montos o factores. La llave no se edita (D25 E-2). <br>• **Los ajustes de las corredoras no cambian** (RF-08): esa es la prueba T2. <br>• Se reutiliza la pantalla de modificar (D25 E-7) en modo `oficial`. <br>• La base: el programador revisa si `modificar_por_*` sirve para el administrador sin romper la regla del analista (para el analista, modificar una oficial crea un ajuste). **Si no sirve, lo reporta antes de escribir la migración**, con la alternativa que propone. |
| P-6 | Retirar una oficial | Solo si **ninguna corredora la ajustó**. Si hay ajustes, se rechaza con `OFICIAL_CON_AJUSTES` y el mensaje «No se puede retirar: hay corredoras que la ajustaron.». <br>Usa la confirmación de Eliminar (D25), con el texto «Retirar». La bitácora guarda el DELETE. <br>La regla del analista (`OFICIAL_NO_SE_ELIMINA`) no cambia. |
| P-7 | Realtime | No cambia. Los avisos por sentencia ya notifican `calificaciones:oficial` y el tema de cada corredora cuando se vincula una fila (P-4). Se verifica en la prueba, no se reescribe. |
| P-8 | Datos de las pruebas | Las pruebas manuales y de API usan un evento **ficticio**: AIG, ejercicio 2025, fecha 30-09-2025 y secuencia 900020. Todo se retira o elimina al final, y la nube vuelve a sus 10 calificaciones (lección de Z-13 de D27). <br>**Las 4 oficiales que ya existen no se tocan**, porque las pruebas de HU anteriores dependen de ellas. Corregir sus factores en cero (Z-4b) queda como tarea operativa del administrador cuando el cliente entregue los valores reales. |

**Escenarios (de la historia y de T2):**
1. **Publicar:** el administrador publica una calificación de un instrumento inscrito y todas las corredoras la ven como «Sistema», sin recargar.
2. **Ajustes que se conservan (T2):** si el administrador corrige una oficial que una corredora ajustó, la corredora sigue viendo su ajuste sin cambios, y las demás ven la oficial corregida.
3. **Fila propia previa (P-4):** si una corredora ya tenía una fila con esa llave, queda como su ajuste y la grilla no duplica la fila.
4. **Retirar:** una oficial sin ajustes se retira; una con ajustes no.
5. **Permisos:** el analista y el auditor no pueden publicar, corregir ni retirar, ni por la pantalla ni por la API.

**Fuera de alcance (no es deuda; son otras HU o propuestas para el cliente):** la publicación de oficiales por CSV, inscribir instrumentos, avisar a una corredora cuando cambia una oficial que ajustó, y la carga de montos (HU-13).

**Adenda 1 (3-dic): revisión del §2. Se aprueba el diseño del programador, con condiciones.** El programador revisó la nube con SQL de solo lectura y no escribió SQL ni hizo commits. El Tech Lead confirmó las firmas de `leer_fila`, `preparar_modificacion` y `preparar_calificacion`.

| # | Propuesta | Decisión del Tech Lead |
|---|---|---|
| Q-1 | **P-5:** `preparar_modificacion` acepta `es_admin()`. `modificar_por_*` escriben en la misma oficial cuando el que llama es el administrador (`o_es_oficial AND NOT es_admin()`). Las firmas no cambian. | **Se aprueba.** Es el cambio mínimo y deja igual la rama del analista. |
| Q-2 | **No calzaba (lectura sin bloqueo):** `leer_fila` lee la oficial sin `FOR UPDATE`. Se agrega una rama `IF es_admin()` que la lee con `FOR UPDATE`, y la del analista queda igual. | **Se aprueba.** Evita que dos correcciones simultáneas se pisen. No se toca la rama del analista, porque con `FOR UPDATE` la RLS de UPDATE le escondería la oficial. |
| Q-3 | **No calzaba (P-6):** el administrador no ve los ajustes (RLS), así que un `EXISTS` le diría siempre que no hay. Se propone apoyarse en la FK `ON DELETE RESTRICT` y atrapar `foreign_key_violation` solo de `calificaciones_calificacion_oficial_id_fkey` para responder `OFICIAL_CON_AJUSTES`. Cualquier otra falla se vuelve a lanzar. | **Se aprueba.** <br>• La revisión de la FK no depende de la RLS, y es atómica frente a un ajuste que se crea al mismo tiempo. <br>• Evita una segunda función `SECURITY DEFINER`. <br>• El registro de la bitácora se revierte junto con el subbloque. <br>**Condición:** se compara por nombre de la restricción (`CONSTRAINT_NAME` de `GET STACKED DIAGNOSTICS`), nunca por el texto del mensaje. |
| Q-4 | **P-2 y P-3:** `preparar_calificacion` pasa a `(jsonb, boolean, p_oficial boolean DEFAULT false)`, con `DROP` de la versión anterior y `CREATE` de la nueva en la misma migración. <br>Con `true`: exige `es_admin()` (si no, `SOLO_ADMIN`), acepta solo instrumentos inscritos (`INSTRUMENTO_NO_INSCRITO`, sin crear el instrumento), busca el duplicado entre las oficiales y omite C-6. | **Se aprueba.** <br>• `DROP` y `CREATE` en la misma transacción es correcto, porque un `CREATE OR REPLACE` con otra firma dejaría dos versiones. <br>• Las funciones `ingresar_por_*` se resuelven al ejecutarse, así que no hay que tocarlas. <br>**Condición:** que las 173 pruebas previas pasen **sin tocarlas**, como prueba de que con `false` no cambió nada. |
| Q-5 | `vincular_propias`: `SECURITY DEFINER` con `search_path = ''`, comprueba `es_admin()` y que el id sea una oficial, y toma la llave de esa misma fila. `authenticated` la puede ejecutar porque la llama una RPC INVOKER. | **Se aprueba.** <br>• El esquema `privado` no lo expone la API. <br>• La función vuelve a comprobar el rol, y su UPDATE solo toca filas sin vínculo con la llave exacta. <br>Si el advisor la marca, se justifica en la auditoría (N-2). |
| N-1 | Al vincular, cambia el `modificado_en` de la fila de la corredora. Si alguien la tiene abierta en Modificar, al grabar verá `CALIFICACION_DESACTUALIZADA`. | **Correcto como está:** la fila sí cambió (ahora es un ajuste), y avisar evita grabar sobre un estado viejo. |
| N-3 | Un administrador sin `aal2` recibe `SOLO_ANALISTA` en modificar y eliminar. | **Se acepta.** No se cambian códigos que ya existen, y la pantalla del administrador siempre exige `aal2`. Lo que importa es el `42501`, que lo verifica P14-B (b). |

**Pruebas que se agregan a P14-B:**
- (h) el administrador no puede corregir ni retirar una fila de corredora: no la ve, así que responde `CALIFICACION_NO_ENCONTRADA`, y la fila no cambia;
- (i) un error de FK distinto del de ajustes no se convierte en `OFICIAL_CON_AJUSTES`; si no se puede provocar, se deja razonado en la auditoría;
- (j) el analista que modifica una oficial sigue creando su ajuste: lo cubren las pruebas que ya existen y deben seguir en verde.

**Adenda 2 (3-dic): Z-1 a Z-3, tres pruebas previas que chocan con la condición 2.** El Tech Lead revisó las líneas de HU08-K4 y HU07-J5 en `pruebas_nube.sql`. **La condición 2 de la adenda 1 era demasiado estricta**, y se precisa así: una prueba previa solo puede cambiar si el cambio **lo exige el diseño aprobado**, se aplica en el mismo commit que la migración, y la auditoría la muestra con su antes y después y explica por qué no se debilita. Todas las demás siguen sin tocarse.

| # | Choque | Decisión del Tech Lead |
|---|---|---|
| Z-1 | K4 espera que Paula (`aal2`) reciba `42501\|SOLO_ANALISTA` al modificar o eliminar la fila de María. Con Q-1, Paula pasa la comprobación de rol, pero la RLS le esconde la fila, así que recibe `P0002\|CALIFICACION_NO_ENCONTRADA`. | **(a) Se cambia solo el valor esperado para Paula.** <br>• K4 sigue probando lo mismo: el administrador no puede tocar filas de corredoras, y la fila de María no cambia (K4 ya comprueba su descripción). <br>• Es la misma regla que pide la prueba nueva (h). <br>• Andrés ya recibe ese código por la misma razón. <br>Se rechaza (b), porque agregaría un caso especial solo para mantener un código. |
| Z-2 | El barrido de permisos de K4 exige que toda función de `privado` sea INVOKER con `search_path=public`. `vincular_propias` es DEFINER con `search_path=''`. | **(a) Se excluye solo esa función, por su firma exacta** (`'privado.vincular_propias(bigint)'::regprocedure`), nunca con un patrón de nombre. <br>P14-B le aplica su propia regla: <br>• `prosecdef`; <br>• `search_path=''`; <br>• sin EXECUTE para `anon` ni `PUBLIC`; <br>• con EXECUTE para `authenticated`; <br>• y además, que sea la **única** función DEFINER de `privado`. <br>Así, si mañana aparece otra DEFINER, el barrido de K4 la detecta. |
| Z-3 | J5 usa `'privado.preparar_calificacion(jsonb,boolean)'::regprocedure`, y con el `DROP` de Q-4 todo `db:test` se cae. | **(b) Se aprueba la envoltura.** Esto **reemplaza el DROP y el DEFAULT de Q-4**: <br>• `preparar_calificacion(jsonb, boolean, boolean)` **sin valor por defecto** tiene toda la validación; <br>• la versión de 2 parámetros queda como una envoltura de una línea que la llama con `false`, INVOKER y con `search_path=public`. <br>No hay firmas ambiguas, J5 y `ingresar_por_*` no se tocan, y el barrido de K4 revisa sola la versión de 3 parámetros. |
| (i) | Las únicas FK que apuntan a `calificaciones` son la de los ajustes (RESTRICT) y la de `factores` (CASCADE). Un DELETE de una oficial no puede provocar otra falla de FK. | **Se acepta dejarla razonada en la auditoría.** La comparación por `CONSTRAINT_NAME` se mantiene como resguardo. |

Con esto, **solo cambian dos valores de HU08-K4** (Z-1 y Z-2). Las demás pruebas previas no se tocan.

**Adenda 3 (4-dic): revisión de la migración `20261203180000_publicar_oficiales.sql` antes del db push (commit local `ea8518c`).** El Tech Lead leyó las 528 líneas y comparó con la nube (`pg_get_functiondef`, solo lectura) las seis funciones que se reemplazan.

| Punto | Resultado |
|---|---|
| Rama del analista | **Sin cambios.** El cuerpo de `preparar_calificacion` con `false` es el de la nube, línea por línea, solo anidado bajo `IF p_oficial`. `leer_fila`, `preparar_modificacion`, `modificar_por_*` y `eliminar_calificacion` solo agregan la rama `es_admin()`. |
| Z-3 (b) | La versión de 3 parámetros no tiene DEFAULT. La de 2 es una envoltura SQL de una línea, INVOKER y con `search_path=public`. No hay firmas ambiguas. |
| `vincular_propias` | DEFINER, `search_path=''`, nombres calificados. Vuelve a comprobar `es_admin()` y que sea oficial, y hace un solo UPDATE de la llave exacta sobre filas con corredora y sin vínculo. Sin EXECUTE para `anon` ni `PUBLIC`. |
| Q-3 | Retirar compara `CONSTRAINT_NAME` con `calificaciones_calificacion_oficial_id_fkey` y vuelve a lanzar cualquier otra falla. La prueba (i) lo provoca con una FK temporal, así que ya no queda solo razonada. |
| Pruebas previas | Cambian solo el valor de Paula en K4 (Z-1), la exclusión por `regprocedure` exacto (Z-2) y el texto del OK de K4, que quedaba falso. **Se acepta el texto**, porque no cambia lo que se comprueba. |
| Ensayo | 182 de 182 (173 previas y 9 nuevas) en una transacción revertida. (g) queda cubierta por las previas en verde. |

**Decisión: migración aprobada para el db push**, con el OK del usuario.
**Observación:** la prueba (i) crea una tabla con FK hacia `calificaciones` dentro de la transacción revertida. Eso bloquea escrituras sobre `calificaciones` durante los segundos que dura `db:test`. Se acepta porque `db:test` ya corre en la nube y no hay usuarios reales.

**Adenda 4 (4-dic): migración aplicada y pantalla T1b (commit local `8e751a0`).**
- El usuario autorizó el db push.
- El Tech Lead verificó en la nube, con una consulta de solo lectura:
  - la última migración es `20261203180000`;
  - hay 10 calificaciones, 0 sesiones y ningún instrumento TP14;
  - las oficiales 41 a 44 siguen sin `modificado_en`;
  - `vincular_propias` es la única función DEFINER de `privado`.
- El programador informó estos resultados:
  - 182 de 182 en `db:test`;
  - advisors en 19;
  - 330 pruebas unitarias;
  - 57 pruebas de API y 2 omitidas.

| # | Consulta | Decisión del Tech Lead |
|---|---|---|
| W-1 | K8 de `seleccion.test.ts` cambia: la selección pasa de «solo el analista» a «analista o administrador». | **Se acepta.** Lo exige T1b, porque Corregir y Retirar necesitan una fila seleccionada. La prueba sigue fijando que los botones del analista son solo suyos y que el auditor no selecciona. Va en la auditoría con su antes y después. |
| W-2 | El mensaje de vinculadas se escribe en singular cuando es 1: «1 corredora ya la tenía y la conserva como su ajuste.» | **Se acepta**, porque es mejor castellano. Desde 2 en adelante se usa el texto del encargo. |
| W-3 | En el formulario de publicar, el botón sigue diciendo «Grabar». | **Se cambia a «Publicar»**, solo en el modo de publicar. El botón debe nombrar la acción. Además, la pantalla se titula «Publicar calificación oficial» y la respuesta es «Publicada.». En Corregir sigue «Grabar», igual que en Modificar. |

**Orden para cerrar:**
1. W-3 con su prueba unitaria.
2. El informe de break-ui.
3. M1 a M3, con el usuario iniciando sesión y su segundo factor.
4. La auditoría con todas las evidencias.

**Adenda 5 (4-dic): C-1, M2 no cuadraba.**
- El programador revisó el guion y encontró un problema en M2. En M1 la oficial se publica con F8 = 0,6 y F11 = 0,4. M2 pedía corregir solo F8 a 0,7, y con eso la suma de F8 a F16 queda en 1,1. La regla de la HU-07 deshabilita Grabar, así que M2 no se podía completar.
- **Error del Tech Lead al escribir M2. Se acepta la propuesta:** Paula corrige F8 = 0,7 y F11 = 0,3, que suman 1, igual que en P14-C (b). Andrés ve la oficial con 0,7 y 0,3. El ajuste de María (F8 = 0,5 y F11 = 0,4, suma 0,9) no cambia. Se corrigió la fila M2 del encargo.
- El informe de break-ui (commit `0608a91`) se recibe: corrigió los tres textos que seguían diciendo «grabar» junto al botón «Publicar».

**Nota de cierre (5-dic): HU-14 cerrada técnicamente.**
- **Verificado por el Tech Lead en la nube (SQL de solo lectura):** 10 calificaciones, 0 sesiones, 0 filas con la secuencia 900020 y las oficiales 41 a 44 con `modificado_en` nulo.
- **Verificado por el Tech Lead en el repositorio:** gitleaks sin hallazgos en los 13 commits sin push; 17 capturas de M1 a M3.
- **La auditoría (`2b92339`)** traza P-1 a P-8, Q-1 a Q-5, Z-1 a Z-3, W-1 a W-3 y C-1, y muestra K4 y K8 con su antes y su después.
- **Pruebas reportadas por el programador:** db:test 182/182, npm test 332/332, test:api 57 más 2 omitidas, advisors en 19.
- **Se acepta no volver a correr `test:api` después de W-3**, porque son solo textos de la pantalla. M1 a M3 ejercieron las mismas RPC de punta a punta contra la nube.
- **Se acepta el orden distinto de M3.1 y M2.5**, porque ninguno cambia datos. **Se acepta el clic equivocado de M2.1**, porque no se grabó y la bitácora lo confirma.
- **Pendiente:** el `git push`, con el OK del usuario, y la revisión de pares de la E2 (D15). Las 4 oficiales de demostración siguen con sus factores en cero; es tarea operativa del administrador cuando el cliente entregue los valores (Z-4b).

### D30: siguiente HU y diseño de «Ver formato» del archivo de carga · Decidida por el Tech Lead (5-dic-2026; HU-12, RF-13, D5, D27)

**Orden.** Quedan la HU-12 (Should, 2 puntos), la HU-13 (Should, 8) y la HU-15 (Could, 3). **Se elige la HU-12**, por tres razones:
- el plan la pone antes que la HU-13, y las dos comparten fechas (9 al 11 de diciembre);
- es la que fija **el contrato del archivo en un solo lugar**, y la HU-13 lo va a extender con el formato de montos, en vez de crear un segundo formato;
- es chica y no toca la base.

La HU-15 queda al final, porque es Could.

**La historia:** *«Como analista tributario, quiero ver el formato esperado del archivo antes de cargarlo, para preparar el CSV sin errores.»* Subtarea T1 (NUAM-62): ventana con los campos, tipos, largos y un ejemplo. Criterio del plan de pruebas: cada campo con su posición, tipo, largo, decimales, si es obligatorio y un ejemplo (Unitarias · manual).

**Lo que ya existe (revisado el 5-dic en el código):**
- `lib/csv.ts` define `COLUMNAS_CABECERA`, `COLUMNAS_FACTORES` y `ENCABEZADO_EJEMPLO`, y aplica las reglas con expresiones regulares en `errorCabecera` y `FACTOR_CSV`.
- `carga.ts` tiene los límites (`TAMANO_MAXIMO`, `FILAS_MAXIMAS`) y los textos de cada campo (`CAMPO`).
- `CargaFactoresPage.tsx` muestra un párrafo con las reglas y el encabezado en un bloque `<code>`.
- El nombre oficial de cada factor sale de `columnas_sii` (D6), igual que en `consulta.ts` e `ingreso.ts`.
- Los diálogos usan `<dialog>` nativo con `showModal()`, como `DialogoEliminar.tsx`.
- En la nube hay un solo mercado: `AC` Acciones.

| # | Tema | Decisión |
|---|---|---|
| F-1 | Alcance | Botón **«Ver formato»** en la pantalla «Carga x Factor» (HU-11), que hoy solo usa el analista. Abre un diálogo con el formato del **archivo de factores**. <br>El formato de montos lo agrega la HU-13 al mismo contrato, porque esa carga todavía no existe. **No es deuda.** |
| F-2 | Una sola fuente | Un módulo `lib/formatoCsv.ts` describe cada columna con estos datos: <br>• posición; <br>• nombre; <br>• tipo; <br>• largo máximo; <br>• decimales; <br>• si es obligatoria; <br>• un ejemplo; <br>• la regla en palabras. <br>**`leerCsv`, el diálogo, el párrafo de la pantalla y el ejemplo descargable salen de ese módulo.** <br>Se eliminan las listas y los límites repetidos. `COLUMNAS_CSV` y `ENCABEZADO_EJEMPLO` se derivan del contrato. <br>Las expresiones regulares pueden quedarse en `csv.ts`, pero la descripción tiene que coincidir con ellas, y lo comprueba F-5. |
| F-3 | Contenido | Una tabla de 36 filas: las 6 de la cabecera y F8 a F37. <br>• Columnas: Posición · Campo · Tipo · Largo · Decimales · Obligatorio · Ejemplo · Regla. <br>• Los factores muestran el nombre oficial del SII (D6), leído de `columnas_sii` como en la HU-07. Si la lectura falla, se muestra solo `F8` y el diálogo sigue funcionando. <br>• Debajo, las **reglas del archivo**: <br>&nbsp;&nbsp;– UTF-8 con o sin BOM; <br>&nbsp;&nbsp;– separador `;`; <br>&nbsp;&nbsp;– el encabezado va en la fila 1 y no distingue mayúsculas; <br>&nbsp;&nbsp;– coma decimal; <br>&nbsp;&nbsp;– un factor vacío vale 0 y no se redondea; <br>&nbsp;&nbsp;– la suma de F8 a F16 no puede pasar de 1; <br>&nbsp;&nbsp;– hasta 10 MB y 10.000 filas; <br>&nbsp;&nbsp;– las celdas se leen como texto y nunca se evalúan como fórmulas; <br>&nbsp;&nbsp;– una fila con la misma llave actualiza en vez de duplicar (D5); <br>&nbsp;&nbsp;– el NEMO tiene que existir en ese mercado. <br>**Los valores salen del código, no de este documento.** Si el código y D27 A-2 no coinciden, se reporta como Z antes de elegir uno. |
| F-4 | Ejemplo descargable | Botón **«Descargar ejemplo»**: genera en el navegador un `.csv` con el encabezado y una fila de ejemplo armada con los ejemplos del contrato. Usa UTF-8 con BOM, para que Excel muestre bien los acentos. <br>No llama a la red ni a Storage. El ejemplo tiene que pasar `leerCsv` **sin errores**. |
| F-5 | Prueba de contrato | Pruebas unitarias que fallen si el contrato y el lector se separan: <br>• el ejemplo pasa `leerCsv` sin errores; <br>• por cada columna, un valor que rompe su regla (largo + 1, decimales + 1, vacío si es obligatoria, letra en un número) da error en esa misma columna; <br>• el encabezado del diálogo es igual al que exige `leerCsv`. |
| F-6 | Diálogo | `<dialog>` nativo con `showModal()`, título «Formato del archivo», foco inicial en Cerrar; Esc cierra y el foco vuelve a «Ver formato». <br>La tabla lleva `<caption>` y `<th scope>`. <br>A 375 y 320 px la página no se desplaza a lo ancho: la tabla va dentro de un contenedor con desplazamiento propio, con `tabIndex=0` y nombre accesible, o se apila en tarjetas. El programador elige y lo justifica. |
| F-7 | Sin base | No hay migración ni cambios en la base, la RLS o Storage. `db:test` y `test:api` deben seguir en verde sin tocarlos. |

**Pruebas:** P12-U (unitarias, F-2 a F-6), break-ui sobre el diálogo y M1 (manual, con el usuario iniciando sesión como María). No hace falta P12-B ni P12-C, porque la HU no toca la base ni la API.

**Fuera de alcance (no es deuda; son otras HU):** el formato de montos y su carga (HU-13), exportar (HU-15) y la carga de oficiales por CSV (no está en el backlog).

**Adenda 1 (5-dic): revisión del §2 del encargo, Z-1 a Z-5.** El programador armó la tabla de las 36 columnas con lo que hace el código hoy y la comparó con D27 A-2. Coinciden, salvo cinco puntos. Las reglas que A-2 no menciona, pero que vienen de D23 M-3 y A-4, se aceptan como están.

| # | Punto | Decisión del Tech Lead |
|---|---|---|
| Z-1 | `leerCsv` reconoce las columnas por su nombre, en cualquier orden. | **(a)** En el diálogo, la columna se llama **«Orden en el ejemplo»** y no «Posición». Se agrega la regla: «las columnas se reconocen por su nombre y pueden ir en otro orden». El código no cambia. No se rechazan archivos que hoy son válidos. |
| Z-2 | SEC_EVE acepta hasta 9 dígitos en las dos capas, que es el mismo límite del ingreso manual. | **(a)** Se documenta así: largo 9, con ceros a la izquierda aceptados. No hay migración, porque 999.999.999 alcanza de sobra. |
| Z-3 | MERCADO solo acepta mayúsculas. | **(a)** Se documenta: «2 letras en mayúsculas; hoy solo existe AC». Es la regla de la base desde la HU-06, y la HU-12 no toca la base (F-7). |
| Z-4 | El código mide 10 MiB y el texto dice 10 MB. | **(a)** Se mantiene el código y se escribe «hasta 10 MB», como lo muestran Windows y Excel. El número sale del contrato, no queda escrito a mano. |
| Z-5 | Para que M1 dé 0 errores, el NEMO del ejemplo tiene que existir. | **(a)** El ejemplo usa AC, AIG, 2025, 30-09-2025, la secuencia 900030 y factores que suman 1 o menos. **Agregado:** la DESCRIPCION del ejemplo dice «EJEMPLO, reemplazar por la descripción real», para que nadie grabe el ejemplo creyendo que es un dato real. M1 no graba. |

Con esto no hace falta migración. T1a junta en `formatoCsv.ts` las listas, los límites, los textos de CAMPO, el «10.000» y el «10 MB» escritos a mano, y el párrafo de la página.

**Adenda 2 (5-dic): construcción y break-ui (commits locales `e05b466` y `9741b8b`).** El programador informa:
- `npm test` da 392 (las 332 de antes y 60 nuevas), sin cambiar ninguna prueba anterior; lint, tipos y build en verde;
- `db:test` da 182/182 y `test:api` 57 más 2 omitidas;
- la nube sigue con 10 calificaciones y 0 sesiones;
- break-ui encontró 2 defectos de CSS y quedaron corregidos.

| # | Punto | Decisión del Tech Lead |
|---|---|---|
| E-1 | Al bajar por las 36 filas en escritorio, los encabezados salen de la vista. El programador propone dejarlo así, porque `position: sticky` no se queda fijo dentro de un contenedor que solo se desplaza a lo ancho. | **No se acepta dejarlo así.** Sin «Largo» ni «Decimales» a la vista, la tabla deja de servir para lo que pide la HU. <br>**Solución:** el contenedor de la tabla se desplaza **en los dos ejes** (`overflow: auto`) y tiene alto máximo (por ejemplo, `max-height` en `dvh`, dejando visibles el título y Cerrar). Dentro de ese contenedor, `thead th` con `position: sticky; top: 0` sí se queda fijo. La columna «Campo» también va fija a la izquierda, para no perder la fila al desplazarse a lo ancho en el celular. <br>Se repite break-ui en escritorio, a 375 y a 320 px, y con teclado: el contenedor sigue con `tabIndex=0` y su nombre accesible. |
| E-2 | Los 2 arreglos de CSS no tienen prueba unitaria, porque Vitest no lee `.css`. | **Se acepta.** Los respaldan las medidas del navegador y las capturas de antes y después. No se cambia la configuración de Vitest en esta HU. |
| E-3 | «Descargar ejemplo» no se probó en el navegador. | **Se acepta que quede para M1.** Las pruebas unitarias ya comparan el contenido byte a byte. En M1, el archivo descargado se elige en la misma pantalla. |

**M1 se autoriza después de E-1**, con su break-ui repetido.

**Adenda 3 (5-dic): cierre técnico de la HU-12 (commits locales `d395be9` y `2a5bc2d`).** El Tech Lead revisó el diff de E-1 y la auditoría, y comprobó la nube con SQL de solo lectura: 0 sesiones, 10 calificaciones y ninguna con descripción «EJEMPLO».
- **E-1 cumplido en el modo tabla (40rem o más).**
  - El marco usa `overflow: auto` y `max-height: max(16rem, calc(100dvh - 13rem))`.
  - `thead th` es sticky y la esquina «Campo» queda fija en los dos ejes.
  - En M1.3 se desplazó 1899 px hacia abajo y 165 a la derecha, y los títulos y «Campo» quedaron a 1 px del borde.
- **Consulta del programador: E-1 bajo 40rem (tarjetas).**
  - **Se acepta dejar las tarjetas como están.** E-1 pedía «Campo» fijo para no perder de qué fila se trata al desplazarse a lo ancho.
  - Las tarjetas no se desplazan a lo ancho, y cada una empieza con el nombre del campo y lleva la etiqueta en cada dato. Así, el objetivo de E-1 se cumple por diseño.
  - Volver a la tabla a 375 px mostraría de nuevo solo columna y media, que es el defecto que corrigió el break-ui. **No es deuda.**
- **M1 en verde**, con 5 capturas: ver formato, Esc, y el ejemplo descargado y elegido con «1 fila · 0 con errores», sin grabar.
- **Pruebas:** `npm test` da 392; lint, tipos y build en verde; `db:test` 182/182 y `test:api` 57 + 2 sin cambios (F-7). gitleaks no encontró nada.
- NUAM-62 pasa a *Hecho* y NUAM-32 a *En revisión*; la revisión de pares queda para la tanda final de la E2 (adenda 3 de D15).
- Falta el `git push`, con el OK del usuario.

**Cierre (5-dic, noche):** la HU-12 quedó en main (`e701576..649bb44`), con el OK del usuario.

### D31: diseño de la carga masiva de montos · Decidida por el Tech Lead (5-dic-2026; HU-13, RF-12, RF-05, RNF-02, RNF-09, D1, D2, D5, D23, D27, D30)

**Orden.** Quedan la HU-13 (Should, 8 puntos) y la HU-15 (Could, 3). **Se elige la HU-13:** es Should, va antes en el plan (9 al 11 de diciembre) y extiende lo que acaban de dejar la HU-11 (carga) y la HU-12 (contrato del archivo).

**Historia:** *como analista tributario, quiero cargar un archivo con montos de la DJ 1948, para que el sistema calcule los factores de muchos eventos a la vez.* Plan de pruebas: los factores de la vista previa coinciden con RF-05, y las filas con los montos 8 a 19 en cero quedan marcadas. Subtareas: NUAM-63 (T1, cálculo de factores en la vista previa) y NUAM-64 (T2, reutilizar la grabación de la HU-11).

**Verificado en la nube (5-dic, solo lectura).**
- `calcular_factores(jsonb)` y `validar_montos(jsonb)` son PL/pgSQL y trabajan de a una fila; lanzan el primer error que encuentran (`MONTO_INVALIDO:<col>`, `MONTO_NEGATIVO`, `MONTOS_EN_CERO`, `FACTOR_FUERA_DE_RANGO:<col>`).
  - Los montos aceptan hasta 10 enteros y 8 decimales.
  - Cada factor es `round(monto / Σ montos 8..19, 8)` (D1).
- `factores.monto` es `numeric(18,8)`.
- La carga de la HU-11 ya resuelve:
  - la validación por conjuntos, con los validadores `privado.error_*` que devuelven texto (D27 Z-4 y Z-6);
  - el upsert por llave y los ajustes con `privado.crear_ajustes` (Z-3);
  - el límite de 60 s y los avisos de Realtime por sentencia.
- **D5 dice que los montos llevan 4 decimales; el código acepta 8.** Manda el código, igual que en la HU-06: la carga acepta lo mismo que el ingreso por pantalla.

| # | Tema | Decisión |
|---|---|---|
| C-1 | Alcance | **Solo el analista**, para su corredora, con un botón **«Carga x Monto»** junto a «Carga x Factor» en la grilla. <br>La pantalla trae «Ver formato» y «Descargar ejemplo», como la HU-12. <br>Solo se cargan filas de mercados con `calculo_automatico` (hoy, AC). Una fila de otro mercado se marca con `MERCADO_SIN_CALCULO`, igual que en la HU-06. |
| C-2 | Formato del archivo | **Igual que el de factores (D27 A-2), con 3 diferencias:** <br>• **Las columnas de valores se llaman `M8` a `M37`**, no `F8` a `F37`. Así, un archivo de factores elegido en «Carga x Monto», o al revés, se rechaza como error de archivo con un mensaje que dice cuál carga usar. Nunca se leen factores como montos. <br>• Los montos son **enteros o con coma decimal**, de 0 en adelante, con hasta 10 enteros y 8 decimales, sin separador de miles. Una celda vacía vale 0. No se redondea: 9 decimales son un error de la fila. <br>• No hay suma ≤ 1 en el archivo: los factores los calcula la base. <br>El resto queda igual: separador `;`, UTF-8 con o sin BOM, columnas reconocidas por nombre, 10 MB, 10.000 filas, todo leído como texto y la numeración de filas de A-3. |
| C-3 | Un solo contrato | `lib/formatoCsv.ts` pasa a tener **dos formatos con la misma cabecera**: las 6 columnas de la llave se definen una vez, y cada formato agrega sus 30 columnas de valor. <br>• `leerCsv`, el diálogo «Formato del archivo», el párrafo de la página y el ejemplo de cada carga salen del formato que les toca. <br>• **El ejemplo de montos** usa los montos del ejemplo del HDU, los mismos de la prueba P1 de la HU-06. Su DESCRIPCION es «EJEMPLO, reemplazar por la descripción real», como en Z-5 de D30. <br>• Las pruebas de contrato de D30 F-5 se repiten para montos: el ejemplo pasa `leerCsv` sin errores, cada columna tiene una prueba que la rompe y el encabezado del diálogo es el que exige el lector. <br>**Las pruebas de la HU-12 siguen sin cambios.** |
| C-4 | Cálculo | **Los factores los calcula siempre la base** (RNF-02, RNF-09, D23 M-2). El navegador solo revisa el formato de las celdas y nunca convierte un monto a `Number`. <br>**Una sola fórmula, sin duplicar** (mismo patrón que D27 Z-4 y Z-6): <br>• `privado.error_montos(p_montos jsonb) RETURNS text` devuelve el primer error ya formado, o `NULL`. <br>• `privado.factores_de_montos(p_montos jsonb) RETURNS jsonb` devuelve los 30 factores como texto exacto. Es una función SQL, sin `EXCEPTION`. <br>• `validar_montos` y `calcular_factores` pasan a llamarlas **sin cambiar su firma, sus códigos ni sus mensajes**. Las pruebas de las HU-06, HU-08 y HU-14 siguen en verde sin tocarlas. <br>• El caso de borde de D1 también se respeta: después de redondear, los factores de una fila pasan por `privado.error_factores`, igual que en el ingreso. Si F8 a F16 suman más de 1 por el redondeo, la fila se marca con ese error y no se graba. |
| C-5 | Vista previa (T1, NUAM-63) | Hay dos capas, como en D27 A-4. <br>• **Navegador:** formato de cada celda, montos 8 a 19 en cero y llaves repetidas en el archivo. <br>• **Base:** `previsualizar_carga_montos(p_filas jsonb) RETURNS jsonb`, `SECURITY INVOKER`, `search_path=public` y `SET statement_timeout = '60s'`. **No escribe nada.** <br>&nbsp;&nbsp;– Devuelve `{errores: [{fila, columna, codigo}], factores: [{fila, f: [30 textos]}]}`. <br>&nbsp;&nbsp;– Aplica las reglas de cabecera de la HU-11, el instrumento existente y el mercado con cálculo (`error_mercado_existe(…, true)`). <br>&nbsp;&nbsp;– Las filas con error no traen factores. <br>&nbsp;&nbsp;– Trabaja por conjuntos (`jsonb_to_recordset` + LATERAL) y no usa bloques `EXCEPTION`. <br>• **Pantalla:** muestra todas las filas, con cada error en su celda y el resumen «N filas · M con errores». <br>&nbsp;&nbsp;– Los **30 factores calculados** de cada fila se ven en la vista previa, con los nombres oficiales de `columnas_sii`, en el formato de 8 decimales con coma de `lib/formato.ts`. Cómo mostrarlos (fila expandible, panel o columnas) lo decide el programador con las skills de diseño, y lo prueba en break-ui. <br>&nbsp;&nbsp;– Una fila con los montos 8 a 19 en cero queda marcada con `MONTOS_EN_CERO` (plan de pruebas). <br>• Grabar se habilita solo con cero errores en las dos capas. |
| C-6 | Grabado (T2, NUAM-64) | `grabar_carga_montos(p_nombre_archivo text, p_ruta text, p_filas jsonb) RETURNS jsonb`, con los mismos atributos y el mismo resultado `{carga_id, insertadas, actualizadas}` que `grabar_carga_factores`. <br>• **Se reutiliza la grabación de la HU-11, sin copiarla:** su cuerpo se saca a una función interna en `privado` que recibe el tipo de carga y las filas ya con sus factores. `grabar_carga_factores` la llama **sin cambiar su firma, sus códigos ni su comportamiento**, y todas las pruebas de la HU-11 (Q1 a Q6, G4) siguen en verde sin tocarlas. <br>• `grabar_carga_montos`: <br>&nbsp;&nbsp;– vuelve a validar todo y **vuelve a calcular los factores en la misma transacción**; nunca recibe factores del cliente; <br>&nbsp;&nbsp;– con cualquier error responde `CARGA_CON_ERRORES` y no graba nada; <br>&nbsp;&nbsp;– usa la misma regla de ruta (`ARCHIVO_NO_ENCONTRADO`); <br>&nbsp;&nbsp;– crea `cargas_masivas` con **`tipo MONTO`**; <br>&nbsp;&nbsp;– aplica el mismo upsert por llave, **guardando los montos y los factores**: si la fila no existe, INSERT; si existe, UPDATE solo de lo que cambia; si la llave es de una oficial, crea el ajuste con `crear_ajustes`. <br>• Las filas grabadas quedan con origen `ARCHIVO` y su `carga_id`. Cargar dos veces el mismo archivo no duplica nada. <br>• La llave sale completa del archivo, también para instrumentos no inscritos (D27 Z-8). |
| C-7 | Permisos | Las dos RPC nuevas se revocan a `PUBLIC` y `anon` y se dan a `authenticated`. <br>Solo el analista puede usarlas (`42501 SOLO_ANALISTA`), y la corredora sale de la sesión. <br>No se agrega ninguna función `SECURITY DEFINER` y no cambia ninguna política de RLS ni de Storage. |
| C-8 | Pantalla | **No se duplica la página:** `CargaFactoresPage` se generaliza en una página de carga con el tipo `factores` o `montos`. <br>• La ruta nueva lleva `SoloRoles ['analista']`, igual que «Carga x Factor». <br>• El flujo es el de D27 A-7: elegir, revisar, validar en la base, subir a `cargas-csv` y grabar. <br>• Al terminar muestra «Carga grabada · N nuevas · M actualizadas» y vuelve a la grilla. <br>«Carga x Factor» debe quedar exactamente igual para el usuario. Sus pruebas siguen en verde; si alguna tiene que cambiar por la generalización, la auditoría muestra el antes, el después y por qué no queda más débil. |
| C-9 | Rendimiento | Las mismas metas de la HU-11: <br>• vista previa de 10.000 filas en el navegador en menos de 3 s (D7); <br>• `previsualizar_carga_montos` de 10.000 filas en **5 s o menos** en la base; <br>• grabado de 10.000 filas en **35 s o menos** en la base. <br>Si algo no se cumple, se reporta como Z, sin bajar los límites. <br>Si el grabado en la base pasa de 8 s, se repite **una** medición por la API, con el mismo procedimiento de la HU-11 (adenda 2 de D27): umbral de 45 s y limpieza por Eliminar. Se corre después del `db push` y en una sesión acordada. |
| C-10 | Migración | **Una sola** migración. Antes del `db push` la reviso yo; luego van el `--dry-run` y el OK del usuario. <br>Después del push: advisors sin hallazgos nuevos (hoy hay 19), tipos regenerados y `db:test` en verde. |

**Fuera de alcance (no es deuda; son otras HU o preguntas para el cliente):**
- leer el PDF de la DJ 1948 o enviar la DJ al SII (D2, HU-16 Won't);
- cargar montos de oficiales por el administrador;
- el cálculo para CFI y fondos mutuos (D4);
- exportar (HU-15).

**Adenda 1 del 5-dic-2026: revisión del §2 y contradicciones Z-1 a Z-6.** El programador leyó las funciones en la nube con SQL de solo lectura y la app, sin escribir código. El Tech Lead verificó en la nube `validar_montos`, `calcular_factores`, `privado.error_factores` y `tg_validar_suma_factores`, y midió el redondeo (ver la adenda de D1).

| Z | Decisión | Por qué |
|---|---|---|
| Z-1 | **Dos funciones que se componen, sin parámetro booleano.** <br>• `privado.error_montos` aplica las reglas de `validar_montos`. <br>• `privado.error_calculo_montos` llama primero a `error_montos` y después revisa `MONTOS_EN_CERO` y `FACTOR_FUERA_DE_RANGO:<columna mínima>`, en ese orden. <br>`validar_montos` usa la primera y `calcular_factores` la segunda. | Un parámetro booleano junta dos responsabilidades en una función. Componerlas mantiene el orden de detección de hoy y deja cada regla en un solo lugar. |
| Z-2 | **Se acepta la propuesta.** `validar_montos` y `calcular_factores` levantan el error con el mismo SQLSTATE de hoy: `MONTO_NEGATIVO` 22003, `MONTOS_EN_CERO` 22012 y el resto 22023. <br>La tabla código → SQLSTATE vive en **un solo lugar**, una función interna en `privado`, y no se repite en cada RPC. <br>Los mensajes quedan **idénticos, letra por letra**. | Las pruebas de `pruebas_nube.sql` (líneas 286, 364 y 742) siguen sin tocarse. |
| Z-3 | **Mayor resto, decidido por el usuario** (adenda de D1). <br>• `privado.factores_de_montos` aplica la regla nueva. `calcular_factores` la usa, así que el ingreso de la HU-06 también queda corregido. **Es el único cambio de comportamiento permitido** en las funciones existentes. <br>• Después de calcular, la carga sigue pasando los factores por `privado.error_factores`, como defensa. Con la regla nueva no debería saltar nunca. <br>• Como `SUMA_FACTORES` (23514) es un código conocido de la base, el traductor de errores de la app lo muestra con el mismo mensaje que `SUMA_FACTORES_EXCEDE`, en vez del error genérico, y lleva su prueba unitaria. | Con redondeo simple, entre el 12 % y el 28 % de las filas reales con 3 o más montos entre la 8 y la 16 no se podrían grabar. Es un defecto, y la regla de cero deuda pide corregirlo. |
| Z-4 | **(a)** Las aserciones de `formato.test.tsx` que leen el código fuente como texto pasan a revisar la página renderizada, con los dos tipos. La auditoría muestra el antes, el después y por qué no quedan más débiles. **(b) queda prohibida.** | Una prueba que busca nombres de variables en el código fuente no prueba comportamiento. C-8 permite el cambio si se justifica. |
| Z-5 | **Misma forma que `validar_carga_factores`:** `{fila, columna, codigo, detalle, mensaje}`, con la columna como `M<n>`. <br>**La columna y el código no se sacan del texto del mensaje.** Las funciones de Z-1 los entregan como campos separados (columna, código y mensaje), y la versión de texto que usan `validar_montos` y `calcular_factores` se arma a partir de ellos. Las firmas exactas las propone el programador en la migración, y yo las reviso. | Analizar el texto de un mensaje es frágil: el de `MONTO_NEGATIVO` lleva la columna entre paréntesis, y cualquier cambio de redacción rompería la vista previa. |
| Z-6 | **Se acepta la propuesta.** El lector no envía las celdas vacías, y para la base un monto ausente vale 0. Un `0` escrito se envía tal cual. | No cambia `validar_montos` y cumple C-2. |

**§2.3 (tamaño):**
- Se aceptan 4,4 MB de respuesta.
- Lo que se envía en el peor caso (10.000 filas × 30 montos de 19 caracteres, unos 9,7 MB, dos veces) se mide en la prueba de rendimiento y en P13-API con ese peor caso exacto.
- Si la API lo rechaza o no cumple C-9, se reporta como Z antes de seguir, sin bajar los límites.

**Pruebas que se agregan:**
- **P13-B (11) cambia:** con montos 8 a 13 iguales a 1, `calcular_factores`, `previsualizar_carga_montos` y el grabado dan 0,16666667 × 4 y 0,16666666 × 2, con suma exacta 1, y la fila se graba.
- **P13-B (12), nueva:** 1.000 filas al azar dan siempre F8–F19 = 1,00000000, y cada factor difiere del redondeo simple en 0,00000001 como máximo.
- **HU-06:** el mismo caso de 1/6 por `calcular_factores`. P1 y HU06-I1 siguen sin tocarse.

**Adenda 2 del 6-dic-2026: revisión de la migración T0** (`20261205120000_carga_montos_csv.sql`, commit `4b252e9`). El Tech Lead la leyó completa y la comparó con las definiciones vivas de `validar_carga_factores`, `grabar_carga_factores`, `validar_montos` y `calcular_factores`. **Queda aprobada para el `--dry-run`.**

- **Refactor fiel:**
  - `validar_carga_factores` conserva el orden de los errores (analista, filas, cabecera 1 a 6, factores 7 y llave 8), los códigos, las columnas y los textos.
  - `grabar_carga_factores` conserva la secuencia: analista, nombre, ruta, `CARGA_CON_ERRORES` y grabación.
  - Con `FACTOR`, la condición `f.monto IS DISTINCT FROM NULL` equivale a la de hoy, `f.monto IS NOT NULL`.
- **Mayor resto (Z-3):** `div` y `mod` sobre monto × 10⁸ dan el truncado y el resto exactos, aunque la suma tenga decimales.
  - La suma de los restos es un entero menor que la cantidad de restos distintos de cero, así que nunca recibe unidad una columna con resto cero.
  - F20 a F37 usan la misma expresión de hoy.
- **Punto 1 del programador (`errores_cabecera_carga(jsonb, p_exige_calculo boolean)`): se acepta.** No junta dos responsabilidades: solo pasa el mismo parámetro a la función ya existente `error_mercado_existe(…, p_exige_calculo)`. Z-1 sigue valiendo para las reglas de montos.
- **Punto 2 (leer el código del texto de `error_factores`): se acepta.** Es el patrón vivo de la HU-11 para validadores que devuelven texto, y en la carga de montos es solo una defensa que con mayor resto no salta. Z-5 se refería a las funciones nuevas de montos.
- **Punto 3 (`grabar_filas_carga` no vuelve a validar): se acepta.**
  - La API no expone `privado` (D24 F-2, prueba J6).
  - La función vuelve a exigir analista y toma la corredora de la sesión.
  - Por ser INVOKER, rigen la RLS, los CHECK y el trigger de suma.
- **Lo que queda por verificar después del push, no antes:**
  - la compilación de las funciones PL/pgSQL;
  - `db:test` sin tocar las pruebas de las HU-06, HU-07, HU-08, HU-11 y HU-14;
  - P13-B (1) a (12);
  - advisors en 19;
  - los tiempos de C-9.

  Si algo falla, se corrige con una **migración nueva**. Nunca se edita una migración ya aplicada.

**Adenda 3 del 6-dic-2026: migración T0 aplicada en la nube.** El usuario autorizó el `db push`, y lo corrió el programador con `npx supabase db push --remote --yes`. El CLI en modo agente no acepta una `Y` escrita en la entrada, y `--yes` equivale a esa respuesta.

**Lo que reportó el programador:**
- las funciones compilaron sin errores;
- `db:test` sigue en 182/182, sin tocar ninguna prueba, y P1 sigue igual;
- los advisors siguen en 19, sin ninguno nuevo;
- los tipos regenerados (commit `7e20cb4`) solo agregan las dos RPC.

**Lo que verificó el Tech Lead con SQL de solo lectura:**
- la última migración es `20261205120000`;
- las 14 funciones son INVOKER, con `search_path=public`, sin `EXECUTE` para `anon` y con `EXECUTE` para `authenticated`;
- las 4 RPC de carga llevan `statement_timeout=60s`;
- las ACL son iguales a las de las funciones que no cambiaron (`postgres`, `authenticated` y `service_role`);
- la nube tiene 10 calificaciones y 0 sesiones.

**Lo que no se pudo ejecutar:** el ejemplo del HDU y el caso de 1/6, porque el rol de solo lectura no tiene `EXECUTE`, lo cual es correcto. Los cubren P1 (en verde) y P13-B (11).

**Adenda 4 del 6-dic-2026: P13-B en verde y Z-7 (rendimiento).**

**Lo que reportó el programador:**
- P13-B (1) a (12) y HU06-I6 están en verde, y `db:test` da 195/195 (commits `f9aca84` y `c39985b`).
- C-9 no se cumple:

| Medición | Tiempo | Meta |
|---|---|---|
| Vista previa de 10.000 filas, en el peor caso | 11,7 s | 5 s o menos |
| Grabado de filas nuevas | 91 s | 35 s o menos |

- El grabado se reparte en unos 12 s de validación, 58 s de sentencia y 21 s de COMMIT.
- La nube quedó con 10 calificaciones, 0 sesiones y sin datos de prueba (verificado con SQL de solo lectura).

**Lo que verificó el Tech Lead en la nube:**
- Al insertar, `factores` **no tiene bitácora por fila**. Su único trigger por fila es `tr_bitacora_factor_update`, que solo corre en los UPDATE.
- Con filas nuevas, el COMMIT corre dos triggers diferidos por fila: `ct_bitacora_insert` sobre `calificaciones` (10.000 veces) y `ct_validar_suma_factores` sobre F8 a F16 (90.000 veces).
- La HU-11 graba la misma cantidad de filas y factores, con los mismos triggers, en 31,7 s, y valida en 3,0 s (adenda 3 de D27).
- Por eso la bitácora no explica, por sí sola, por qué el grabado de montos tarda el triple. Falta medir dónde se va el tiempo.

| Punto de la Z-7 | Decisión |
|---|---|
| 1. Calcular y validar de una sola vez | **Se aprueba, sin duplicar reglas.** <br>• Habrá **una sola definición por conjuntos**, por ejemplo `privado.calculo_montos_lote(p_filas jsonb)`, que devuelva para cada fila el primer error (código, columna, detalle y mensaje) o sus 30 factores. Tendrá el mismo orden de detección y los mismos textos que hoy. <br>• `error_montos`, `error_calculo_montos` y `factores_de_montos` pasan a ser **envolturas de una fila** sobre esa definición, con su firma y su comportamiento actuales. Así la HU-06 y P13-B siguen sin tocarse. <br>• No se permite una segunda copia de las reglas para el lote: ese es el mismo patrón de `error_factores` en la HU-11. |
| — Defensa con `error_factores` en la vista previa | **Se quita de la vista previa y del grabado de montos** (corrige la adenda 1, Z-3). Cuesta 4,0 s y nunca salta, por tres razones: <br>• con mayor resto, F8 a F19 suman exactamente 1, como prueban P13-B (11) y (12); <br>• `FACTOR_FUERA_DE_RANGO` ya cubre los créditos; <br>• el trigger `ct_validar_suma_factores` sigue siendo la última barrera al grabar. <br>No es deuda: es una verificación redundante, demostrada por la regla y por las pruebas. |
| 2. Grabar con el resultado ya calculado | **Se aprueba solo si se sigue usando `privado.grabar_filas_carga`**, la misma grabación de la HU-11 (C-6). Si hay que cambiar cómo recibe las filas, por ejemplo con una tabla temporal en vez de jsonb, el cambio vale para los dos tipos, y la HU-11 sigue sin cambios: Q1 a Q6 y G4 en verde. No se permite un INSERT propio para los montos. |
| 3. Bitácora por sentencia | **No se aprueba por ahora.** <br>• El trigger por fila que propone cambiar no corre en el caso medido (filas nuevas). <br>• La bitácora es compartida por las HU-03, HU-06, HU-08 y HU-11, y debe ser inalterable. <br>• Se decide **con datos**, en la siguiente medición. |

**Medición que se pide antes de escribir la migración Z-7** (en la base, revertida, como hoy):
1. Repetir hoy `rendimiento_q5.sql` (a), para separar la carga de la nube de la diferencia real.
2. Medir `grabar_carga_montos` (b) **por pasos**, con `clock_timestamp()` o `RAISE NOTICE`:
   - la vista previa interna;
   - armar `v_filas`;
   - cada sentencia de `grabar_filas_carga`;
   - en el COMMIT, por separado, `SET CONSTRAINTS ct_bitacora_insert IMMEDIATE` y `SET CONSTRAINTS ct_validar_suma_factores IMMEDIATE`.
3. Medir `grabar_carga_factores` con las mismas filas, pero con factores en vez de montos (30 distintos de cero), para saber si influye cuántos factores son distintos de cero.

Con esos números el Tech Lead decide el punto 3 y aprueba la migración Z-7. **Las metas no se bajan.**

**Adenda 5 del 6-dic-2026: mediciones por pasos (commit `e8e3db1`) y decisión de la Z-7.**

**Lo que muestran los datos:**
- La nube varía hasta un 40 % entre corridas. Las 4 corridas, todas en la base y revertidas:

| Corrida | Antes | Hoy |
|---|---|---|
| Q5 de la HU-11 | 31,7 s | 30,6 s y 42,1 s |
| Grabado de montos | 91 s | 55,2 s |
| Grabado de factores con 30 factores distintos de cero | — | 45,7 s y 41,8 s |

- **Lo propio de los montos son unos 11 a 15 s:** la vista previa interna (11,1 s) y el armado de `v_filas` (3,6 s), contra 3,0 s de `validar_carga_factores`. `grabar_filas_carga` cuesta casi lo mismo en los dos tipos.
- **El resto es compartido con la HU-11:**
  - el INSERT de 300.000 factores, entre 10 y 12 s;
  - `ct_bitacora_insert`, entre 10 y 15 s;
  - `ct_validar_suma_factores`, entre 11 y 16 s, en 90.000 llamadas.
- **Leído en la nube por el Tech Lead:**
  - `fact_insert` revisa en su WITH CHECK un `EXISTS` sobre `calificaciones` en cada una de las 300.000 filas, y ese `EXISTS` a su vez pasa por la RLS de `calificaciones`. Las funciones de rol ya están envueltas en `(SELECT …)`.
  - `tg_bitacora_insert` llama a `fn_foto_calificacion` una vez por calificación.

**Decisión:**
1. **Puntos 1 y 2 de la Z-7, aprobados.** Se escriben ahora, como dice la adenda 4: una sola definición por conjuntos, sin la defensa de `error_factores`, y `grabar_filas_carga` sin copiar. Así el costo propio de los montos baja a lo mismo que el de los factores.
2. **Z-8 (nueva): perfilar el costo compartido antes de cerrar la migración Z-7.** La migración no se manda al dry-run hasta que yo decida la Z-8, así ambas van en un solo push. El perfil se hace **sin cambiar nada** y con 10.000 filas revertidas:
   - `EXPLAIN (ANALYZE, BUFFERS)` del INSERT de factores como `authenticated` y como `postgres`, para aislar el costo de `fact_insert`;
   - el costo de `fn_foto_calificacion` por llamada;
   - el costo de `tg_validar_suma_factores` por llamada.

   Con eso se propone cómo bajarlos **sin** `SECURITY DEFINER` nuevo, **sin** debilitar la RLS y **sin** perder una sola entrada de bitácora, que sigue siendo una por calificación y con su foto. Cada propuesta va con su ahorro estimado, y yo decido.
3. **Cómo se mide desde ahora:** la **mediana de 3 corridas**, por la variación de la nube. Las metas **no se bajan**: vista previa ≤ 5 s y grabado ≤ 35 s en la base, y después una medición por la API con umbral de 45 s (C-9).
4. **Punto 3 de la Z-7 (bitácora por sentencia):** queda **descartado**. El trigger que proponía cambiar no corre al insertar, y lo que cuesta es `ct_bitacora_insert`, que entra en la Z-8.

**Adenda 6 del 6-dic-2026: revisión de la migración Z-7 (commit `0fce1f4`) y decisión de la Z-8 (perfil en `b7d5bd7`).**

**Lo que muestran los datos (mediana de 3, en la base):**
- **Con la Z-7 sola, las dos metas siguen fuera:** la vista previa tarda 6,4 s (antes 11,1 s) y el grabado 50,3 s. El grabado reparte unos 22 s en la sentencia y unos 23 s en el COMMIT.
- **La equivalencia de la Z-7 está demostrada** (`03d0153`): 48 casos de borde y 3.000 al azar dan 0 diferencias en las tres reglas y en la vista previa. db:test da 195/195 con la migración aplicada en una transacción revertida.
- **La RLS no es el costo del INSERT de factores:** como `authenticated` tarda 10,8 s y como `postgres` 10,9 s. Lo que pesa son las dos FK, revisadas fila por fila (3,2 s y 2,6 s). Mi lectura de la adenda 5 sobre `fact_insert` queda refutada por la medición.
- **La bitácora cuesta 6,9 s** en 10.000 llamadas a `ct_bitacora_insert`, y de eso la foto es solo 1,0 s. El resto es disparar el trigger y hacer un INSERT de una fila cada vez.
- **La suma F8–F16 cuesta 12,0 s** en 90.000 llamadas: se recalcula 9 veces por calificación. La misma regla, agrupada una sola vez, tarda 0,6 s.
- **Leído en la nube por el Tech Lead:**
  - `tg_bitacora_insert` y `tg_validar_suma_factores` ya son `SECURITY DEFINER` con `search_path=""`, y sus triggers son de restricción, diferidos y por fila.
  - Los únicos roles con LOGIN que pueden escribir en `factores` o `bitacora` son `postgres` y `supabase_admin`. `authenticated` es NOLOGIN y solo se llega a él por la API, que no permite SQL libre.

**Revisión de la migración Z-7:** su contenido queda **aprobado**:
- una sola definición por conjuntos (`privado.calculo_montos_lote`), con tres envolturas de una fila;
- sin la defensa de `error_factores`;
- `grabar_filas_carga` reutilizada mediante `carga_filas`;
- la unión `carga_revision`–`carga_filas` por número de fila es segura, porque `verificar_filas_carga` rechaza números repetidos;
- no hay `SECURITY DEFINER` nuevo, y los permisos siguen el patrón.

Irá al dry-run junto con la migración Z-8, en un solo push.

**Decisión de la Z-8:**
1. **S1, suma una vez por calificación: aprobada con condiciones.** Va en una migración nueva, posterior a la Z-7.
   - Se cambia el cuerpo de `tg_validar_suma_factores`. La cola la llena un trigger por sentencia **INVOKER**; no se crea ningún `SECURITY DEFINER`.
   - **Cada disparo por fila garantiza la revisión de su propia calificación.** Solo puede saltarla si esa calificación ya se validó después de su último cambio. No puede depender del orden entre los triggers por fila y por sentencia, porque con `SET CONSTRAINTS … IMMEDIATE` los triggers por fila corren antes que el de sentencia.
   - **El resultado es idéntico al de hoy:** mismo SQLSTATE (23514) y mismo mensaje. Ante varias calificaciones inválidas se informa la misma que hoy, la primera en orden de disparo.
   - La cola es una temporal de la transacción, referida como `pg_temp.<nombre>` desde las funciones `SECURITY DEFINER`.
2. **B1, bitácora por conjunto: aprobada con condiciones.**
   - Se cambia el cuerpo de `tg_bitacora_insert`.
   - Sigue habiendo **exactamente una entrada INSERT por calificación**, con la foto tomada en el COMMIT, el mismo usuario y la misma hora. Los id de la bitácora quedan en el mismo orden que hoy.
   - Cada disparo por fila garantiza que su calificación tenga su entrada, así que vaciar la cola no puede borrar una entrada. El INSERT por conjunto solo escribe entradas para calificaciones que todavía no tienen la suya, sin duplicar.
   - Una calificación insertada y borrada antes del COMMIT debe dejar en la bitácora **lo mismo que hoy**. Primero se documenta qué deja hoy, con una prueba.
3. **F2, cambiar la FK `columna` por un CHECK: rechazada.**
   - La FK a `columnas_sii` está en el modelo de datos del informe EV2, que manda.
   - Un CHECK repetiría en otro lugar el catálogo de 30 columnas.
   - El ahorro estimado es de 2,6 s.
   - La FK `calificacion_id` también se queda.
4. **`fact_insert` con IN: no se hace.** Ahorra 0,08 s.
5. **Riesgo residual de S1 y B1, aceptado y documentado:** la cola vive en la sesión.
   - Para alterarla dentro de la misma transacción hace falta SQL libre con un rol que pueda pasar a `authenticated`.
   - Ese acceso hoy lo tienen solo los roles de la plataforma y el dueño, que ya pueden desactivar triggers o escribir la bitácora directamente.
   - Por eso S1 y B1 no abren nada que hoy esté cerrado por la API. Este análisis queda en la auditoría, con la consulta de roles.
6. **Equivalencia obligatoria (`equivalencia_z8.sql`).** Cada escenario se ejecuta con las funciones de hoy y con las nuevas, en transacciones revertidas, y debe dar resultados idénticos:
   - INSERT de varias calificaciones válidas e inválidas;
   - UPDATE después de un INSERT en la misma transacción;
   - varias sentencias;
   - `SET CONSTRAINTS ct_validar_suma_factores IMMEDIATE`;
   - `SAVEPOINT` y `ROLLBACK TO`;
   - una calificación insertada y borrada;
   - la carga de factores (HU-11) y la de montos (HU-13);
   - el ingreso y la modificación de las HU-06 y HU-07.
7. **Z-9 (nueva): la vista previa sigue en 6,4 s.**
   - Se perfila por pasos, sin cambiar nada, para explicar la diferencia entre 4,5 s, cuando se mide por pasos, y 6,4 s, cuando se mide la llamada completa.
   - Hoy `p_filas` se lee entre 3 y 4 veces (`verificar_filas_carga`, `errores_cabecera_carga` y `revisar_carga_montos`), y el arreglo `f` se arma con una subconsulta por fila.
   - Se propone cómo bajarlo, con el ahorro estimado. Yo decido.
   - Como referencia, se mide también `validar_carga_factores` con 10.000 filas.
8. **Las metas no cambian.** Si con S1 y B1 el grabado sigue sobre 35 s (mediana de 3), se reporta como Z con los números. No se reabre F2 por cuenta propia.

**Adenda 7 del 6-dic-2026: revisión de la migración Z-8 (commit `5a66c30`) y decisión de la Z-9 y del grabado.**

**Lo que muestran los datos:**
- **Equivalencia Z-8** (`5a2d09e`): 27 escenarios dan 0 diferencias, comparando error, mensaje y 212 entradas de bitácora con su foto y su orden.
  - Las colas se usan de verdad: 23 escenarios llegan al COMMIT con la cola de suma con datos y 22 con la de bitácora.
  - La prueba detecta cambios: invertir el orden de la cola da 16 diferencias, y quitar la regla `revisada_en_sentencia` da 1 (E4c).
  - db:test da 196/196, con la prueba B1-0 nueva (`81c5518`).
- **La Z-8 baja el COMMIT de ~26,8 s a 11,6–14,7 s.** El grabado con las Z-7 y Z-8 tiene dos corridas completas, de 38,1 s y 42,8 s. Una tercera se cortó a los ~100 s por el límite de Cloudflare del endpoint de consultas, y la tabla de medianas del reporte mezcla corridas con y sin la Z-8. La mediana oficial queda pendiente de una medición limpia.
- **Vista previa:**
  - mediana de 5,9 s con corridas de 5,3, 5,9 y 8,3 s;
  - en el perfil de la Z-9, entre 4,0 y 4,3 s;
  - `calculo_montos_lote` es el 75 % (3,1 s), y su plan se derrama a disco en `totales` y en el ordenamiento del mayor resto;
  - `validar_carga_factores` con 10.000 filas tarda 3,2 s, como referencia.
- **Leído en la nube por el Tech Lead:**
  - B1 busca la entrada INSERT de cada calificación con `ix_bitacora_calif_id (calificacion_id, id)`, que ya existe.
  - Las 2 entradas UPDATE del 6-dic sobre una calificación MANUAL de la corredora 9 son de la prueba G7. Esa prueba cambia la descripción y la restaura desde el 22-nov; ya se ha corrido 18 veces y siempre revierte el valor. La calificación no cambia; es un comportamiento conocido y no hay que hacer nada.

**Decisión:**
1. **Migración Z-8: aprobada en su contenido.**
   - Se acepta el trigger extra `tr_factores_suma_inicio`, un BEFORE por sentencia e INVOKER. Es lo que hace correcta la regla con `SET CONSTRAINTS … IMMEDIATE`, y el control de mutación E4c lo demuestra.
   - El riesgo residual de las colas queda documentado en `HU-13_riesgo_colas_z8.md`.
   - **No se aprueba cambiar la definición de los triggers por fila** para bajar el piso de ~12 s del COMMIT.
2. **Z-9:**
   - **P1 a P4 aprobadas:** recorrer cada objeto una sola vez, ordenar solo números antes de armar el jsonb, armar la respuesta con `jsonb_build_array` y leer `p_filas` una sola vez.
   - **P5 aprobada con una condición:** `errores_cabecera_carga` es compartida con la HU-11, así que `validar_carga_factores` debe dar una salida idéntica a la de hoy en el corpus de pruebas de la HU-11 y en 3.000 filas al azar.
   - **P6 descartada** por los datos.
   - **P7 no se adopta:** una instancia más grande es un gasto, y para eso no hay justificación.
   - Los cambios van en una **migración nueva (Z-9), posterior a la Z-8**, para no tocar archivos ya revisados. `equivalencia_z7.sql` debe seguir dando 0 diferencias.
3. **Z-10 (nueva): ¿la meta del grabado se puede alcanzar en esta instancia?** Se mide con las Z-7, Z-8 y Z-9 aplicadas, en transacciones revertidas y en la misma ventana de tiempo. Se intercalan 3 corridas completas del grabado de montos con 3 del grabado de factores de la HU-11 (Q5 con 10.000 filas), como control.
   - Se reportan **todos** los intentos, también los cortados. Un corte no cuenta como corrida: se repite.
   - La parte de la sentencia (21 a 28 s) se perfila por pasos: el INSERT de calificaciones, el INSERT de factores con sus FK, los triggers por sentencia con tablas de transición (los avisos y las colas nuevas, sobre 300.000 filas), `crear_ajustes`, `revisar_carga_montos` y `cargar_filas_carga`.
   - Con eso, el programador propone sin elegir.
4. **Criterio para decidir con la Z-10:**
   - **Si el grabado de factores cumple 35 s y el de montos no**, la diferencia es propia de los montos y se sigue optimizando.
   - **Si ninguno de los dos cumple**, el límite es de la instancia y no del código. En ese caso reabro C-9 con esa evidencia y se lo informo al usuario.
   - Mientras tanto, **las metas no cambian.**
5. **El dry-run espera la Z-10.** Las migraciones Z-7, Z-8 y Z-9 van juntas en un solo push.

**Adenda 8 del 6-dic-2026: incidente de tamaño en la nube, revisión de la Z-9 (commit `42b2f27`) y decisión sobre la Z-10.**

**Incidente.** Unas 20 corridas revertidas de 300.000 factores dejaron ~7 millones de filas muertas en `factores`. La base llegó a 716 MB, sobre el límite de 500 MB del plan Free, y Supabase la pasó a solo lectura. Los datos no cambiaron.
- **Leído en la nube por el Tech Lead a las 23:57 UTC:**
  - la base ya volvió sola a lectura y escritura (`default_transaction_read_only = off`);
  - pesa 300 MB;
  - el autovacuum terminó a las 23:15 y dejó 0 filas muertas en `factores`, `bitacora` y `calificaciones`;
  - hay 10 calificaciones, 0 sesiones, y la última migración sigue siendo `20261205120000`.
- **Queda hinchazón:** `factores` ocupa 175 MB con 300 filas y `bitacora` 95 MB con 5.306. Ese espacio se reutiliza, pero deja solo 200 MB de margen y no es la misma base en la que se midió la HU-11.
- La guía de Supabase (*Understanding Database and Disk Size*) confirma que la escritura vuelve sola al bajar del límite. No hace falta el `SET SESSION CHARACTERISTICS … READ WRITE`, y no se autoriza.
- **Causa en el proceso:** las corridas pesadas se encadenaron sin vigilar el tamaño. La regla nueva es el punto 4.

**Lo que muestran los datos de la Z-9:**
- `equivalencia_z7` da 0 diferencias en 3.048 casos; invertir el mayor resto da 1.703.
- `equivalencia_z8` da 0 diferencias en 27 escenarios.
- `equivalencia_z9` da 0 diferencias en 28 comparaciones, sobre 7 cargas y 3.167 filas (corpus de la HU-11 Q1 a Q4, casos borde y 3.000 al azar); quitar el error de ejercicio NULL da 8.
- Con la base sana, la vista previa bajó de 4,5–5,2 s a 3,3–3,4 s, y `calculo_montos_lote` de 3,2 s a 2,4 s, sin ir a disco.

**Lo que muestra la Z-10, y por qué no sirve para decidir:** las 9 corridas (20:01–20:13) se tomaron mientras la base se llenaba.
- La vista previa, que aislada daba 3,3 s, salió entre 5,0 y 10,9 s.
- El COMMIT del grabado subió a 21 s, frente a 11,6–14,7 s antes.
- La primera corrida de montos dio 63,0 s.
- Las medianas (montos 36,1 s, factores 30,1 s, vista previa 6,3 s) se registran pero **no cuentan** para el criterio del punto 4 de la adenda 7.
- El perfil por pasos sí sirve para ordenar el costo, aunque no sirva como medida absoluta. Dentro del INSERT de factores (12,3 s) pesan el índice PK con su WAL (~4,0 s), las FK (~3,9 s) y la RLS `fact_insert` (~3,4 s); los triggers por sentencia, ~0.
- El grabado de montos supera al de factores en unos 6 s; eso es lo propio de los montos (`revisar_carga_montos` 3,7 s y `cargar_filas_carga` 1,1 s).

**Decisión:**
1. **Migración Z-9: aprobada en su contenido.**
   - Se acepta la desviación de P4: `p_filas` se lee dos veces (antes, cinco). La lectura de `verificar_filas_carga` tiene que ir antes, para rechazar un elemento que no es objeto con su propio mensaje.
   - `errores_cabecera_lote` sigue el patrón de permisos de la Z-7. No hay `SECURITY DEFINER` nuevo.
2. **Propuestas del grabado:**
   - **C aprobada:** llenar `carga_filas` con la misma lectura de `p_filas`. Va en una **migración Z-11 nueva**, posterior a la Z-9, con equivalencia propia; la Z-9 ya revisada no se toca.
   - **A rechazada tal como viene.** La revisión depende de la base (que el mercado y el instrumento existan, y las llaves), así que reutilizar la de la vista previa podría grabar con datos viejos.
     - Queda una variante **A′** para estimar, sin implementarla: reutilizar solo el resultado de `calculo_montos_lote`, que es IMMUTABLE y depende solo de los montos. La cabecera se vuelve a revisar siempre.
   - **B rechazada.** Necesita un `SECURITY DEFINER` nuevo, y `fact_insert` ya usa `(SELECT …)` en sus funciones; no hay un arreglo barato que respete la regla.
   - **D y E siguen rechazadas** (F2, y punto 1 de la adenda 7).
3. **La Z-10 se repite limpia (Z-10b)** con las Z-7, Z-8, Z-9 y Z-11, y con el mismo diseño: 3 grabados de montos intercalados con 3 de factores, y la vista previa en mediana de 3. Se reportan todos los intentos.
   - Antes de la serie, **un `VACUUM FULL` y un `ANALYZE`** de `factores`, `bitacora` y `calificaciones`, para medir sobre una base sin hinchazón. No cambia datos; las tablas tienen pocas filas vivas y el bloqueo dura poco. Lo autorizo yo, como Tech Lead.
   - El criterio de la adenda 7 se aplica a la Z-10b. Si factores cumple y montos no, con la brecha bajo ~2 s, se presenta A′ con su ahorro estimado y decido yo.
4. **Regla nueva para toda prueba pesada en la nube:**
   - antes de cada corrida, `pg_database_size` bajo 400 MB; si no, se detiene la serie;
   - después de cada corrida revertida de más de 10.000 filas, un `VACUUM` (sin FULL) de `factores`, `calificaciones` y `bitacora`;
   - a lo más 8 corridas pesadas por serie;
   - el tamaño antes y después de cada serie va en el reporte;
   - si la base vuelve a quedar en solo lectura, se detiene todo y se avisa. Salir de solo lectura a mano no está autorizado.
5. **Pendientes de la Z-9:** `db:test` y `test:api` se corren con la base sana antes de la Z-10b. El dry-run espera la Z-10b, y las Z-7, Z-8, Z-9 y Z-11 van en un solo push.

**Adenda 9 del 6-dic-2026: revisión de la migración Z-11 (commit `7c7e0c4`), resultado de la Z-10b y paso al dry-run.**

**Lo que muestran los datos:**
- **Base sana.** El `VACUUM FULL` y el `ANALYZE` bajaron la base de 300 MB a 41 MB:
  - `factores` de 175 MB a 48 kB;
  - `bitacora` de 95 MB a 26 MB;
  - `calificaciones` de 14 MB a 120 kB.
  - `db:test` da 196/196 y `test:api` 57 + 2 omitidas.
- **Equivalencias con la Z-11 ensamblada:**
  - `equivalencia_z11` da 0 diferencias en 14 escenarios: 1.013 filas de `carga_filas`, 1.014 calificaciones con sus 30 factores y 1.088 entradas de bitácora. La versión mutada da 4.
  - `equivalencia_z7`, `equivalencia_z8` y `equivalencia_z9` siguen en 0.
- **Z-10b** (6 corridas pesadas de las 8 permitidas, sin cortes, con la base siempre bajo 400 MB y en lectura y escritura):

| Medición | Corridas | Mediana | Meta |
|---|---|---|---|
| Grabado de montos | 28,1 · 30,5 · 27,5 s | **28,1 s** | 35 s ✓ |
| Grabado de factores (HU-11, control) | 17,5 · 17,6 · 17,6 s | 17,6 s | 35 s ✓ |
| Vista previa | 4,0 · 4,5 · 4,2 s | **4,2 s** | 5 s ✓ |

  - El COMMIT de los montos queda en 9,5–10,5 s.
  - El grabado de factores de la HU-11 bajó de 30,1 s a 17,6 s solo por quitar la hinchazón. Eso confirma que la Z-10 estaba contaminada.
- **Leído en la nube por el Tech Lead (02:05 UTC):**
  - la base pesa 84 MB, está en lectura y escritura y tiene 0 filas muertas;
  - hay 10 calificaciones, 300 factores y 0 sesiones;
  - la última migración sigue siendo `20261205120000`;
  - hay 14 cargas masivas: la nueva la deja `test:api` por diseño (D27 A-7).

**Revisión de la Z-11:**
- Cambia solo `grabar_carga_montos`, con la misma firma. Es INVOKER, no tiene `SECURITY DEFINER` nuevo y `CREATE OR REPLACE` conserva los permisos.
- El INSERT a `carga_filas` va en un CTE que modifica datos, y PostgreSQL lo ejecuta una vez aunque nadie lea su salida.
- La condición `(SELECT e.n FROM e) = 0` no depende de cada fila, así que se evalúa una sola vez antes de convertir. Si hay errores, no se convierte nada y la respuesta sigue siendo `CARGA_CON_ERRORES`. Los 7 escenarios con error de la equivalencia lo comprueban.
- `carga_filas` se sigue creando en `cargar_filas_carga`, así que su definición queda en un solo lugar.

**Decisión:**
1. **Migración Z-11: aprobada en su contenido.**
2. **C-9 se cumple en la base de datos** con la mediana de 3 de la Z-10b: grabado de montos 28,1 s y vista previa 4,2 s. **Las metas no cambian.** Falta medir por la API, con el umbral de 45 s, después del push.
3. **A′ no se adopta.** No hace falta, y agregaría estado entre llamadas, una tabla que limpiar y una vista previa que deja de ser STABLE.
4. **Dry-run autorizado** de las Z-7, Z-8, Z-9 y Z-11 juntas. El `db push` real necesita el OK explícito del usuario, y yo reviso el dry-run antes de pedirlo.
5. **La regla de tamaño de la adenda 8 queda permanente** para toda prueba pesada en la nube, también la medición por la API.

**Adenda 10 del 7-dic-2026: revisión del dry-run (commit `1bcce51`) y del plan posterior al push.**

**Lo que muestran los datos:**
- **El dry-run** (`npx supabase db push --remote --dry-run`) muestra exactamente las cuatro migraciones, en orden: `20261206120000`, `20261206130000`, `20261206140000` y `20261206150000`. No trae seeds ni roles.
  - El comando de la adenda 9 no llevaba `--remote`, y la CLI v3.1.0 apunta a la base local. Falló sin conectarse. El programador lo repitió con `--remote`, como manda la regla de la nube. **El error de la orden fue mío.**
- **Leído en la nube por el Tech Lead (16:17 UTC):**
  - 84 MB, lectura y escritura;
  - 10 calificaciones y 0 sesiones;
  - última migración `20261205120000`;
  - 17 `SECURITY DEFINER` en `public` y `privado`, que coincide con `verificacion_post_push_hu13.sql`.
- **Bitácora:** tiene 60.802 entradas, de las cuales 60.000 son del 1-dic, con origen ARCHIVO; las dejó la medición por la API de la HU-11 (3 corridas de unas 20.000 entradas). La estimación de 5.306 de la adenda 8 venía de una estadística desactualizada.

**Decisión:**
1. **Dry-run aprobado.** El push real es `npx supabase db push --remote --yes`, lo ejecuta el programador y **necesita el OK explícito del usuario**. No se actualiza la CLI (v3.1.0 → v3.5.0) en medio de la HU.
2. **Medición por la API aprobada como viene:** 3 corridas de 10.000 filas del peor caso, con la sesión de María iniciada por el usuario, un umbral de 45 s para el grabado y la regla de tamaño de la adenda 8.
   - Se acepta la bitácora permanente: unas 60.000 entradas y unos 50 MB. Sigue el precedente de la HU-11 del 1-dic, y la bitácora es inmutable por diseño. La base quedaría en unos 135 MB, de 500 MB.
   - Se aceptan los 3 archivos de ~9,7 MB en Storage (D27 A-7).
   - **No se mide la recarga.**
   - Si la base pasa de 400 MB, o el envío de 9,7 MB es rechazado, se detiene y se reporta como Z.
3. **Orden de lo que sigue:**
   1. push;
   2. `verificacion_post_push_hu13.sql`, advisors (19, sin nuevos), tipos, `db:test`, `test:api` y pruebas locales;
   3. medición por la API;
   4. **construir la parte de la app**: lector de montos, vista previa con factores y «Carga x Monto», con las skills de diseño de la regla del usuario;
   5. T1/T2 (P13-U a–g y P13-API), break-ui y M1–M3 con mi OK previo;
   6. auditoría de la HU-13;
   7. `git push` con el OK del usuario.
4. **OK del usuario para el push (7-dic):** el usuario escribió «Sí, autorizo el push». Cubre solo el `db push --remote --yes` de estas cuatro migraciones, una vez; no cubre el `git push`.

**Adenda 11 del 7-dic-2026: el push de la Z-7 a la Z-11 rompió los ingresos por la API (safeupdate); corrección Z-12.**

**Lo que muestran los datos:**
- **El push** (13:23 hora local, código 0) aplicó las 4 migraciones.
  - Pasan `verificacion_post_push_hu13.sql`, los advisors (19, sin nuevos), los tipos sin cambios, `db:test` 196/196 y `npm test` 392/392.
  - **`test:api` falla 20 de 57:** toda transacción por la API que inserta calificaciones o inserta o modifica factores falla en el COMMIT con el error 21000 «DELETE requires a WHERE clause».
- **Causa, verificada por el Tech Lead en la nube:**
  - el rol `authenticator` tiene `session_preload_libraries=supautils, safeupdate`, y safeupdate rechaza todo DELETE y UPDATE sin WHERE, incluidos los de las funciones;
  - en `public` y `privado` hay **exactamente dos** DELETE sin WHERE, los dos de la Z-8: `DELETE FROM pg_temp.suma_factores_cola` en `tg_validar_suma_factores` y `DELETE FROM pg_temp.bitacora_insert_cola` en `tg_bitacora_insert`;
  - no hay ningún UPDATE sin WHERE.
- **Por qué no se detectó:** `db:test` y las equivalencias corren como `postgres`, que no carga safeupdate. El hueco era del plan de verificación, que yo aprobé; la medición por la API estaba justo después del push.
- **No hubo daño en los datos:** las transacciones fallidas se revierten completas. Siguen 10 calificaciones y las mismas 14 cargas, y no hay restos de prueba.

**Decisión:**
1. **Se corrige hacia adelante con una migración Z-12 nueva.** No se revierte la Z-8 ni se edita su archivo.
   - Z-12 redefine **solo** `tg_validar_suma_factores` y `tg_bitacora_insert`, con el cuerpo idéntico salvo esas dos líneas, que pasan a `DELETE FROM … WHERE true`. Se mantienen `SECURITY DEFINER`, `search_path = ''`, el dueño y los permisos.
   - **No se usa TRUNCATE:** toma un bloqueo exclusivo y puede fallar si la tabla está en uso en la misma sesión.
   - Antes del push se demuestra que `pg_get_functiondef` de ambas, antes y después, difiere solo en esas dos líneas.
2. **Prueba que lo habría detectado:**
   - **(a)** `db:test` y `pruebas_nube.sql` cargan safeupdate (`LOAD 'safeupdate'`) al comenzar, como la API. Se demuestra que con eso un `DELETE` sin WHERE falla, y que la prueba que inserta una calificación falla sin la Z-12 y pasa con ella.
   - **(b)** Una prueba nueva en `db:test` recorre `pg_proc` de `public` y `privado` y falla si encuentra un DELETE o UPDATE sin WHERE. Es la red para el futuro.
   - Si `LOAD 'safeupdate'` no está permitido para `postgres`, se reporta y queda solo (b) más `test:api`.
3. **Condiciones de aprobación:**
   - `equivalencia_z8` en 0 diferencias con la Z-12;
   - `db:test` en 197 o más;
   - lint, tipos y build en verde.
   - Después, el dry-run debe mostrar **solo** `20261207…_safeupdate_colas.sql`.
4. **El push de la Z-12 necesita un OK nuevo del usuario,** que puede darse condicionado a mi aprobación y a ese dry-run, para no demorar la reparación.
5. **Después del push**, `test:api` debe dar 57 + 2 omitidas, y recién entonces sigue la medición por la API.
6. **Regla nueva para todo cambio de base:** la verificación posterior al push incluye siempre `test:api` **antes** de dar el push por bueno, y toda función nueva se prueba con safeupdate cargado.
7. **OK condicionado del usuario (7-dic):** el usuario escribió «Sí, OK condicionado». Cubre un solo `db push --remote --yes` de la Z-12, y solo si se cumplen dos condiciones: que el Tech Lead apruebe la migración y que el dry-run muestre únicamente esa migración. Si cualquiera de las dos falla, el OK no aplica. No cubre el `git push`.

**Adenda 12 del 7-dic-2026: Z-12 aprobada (commit `e9099ea`); se cumple el OK condicionado.**
- La migración `20261207120000_safeupdate_colas.sql` redefine solo las dos funciones de trigger.
  - El diff de `pg_get_functiondef` en la nube, antes y después, difiere solo en las dos líneas `… WHERE true;`.
  - Siguen `SECURITY DEFINER`, `search_path ''`, el dueño `postgres` y los permisos. No hay TRUNCATE y la Z-8 no se tocó.
- `LOAD 'safeupdate'` no está permitido para `postgres` (42501); el Tech Lead lo comprobó por su lado. Queda la prueba **SU1**, que pasa con controles bueno y malo: sin la Z-12 da 196/197 y con ella 197/197. `equivalencia_z8` da 0 diferencias.
- **Límite de SU1:** lee el texto de las funciones, así que no ve un DELETE armado con `EXECUTE` dinámico. Eso lo cubre `test:api` después de cada push (punto 6 de la adenda 11).
- El dry-run muestra **solo** la Z-12.
- **Decisión:** la Z-12 queda aprobada. Se cumplen las dos condiciones del OK del usuario, así que el programador ejecuta **un** `npx supabase db push --remote --yes`.
  - Después corre `verificacion_post_push_hu13.sql` (5 versiones) y los advisors.
  - **`test:api` debe dar 57 + 2 omitidas.**
- El commit `ede1716` es del Tech Lead: el plan de cierre de la EVA 3 y la EVA 4.

**Adenda 13 del 7-dic-2026: la medición por la API no cumple y la corrida 2 reinició Postgres.**

**Lo que muestran los datos:**
- **Z-12 aplicada:** la verificación da OK con 5 versiones, hay 19 advisors y `test:api` da 57 + 2. Los ingresos funcionan.
- **Corrida 1, con la sesión de María:**
  - vista previa 27,3 s (24,4 s en el servidor);
  - grabado 61,1 s (59,2 s en el servidor), a menos de 1 s del `statement_timeout` de 60 s;
  - la limpieza de 10.000 calificaciones tardó 250,8 s.
  - En la base, como `postgres`, la Z-10b había dado 4,2 s y 28,1 s: **por la API es entre 2 y 6 veces más lento.**
- **Corrida 2:** error 520 a los ~75 s y Postgres se reinició (*not properly shut down; automatic recovery*). El Tech Lead lo confirmó: `pg_postmaster_start_time` = 17:12:20 UTC. El grabado se revirtió completo.
- **Leído por el Tech Lead (17:15 UTC):**
  - 120 MB, en lectura y escritura;
  - 10 calificaciones, 16 cargas (413 y 414 quedan por diseño) y 80.865 entradas de bitácora;
  - **1 sesión abierta, la de María**;
  - última migración `20261207120000`.
- **Hipótesis principal:** la Z-10b corrió como `postgres`, que es dueño de las tablas y se salta la RLS. Por la API, cada fila pasa por las políticas (`calif_insert`, `fact_insert` con un EXISTS sobre `calificaciones`, que a su vez tiene RLS) y por las lecturas con RLS de la vista previa.
- **El reinicio es más grave que el tiempo:** una carga legítima de 10.000 filas puede botar la base del plan Free. La EVA 3 (ítem 4.1) y la EVA 4 (ítem 16) piden un sistema «sin caídas».

**Decisión:**
1. **Z de rendimiento abierta. No se bajan las metas ni el límite de 10.000 filas por ahora.** No se corren más cargas de 10.000 filas por la API hasta tener un diagnóstico.
2. **Se autoriza cerrar la sesión de María** por la misma ruta de las pruebas: entrar como María con las credenciales del dueño en `app/.env.test.local` y cerrar sus sesiones. Sin SQL ni `service_role`.
3. **Diagnóstico liviano (Z-13), sin cargas grandes:**
   - **(a)** Perfilar en SQL la vista previa de 10.000 filas como `authenticated`, con los claims de María (`SET LOCAL ROLE authenticated` y `request.jwt.claims`), dentro de una transacción revertida. Comparar paso a paso con la misma corrida como `postgres`. La vista previa no escribe, así que no hay riesgo.
   - **(b)** Medir el grabado con **1.000 filas** como `authenticated` y como `postgres`, también en una transacción revertida, para obtener el factor de la RLS por paso. Aplicar la regla de tamaño.
   - **(c)** En los logs de Postgres, buscar la causa del reinicio (OOM, señal 9, memoria) alrededor de las 17:12 UTC.
   - **(d)** Proponer opciones con su ahorro estimado, **sin elegir**. Por ejemplo: políticas más baratas que mantengan la misma semántica, o mover la verificación de pertenencia a una sola comprobación por lote sin `SECURITY DEFINER` nuevo.
4. **Mientras tanto, se construye la pantalla de la HU-13.** No depende de los tiempos: las firmas de las funciones no cambian.
5. **Si con el diagnóstico la meta no es alcanzable en el plan Free sin romper reglas**, reabro C-9 con esa evidencia y se lo planteo al usuario. Las alternativas serían un límite menor de filas por archivo, documentado como restricción del plan, o pasar al plan Pro.

**Adenda 14 del 7-dic-2026: revisión de Matías Soto al PR #10.** Soto revisó el PR (cuenta `MatiasSsSsSsSsSsS`, veredicto «Comment»), con lint, typecheck, `npm test` 392/392 y build en verde. Decido así sus observaciones:
- **Se corrigen antes del merge, a cargo del programador:**
  - el regex de SU1 en `pruebas_nube.sql` no acepta dígitos y el total cuenta las funciones de control;
  - el `afterAll` de `rendimiento_hu13.apitest.ts` no cierra la sesión si falla la limpieza; es la causa probable de la sesión de María que quedó abierta y se corrige con `try/finally`;
  - el comentario «cuatro versiones» de `verificacion_post_push_hu13.sql`;
  - los avisos en tiempo futuro de `HU-13_plan_post_push.md`.
- **Conteo de `test:api`:** desde `9ef5315` hay una prueba más que se omite por defecto (la medición de la HU-13), así que lo esperado es **57 + 3 omitidas**. Las menciones a «57 + 2» de las adendas 10 a 13 eran ciertas cuando se escribieron; el programador confirma el conteo nuevo.
- **D32:** el punto 1 se alinea con el punto 5 (la aprobación no bloquea). Pendientes actualizado.
- **Estimaciones de tamaño (dato real, no defecto):** la corrida 1 dejó 35 MB después del VACUUM, contra los ~15 MB estimados, y el CSV pesó 6,27 MB, contra los 9,7 MB estimados. La regla de tamaño se mantiene.
- **Captura del script de la EVA 4 (ítem 12):** Soto la toma en **su propio proyecto Supabase gratis**, corriendo el script completo. Así también se demuestra que el script regenera la base desde cero, sin darle acceso a la nube del equipo.

**Adenda 15 del 7-dic-2026: diagnóstico Z-13 y diseño de la carga por lotes.**

**Lo que muestran los datos** (`docs/03_construccion/auditorias/HU-13_Z13_diagnostico.md`, todo en transacciones revertidas):
- **La RLS no explica la diferencia.** Factor 1,00 en la vista previa de 10.000 filas (3.181 frente a 3.194 ms) y 1,19 en el grabado de 1.000 filas. La hipótesis de la adenda 13 queda descartada: la Z-10b no corrió sin RLS.
- **La diferencia está en el camino de la API sobre la instancia Nano** (CPU por ráfagas y 0,5 GB compartidos con PostgREST, Auth y el resto). La misma sentencia que arma PostgREST tarda 8,4 s y luego 22,1 s; convertir el JSON, 0,7 s y luego 7,2 s.
- **El reinicio de las 17:12 UTC fue de la máquina completa**, no solo de Postgres: Postgres, PostgREST, pgbouncer y Auth arrancan juntos, y no hay líneas de *signal 9* ni de falta de memoria. Lo más probable es que el segundo envío seguido de ~10 MB dejara la máquina sin memoria. Para confirmarlo harían falta las métricas del panel.
- **Medición liviana autorizada**: 1.000 filas por la API, 3 corridas, envío de 0,92 MB. Mediana en el servidor: vista previa 680 ms, grabado 3.455 ms. Sin reinicios y sin pasar a solo lectura; la base terminó en 134 MB.

**Decisión:**
1. **Opción 1 + opción 2.** El navegador envía lotes de hasta 1.000 filas a una tabla de preparación con RLS y el grabado se hace en una sola llamada, sin el JSON grande. La vista previa se pagina. Se mantienen 10.000 filas por archivo y las metas de C-9. Se descartan la opción 3 (la absorbe la 1), la 4 y la 7. La 5 (límite menor) y la 6 (plan pago) quedan como plan B, que decide el usuario si la 1+2 no está programada y medida el **jueves 10-dic**. En la adenda 13 y en el prompt anterior la fecha decía «miércoles 10-dic», un error del Tech Lead: el miércoles es 9.
2. **Diseño aprobado con cambios:**
   - **(a)** RLS de `carga_preparacion` con el patrón de `calif_insert`: `(SELECT es_analista())`, `usuario_id = (SELECT auth.uid())` y `corredor_id = (SELECT mi_corredor())`, en las cuatro operaciones.
   - **(b)** `grabar_carga_preparada` recibe el total de filas esperado y rechaza con `CARGA_INCOMPLETA` si lo preparado no coincide (filas 1..n sin huecos). Así un lote perdido no se graba como un archivo parcial.
   - **(c)** Si otra pestaña reemplazó la carga, el grabado responde `CARGA_NO_ENCONTRADA` con un mensaje claro.
   - **(d)** `previsualizar_carga_montos` y `grabar_carga_montos` **se eliminan** en la misma migración y sus pruebas pasan a las funciones nuevas. Dejarlas sería código muerto y, además, una vía abierta para mandar 10 MB y botar la instancia.
   - **(e)** **No se activa pg_cron.** Las cargas abandonadas se borran cuando el mismo analista prepara una carga nueva, y además se borran las de más de 2 horas de ese analista. Una extensión y un trabajo en segundo plano más no se justifican para un máximo de ~10 MB por analista.
3. **Carga por factores (HU-11):** envía todo el archivo en un solo JSON, igual que los montos. El programador calcula sin la nube el peso de un envío de 10.000 filas y revisa qué mediciones por la API existen. Si es del mismo orden (~10 MB), se le aplica el mismo patrón después de la HU-13, antes de la demostración.
4. Sin `db push` hasta que el Tech Lead revise la migración y el usuario dé su OK.

**Adenda 16 del 10-dic-2026: plan B de la Z-13, decidido por el usuario: optimizar y medir.**

**Lo que muestran los datos** (`docs/03_construccion/auditorias/HU-13_Z13_plan_post_push.md` §6 y diagnóstico de solo lectura del 9 y 10-dic):
- Medición por la API con 10.000 filas después del push de la 1+2: vista previa 14,7 s y 28,9 s; grabado 42,2 s (cumple) y 69,7 s (no cumple). La tercera corrida no se hizo: la vista previa ya superaba los 5 s en las dos.
- Grabado: el trigger diferido de bitácora toma 16–20 s (10.000 llamadas a `fn_foto_calificacion` y el índice GIN). El resto de la función varía entre 21 y 44,5 s según el estado de la instancia Nano.
- Vista previa: los lotes suman más de 1 s de red cada uno, y `revisar_carga_preparada` sola toma 4,3–5,0 s.
- Realtime no influye en el grabado: emite 2 mensajes por grabado. Los ~31.000 mensajes del 7-dic salieron de las limpiezas fila por fila.
- Cada corrida de 10.000 filas, con su limpieza, deja ~32 MB permanentes en la bitácora. La base está en 215 MB.

**Decisión** (el usuario eligió la opción recomendada):
1. **Se optimiza antes de tocar el límite:**
   - **(a)** La bitácora de una carga se escribe en bloque. Las filas de bitácora tienen que quedar idénticas a las de hoy: una por calificación, con la misma acción, el mismo origen y la misma foto. Una prueba de equivalencia lo compara. Las operaciones de una sola calificación no cambian.
   - **(b)** Los lotes de la vista previa se envían en paralelo, con un máximo acotado de envíos simultáneos, y se optimiza `revisar_carga_preparada` con EXPLAIN ANALYZE en transacciones revertidas.
   - **(c)** Las filas de cada medición se limpian en una sola sentencia, no fila por fila. La bitácora registra igual cada eliminación.
2. **Medición:** 3 corridas de 10.000 filas por la API, tomando la mediana, con la regla de tamaño: VACUUM después de cada corrida y detenerse si la base pasa de 380 MB o queda en solo lectura. Metas sin cambios: vista previa ≤ 5 s y grabado ≤ 45 s.
3. **Si la mediana no cumple, se baja el límite sin volver a preguntar.** El nuevo valor es el mayor que cumpla según la escala medida. Se confirma con 3 corridas a ese límite y queda documentado como restricción del plan Free de Supabase en la sección técnica del informe. No se contrata el plan Pro.
4. **HU-11:** `grabar_filas_carga` es común a montos y factores, así que la bitácora en bloque la beneficia de inmediato. El patrón por lotes de la HU-11 se programa después de esta medición, antes de la demostración del 16-dic.
5. Sin `db push` hasta que el Tech Lead revise la migración y el usuario dé su OK.
6. **Revisión de la migración `20261210120000_carga_bitacora_en_bloque.sql` (10-dic): aprobada.** En transacciones revertidas el grabado bajó de ~60 s a ~27 s: el cuerpo de 45,9 s a 17,5 s (sin el Nested Loop) y los diferidos de 14–20 s a ~9 s. `preparar_lote_montos` bajó de ~0,5 s a ~50 ms por lote. La bitácora en bloque queda idéntica: B9 da 0 diferencias en montos y factores, con un control que detecta una foto alterada, y db:test pasa 216/216. La vista previa no baja de ~12 s por la red: 2 lotes a la vez es el óptimo medido, y desde 3 la Nano se satura. Es probable que se aplique el punto 3.
7. **`ix_bitacora_jsonb` se elimina (opción A de la migración).** Motivos:
   - Tiene 0 usos y ninguna consulta de la app ni de la base busca por contenido de la foto (`@>`). El operador `?` de `bitacora_llave_vigente` no lo puede usar.
   - Ya pesa ~100 MB, porque las transacciones revertidas también lo hacen crecer.
   - Encarece la bitácora en bloque: 11,5–13,9 s con el índice y 3,4 s sin él.
   - Las consultas de la bitácora (D16) van por fecha, acción, usuario, corredora y calificación, y tienen sus propios índices.
   - Es una desviación del modelo del EV2 (`01_modelo.sql`), que se anota en el inventario y en la sección 4.2 del informe final.
   - No se hace REINDEX: al eliminar el índice se recupera su espacio.

**Adenda 17 del 10-dic-2026: la carga por montos admite hasta 3.000 filas (punto 3 de la adenda 16).**

**Medición oficial con 10.000 filas por la API, con la migración `20261210120000` aplicada.** Después de cada corrida se hizo VACUUM.

| Corrida | Vista previa | Grabado | Base después |
|---|---|---|---|
| 1 | 14,9 s | 28,4 s | 318 MB |
| 2 | 9,8 s | 26,7 s | 334 MB |
| 3 | 10,0 s | 26,4 s | 364 MB |
| **Mediana** | **10,0 s ✗** | **26,7 s ✓** | |

El grabado cumple (meta 45 s), pero la vista previa no (meta 5 s). La base quedó en 364 MB porque cada corrida con grabado deja ~3 MB permanentes de bitácora por cada 1.000 filas (D27). Confirmar 4.000 filas con grabado la habría llevado a ~400 MB, sobre el tope de 380 MB.

**Decisión del Tech Lead:**
1. **La confirmación se hace solo con la vista previa.** Así no se sube el tope de tamaño ni se acepta una corrida única.
   - El grabado ya cumple con 10.000 y con 1.000 filas, así que con menos filas no puede empeorar.
   - La vista previa escribe solo en `carga_preparacion`, que no tiene triggers de bitácora y queda vacía al descartar.
2. **Corridas:** subir, preparar en lotes de 1.000 de a 2, revisar, pedir la primera página y descartar. VACUUM de `carga_preparacion` después de cada una.

   | Filas | Corrida 1 | Corrida 2 | Corrida 3 | Mediana | ¿≤ 5 s? |
   |---|---|---|---|---|---|
   | 4.000 | 7,2 s | 4,1 s | 5,8 s | 5,8 s | no |
   | 3.500 | 6,8 s | 4,9 s | 17,9 s | 6,8 s | no |
   | 3.000 | 4,3 s | 3,4 s | 2,9 s | **3,4 s** | **sí** |

   - Antes y después de las 9 corridas, la base quedó en 364 MB, con 227.682 registros de bitácora y 10 calificaciones. Verificado por el Tech Lead.
   - Los 9 archivos subidos quedan en `cargas-csv`, igual que en las mediciones de la HU-11.
3. **Límite: 3.000 filas para la carga por montos**, el mayor valor cuya mediana cumple.
   - Es una **restricción del plan Free de Supabase (instancia Nano)** y se explica así en la sección técnica del informe y en la defensa.
   - La Nano varía mucho entre corridas iguales: a 3.500 filas hubo una de 17,9 s, toda en el servidor. A 3.000 la peor fue de 4,3 s.
4. **La carga por factores (HU-11) sigue en 10.000.** Se midió a 10.000 (adenda 2 de D27: validar 3,7 s, grabar 34 s) y su vista previa no calcula factores. `privado.verificar_filas_carga` no cambia.
5. **Migración `20261210140000_limite_carga_montos.sql`, revisada y aprobada.**
   - Solo cambia el tope y el mensaje de `preparar_lote_montos` («la carga admite hasta 3.000 filas»), el tope de `p_total` en `grabar_carga_preparada` y el CHECK de `carga_preparacion.posicion` (1 a 3.000). Los cuerpos son los de `20261210120000`.
   - En la app, cada formato tiene su propio máximo (`FILAS_MAXIMAS_MONTOS = 3000`). Los mensajes y «Ver formato» de montos dicen 3.000, y los de factores siguen en 10.000.
   - Pruebas de borde: montos 3.000 / 3.001 y factores 10.000 / 10.001.
6. **Aplicada el 10-dic, con el OK del usuario** (commit `806d4d3`, PR #22).
   - El ensayo en seco listó solo `20261210140000`.
   - Verificación del Tech Lead con SQL de solo lectura: el CHECK quedó en 1–3.000, las dos funciones tienen el tope de 3.000 y ya no el de 10.000, `verificar_filas_carga` sigue en 10.000, y la base sigue en 364 MB.
   - db:test 218/218 y db:types sin cambios.
7. **Ajuste a C-2 de D31 («Formato del archivo»):** desde esta adenda, la carga por montos admite hasta **3.000** filas de datos, no 10.000. El resto del formato no cambia. Se deja el texto original de C-2 para la trazabilidad.
8. **Pendiente:**
   - El script SQL de la entrega (PR #19 de Soto) se regenera cuando las migraciones 30 y 31 estén en `main`.
   - La medición del patrón por lotes de la HU-11 se diseña sin grabados de 10.000 filas, que se comerían el margen de tamaño de la base.

### D32: cierre del semestre según las pautas EVA 3 y EVA 4, y reparto del trabajo · Decidida por el Tech Lead con el usuario (7-dic-2026; EV3, EV4)

**Contexto.** El docente subió dos pautas:
- **EVA 3** (30 %, 16-dic): el producto mínimo 100 % terminado y en producción, sin desarrollos parciales.
- **EVA 4** (35 %, 18-dic): un único ZIP con `01_Sistema` (`enlace_github.txt`, proyecto comprimido, modelo de datos, script `.sql` con DDL y DML) y `02_Informe_Final` (portada con RUT, índice, introducción, desarrollo 4.1 a 4.5, conclusión, bibliografía APA), más la demostración y la defensa.

**Lo que muestran los datos (7-dic):**
- **Colaboración.** GitHub tiene 218 commits de `Luisillo377` y 10 de dependabot. `Matii2105` (Matías Cerda) y `MatiasSsSsSsSsSsS` (Matías Soto) tienen permiso de escritura, pero 0 commits y 0 PR; los 9 PR son de dependabot. Las pautas evalúan esto: EVA 3 ítem 4.2 «commits colaborativos» (7 pts) y EVA 4 ítem 2 «evidencia de trabajo colaborativo» (5 pts). Ambas exigen además que **todos** dominen el código en la defensa (EVA 3 5.2 y EVA 4 17).
- No hay despliegue en producción. Faltan la pantalla de la HU-13 y la HU-15. Hay 36 commits locales sin `git push`.
- La EVA 4 dice «TIHI43, D-IEI-N4-P2-C1» y la EVA 3 «TIHV43, V-IEC-N4-P2-C1». Hay que confirmarlo con el docente antes de la portada.

**Decisión:**
1. **No se reescribe el historial ni se inventa autoría.** La colaboración se demuestra con trabajo real desde ahora:
   - cada integrante trabaja en su rama, con commits hechos con el correo de su cuenta de GitHub;
   - cada PR lo revisa otro integrante; la aprobación no bloquea el merge (punto 5);
   - `Co-authored-by` solo para quien de verdad participó en ese commit.
2. **Reparto según el tiempo de cada uno** (Matías Cerda tiene menos tiempo):
   - **Matías Cerda:**
     - despliegue en Vercel en un PR suyo: variables de entorno, `vercel.json` con la regla de rutas de la SPA y la CSP de T20, y la URL en el README;
     - revisar un PR de Soto y uno de Luis;
     - introducción y bibliografía del informe;
     - `enlace_github.txt` y el ZIP;
     - capturas del manual para el perfil auditor.
   - **Matías Soto:**
     - modelo de datos actualizado (4.1);
     - script SQL único (4.2);
     - la HU-15;
     - capturas del manual para su perfil.
   - **Luis:**
     - cerrar la HU-13;
     - revisar los PR;
     - pruebas documentadas (mínimo 4, 4.4) y códigos importantes (4.3);
     - conclusión, integración del informe y `git push`.
   - **Los tres:** RUT para la portada y ensayo de la defensa. El Tech Lead prepara una guía de estudio de una página.
3. **Soto empieza ya con trabajo que no es una HU,** para no romper la regla de una HU a la vez:
   - **(a)** el modelo de datos actualizado desde las migraciones;
   - **(b)** el procedimiento del script SQL único, cuya versión final se genera después del `db push` de la HU-13 y se regenera al cerrar la HU-15;
   - **(c)** la preparación de la HU-15 sin código: criterios de aceptación, casos de prueba y bosquejo de la pantalla.
   - Si no tiene acceso a la organización Supabase, trabaja solo con las migraciones del repositorio, y la versión final del script la genera quien tenga acceso. Su acceso a la nube es solo de lectura.
   - La HU-15 se programa cuando la HU-13 cierre.
4. **Para que Soto vea las migraciones Z-7 a Z-11 hace falta el `git push`,** que necesita el OK del usuario.
5. **Regla de PR (decidida por el usuario el 7-dic, «Sí, así»):**
   - todo entra a `main` por un PR, uno por historia o por bloque grande;
   - la aprobación **no bloquea**: si nadie revisa en unas horas, Luis hace el merge de su PR;
   - Soto y Cerda revisan cuando pueden, también después del merge;
   - los PR de ellos los revisa Luis.
   - El OK del usuario para subir a GitHub ahora se refiere a subir la rama y abrir el PR.
   - El detalle está en `docs/03_construccion/tablero/plan_cierre_eva3_eva4.md`.
6. **Orden hasta el 18-dic:**
   1. HU-13;
   2. despliegue (en paralelo, Cerda);
   3. HU-15;
   4. `git push`, README con la URL y acceso del docente: EVA 3 lista el 15-dic;
   5. entregables de la EVA 4;
   6. ensayo de la defensa.

## Historial

Antes del informe, este registro decía: D1 validaba Σ F8–F19 con ajuste por mayor resto, D3 pedía eliminación lógica con versionado, y D4 aceptaba los alias `ACN` y `ACCIONES`. Esas versiones quedaron reemplazadas por el informe y no deben usarse. Excepción: el **ajuste por mayor resto** vuelve el 5-dic-2026, solo para calcular desde montos y con la validación Σ F8–F16 (adenda de D1). La regla Σ F8–F19 sigue reemplazada.

## Pendientes
- Z de rendimiento de la HU-13: **resuelta en la nube** (adendas 16 y 17 de D31). La carga por montos admite 3.000 filas, con una vista previa de 3,4 s y un grabado de 26,7 s con 10.000 filas. Falta el merge del PR #22 y el cierre de la HU-13 (break-ui, auditoría y Jira).
- Confirmar con el docente el código del curso para la portada: TIHI43 o TIHV43 (D32).
- Preguntas del Anexo A del informe.
