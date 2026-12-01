# Encargo · HU-11 Carga masiva de factores por CSV

| Campo | Valor |
|---|---|
| De | Tech Lead |
| Para | Agente programador |
| Fecha | 30-nov-2026 |
| Historia | HU-11 · *Como analista tributario, quiero subir un archivo con muchas calificaciones y revisarlas antes de grabar, para no tener que ingresarlas una por una.* |
| Jira | **NUAM-31**, ya en *En progreso*. Subtareas: **NUAM-59** (T1 lectura del CSV y vista previa), **NUAM-60** (T2 validación por fila y columna) y **NUAM-61** (T3 función SQL que graba en una transacción). Pon `NUAM-31` en cada commit. |
| Épica / Sprint | E2 · Sprint 3 · 8 pts · **Must** |
| Requisitos | **RF-11** · **D5** (formato y llave) · **D7** (vista previa < 3 s) · **RNF-03** · escenarios 1 a 3 de la HU-11 · informe EV2: Figura 5, ruta en Storage, matriz OWASP (CSV), P5 y S1 |
| Decisiones | **D27** (diseño de esta HU y orden HU-11 → HU-10). También D22 (Realtime C-7 y **Z-7**: aviso por sentencia y grabado < 60 s), D23 M-3, D24 F-4 (`validar_factores`) y D25 E-4 (`obtener_ajuste`). |
| Entrega | Objetivo: **6-dic**. Es la HU más grande del sprint: avísame si el plazo no alcanza. |

## 0. Reglas que no se negocian

- **Una HU a la vez.** No toques la HU-10 (Copiar), la HU-12 (Ver formato), la HU-13 (montos) ni la HU-14 (oficiales).
- **Supabase solo en la nube.** Ensaya cada migración **en una transacción revertida**. **Antes del `db push`, el Tech Lead revisa la migración**, y después el usuario da su OK. El `git push` también necesita el OK del usuario.
- **La matriz RLS no cambia.** Nada de `SECURITY DEFINER` nuevo y nada de `service_role`. Las políticas de Storage y de `cargas_masivas` se usan como están.
- **RNF-02:** ningún factor pasa por `Number`. Reutiliza `factorChilenoATexto` y `sumarFactores`, pero **sin redondear**: en el CSV, 9 decimales son un error (D27 A-2).
- **Dependencia nueva:** PapaParse, con **versión exacta** (sin `^`), `npm audit` limpio y lectura **como texto**: sin `dynamicTyping` y sin evaluar fórmulas.
- **Datos de prueba:** los CSV de prueba van en `app/src/dev/csv/` o `docs/03_construccion/auditorias/evidencias/csv/`, con datos ficticios. **Nunca** datos reales de clientes.
- **Credenciales:** solo en `app/.env.test.local` del usuario. En las pruebas manuales inicia sesión el usuario; tú solo navegas y capturas.
- **gitleaks** antes de hacer commit de evidencias y CSV. **Cero deuda técnica.**
- **No toques** mis archivos (`docs/02_decisiones.md`, `docs/03_construccion/tablero/` y `docs/03_construccion/encargos/`) ni los PDF de `docs/02_diseno/`. Agrega solo tus archivos, uno por uno, nunca con `git add -A`.
- **UI:**
  - Antes de escribir UI, carga `emil-design-eng`, `apple-design` y `mobile-native`.
  - Al terminar, corre `break-ui` sobre la vista previa (filas con errores, descripciones largas y 10.000 filas).
  - Prototipo: pantallas 18 a 22 y `docs/02_diseno/prototipo/12_carga_error_fila15.png`. Cada diferencia es una desviación anotada.
- Termina con la auditoría en `docs/03_construccion/auditorias/HU-11_carga_factores_csv.md`.

## 1. Lo que ya existe (verifícalo, no lo rehagas)

