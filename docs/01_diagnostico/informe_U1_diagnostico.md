> ⚠️ **OBSOLETO (13-nov-2026). No usar como fuente.** Este es el borrador antiguo del informe. La versión entregada y vigente es `Informe_Diagnostico_nuam_ready_v2.pdf`, y el resumen alineado está en `CONTEXTO_PROYECTO_NUAM.md` y `docs/02_decisiones.md`.
> Lo que aquí quedó desactualizado: la validación usa Σ F8–F19 y el ajuste por mayor resto (vigente: **Σ F8–F16 ≤ 1**, con redondeo simple a 8 decimales); la numeración de RF y HU es la antigua (vigente: RF-01..19 por actor, HU-01..16 por sprint); los orígenes "Corredor"/"fuente" (vigente: Sistema, Archivo o Manual); y las épicas y el plan de sprints.

# Informe de Diagnóstico — Unidad 1

**Proyecto:** Mantenedor de Calificaciones Tributarias para nuam Exchange
**Asignatura:** Proyecto Integrado (TIHV43) — INACAP Sede Santiago Sur
**Docente:** Helton Smith Bustos Sáez
**Integrantes:** _[Nombre Apellido 1]_ · _[Nombre Apellido 2]_ · _[Nombre Apellido 3]_
**Sección:** _[XX]_ · **Fecha de entrega:** _[DD-MM-2026]_
**Evaluación:** Sumativa 1 — rúbrica RU_U1_ES01_EV01_TIHV43 (85 puntos)

> **Estado: BORRADOR.** Los textos entre _[corchetes]_ deben completarse. Las fuentes de cada afirmación están en `docs/00_fuentes/` y las decisiones del equipo en `docs/02_decisiones.md`.

---

## Resumen ejecutivo

nuam, el holding que integra las bolsas de Santiago, Lima y Colombia, necesita que sus corredores gestionen con precisión las **calificaciones tributarias** de los instrumentos que pagan dividendos. Cada año, los emisores informan los dividendos distribuidos mediante certificados y declaraciones juradas (DJ 1948 y DJ 1922). Los corredores deben convertir esos montos en **factores tributarios** (columnas 8 a 37 del certificado) con 8 decimales de precisión.

Hoy ese proceso es **manual**. Los certificados llegan en PDF sin formato estándar, los datos vienen de fuentes diversas (emisores y SII) y no existe un sistema que valide las reglas tributarias, aísle los ajustes de cada corredor ni conserve un historial auditable. El resultado son errores de digitación y redondeo, tiempos altos de proceso y dificultades para responder cuando el SII fiscaliza ejercicios de años anteriores.

El diagnóstico propone desarrollar un **mantenedor web de calificaciones tributarias** que permita:
- consultar calificaciones por mercado, origen y ejercicio;
- ingresarlas manualmente por montos (con cálculo automático de factores) o por factores;
- cargarlas masivamente mediante archivos CSV, con previsualización y validación;
- aislar las modificaciones de cada corredor sin alterar los datos oficiales de la Bolsa;
- registrar cada operación en una bitácora versionada que se conserva sin límite de años.

Se identificaron **10 requisitos funcionales y 8 no funcionales**, sintetizados en un Product Backlog de **6 historias de usuario clave** priorizadas con **MoSCoW** y el **método de los 100 puntos**. Para el desarrollo se propone **Scrum**, con sprints alineados a las cuatro unidades del curso y un tablero Kanban para el seguimiento. La solución considera los requisitos de la **Ley 19.628**, la **Ley Marco de Ciberseguridad 21.663** y el **Decreto N° 7**, junto con un análisis de riesgos y de impacto ético.

---

## 1. Contexto organizacional

### 1.1 La organización
nuam Exchange es el holding regional que integra la Bolsa de Comercio de Santiago, la Bolsa de Valores de Lima y la Bolsa de Valores de Colombia. Como infraestructura del mercado financiero, su operación exige **continuidad, precisión y ciberseguridad**.

### 1.2 El proceso de negocio involucrado
1. Los **emisores** (sociedades con acciones, cuotas de fondos, etc.) pagan dividendos a sus accionistas.
2. Una vez al año, el emisor declara esos dividendos al **SII** en su declaración de renta y entrega **certificados** a los corredores. Los certificados de referencia son el N° 70, asociado a la DJ 1948, y el N° 44, asociado a la DJ 1922.
3. Los **corredores** deben transformar los montos de esos certificados en **calificaciones tributarias**: 29 factores (columnas 8 a 37) que indican qué proporción del dividendo corresponde a cada tratamiento tributario (con o sin crédito por IDPC, rentas exentas, ingresos no constitutivos de renta, créditos, etc.).
4. La **Bolsa** mantiene calificaciones generales. Cada corredor puede ajustarlas para sus clientes, y su versión tiene prioridad para él.

