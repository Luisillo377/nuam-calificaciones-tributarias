> ⚠️ **Parcialmente obsoleto (13-nov-2026).** El resumen del video sigue sirviendo como fuente del cliente, pero las conclusiones de las secciones 5 y 6 quedaron reemplazadas por el `Informe_Diagnostico_nuam_ready_v2.pdf`. Vigente: **Σ F8–F16 ≤ 1**, con redondeo simple a 8 decimales y sin mayor resto; eliminación de una calificación con su foto en la bitácora de solo inserción (no versionado inmutable); el tiempo de retención sigue como pregunta abierta para el cliente. Ver `docs/02_decisiones.md`.

# Análisis — Video problemática nuam (Eduardo Leiva)

Fuente: [transcripción](../00_fuentes/video_eduardo_leiva_transcripcion.md). Los tiempos (mm:ss) remiten a esa transcripción.
Unidad: U1 — Diagnóstico del problema informático (semanas 1 y 2).

## 1. Resumen por bloque

### 1.1 Problema (00:08 – 00:53)
- La información de las calificaciones tributarias se maneja **manualmente**.
- Eso dificulta generar datos a partir de **fuentes distintas**: declaraciones juradas y otros archivos de factores.
- Objetivo: un mantenedor de calificaciones tributarias **robusto y fácil de usar** para cargar, modificar y gestionar calificaciones a partir de **montos convertidos en factores**.

### 1.2 Funciones, encargo y expectativas (01:01 – 01:47)
- Funciones: despliegue y búsqueda eficiente; crear, modificar y eliminar; carga manual y **masiva mediante archivos específicos**.
- Calidad: **garantizar la confiabilidad y la actualización constante** de la información.
- Encargo explícito a los estudiantes:
  1. analizar el detalle de los requerimientos;
  2. **identificar los riesgos asociados**;
  3. proponer un diseño técnico que **integre diferentes fuentes de forma segura y eficiente**.
- Expectativas de la empresa: optimizar la gestión tributaria, facilitar el trabajo de los corredores, **asegurar la integridad y la trazabilidad** de los datos y **reducir tiempos y errores**.

### 1.3 Origen de los datos (01:47 – 03:02)
- Las fuentes externas son **públicas**.
- Los **emisores** pagan dividendos a sus accionistas y **una vez al año** envían esa información a los **corredores** para calcular las calificaciones.
- Hay dos canales:
  - el emisor declara los dividendos al **SII** en su declaración de renta;
  - el corredor recibe **certificados** directamente del emisor.
- Por eso la carga debe aceptar **monto, factor o declaración jurada**.
- **Causa de la operación manual:** los certificados llegan en **PDF sin formato estándar** y con un orden distinto al de la DJ, aunque traen todos los campos. Hoy no se puede automatizar.

### 1.4 Almacenamiento (03:13 – fin)
- La información es **anual**, pero el SII puede pedir DJ **de muchos años atrás**.
- Caso típico: el SII afirma que un cliente debe pagar más impuesto y el cliente sostiene que su declaración de ese año decía otra cosa. El corredor tiene que poder **recuperar desde el sistema lo que se declaró ese año**.

## 2. Qué agrega respecto de la HDU

| ID | Hallazgo | Impacto | Estado en la HDU |
|---|---|---|---|
| V-01 | Retención histórica de varios años y consulta por ejercicio | Requisito no funcional: ningún ejercicio anterior puede perderse ni sobrescribirse | No explícito |
| V-02 | Reconstruir lo declarado en un momento dado | La auditoría necesita **versionado** (valores anteriores y nuevos, usuario, fecha y fuente), no solo un registro de eventos | El log se menciona, pero su especificación no existe |
| V-03 | Análisis de riesgos | Debe ser una sección propia del informe U1 | No existe |
| V-04 | Ingesta desde PDF heterogéneos | Fuera del alcance del MVP (se cubre con ingreso manual y CSV). Sirve como **tendencia o técnica emergente** (OCR o extracción con IA) | No existe |
| V-05 | Tres vías de ingreso: monto, factor y DJ | Confirma la HU de carga por monto (DJ1948) y por factor | Coincide |
| V-06 | Integridad y trazabilidad como expectativa central | Justifica que la auditoría sea "Must Have" | Coincide |