| Pieza | Dónde |
|---|---|
| Bucket privado `cargas-csv` (10 MB, `text/csv`) y las políticas `csv_insert` y `csv_select` por carpeta `{mi_corredor}` | migraciones de seguridad (D8) |
| `cargas_masivas` con su RLS (INSERT y SELECT) y `ck_origen_archivo` | modelo |
| `uq_calificacion_llave` (llave de negocio) | modelo |
| `validar_factores`, `privado.validar_campos_editables` y `privado.obtener_ajuste` | HU-07 y HU-08 |
| Triggers de bitácora (INSERT, UPDATE por campo y por factor) | HU-03 |
| `tr_calificaciones_aviso` por fila, que **se reemplaza** | HU-05 |
| `factorChilenoATexto`, `sumarFactores` y `lib/formato.ts` | HU-07 |
| Prueba de rendimiento del diseño (PapaParse, `;`) y R2 | `docs/02_diseno/pruebas/prueba_rendimiento_csv.html` y `sql/08_pruebas_rendimiento.sql` |

## 2. Tareas

### T3 · Base (NUAM-61, y la parte de la base de NUAM-60) · migración `<timestamp>_carga_factores_csv.sql`
1. **`validar_carga_factores(p_filas jsonb) RETURNS jsonb`** (D27 A-4):
   - recibe un arreglo de `{fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion, factores: {"8": "0.5", …}}` con los valores como texto;
   - devuelve `[{fila, columna, codigo}]` sin escribir nada;
   - reutiliza las reglas de D23 M-3 y `validar_factores`;
   - agrega `INSTRUMENTO_NO_EXISTE` y las llaves repetidas dentro del archivo.

   **Decidido en D27 Z-4:**
   - extrae a `privado` un validador por campo, que **devuelve** `CODIGO:campo: mensaje` o `NULL`;
   - `preparar_calificacion` los llama en el mismo orden y lanza el primero con el mismo SQLSTATE y el mismo texto;
   - aquí se evalúan por conjuntos (`jsonb_to_recordset` + LATERAL), **sin bloques `EXCEPTION`**;
   - de los factores, la base informa uno por fila.
2. **`grabar_carga_factores(p_nombre_archivo text, p_ruta text, p_filas jsonb) RETURNS jsonb`** (D27 A-5), con `SET statement_timeout = '60s'`:
   - la ruta debe existir y ser de su corredora;
   - revalida todo y responde `CARGA_CON_ERRORES` si hay errores;
   - registra la carga en `cargas_masivas`;
   - inserta, actualiza o crea el ajuste según la llave;
   - todo en una transacción.

   Hazlo **por conjuntos** (`INSERT … SELECT` y `UPDATE … FROM`), no fila a fila en un bucle, porque 10.000 filas son 300.000 factores.

   **El límite de 60 s se mantiene (D27 Z-1):** PostgREST aplica el `SET` de la función antes de llamarla, así que tu ensayo en SQL directo no lo reproduce. No cambies los límites del rol.

   **Los ajustes (D27 Z-3):** crea `privado.crear_ajustes(ids de oficiales)`, por conjuntos y como única definición de la copia. `obtener_ajuste` pasa a llamarla con un solo id, sin perder su bloqueo ni CALIFICACION_DUPLICADA.
3. **Aviso de Realtime por sentencia** (D27 A-6 y Z-2):
   - triggers `FOR EACH STATEMENT` con tablas de transición, **uno por evento**, en `calificaciones` (INSERT, UPDATE y DELETE) y en `factores` (INSERT, UPDATE y DELETE);
   - todos usan la misma `tg_calificaciones_aviso`, que distingue `TG_TABLE_NAME` y `TG_OP`, ignora `pg_trigger_depth() > 1` y envía `{op, tabla, n}` una vez por tema;
   - no agregues otra función `SECURITY DEFINER`;
   - los temas y la privacidad de C-7 no cambian;
   - G4 se reescribe para contar avisos por sentencia, sin debilitar lo que prueba.