_Fuente: video de Eduardo Leiva, Especialista de Proyectos de Implementación de nuam (01:47–03:02), y HDU_Inacap.xlsx._

### 1.3 Partes interesadas

| Actor | Interés o rol |
|---|---|
| Corredor (analista tributario) | Usuario principal: ingresa, carga y corrige calificaciones en su ámbito local |
| Administrador de la Bolsa (nuam) | Publica las calificaciones oficiales sin sobrescribir los ajustes de los corredores |
| Auditor | Revisa calificaciones e historial de cambios |
| Emisor | Origen de los dividendos y los certificados |
| SII | Recibe las DJ y fiscaliza, incluso ejercicios de años anteriores |
| Accionista o inversionista | Beneficiario final; su carga tributaria depende de la calificación correcta |

---

## 2. Diagnóstico del problema

### 2.1 Planteamiento del problema
Los corredores de nuam reciben anualmente información de dividendos desde fuentes heterogéneas (certificados PDF de emisores sin formato estándar y declaraciones juradas del SII), que hoy se transforman manualmente en calificaciones tributarias (factores 8 a 37). Esto genera errores, demoras y falta de trazabilidad, y dificulta responder ante fiscalizaciones del SII que pueden abarcar varios años.

### 2.2 Situación actual y situación deseada

| Dimensión | Situación actual | Situación deseada |
|---|---|---|
| Ingreso de datos | Digitación manual desde PDF | Ingreso asistido por montos o factores y carga masiva CSV |
| Cálculo de factores | Manual o con planillas, con riesgo de error de redondeo | Cálculo automático con 8 decimales exactos y validación de reglas |
| Ajustes del corredor | Pueden mezclarse con los datos generales | Ámbito local por corredor, con prioridad sobre los datos de la Bolsa |
| Trazabilidad | Sin historial confiable | Bitácora versionada: quién, cuándo, desde dónde y qué cambió |
| Fiscalización SII | Difícil reconstruir lo declarado en años anteriores | Consulta por ejercicio con historial sin límite de antigüedad |

### 2.3 Análisis de causa raíz (5 porqués)
1. **¿Por qué hay errores y demoras en las calificaciones tributarias?** Porque los corredores las construyen manualmente a partir de certificados.
2. **¿Por qué se construyen manualmente?** Porque los certificados llegan en PDF sin un formato estándar, con un orden de campos distinto al de la DJ, y eso impide automatizar la lectura.
3. **¿Por qué la digitación manual produce errores difíciles de detectar?** Porque no existe una herramienta que valide en el momento las reglas tributarias (cálculo proporcional, redondeo a 8 decimales, suma de factores ≤ 1).
4. **¿Por qué no se puede corregir ni demostrar después qué se declaró?** Porque los ajustes no se guardan separados por corredor ni con un historial de versiones.
5. **¿Por qué no hay historial ni separación?** Porque no existe un sistema centralizado de calificaciones con persistencia por corredor y bitácora de auditoría.

**Causa raíz:** no existe un mantenedor de calificaciones tributarias que centralice el ingreso (manual y masivo), aplique automáticamente las reglas de cálculo y validación, aísle los datos de cada corredor y conserve un historial auditable.

### 2.4 Regla de negocio central (verificada con datos del cliente)
Cada factor se calcula como:

> **Fᵢ = Montoᵢ / Σ(Montos de las columnas 8 a 19)**, redondeado al 8.º decimal.

Esto aplica también a las columnas de créditos (20 a 37). Ejemplo tomado de la hoja "3.2 Homologación columnas" del Excel del cliente:

| Columna | Monto ($) | Factor |
|---|---:|---:|
| 8 — Con crédito por IDPC generados desde 01.01.2017 | 192.770.580 | 0,52277431 |
| 9 — Con crédito por IDPC acumulados hasta 31.12.2016 | 64.161.878 | 0,17400052 |
| 11 — Sin derecho a crédito | 111.812.860 | 0,30322517 |
| **Suma columnas 8–19** | **368.745.318** | **1,00000000** |
| 25 — Crédito, sujetos a restitución, con derecho a devolución | 71.298.705 | 0,19335488 |
| 30 — Crédito acumulado hasta 31.12.2016, con derecho a devolución | 15.837.333 | 0,04294924 |

