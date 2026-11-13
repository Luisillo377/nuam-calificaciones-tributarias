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

## Historial

Antes del informe, este registro decía: D1 validaba Σ F8–F19 con ajuste por mayor resto, D3 pedía eliminación lógica con versionado, y D4 aceptaba los alias `ACN` y `ACCIONES`. Esas versiones quedaron reemplazadas por el informe y no deben usarse.

## Pendientes
_(ninguno fuera de las preguntas del Anexo A del informe)_