4. **Adenda 2 de D27 (1-dic), cambios antes del `db push`:**
   - **Z-5:** quita la marca `nuam.avisos_enviados` de `tg_calificaciones_aviso`, y su limpieza en G4 y Q4.
   - **Z-6:**
     - agrega `SET statement_timeout = '60s'` a `validar_carga_factores`;
     - reescribe por dentro `privado.error_factores` para que haga una sola consulta por fila, con los mismos códigos, textos y orden;
     - metas en la base: validación de 10.000 filas en **5 s o menos** y Q5 en **35 s o menos**.
   - **Z-8:** agrega a Q1 un caso de instrumento no inscrito cargado dos veces sin duplicarse.
   - **Medición por la API, después del `db push`:** `app/src/api/rendimiento_hu11.apitest.ts`, que solo corre con `NUAM_RENDIMIENTO_HU11=1`.
     - Mide grabar 10.000 filas nuevas y una recarga; el umbral es **45 s o menos**.
     - Limpia con `eliminar_calificacion` como María.
     - En la auditoría anota lo que queda: 2 cargas, 2 objetos en Storage y la bitácora.
5. **Permisos:** `REVOKE` a `PUBLIC` y `anon` y `GRANT EXECUTE` a `authenticated` en las funciones nuevas.

### T1 y T2 · Pantalla (NUAM-59 y NUAM-60) · D27 A-2, A-3, A-4 y A-7
- **`app/src/lib/csv.ts`:**
  - lee el archivo con PapaParse (`;` y UTF-8 con o sin BOM, todo como texto);
  - valida el encabezado;
  - valida cada celda con los códigos de D27;
  - comprueba la suma F8–F16, el caso de todo en cero y las llaves repetidas dentro del archivo;
  - informa la fila con la numeración de Excel (el encabezado es la fila 1).
- **Módulo de datos `app/src/calificaciones/carga.ts`:** `validarEnBase`, `subirArchivo` (ruta única con uuid) y `grabarCarga`, con la traducción de cada código a un mensaje humano.
- **Pantalla «Carga x Factor»** (botón en la grilla, solo para el analista):
  - elegir el archivo;
  - la vista previa con **todas** las filas (virtualizada si hace falta), los errores marcados en su celda, el resumen y «Ir al primer error»;
  - Grabar, que se habilita solo con cero errores de las dos capas;
  - el resultado «N nuevas · M actualizadas».
  - Uso completo con teclado; en el celular, desplazamiento horizontal **solo dentro de la tabla**.

## 3. Pruebas obligatorias