**Validación:** la suma de los factores 8 a 19 no puede superar 1 (decisión D1). Esto implica también que la suma de los factores 8 a 16 sea ≤ 1, como piden las HU del cliente.

### 2.5 Restricciones identificadas

| Tipo | Restricción |
|---|---|
| Datos de entrada | Los certificados vienen en PDF no estructurado. En el alcance se consideran ingreso manual y CSV; el PDF queda como mejora futura |
| Precisión | Factores con 1 entero y 8 decimales; montos con hasta 4 decimales. Se requiere aritmética decimal exacta, no de punto flotante |
| Integridad | Las modificaciones de un corredor no pueden alterar los datos de la Bolsa ni los de otros corredores |
| Historial | Las DJ pueden solicitarse años después; ningún ejercicio puede perderse ni sobrescribirse |
| Normativa | Sector financiero sujeto a la Ley 21.663 y a la protección de datos de la Ley 19.628 |
| Proyecto | 9 semanas, equipo de 2 a 3 estudiantes, sin acceso a los sistemas reales de nuam (se trabajará con datos de prueba) |

---

## 3. Tendencias y técnicas emergentes aplicables

| Tendencia | Aplicación al proyecto | Alcance |
|---|---|---|
| **Extracción inteligente de documentos (OCR + IA)** | Leer automáticamente los certificados PDF de los emisores, que hoy obligan al ingreso manual | Mejora futura; se diseñará la carga para poder incorporarla |
| **Arquitectura multi-tenant** | Aislar los datos de cada corredor dentro de un mismo sistema | Incluida |
| **Auditoría inmutable y versionado de datos** (enfoque tipo *event sourcing*) | Reconstruir el estado de una calificación en cualquier fecha ante una fiscalización | Incluida |
| **Contenedores (Docker) y despliegue en la nube** | Entornos reproducibles para pruebas y despliegue | Incluida (entorno de pruebas) |
| **API-first / REST con autenticación por tokens (OAuth2/JWT)** | Separar frontend y backend, y permitir integraciones futuras con sistemas de nuam | Incluida |
| **RegTech** (tecnología para cumplimiento regulatorio) | Validaciones tributarias automáticas que reducen el riesgo de incumplimiento | Incluida (motor de reglas) |
| **Zero Trust** | Verificar identidad y permisos en cada solicitud, no solo al iniciar sesión | Incluida (RBAC en cada endpoint) |

---

## 4. Marco legal y normativo

| Norma | Qué exige | Cómo lo aborda la solución |
|---|---|---|
| **Ley N° 19.628**, sobre Protección de la Vida Privada | Tratamiento lícito de datos personales, finalidad definida, seguridad de los datos. _[Verificar: modificada por la Ley 21.719, que crea la Agencia de Protección de Datos Personales y entra en vigencia en diciembre de 2026.]_ | Minimización: la calificación se registra por instrumento, no por persona. Los datos de usuarios se limitan a lo necesario para autenticar y auditar. Cifrado en tránsito (HTTPS) y en reposo |
| **Ley N° 21.663**, Ley Marco de Ciberseguridad | Deberes de seguridad para los servicios esenciales (incluido el sector financiero) y obligaciones reforzadas para los Operadores de Importancia Vital: gestión de riesgos, reporte de incidentes y continuidad operacional | Gestión de riesgos (sección 9), registro de eventos de seguridad, respaldos y control de acceso |
| **Decreto N° 7**, Norma Técnica de Ciberseguridad (según los recursos del curso) | Controles de seguridad de la información: control de acceso basado en roles y registros inalterables | RBAC con tres perfiles y bitácora de solo inserción (sin modificación ni borrado) |
| **Normativa tributaria del SII** (DJ 1948 y DJ 1922, certificados N° 70 y N° 44) | Estructura de columnas y reglas de cálculo de las calificaciones | Homologación de columnas según la hoja 3.2 del cliente y motor de cálculo validado |

---

## 5. Levantamiento de requisitos

### 5.1 Técnicas utilizadas (planificación del levantamiento)