## 3. Actores (diagrama de contexto)

```
Emisor ──(dividendos)──► Accionista / inversionista
  │  └─(certificado PDF anual)──► Corredor ──(ingreso manual / CSV)──► Mantenedor nuam
  └─(declaración de renta / DJ)──► SII ──(fiscalización, años atrás)──► Corredor
Bolsa / nuam ──(calificaciones oficiales)──► Mantenedor nuam  (el corredor ajusta en ámbito local)
```

| Actor | Rol en el problema |
|---|---|
| Emisor | Origen de los dividendos y de los certificados |
| Corredor (analista tributario) | Usuario principal: ingresa, carga y corrige calificaciones en su ámbito local |
| Bolsa / nuam (administrador) | Publica las calificaciones oficiales sin sobrescribir las de los corredores |
| SII | Recibe las DJ y fiscaliza; puede pedir información de años anteriores |
| Auditor | Consulta calificaciones y bitácora |
| Accionista / inversionista | Beneficiario final; titular de datos personales (Ley 19.628) |

## 4. Planteamiento del problema (para el informe)

> Los corredores de nuam reciben anualmente información de dividendos desde fuentes heterogéneas (certificados PDF de emisores sin formato estándar y declaraciones juradas del SII), que hoy se transforman manualmente en calificaciones tributarias (factores 8 a 37). Esto genera errores, demoras y falta de trazabilidad, y dificulta responder ante fiscalizaciones del SII que pueden abarcar varios años. Se requiere un mantenedor que permita ingresar y cargar calificaciones por monto o por factor, valide las reglas tributarias, aísle los ajustes de cada corredor y conserve un historial auditable.

## 5. Riesgos preliminares

| ID | Riesgo | Consecuencia | Mitigación propuesta |
|---|---|---|---|
| R-01 | Error de cálculo o redondeo de factores | DJ incorrecta ante el SII | Motor de cálculo con decimal exacto (NUMERIC(18,8), HALF_UP) y pruebas unitarias con el caso del Excel |
| R-02 | Un corredor sobrescribe datos de la Bolsa o de otro corredor | Pérdida de integridad; conflicto entre corredores | Aislamiento multi-tenant por corredor; control de acceso por ID de corredor (OWASP A01) |
| R-03 | Pérdida o alteración del historial | Corredor sin respaldo ante una fiscalización | Versionado inmutable, retención multi-año, respaldos |
| R-04 | CSV mal formado o malicioso | Datos corruptos, inyección | Validación en dos pasos (previsualizar y confirmar), sentencias preparadas (OWASP A03) |
| R-05 | Acceso no autorizado | Incumplimiento de la Ley 21.663 y el Decreto 7 | Autenticación, RBAC por perfil, registro de accesos |
| R-06 | Error humano al digitar desde PDF | Calificaciones erróneas | Validación de Σ factores ≤ 1, previsualización, carga masiva en vez de digitación |
| R-07 | Exposición de datos personales de inversionistas | Incumplimiento de la Ley 19.628 | Minimización (la calificación es por instrumento), cifrado en tránsito y en reposo |

## 6. Preguntas resueltas

Las tres preguntas que surgieron del video quedaron resueltas en [02_decisiones.md](../02_decisiones.md):

1. Historial: se conservan todos los ejercicios, con versionado de cada cambio → **D3**.
2. Carga "desde la DJ": es un CSV de montos en formato DJ1948; el PDF queda fuera del alcance → **D2**.
3. Suma ≤ 1: se valida Σ F8–F19 ≤ 1, que también cumple F8–F16, con ajuste de redondeo → **D1**.