| ID | Tipo | Qué prueba | Archivo |
|---|---|---|---|
| HU11-Q1 | BD | **Escenario 1 + P5.** Como María, con una carga de 3 filas (una nueva, una que actualiza PRUEBAHU06 por su llave y otra sobre la llave de una oficial), dentro de una transacción revertida y con un objeto de Storage creado en la misma transacción: <br>• se crean y actualizan las filas correctas, con `ARCHIVO` y `carga_id`; <br>• la oficial no cambia y se crea su ajuste; <br>• la bitácora y `modificado_en` quedan bien; <br>• **grabar dos veces no duplica nada**; <br>• **paridad (Z-3):** el ajuste creado por la carga y uno creado por `modificar_por_montos` tienen iguales todas las columnas copiadas de la oficial. | `supabase/pruebas/pruebas_nube.sql` |
| HU11-Q2 | BD | **Escenario 2.** `validar_carga_factores` con la fecha 31-02-2025 en la fila 15 devuelve `{fila: 15, columna: "FEC_PAGO", …}`. También cubre: NEMO inexistente, factor con 9 decimales, suma 1,05, todo en cero, llave repetida en el archivo, SEC_EVE 0 y una descripción de 201 caracteres. `grabar_carga_factores` con cualquiera de ellos responde `CARGA_CON_ERRORES` y no escribe **nada**. | ídem |
| HU11-Q3 | BD | Seguridad: <br>• Jorge y Paula reciben `42501`; <br>• una ruta de otra corredora o inexistente da `ARCHIVO_NO_ENCONTRADO`; <br>• Andrés no ve nada de la carga de María (ni calificaciones ni `cargas_masivas`). | ídem |
| HU11-Q4 | BD | Realtime por sentencia (Z-2): el número de avisos por tema es **constante**, el mismo para una carga de 3 filas y una de 100, y no crece con N. Va sin marca de deduplicación (D27 adenda 2, Z-5). La otra corredora no recibe nada. Las pruebas de Realtime de las HU-05 (G4 reescrita) y HU-08 siguen en verde. | ídem |
| HU11-Q5 | BD (rendimiento) | **10.000 filas** con `grabar_carga_factores`, como María y dentro de una transacción revertida. Mide el **total, sentencia más COMMIT** (los triggers diferidos), y anota el tiempo y el plan. <br>• **Menos de 8 s:** basta con Q6. <br>• **8 s o más (hasta 60 s):** repórtalo, y se hará una medición única por la API (D27 Z-1). | ídem, o un archivo de rendimiento aparte |
| Q6 | API real | Con el token de María: <br>• sube un CSV pequeño a Storage, lo valida y lo graba; <br>• Andrés no lo ve; <br>• después se borran las calificaciones creadas. <br>Una ruta de otra carpeta y un archivo `.txt` se rechazan (S1). Si no hay credenciales, la prueba se omite. <br>Anota lo que queda por diseño en cada ejecución: **1 objeto en Storage y 1 registro en `cargas_masivas`**, que son inmutables (D27 A-7), además de la bitácora. | `app/src/api/carga.apitest.ts` |
| Q7 | Unitaria | `csv.ts`: el encabezado (faltante, repetido, desconocido y con BOM); cada código de celda; la numeración de Excel; las fórmulas `=`, `+`, `-` y `@` leídas como texto; la suma con `BigInt`; y **10.000 filas en menos de 3 s** (D7). | `app/src/lib/csv.test.ts` |
| Q8 | Unitaria | `carga.ts`: la traducción de los códigos, la ruta única y el estado de Grabar (deshabilitado con errores de cualquiera de las dos capas). | `app/src/calificaciones/carga.test.ts` |
| M1 | Manual (usuario) | **Escenario 1.** María pulsa «Carga x Factor» y elige `PRUEBAHU11_valido.csv`, con 3 filas que incluyen la llave de PRUEBAHU06. Ve la vista previa con todas las filas y Grabar habilitado. **Captura.** | evidencia |
| M2 | Manual (usuario) | **Escenario 2.** `PRUEBAHU11_fila15.csv` tiene 31-02-2025 en la **línea 15**. La fila 15 queda marcada en FEC_PAGO y Grabar está deshabilitado. **Captura.** | evidencia |
| M3 | Manual (usuario) | **Escenario 3.** María graba el archivo de M1 y ve «N nuevas · M actualizadas». En la grilla, PRUEBAHU06 sale con origen «Archivo» y su nueva fecha de modificación. Andrés no ve las filas de María. **Captura.** | evidencia |

Además, deben pasar todos estos controles, sin hallazgos nuevos:
- `npm run db:test`, incluidas las 164 previas;
- `npm run test:api`, incluidas las previas;
- `npm test`, incluidas las 269 previas;
- lint, typecheck y build;
- `npm audit`;
- los advisors (22);
- gitleaks.

## 4. Definition of Done

- [ ] Escenarios 1 a 3, P5 y S1 con evidencia en la base, la API y la pantalla.
- [ ] HU11-Q1 a Q5, Q6 a Q8 y M1 a M3 en verde, sin regresiones.
- [ ] La vista previa de 10.000 filas toma menos de 3 s, y el grabado de 10.000 filas menos de 60 s.
- [ ] Un aviso de Realtime por sentencia y tema; el aislamiento entre corredoras no cambia.
- [ ] Documentación al día: auditoría HU-11, tipos regenerados y README si cambia algún comando.
- [ ] Revisión de pares de la E2: **abierta según D15**.

## 5. Qué me entregas

1. **Antes del `db push`:** la migración, el ensayo revertido (Q1 a Q5) y el tiempo de Q5.
2. Un resumen de la auditoría y los comandos exactos que el usuario debe aprobar.
3. Cualquier contradicción, por ejemplo si el límite de 60 s no alcanza para 10.000 filas o si la grilla depende del aviso por fila. **No la resuelvas en silencio: la decido yo.**