| Técnica | Fuente | Resultado |
|---|---|---|
| Análisis documental | Hojas de Usuario (HDU_Inacap.xlsx): objetivo, alcance, HU, tipos de datos, homologación y archivo de carga | Requisitos funcionales, reglas de cálculo y formato de datos |
| Entrevista grabada al cliente | Video de Eduardo Leiva (nuam) | Problema, expectativas, fuentes de datos y necesidad de historial |
| Análisis de prototipos | 10 mockups incluidos en la HDU | Pantallas, campos y botones esperados |
| Análisis de inconsistencias | Comparación cruzada entre las fuentes | Registro de decisiones D1 a D7 (`docs/02_decisiones.md`) |

### 5.2 Requisitos funcionales

| ID | Requisito | Fuente |
|---|---|---|
| RF-01 | Consultar calificaciones con filtros por mercado (Acciones, CFI, Fondos Mutuos), origen y periodo comercial, con botones Buscar y Limpiar. La grilla muestra ejercicio, instrumento, fecha de pago, descripción, secuencia, ISFUT, origen, factor de actualización y factores 8 a 37 | HDU esc. 1 |
| RF-02 | Ingresar una calificación nueva (cabecera): mercado, instrumento, secuencia de evento (> 10.000), dividendo, fecha de pago, valor histórico, año, descripción, ISFUT y factor de actualización | HDU esc. 2 |
| RF-03 | Ingresar los montos de las 29 columnas y calcular automáticamente los factores (Fᵢ = Mᵢ / Σ M₈..₁₉, 8 decimales) | HDU esc. 3; hoja 3.2 |
| RF-04 | Ingresar o editar los 29 factores directamente | HDU esc. 4 |
| RF-05 | Validar que la suma de los factores 8 a 19 sea ≤ 1 antes de grabar | HDU esc. 3–4, hoja 4; D1 |
| RF-06 | Modificar una calificación (montos y factores) registrando la fecha de la última modificación, y eliminar una calificación a la vez | HDU esc. 5 |
| RF-07 | Cargar calificaciones masivamente desde CSV por **factores** y por **montos**, con previsualización, validación de formato y consulta del formato esperado | HDU esc. 8–9; D2 |
| RF-08 | En la carga masiva, actualizar las calificaciones existentes (identificadas por su llave) e insertar las nuevas | HDU esc. 10 |
| RF-09 | Guardar las calificaciones de cada corredor en su ámbito local, con prioridad sobre las de la Bolsa y sin alterarlas | HDU, Consideraciones; hoja 4 |
| RF-10 | Registrar en una bitácora cada alta, modificación y eliminación (usuario, fecha y hora, fuente, valores anteriores y nuevos), y mostrar en la grilla la fuente de ingreso (manual, archivo o sistema) | HDU esc. 16; Consideraciones; video; D3 |

### 5.3 Requisitos no funcionales

| ID | Categoría | Requisito |
|---|---|---|
| RNF-01 | Seguridad | Autenticación con tokens (OAuth2/JWT) y control de acceso por rol (RBAC) en cada operación |
| RNF-02 | Rendimiento | Previsualizar y validar un CSV de 10.000 filas en menos de 3 segundos (D7) |
| RNF-03 | Exactitud | Factores almacenados como NUMERIC(18,8) y cálculo con aritmética decimal exacta |
| RNF-04 | Aislamiento | Separación multi-tenant de los datos de cada corredor |
| RNF-05 | Trazabilidad | Bitácora inalterable (solo inserción) y versionado de cada calificación |
| RNF-06 | Retención | Conservar todos los ejercicios sin límite de antigüedad; eliminación lógica, nunca física (D3) |
| RNF-07 | Usabilidad | Interfaz web fiel a los mockups del cliente, con mensajes de error que indiquen fila y campo |
| RNF-08 | Portabilidad | Entorno reproducible mediante contenedores (Docker) |

---

## 6. Product Backlog

### 6.1 Historias de usuario clave

Formato Rol–Quiero–Para, con criterios de aceptación en Gherkin (Dado / Cuando / Entonces).

---

**HU-01 · Consultar calificaciones tributarias**
**Como** corredor autenticado, **quiero** filtrar las calificaciones por mercado, origen y periodo comercial **para** revisar los factores vigentes de cada instrumento.
_Requisitos: RF-01, RF-09 · Fuente: HDU esc. 1 y 16_

- **Escenario 1 — Búsqueda con filtros:** _Dado_ que el corredor está en el mantenedor, _cuando_ selecciona mercado "Acciones", origen "Corredor" y periodo "2025" y presiona **Buscar**, _entonces_ la grilla muestra las calificaciones que cumplen los filtros, con los factores 8 a 37 y la fuente de ingreso.
- **Escenario 2 — Prioridad local:** _Dado_ que existe una calificación de la Bolsa y una versión modificada por el corredor para el mismo instrumento y evento, _cuando_ el corredor busca, _entonces_ ve su versión local y no la de la Bolsa.
- **Escenario 3 — Limpiar:** _Dado_ que hay filtros aplicados, _cuando_ presiona **Limpiar**, _entonces_ los filtros vuelven a sus valores por defecto.

---

**HU-02 · Ingresar una calificación por montos**
**Como** analista tributario del corredor, **quiero** ingresar los montos de un dividendo y que el sistema calcule los factores **para** evitar errores de cálculo y redondeo.
_Requisitos: RF-02, RF-03, RF-05, RF-09 · Fuente: HDU esc. 2 y 3_

- **Escenario 1 — Cálculo correcto:** _Dado_ que completó la cabecera (mercado, instrumento, fecha de pago, secuencia > 10.000), _cuando_ ingresa los montos 192.770.580 (col. 8), 64.161.878 (col. 9) y 111.812.860 (col. 11) y presiona **Calcular**, _entonces_ el sistema muestra los factores 0,52277431, 0,17400052 y 0,30322517 y habilita **Grabar**.
- **Escenario 2 — Cabecera incompleta:** _Dado_ que falta el instrumento o la fecha de pago, _cuando_ intenta avanzar, _entonces_ el sistema indica el campo faltante y no permite continuar.
- **Escenario 3 — Ámbito local:** _Dado_ que el corredor A graba una calificación, _cuando_ el corredor B consulta el mismo instrumento, _entonces_ no ve la calificación de A.

---

**HU-03 · Ingresar o ajustar factores directamente**
**Como** analista tributario, **quiero** ingresar o editar los 29 factores de una calificación **para** registrar factores que ya calculé por otra vía.
_Requisitos: RF-04, RF-05 · Fuente: HDU esc. 4_

- **Escenario 1 — Factores válidos:** _Dado_ que ingresó factores cuya suma de las columnas 8 a 19 es 1,00000000, _cuando_ presiona **Grabar**, _entonces_ la calificación se guarda con origen "Corredor" y fuente "Manual".
- **Escenario 2 — Suma excedida:** _Dado_ que la suma de los factores 8 a 19 es 1,05, _cuando_ presiona **Grabar**, _entonces_ el sistema muestra un error con el valor de la suma y no graba.
- **Escenario 3 — Formato inválido:** _Dado_ que un factor tiene más de 8 decimales o es negativo, _cuando_ sale del campo, _entonces_ el sistema marca el campo como inválido.

---

**HU-04 · Modificar y eliminar una calificación**
**Como** analista tributario, **quiero** modificar o eliminar una calificación **para** corregir errores detectados después de su ingreso.
_Requisitos: RF-06, RF-10 · Fuente: HDU esc. 5_

- **Escenario 1 — Modificar:** _Dado_ que seleccionó una calificación, _cuando_ cambia un monto, recalcula y graba, _entonces_ se actualizan los factores, se registra la fecha de modificación y la bitácora guarda los valores anteriores y nuevos.
- **Escenario 2 — Eliminar:** _Dado_ que seleccionó una calificación, _cuando_ presiona **Eliminar** y confirma, _entonces_ la calificación deja de mostrarse en la grilla, pero se conserva en el historial (eliminación lógica).
- **Escenario 3 — Una a la vez:** _Dado_ que no hay ninguna fila seleccionada, _entonces_ los botones **Modificar** y **Eliminar** están deshabilitados.

---

**HU-05 · Cargar calificaciones masivamente desde CSV**
**Como** analista tributario, **quiero** cargar un archivo CSV de montos o de factores **para** registrar muchas calificaciones sin digitarlas una por una.
_Requisitos: RF-07, RF-08, RF-05, RNF-02 · Fuente: HDU esc. 8, 9 y 10_

- **Escenario 1 — Previsualización:** _Dado_ que seleccionó un CSV válido de factores, _cuando_ lo sube, _entonces_ el sistema muestra una previsualización con todas las filas y el resultado de la validación, sin grabar todavía.
- **Escenario 2 — Errores por fila:** _Dado_ que el archivo tiene filas con fecha inválida o con suma de factores 8–19 > 1, _cuando_ se previsualiza, _entonces_ el sistema indica la fila, el campo y el motivo, y no permite grabar esas filas.
- **Escenario 3 — Carga por montos:** _Dado_ que sube un CSV de montos (formato DJ 1948), _cuando_ se previsualiza, _entonces_ el sistema muestra los factores ya calculados.
- **Escenario 4 — Actualizar o insertar:** _Dado_ que una fila coincide con la llave de una calificación existente (ejercicio, mercado, instrumento, secuencia, corredor), _cuando_ confirma con **Grabar**, _entonces_ esa calificación se actualiza y las demás se insertan, quedando registradas con la fuente "Archivo".

---

**HU-06 · Consultar el historial auditable**
**Como** auditor (o corredor ante una fiscalización del SII), **quiero** ver el historial de cambios de una calificación **para** demostrar qué estaba registrado en una fecha determinada.
_Requisitos: RF-10, RNF-05, RNF-06 · Fuente: HDU Consideraciones; video 03:13; D3_

- **Escenario 1 — Historial completo:** _Dado_ que una calificación fue creada y luego modificada dos veces, _cuando_ el auditor consulta su historial, _entonces_ ve las tres versiones con usuario, fecha y hora, fuente y valores.
- **Escenario 2 — Bitácora inalterable:** _Dado_ cualquier usuario, incluido el administrador, _cuando_ intenta modificar o borrar un registro de la bitácora, _entonces_ el sistema lo rechaza.
- **Escenario 3 — Ejercicios antiguos:** _Dado_ que se consulta un ejercicio de varios años atrás, _cuando_ se busca, _entonces_ la información sigue disponible.

### 6.2 Priorización

**Técnica 1 — MoSCoW** (aplicada al backlog completo, incluidos los ítems que no son clave)

| ID | Ítem | MoSCoW | Justificación |
|---|---|---|---|
| HU-01 | Consultar calificaciones | **Must** | Sin consulta no hay mantenedor |
| HU-02 | Ingreso por montos con cálculo | **Must** | Es el núcleo del problema: convertir montos en factores |
| HU-05 | Carga masiva CSV | **Must** | El cliente pide explícitamente la carga masiva; reduce la digitación manual |
| HU-06 | Historial auditable | **Must** | Integridad y trazabilidad (video), registros inalterables (Decreto 7), fiscalización del SII |
| HU-04 | Modificar y eliminar | **Must** | Parte del alcance del cliente; sin corrección, los datos quedan erróneos |
| HU-03 | Ingreso directo de factores | **Should** | Importante, pero la HU-05 cubre gran parte del caso por factores |
| — | Filtro "Calificación pendiente" y botón "Copiar" (vistos en los mockups) | **Could** | Aparecen en los prototipos, pero sin historia de usuario |
| — | Exportar la grilla a CSV o Excel | **Could** | Útil para los corredores; no fue pedido |
| — | Lectura automática de certificados PDF (OCR/IA) | **Won't** (esta versión) | Formatos heterogéneos; alto costo y riesgo para 9 semanas |

**Técnica 2 — Método de los 100 puntos** (orden dentro de los Must y Should). Cada integrante reparte 100 puntos y se promedia. _[Reemplazar con los puntajes reales del equipo.]_

| HU | Puntos | Orden |
|---|---:|---:|
| HU-02 Ingreso por montos | 25 | 1 |
| HU-01 Consulta | 20 | 2 |
| HU-05 Carga masiva | 20 | 3 |
| HU-06 Historial | 15 | 4 |
| HU-04 Modificar y eliminar | 12 | 5 |
| HU-03 Ingreso de factores | 8 | 6 |
| **Total** | **100** | |

---

## 7. Metodología de desarrollo

### 7.1 Comparación

| Criterio | Cascada (tradicional) | Kanban | **Scrum** |
|---|---|---|---|
| Requisitos | Fijos desde el inicio | Flujo continuo | Backlog priorizado que se refina por sprint |
| Entregas | Una al final | Continuas, sin cadencia | **Incrementos al cierre de cada sprint** |
| Calce con el curso | Bajo: el curso evalúa un avance cada 2 semanas | Medio: no hay hitos fijos | **Alto: cada unidad termina con una entrega evaluada** |
| Manejo de incertidumbre (fuentes contradictorias) | Bajo | Alto | Alto (revisión y retrospectiva) |
| Roles y ceremonias | Gestión jerárquica | Mínimos | Definidos; útiles para repartir tareas en un equipo de 2 a 3 |

### 7.2 Metodología seleccionada: Scrum con tablero Kanban
Se elige **Scrum** porque el curso ya está organizado en entregas periódicas que funcionan como revisiones de sprint, y porque los requisitos del cliente traen inconsistencias que se deben resolver de forma iterativa. Para el seguimiento diario se usa un **tablero Kanban** (Trello o Jira) con las columnas Por hacer → En progreso → En revisión → Hecho.

| Sprint | Semanas | Objetivo (incremento) | Entrega |
|---|---|---|---|
| 1 | 1–2 | Diagnóstico, requisitos y backlog | Sumativa 1 |
| 2 | 3–4 | Arquitectura 4+1, prototipo en Figma, modelo de datos, seguridad y plan de pruebas | Sumativa 2 |
| 3 | 5–7 | Implementación del frontend, el backend y la base de datos, la carga CSV y la bitácora; ejecución de pruebas | Sumativa 3 |
| 4 | 8–9 | Memoria técnica, plan de mantención y demo en vivo | Sumativa 4 |

**Roles:** Product Owner _[integrante]_ (representa al cliente, prioriza el backlog) · Scrum Master _[integrante]_ (facilita y elimina bloqueos) · Equipo de desarrollo: todos los integrantes.
**Ceremonias adaptadas:** planificación al inicio de cada unidad, reunión diaria breve (presencial o por chat), revisión en la entrega sumativa y retrospectiva posterior.

---

## 8. Necesidades de seguridad TI

### 8.1 Objetivos de seguridad (tríada CIA)
- **Confidencialidad:** cada corredor solo ve sus datos locales y los oficiales de la Bolsa.
- **Integridad:** los factores no pueden alterarse sin dejar rastro, y la validación impide grabar datos inconsistentes.
- **Disponibilidad:** la información debe estar disponible para responder a fiscalizaciones de años anteriores (respaldos, retención).

### 8.2 Control de acceso por rol (RBAC)

| Permiso | Corredor | Administrador Bolsa | Auditor |
|---|:-:|:-:|:-:|
| Consultar calificaciones propias y de la Bolsa | ✔ | ✔ (todas) | ✔ (todas) |
| Ingresar, modificar o eliminar en el ámbito local | ✔ | — | — |
| Publicar calificaciones oficiales de la Bolsa | — | ✔ | — |
| Carga masiva CSV | ✔ | ✔ (oficiales) | — |
| Consultar la bitácora | Solo la propia | ✔ | ✔ |
| Modificar o borrar la bitácora | ✖ | ✖ | ✖ |

### 8.3 Riesgos OWASP Top 10 relevantes

| OWASP (2021) | Riesgo en este sistema | Control previsto |
|---|---|---|
| A01 Broken Access Control | Un corredor consulta o modifica datos de otro cambiando un ID en la URL | Verificar en el servidor que cada registro pertenece al corredor del token |
| A03 Injection | Inyección SQL a través de los filtros o del contenido del CSV | Sentencias preparadas y validación estricta de tipos |
| A04 Insecure Design | Grabar un CSV sin revisarlo | Flujo en dos pasos: previsualizar y luego confirmar |
| A05 Security Misconfiguration | Credenciales escritas en el código o en docker-compose | Variables de entorno o gestor de secretos |
| A07 Identification and Authentication Failures | Sesiones sin expiración, contraseñas débiles | JWT con expiración, política de contraseñas |
| A09 Security Logging and Monitoring Failures | No detectar accesos indebidos | Registrar los eventos de seguridad además de la bitácora de negocio |

---

## 9. Análisis de riesgos del proyecto

| ID | Riesgo | Prob. | Impacto | Mitigación |
|---|---|:-:|:-:|---|
| R-01 | Error de cálculo o redondeo de factores → DJ incorrecta | Media | Alto | Aritmética decimal exacta; pruebas unitarias con los casos del cliente; ajuste por mayor resto (D1) |
| R-02 | Un corredor sobrescribe datos de la Bolsa o de otro corredor | Media | Alto | Aislamiento multi-tenant; control de propiedad en cada operación |
| R-03 | Pérdida o alteración del historial | Baja | Alto | Bitácora de solo inserción, eliminación lógica y respaldos |
| R-04 | CSV mal formado o malicioso | Alta | Medio | Validación por fila, previsualización y límite de tamaño |
| R-05 | Acceso no autorizado | Media | Alto | Autenticación, RBAC y registro de accesos |
| R-06 | Error humano al digitar desde PDF | Alta | Medio | Validación inmediata y carga masiva en vez de digitación |
| R-07 | Exposición de datos personales | Baja | Alto | Minimización de datos y cifrado |
| R-08 | Requisitos ambiguos o contradictorios entre fuentes (proyecto) | Alta | Medio | Registro de decisiones y validación con el docente |
| R-09 | Plazo acotado (9 semanas) para un alcance amplio (proyecto) | Media | Medio | Priorización MoSCoW; los ítems "Could" se hacen solo si sobra tiempo |

---

## 10. Impacto ético

- **Responsabilidad sobre terceros:** una calificación errónea afecta directamente los impuestos que paga cada inversionista. El sistema debe priorizar la exactitud por sobre la velocidad, y por eso bloquea el grabado de datos inválidos.
- **Transparencia y rendición de cuentas:** la bitácora permite saber quién hizo cada cambio y cuándo, lo que protege tanto al corredor como al contribuyente ante una fiscalización.
- **Privacidad:** se trata solo la información necesaria. Las calificaciones son por instrumento, no por persona, y el acceso se restringe por rol.
- **Supervisión humana:** la carga masiva exige revisar la previsualización antes de grabar. Si en el futuro se incorpora lectura automática de PDF con IA, sus resultados deberán ser revisados por una persona antes de usarse.
- **Equidad entre corredores:** el aislamiento garantiza que ningún corredor acceda a la información de otro ni la altere, lo que protege la confianza en la infraestructura de mercado.
- **Impacto en el trabajo:** la herramienta no busca reemplazar al analista tributario, sino eliminar la digitación repetitiva para que se concentre en revisar y controlar.

---

## 11. Conclusión

El problema no es solo calcular factores: es la ausencia de un sistema que **centralice, valide, aísle y conserve** la información tributaria de cada corredor. El mantenedor propuesto aborda directamente la causa raíz identificada, responde a las expectativas del cliente (integridad, trazabilidad y menos tiempos y errores) y considera desde el diseño las exigencias de seguridad y normativa del sector financiero. Las siguientes etapas (Unidad 2) traducirán este backlog en una arquitectura 4+1, un prototipo en Figma y un modelo de datos.

---

## Referencias

- nuam / Eduardo Leiva Palomera. _Hojas de Usuario — Calificaciones Tributarias_ (HDU_Inacap.xlsx). Recurso AAI, INACAP, 2026.
- nuam / Eduardo Leiva Palomera. _Video: presentación de la problemática_. Recurso AAI, INACAP, 2026.
- Bustos Sáez, H. _Planificación Académica Proyecto Integrado TIHV43_. INACAP Santiago Sur, 2026.
- Bustos Sáez, H. _Guía y Ejemplo Modelo de Desarrollo de Proyecto Informático_. INACAP Santiago Sur, 2026.
- Ley N° 19.628, sobre Protección de la Vida Privada. Biblioteca del Congreso Nacional de Chile.
- Ley N° 21.663, Ley Marco de Ciberseguridad. Biblioteca del Congreso Nacional de Chile.
- Decreto N° 7, Norma Técnica de Ciberseguridad. _[Completar la referencia exacta según el recurso del AAI.]_
- OWASP Foundation. _OWASP Top 10: 2021_. https://owasp.org/Top10/
- Servicio de Impuestos Internos. _Instrucciones de la DJ 1948 y la DJ 1922_. https://www.sii.cl _[completar enlace exacto]_

---

## Anexo A — Trazabilidad de las HU con la fuente del cliente

| HU del informe | Escenarios de la HDU | Mockups |
|---|---|---|
| HU-01 | 1 (Mantenedor), 16 (Revisión en el mantenedor) | Pantalla "Calificaciones Tributarias" |
| HU-02 | 2 (Ingreso), 3 (Montos), Calcular | "Ingresar Calificación", "UI_INGRESO_CALIFICACIONES" |
| HU-03 | 4 (Ingreso por factores) | Pestaña de factores |
| HU-04 | 5 (Modificar) | "Modificar Calificación Tributaria" |
| HU-05 | 8, 9, 9 (Ventana de carga), 10 (Carga del archivo) | "Cargar Archivo Carga X Factor", "Formato Archivo de Carga" |
| HU-06 | Consideraciones (log); video 03:13 | — |
