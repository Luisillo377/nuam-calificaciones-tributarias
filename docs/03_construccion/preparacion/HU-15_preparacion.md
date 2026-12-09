# Preparación técnica · HU-15: Consulta de auditoría y exportación de calificaciones (NUAM-35 / NUAM-67)

- **Historia de usuario:** HU-15 — *«Como auditor, quiero consultar las calificaciones de todas las corredoras y exportarlas a Excel o CSV, para revisarlas fuera del sistema.»*
- **Jira:** NUAM-35 · Subtarea T1: NUAM-67 (*«Vista de solo lectura del auditor y exportación con fórmulas neutralizadas»*)
- **Prioridad / Estimación:** Could · 3 puntos · Requisitos **RF-18**, **RF-19** y **OWASP A03-c**
- **Responsable:** Matías Soto (`MatiasSsSsSsSsSsS`) · **Revisión y aprobación:** Luis Muñoz (`Luisillo377`)
- **Fecha de preparación:** 7 de diciembre de 2026 (programación planificada del viernes 11-dic al lunes 14-dic, tras el cierre de HU-13)
- **Fuentes consultadas:**
  - `docs/02_diseno/Informe_EV2_Diseno_Solucion_nuam.docx` (casos de uso RF-18/RF-19 §2.2.1, Tabla 8 de prototipo §2.3.2, Código 6 `neutralizarFormula` §2.5.4 y Tabla 20 amenaza 10)
  - `docs/02_diseno/diagramas/01_casos_de_uso.puml` (actores y casos de uso RF-17 a RF-19)
  - `docs/02_diseno/pruebas/plan_de_pruebas_y_matriz_owasp.md` (A03-c línea 60, fila HU-15 línea 106)
  - `docs/02_decisiones.md` (D16 línea 185, D17 X-1 línea 194, D22 C-2 a C-9 líneas 352–416, D31 adenda 13 Z-13 líneas 1606–1633, D32 líneas 1635–1699)
  - `docs/02_diseno/prototipo/10_pantalla_calificaciones.png` y `14_responsive.png`
  - Código y migraciones vigentes en `main`: `supabase/migrations/20261113203003_seguridad_rls.sql`, `20261114020624_ajuste_local_corredora.sql`, `20261122150000_consulta_calificaciones.sql`, `20261122230000_grilla_pivote_por_fila.sql`, `20261123120000_vistas_solo_select.sql`, `supabase/config.toml`, `app/src/auth/navegacion.ts`, `app/src/rutas/Guardias.tsx`, `app/src/App.tsx`, `app/src/calificaciones/consulta.ts`, `app/src/calificaciones/origen.ts`, `app/src/paginas/CalificacionesPage.tsx`, `app/src/lib/formato.ts`, `app/src/lib/formatoCsv.ts`, `app/src/lib/descarga.ts`

---

## 1. Alcance

### Qué entra en HU-15 (T1 · NUAM-67)
- **RF-18 (Consulta global de solo lectura del auditor):** verificar y consolidar con pruebas automatizadas que el auditor visualiza en `/calificaciones` las calificaciones oficiales de la Bolsa y las de todas las corredoras, con los filtros de la grilla (D22 C-4) y **sin ningún control ni ruta de modificación**.
- **RF-19 (Exportación de calificaciones):** habilitar la descarga en el navegador de un archivo **CSV compatible con Excel** (UTF-8 con BOM, separador `;`, decimales con coma a 8 decimales) con las calificaciones correspondientes a los filtros actualmente aplicados en la grilla.
- **Seguridad OWASP A03-c (CSV Injection):** implementar y probar `neutralizarFormula` (Código 6 del Informe EV2) sobre toda celda de texto libre exportada para neutralizar los prefijos `=`, `+`, `-`, `@`, tabulación (`\t`) y retorno de carro (`\r`).
- **Verificación integral:** pruebas unitarias, pruebas de página por rol, `break-ui` (375 px y 320 px) y prueba manual abriendo el archivo en Excel.

### Qué queda fuera del alcance
- **Exportar la bitácora:** explícitamente descartado por **D16** y **D17 (X-1)** (*«Ningún RF pide exportar la bitácora; RF-19 exporta calificaciones»*).
- **Escritura por parte del auditor:** el auditor nunca ingresa, modifica, copia, elimina, carga por CSV ni publica/retira calificaciones, ni administra usuarios.
- **Cambios en la base de datos o en la matriz RLS:** las migraciones vigentes ya otorgan al auditor lectura completa y bloquean toda escritura; no se agregan migraciones ni RPC nuevas.
- **Generación de binario `.xlsx` con librerías externas** (p. ej. `xlsx`/`exceljs`): descartado (decisión #1 del Tech Lead); se entrega CSV UTF-8 con BOM nativo (cero dependencias nuevas, coherente con `descarga.ts` y `formatoCsv.ts`).
- **Envío de correos o almacenamiento del archivo exportado en Storage:** la descarga ocurre enteramente en el navegador con `descargarArchivo()` (`app/src/lib/descarga.ts`).

---

## 2. Criterios de aceptación (Dado / Cuando / Entonces)

### CA-1 · Consulta de todas las corredoras y oficiales (RF-18)
- **Dado** un usuario autenticado con rol `auditor` que accede a `/calificaciones`,
- **Cuando** se carga la grilla con los filtros aplicados,
- **Entonces** el sistema muestra tanto las calificaciones oficiales de la Bolsa (identificadas como `Bolsa` en la columna `Corredora`) como las calificaciones propias y los ajustes locales de todas las corredoras, sin ocultar la oficial cuando existe un ajuste.

### CA-2 · Solo lectura estricta en interfaz y rutas (RF-18)
- **Dado** un usuario con rol `auditor` en `/calificaciones`,
- **Cuando** visualiza la pantalla o intenta navegar por URL directa a una ruta de escritura (`/calificaciones/nueva`, `/calificaciones/carga`, `/calificaciones/carga-montos`, `/calificaciones/:id/modificar`, `/calificaciones/:id/copiar`, `/calificaciones/oficial/nueva`, `/calificaciones/:id/corregir` o `/usuarios`),
- **Entonces** en la grilla no se renderizan radios de selección ni botones de *Ingresar*, *Modificar*, *Eliminar*, *Copiar*, *Carga x Factor*, *Carga x Monto*, *Publicar*, *Corregir* ni *Retirar*, y cualquier navegación directa a rutas de escritura redirige a `/calificaciones` (respaldado además por la RLS en PostgreSQL).

### CA-3 · Aplicación de filtros sobre la exportación (RF-19, D22 C-4)
- **Dado** un auditor que aplicó filtros en la grilla (Mercado, Origen y Período comercial) pulsando **Buscar** y obtuvo al menos un registro,
- **Cuando** pulsa **Exportar CSV**,
- **Entonces** el archivo descargado contiene exactamente los registros que coinciden con los **filtros aplicados** (todas las páginas del resultado, no solo los 50 visibles en pantalla), en el mismo orden determinista de la grilla (`ejercicio DESC, mercado, instrumento, fecha_pago_orden, secuencia_evento, id`).

### CA-4 · Columnas y precisión numérica del archivo (RF-19, RNF-02, RNF-07)
- **Dado** un conjunto de calificaciones exportado a CSV,
- **Cuando** se inspecciona su contenido,
- **Entonces** el archivo está codificado en UTF-8 con BOM (`\uFEFF`), usa `;` como separador de columnas y `\r\n` como fin de línea, incluye las mismas columnas y orden de la grilla del auditor (desde `Corredora` hasta `F37`), y presenta `Factor de actualización` y `F8` a `F37` con exactamente **8 decimales** y coma decimal derivados desde texto exacto (`::text`), sin pasar por `Number` ni `parseFloat`.

### CA-5 · Neutralización de fórmulas maliciosas (OWASP A03-c, Código 6 EV2)
- **Dado** una calificación cuya descripción, instrumento o nombre de corredora comienza con `=`, `+`, `-`, `@`, `\t` o `\r` (p. ej. `=CMD|' /C calc'!A0` o `@SUM(1+1)`),
- **Cuando** se genera el CSV de exportación,
- **Entonces** `neutralizarFormula` antepone un apóstrofo (`'`) al valor antes del escapado CSV, de modo que Excel lo muestre como texto literal sin evaluarlo como fórmula.

### CA-6 · Sin resultados (0 filas)
- **Dado** que los filtros aplicados devuelven 0 calificaciones («No hay registros»),
- **Cuando** el auditor visualiza la barra de acciones,
- **Entonces** el botón **Exportar CSV** permanece deshabilitado con una nota accesible que indica que no hay registros para exportar, y no se descarga ningún archivo vacío.

### CA-7 · Protección de la base y tope de exportación (lección Z-13)
- **Dado** un resultado filtrado con más de una página de resultados (o por encima del tope máximo definido),
- **Cuando** el auditor pulsa **Exportar CSV**,
- **Entonces** la app lee los registros en páginas secuenciales acotadas (sin pedir todo en una sola consulta gigante), muestra el estado «Exportando…» evitando doble clic, y si el total excede el tope máximo informa que debe acotar los filtros antes de exportar.

### CA-8 · Error de red o servidor durante la exportación
- **Dado** que ocurre un fallo de red o un error del servidor mientras se descargan las páginas para exportar,
- **Cuando** la petición falla,
- **Entonces** no se descarga un CSV incompleto, el botón vuelve a estar disponible y se muestra un mensaje humano de error sin detalles técnicos internos.

### CA-9 · Sin regresiones en analista y administrador
- **Dado** un usuario con rol `analista` o `administrador` en `/calificaciones`,
- **Cuando** abre la pantalla,
- **Entonces** conserva exactamente sus botones, selección de fila y comportamiento actuales sin alteraciones, y **no** ve el botón **Exportar CSV** (exclusivo del auditor; decisión #2).

---

## 3. Qué ya existe y qué falta (verificado en código y migraciones)

| Área | Estado actual verificado | Evidencia en el repositorio | Qué falta para HU-15 |
|---|---|---|---|
| **RLS en PostgreSQL** | **Listo.** El auditor ya tiene `SELECT` global sobre `calificaciones`, `factores`, `corredores`, `mercados`, `instrumentos`, `columnas_sii`, `cargas_masivas`, `usuarios`, `bitacora` y `realtime.messages` (`calif_aviso_select`), y cero permisos de `INSERT`/`UPDATE`/`DELETE`. | `supabase/migrations/20261113203003_seguridad_rls.sql` (líneas 70–125), `20261113205140` (líneas 32–44), `20261122150000` (líneas 90–98). | **Nada.** No se requieren migraciones ni cambios RLS. |
| **Vistas de consulta** | **Listo.** `v_calificaciones_vigentes` (`security_invoker = true`, solo `SELECT` para `authenticated`) no oculta oficiales cuando `mi_corredor()` es `NULL`, por lo que el auditor ve oficiales y todos los ajustes locales, con pivote `LATERAL` rápido y `fecha_pago_orden`. | `20261114020624` (líneas 94–108), `20261122150000` (líneas 30–42), `20261122230000` (líneas 19–87), `20261123120000`. | **Nada.** Se reutiliza la misma vista `v_calificaciones_vigentes`. |
| **Menú y protección de rutas** | **Listo.** El auditor ve solo `Calificaciones` (`/calificaciones`) y `Bitácora` (`/bitacora`); todas las rutas de escritura tienen `<SoloRoles>` restringido a `['analista']` o `['administrador']`. | `app/src/auth/navegacion.ts` (líneas 13–17), `app/src/App.tsx` (líneas 53–129), `app/src/rutas/Guardias.tsx` (líneas 19–27). | **Nada** en código; cubrir con prueba de verificación. |
| **Grilla del auditor (solo lectura)** | **Listo.** `CalificacionesPage.tsx` ya muestra subtítulo de solo lectura (línea 236), columna `Corredora` con `'Bolsa'` para oficiales (líneas 429, 621, 646–652), `conSeleccion = false` (línea 203), **0 botones de modificación** (los bloques `esAnalista` y `esAdmin` están ocultos en líneas 243 y 295), `LeyendaOrigen` adaptada y suscripción Realtime a todas las corredoras. | `app/src/paginas/CalificacionesPage.tsx` (líneas 200–336, 416–465, 621–685), `app/src/calificaciones/origen.ts` (líneas 37–55), `app/src/calificaciones/consulta.ts` (línea 256). | Agregar únicamente el bloque de acción del auditor con el botón **«Exportar CSV»** (y sus estados/mensajes). |
| **Filtro por corredora** | **No existe hoy.** La grilla tiene Mercado, Origen y Período comercial (D22 C-4). | `app/src/calificaciones/consulta.ts` (líneas 25–29), `CalificacionesPage.tsx` (líneas 505–543). | **Nada** (decisión #3: se mantienen los 3 filtros actuales de HU-05; no se agrega selector de corredora). |
| **Utilidades de descarga y formato** | **Parcialmente listo.** Ya existen `descargarArchivo(blob, nombre)` (`descarga.ts`), `formatearFactor` (`formato.ts`) y el estándar UTF-8 BOM + `;` + `\r\n` (`formatoCsv.ts`). **No existe `neutralizarFormula`** en `app/src/`. | `app/src/lib/descarga.ts`, `app/src/lib/formato.ts` (líneas 14–68), `app/src/lib/formatoCsv.ts` (líneas 27, 313–320). | Implementar `neutralizarFormula` (Código 6 EV2) en `app/src/lib/csv.ts`, el armado del CSV y nombre del archivo en `app/src/calificaciones/exportar.ts`, y la lectura paginada en `consulta.ts` / `fuente.ts` (decisión #8). |
| **Pruebas de HU-15** | **Pendiente.** Hoy existen pruebas unitarias de `consulta.ts` y `formato.ts`, pero ninguna prueba de `neutralizarFormula`, armado del CSV de exportación ni prueba de página verificando que el auditor no ve botones de escritura y sí ve Exportar. | `docs/02_diseno/pruebas/plan_de_pruebas_y_matriz_owasp.md` (líneas 60 y 106). | Escribir pruebas unitarias, de página, `break-ui` (375/320 px) y prueba manual en Excel. |

---

## 4. Diseño del archivo exportado (aprobado por el Tech Lead · ver sección 9)

### 4.1 Formato del archivo
- **Tipo:** CSV (`.csv`, MIME `text/csv;charset=utf-8`), sin librerías `.xlsx` ni dependencias nuevas (decisión #1; coherente con `app/src/lib/descarga.ts` y `app/src/lib/formatoCsv.ts`).
- **Codificación:** **UTF-8 con BOM (`\uFEFF`)** al inicio del archivo para que Microsoft Excel en Windows abra automáticamente tildes y eñes (`Descripción`, `Sí`, `Acciones`, razones sociales) sin corrupción de caracteres.
- **Separador de columnas:** punto y coma **`;`** (el estándar de Excel configurado en español de Chile y la misma constante `SEPARADOR = ';'` de `formatoCsv.ts`).
- **Salto de línea:** **`\r\n`** (RFC 4180 y consistente con `textoEjemploDe` en `formatoCsv.ts` línea 315).
- **Decimales:** **coma decimal**, **8 decimales exactos** y **sin separador de miles (`useGrouping: false`)** tanto en `Factor de actualización` como en `F8`–`F37` (`0,52277431`, `1234,50000000`), formateados desde el texto exacto (`::text`) mediante `formatearFactor` sin pasar nunca por `Number()` ni `parseFloat()` (decisión #5).
- **Escapado RFC 4180:** después de aplicar `neutralizarFormula` a las celdas de texto, si el valor contiene `;`, `"`, `\r` o `\n`, se encierra entre comillas dobles (`"`) duplicando las comillas internas (`""`).

### 4.2 Columnas y orden (41 columnas · decisión #4)
Se sigue el mismo orden exacto de la grilla del auditor en `CalificacionesPage.tsx` (líneas 429–450), con **`Ajuste local` como columna aparte (`Sí`/`No`)**, totalizando exactamente **41 columnas**:

| # | Encabezado CSV | Origen del dato (`FilaCalificacion`) | Formato en CSV | ¿Aplica `neutralizarFormula`? |
|---|---|---|---|---|
| 1 | `Corredora` | `corredorId == null ? 'Bolsa' : corredoras[corredorId]` | Texto | Sí (razón social viene de BD) |
| 2 | `Ejercicio` | `ejercicio` | Entero 4 dígitos (`2025`) | No (entero) |
| 3 | `Mercado` | `mercado` | Código 2 letras (`AC`) | Sí (defensivo) |
| 4 | `Instrumento` | `instrumento` | Nemotécnico (`ADP`) | Sí (defensivo; instrumento no inscrito es ingresado por analista) |
| 5 | `Fecha de pago` | `fechaPago` | `DD-MM-YYYY` (`01-04-2025`) | No (formato fijo) |
| 6 | `Descripción` | `descripcion` | Texto libre | **Sí (principal vector A03-c)** |
| 7 | `Secuencia` | `secuencia` | Entero sin puntos (`133947`) | No (entero) |
| 8 | `ISFUT` | `isfut` | `Sí` / `No` | No (constante) |
| 9 | `Origen` | `ETIQUETA_ORIGEN[origen]` | `Sistema` / `Manual` / `Archivo` | No (constante) |
| 10 | `Ajuste local` | `esAjusteLocal` | `Sí` / `No` (columna aparte; decisión #4) | No (constante) |
| 11 | `Factor de actualización` | `factorActualizacion` | 8 decimales con coma, `useGrouping: false` (`0,00000000`) | No (numérico validado) |
| 12–41 | `F8` … `F37` | `factores[0..29]` | 8 decimales con coma, `useGrouping: false` (`0,52277431`; vacío si `null`) | No (numérico validado) |

### 4.3 Nombre del archivo
Patrón determinista con filtros aplicados y fecha local (`YYYY-MM-DD`):
```text
calificaciones_<MERCADO>_<EJERCICIO>_<ORIGEN>_<YYYY-MM-DD>.csv
```
Ejemplos:
- Filtros `AC`, `2025`, `TODOS` el 11-dic-2026 → `calificaciones_AC_2025_todos_2026-12-11.csv`
- Filtros `AC`, `2025`, `MANUAL` el 11-dic-2026 → `calificaciones_AC_2025_manual_2026-12-11.csv`

### 4.4 Lectura paginada y límites (lección Z-13 y `config.toml`)
- **Qué se exporta:** **lo filtrado** (`aplicados` en `CalificacionesPage.tsx`), nunca una descarga ciega de toda la tabla sin filtros.
- **Por qué se lee por páginas:**
  1. `supabase/config.toml` línea 19 fija `max_rows = 1000` en PostgREST: una petición sin paginación se corta silenciosamente a 1.000 filas.
  2. La adenda 13 de D31 (diagnóstico Z-13) demostró que el plan Free de Supabase tiene memoria limitada y conviene evitar consultas o respuestas masivas simultáneas.
- **Estrategia aprobada (decisión #6):**
  - Leer secuencialmente desde `v_calificaciones_vigentes` (reutilizando la selección `::text`, sin `count: 'exact'` repetido en las páginas siguientes) en bloques de **500 filas** (`LOTE_EXPORTACION = 500`, con `range(0, 499)`, `range(500, 999)`, etc.) hasta recibir un bloque menor a 500 filas.
  - **Orden con columna única de desempate (obligatorio):** la consulta debe terminar siempre ordenando por la columna única **`id`** de la calificación —verificado en `app/src/calificaciones/consulta.ts` (líneas 173–178), donde `pedirPagina` ordena por `ejercicio DESC, mercado, instrumento, fecha_pago_orden, secuencia_evento, id` (D22 C-3)— para garantizar que la paginación por `range()` nunca duplique ni salte filas entre bloques. Esto se valida con una prueba unitaria dedicada.
  - **Tope máximo:** **10.000 filas** definidas en una constante con nombre (p. ej. `TOPE_EXPORTACION = 10_000`, coherente con `FILAS_MAXIMAS` en `formatoCsv.ts`, ~20 peticiones rápidas de 500 filas). Si `total > TOPE_EXPORTACION`, se indica al auditor que acote los filtros (p. ej. por Origen o Período) antes de exportar.
  - Si el usuario cambia filtros o sale de la página mientras exporta, se cancela la operación en curso (`AbortController` / bandera `vigente`) sin disparar descarga tardía.

### 4.5 `neutralizarFormula` (Código 6 EV2 + OWASP A03-c · decisiones #7 y #8)
Ubicación decidida: **`app/src/lib/csv.ts`** (tal como indica el Informe EV2 §2.5.4, Código 6), mientras el armado del CSV y el nombre del archivo viven en **`app/src/calificaciones/exportar.ts`**:
```ts
const PELIGROSOS = ['=', '+', '-', '@', '\t', '\r']
/** Evita que Excel ejecute una celda como fórmula (CSV injection). */
export function neutralizarFormula(valor: string): string {
  if (valor.length > 0 && PELIGROSOS.includes(valor[0])) {
    return `'${valor}` // el apóstrofo obliga a tratarla como texto
  }
  return valor
}
```
> **Criterio confirmado (decisión #7):** se implementa **exactamente** el Código 6 del EV2 —solo los 6 caracteres (`=`, `+`, `-`, `@`, `\t`, `\r`) evaluados sobre `valor[0]`, **sin `trimStart()` ni `'\n'`**— y las pruebas unitarias cubren todos los vectores de la tabla siguiente.

**Ejemplos de transformación (antes de serializar a CSV):**

| Entrada original | Salida de `neutralizarFormula` | Celda en el CSV (`;` separador) | Resultado al abrir en Excel |
|---|---|---|---|
| `DIVIDENDO US$ 1,54` | `DIVIDENDO US$ 1,54` | `DIVIDENDO US$ 1,54` | Texto normal sin alteraciones |
| `DIVIDENDO; INF "A"` | `DIVIDENDO; INF "A"` | `"DIVIDENDO; INF ""A"""` | Texto con `;` y `"` escapados (RFC 4180) |
| `=CMD\|' /C calc'!A0` | `'=CMD\|' /C calc'!A0` | `'=CMD\|' /C calc'!A0` | Texto literal; **no ejecuta comando** |
| `+1+1` | `'+1+1` | `'+1+1` | Texto literal; **no evalúa suma** |
| `-2+3` | `'-2+3` | `'-2+3` | Texto literal; **no evalúa resta** |
| `@SUM(1+1)` | `'@SUM(1+1)` | `'@SUM(1+1)` | Texto literal; **no evalúa función** |
| `\t=1+1` | `'\t=1+1` | `'\t=1+1` | Texto literal con apóstrofo |
| `\r=1+1` | `'\r=1+1` | `"'` + `\r` + `=1+1"` | Encerrado entre comillas y neutralizado |
| `""` (cadena vacía) | `""` | `` (vacío) | Celda vacía sin apóstrofo espurio |

---

## 5. Casos de prueba planificados

### 5.1 Pruebas unitarias (Vitest — sin red)
1. **`neutralizarFormula` en `app/src/lib/csv.ts` (OWASP A03-c · decisión #7):**
   - Cubre todos los vectores de la tabla 4.5: los 6 caracteres peligrosos en `valor[0]` (`=`, `+`, `-`, `@`, `\t`, `\r`, incluyendo `=CMD|' /C calc'!A0`, `=HYPERLINK("http://evil.example","clic")`, `+1+1`, `-2+3`, `@SUM(1+1)`, `\t=1+1`, `\r=1+1`).
   - Deja intactos textos normales (`DIVIDENDO US$ 1,54`), textos con `;` y `"` (`DIVIDENDO; INF "A"`), cadenas vacías `""`, valores con espacio o `\n` al inicio (sin `trimStart()` ni `\n`, según Código 6) y caracteres `=`/`-` en medio del texto (`DIVIDENDO A-B = 10`).
2. **Armado del CSV en `app/src/calificaciones/exportar.ts` (decisiones #1, #4, #5 y #8):**
   - Comienza con BOM UTF-8 (`\uFEFF`) y usa `\r\n` y separador `;`.
   - Encabezado exacto con las **41 columnas** del auditor en el mismo orden que `CalificacionesPage.tsx` (`Corredora`, …, `Origen`, `Ajuste local`, `Factor de actualización`, `F8` … `F37`).
   - Precisión numérica (RNF-02 / RNF-07): `0.52277431` → `0,52277431`, `0` → `0,00000000`, `1` → `1,00000000`, `1234.5` en `Factor de actualización` → `1234,50000000` (`useGrouping: false`, sin separador de miles), `null` → celda vacía; sin pérdida de precisión en números largos de `NUMERIC(18,8)` (ej. `9999999999.12345678`).
   - Escapado RFC 4180 en descripciones con `;`, `"` y saltos de línea, combinado con `neutralizarFormula`.
   - Mapeo de `corredorId: null` → `Bolsa`, `isfut` → `Sí`/`No`, `origen` → `Sistema`/`Manual`/`Archivo`, `esAjusteLocal` → `Sí`/`No`.
3. **Nombre de archivo (`exportar.ts`):** genera el nombre esperado con mercado, ejercicio, origen (`todos`/`sistema`/`manual`/`archivo`) y fecha `YYYY-MM-DD`.
4. **Lectura paginada (con doble de fuente · decisión #6):**
   - Resultado de 1 página (4 filas) → 1 sola llamada.
   - Resultado multipágina (p. ej. 1.250 filas con bloques de 500) → 3 llamadas secuenciales (`0..499`, `500..999`, `1000..1499`), entrega las 1.250 filas en orden.
   - **Orden determinista con desempate único por `id`:** verifica explícitamente que la consulta de exportación aplica `.order('id')` como última cláusula de ordenamiento para impedir duplicados o saltos de filas entre páginas.
   - Total superior a `TOPE_EXPORTACION` (10.001 filas) → rechaza antes de iterar y devuelve mensaje claro.
   - Error de red en la página 2 → detiene la lectura, devuelve `{ ok: false }` y no dispara descarga.

### 5.2 Pruebas de página (Vitest + Testing Library sobre `CalificacionesPage.tsx`)
1. **Rol `auditor`:**
   - Renderiza la columna `Corredora` (`Bolsa` y nombres de corredoras), el subtítulo de solo lectura y el botón **Exportar CSV**.
   - **No renderiza** radios de selección ni ninguno de los 9 botones de escritura (*Ingresar calificación*, *Modificar*, *Eliminar*, *Copiar*, *Carga x Factor*, *Carga x Monto*, *Publicar calificación*, *Corregir*, *Retirar*).
   - Con 0 registros, **Exportar CSV** aparece deshabilitado.
   - Al pulsar **Exportar CSV** con datos, pasa a estado ocupado («Exportando…»), invoca la fuente paginada con los filtros **aplicados** (no el borrador sin buscar) y descarga el archivo.
   - Ante error de exportación, muestra aviso de error y rehabilita el botón.
2. **Sin regresiones en `analista` y `administrador` (decisión #2):**
   - El analista sigue viendo exactamente sus 6 botones y selección de fila, y **no** ve **Exportar CSV**.
   - El administrador sigue viendo exactamente sus 3 botones (*Corregir*, *Retirar*, *Publicar calificación*) y selección de fila, y **no** ve **Exportar CSV**.

### 5.3 Pruebas manuales y `break-ui`
1. **Excel (Windows, español de Chile):** iniciar sesión como Jorge Silva (auditor, cuenta ficticia de `seed.sql`), filtrar `AC / 2025 / Todos`, pulsar **Exportar CSV**, abrir el archivo directamente con doble clic en Excel y comprobar:
   - columnas separadas correctamente (no todo en la columna A);
   - tildes y caracteres especiales legibles (`Descripción`, `Sí`, nombres con tilde);
   - factores con 8 decimales y coma decimal;
   - una fila de prueba con descripción maliciosa ficticia (p. ej. `=1+1` o `@SUM(1+1)`, probada localmente en `break-ui` o en prueba unitaria/manual controlada) se visualiza como texto literal y **no se evalúa como fórmula**.
2. **`break-ui` (375 px y 320 px):** verificar que el botón **Exportar CSV**, el estado «Exportando…» y los avisos no se desbordan, mantienen área táctil ≥ 44 px, son alcanzables por teclado (`Tab`/`Enter`) y anuncian resultado mediante `aria-live`.
3. **Limpieza post-manual:** cerrar sesión de Jorge y confirmar 0 sesiones abiertas.

---

## 6. Bosquejo de la pantalla (en texto)

### Escritorio (rol `auditor`, `/calificaciones`)
```text
+-----------------------+-----------------------------------------------------------------------+
| Calificaciones        | Calificaciones tributarias                         [ Exportar CSV ]   |
| Mantenedor · nuam     | Vista de solo lectura de todas las calificaciones  Exporta los        |
|                       | (oficiales y de cada corredora).                   filtros aplicados. |
| [■] Calificaciones    |                                                                       |
| [ ] Bitácora          | +-------------------------------------------------------------------+ |
|                       | | Mercado [Acciones v]  Origen [Todos v]  Período [2025 v] [Buscar] | |
|                       | |                                                        [Limpiar]  | |
|                       | +-------------------------------------------------------------------+ |
|                       |                                                                       |
|                       | Leyenda de origen: Sistema · Manual · Ajuste · Archivo  [Ocultar]     |
|                       |                                                                       |
|                       | +-------------------------------------------------------------------+ |
|                       | | Corredora   | Ejerc. | Merc. | Instrumento | Fecha pago | ... F37 | |
|                       | |-------------+--------+-------+-------------+------------+---------| |
|                       | | Bolsa       | 2025   | AC    | ADP         | 01-04-2025 | ...     | |
|                       | | Corredora X | 2025   | AC    | ADP         | 01-04-2025 | ...     | |
|                       | | Corredora Y | 2025   | AC    | AGG         | 06-03-2025 | ...     | |
|                       | +-------------------------------------------------------------------+ |
| Jorge Silva           | Filas 1–50 de 124                              [Anterior] [Siguiente] |
| Auditoría · Cumplim.  |                                                                       |
| [→] Cerrar sesión     |                                                                       |
+-----------------------+-----------------------------------------------------------------------+
```

### Celular (375 px, rol `auditor`)
```text
+-----------------------------------+
| [=] Calificaciones            [JS]|
+-----------------------------------+
| Calificaciones tributarias        |
| Vista de solo lectura de todas    |
| las calificaciones...             |
|                                   |
| [        Exportar CSV           ] |
| Exporta los filtros aplicados.    |
|                                   |
| [Filtros] [Acciones][Todos][2025] |
|                                   |
| [ Grilla desplazable horizontal ] |
| Corredora | Ejerc. | Instrumento  |
+-----------------------------------+
```

### Estados y mensajes del botón «Exportar CSV»

| Estado | Apariencia del botón | Mensaje / anuncio (`aria-live="polite"` o `role="alert"`) |
|---|---|---|
| **Listo con datos** (`total > 0` y `≤ 10.000`) | Habilitado (`boton-primario` o `boton-secundario`) | Nota bajo el botón: *«Exporta las N calificaciones de los filtros aplicados (CSV para Excel).»* |
| **Sin resultados** (`total === 0` o cargando grilla) | Deshabilitado (`disabled`) | Nota: *«No hay registros para exportar con los filtros actuales.»* |
| **Supera el tope** (`total > 10.000`) | Deshabilitado (`disabled`) | Nota: *«El resultado supera 10.000 filas; acota los filtros para exportar.»* |
| **Exportando** | Deshabilitado, texto *«Exportando… (500 de 1.250)»* | Anuncio accesible: *«Generando archivo CSV, espera un momento.»* |
| **Éxito** | Vuelve a habilitado | `<Aviso tono="info">`: *«Archivo exportado · N calificaciones.»* |
| **Error** (red o servidor) | Vuelve a habilitado | `<Aviso tono="error">`: *«No se pudo exportar el archivo. Revisa tu conexión e intenta de nuevo.»* |

---

## 7. Estimación por tarea (viernes 11-dic a lunes 14-dic)

La historia vale **3 puntos** (Could) y se programará en una rama nueva **`soto/hu15-exportar`** (desde `main`) en ~10 horas efectivas entre viernes 11 y lunes 14, dejando margen para revisión del PR y cierre antes de la EVA 3 (miércoles 16-dic):

| Día | Subtarea | Horas est. | Entregable verificable |
|---|---|---:|---|
| **Vie 11-dic** | Implementar `neutralizarFormula` (Código 6 EV2) en `app/src/lib/csv.ts` y el módulo puro `app/src/calificaciones/exportar.ts` (41 columnas, BOM UTF-8, escapado RFC 4180, nombre de archivo). | 2,5 h | Código puro + pruebas unitarias de A03-c (tabla 4.5) y decimales en verde. |
| **Sáb 12-dic** | Agregar consulta paginada para exportación en `consulta.ts` / `fuente.ts` (lotes de 500, tope `TOPE_EXPORTACION = 10_000`, orden con desempate único por `id`, cancelación) e integrar botón solo para auditor + estados/avisos en `CalificacionesPage.tsx`. | 3,0 h | Exportación funcional de punta a punta en el navegador + prueba unitaria de orden único. |
| **Dom 13-dic** | Pruebas de página (`CalificacionesPage` para auditor, analista y administrador), verificación de accesibilidad, `lint`, `typecheck`, `npm test` y `build`. | 2,5 h | Suite completa en verde sin regresiones. |
| **Lun 14-dic** | Revisión `break-ui` (375 px y 320 px), prueba manual abriendo el CSV en Excel con evidencias, abrir PR de `soto/hu15-exportar` hacia `main` y atender observaciones de Luis. | 2,0 h | PR revisado y listo para merge antes de EVA 3. |
| **Total** | | **10,0 h** | |

---

## 8. Dudas para Luis *(resueltas en la sección 9)*

1. **Formato del archivo (CSV vs. `.xlsx`):** el enunciado dice *«exportarlas a Excel o CSV»*, y el Informe EV2 (Código 6) junto con el plan de pruebas (A03-c, línea 106) especifican CSV con `neutralizarFormula`. ¿Confirmas entregar **CSV UTF-8 con BOM y `;`** (sin dependencias nuevas para `.xlsx`), abrible directamente en Excel en español de Chile?
2. **Roles con acceso a «Exportar CSV»:** RF-19 y el diagrama de casos de uso (`01_casos_de_uso.puml`) asignan *Exportar calificaciones* únicamente al **auditor**. ¿El botón se muestra **solo al auditor**, o prefieres habilitarlo también para analista y administrador?
3. **Filtro por corredora para el auditor:** hoy `CalificacionesPage.tsx` filtra por Mercado, Origen y Período comercial (D22 C-4), y muestra la columna `Corredora` al auditor, pero no tiene un selector «Corredora» en el formulario de filtros. ¿Mantenemos exactamente los 3 filtros actuales de HU-05 en HU-15, o agregamos un filtro opcional por corredora solo para el auditor?
4. **Columna `Ajuste local` en el CSV:** en la grilla, un ajuste muestra dos etiquetas en la celda `Origen` (`Manual` y `Ajuste`). Para el CSV, ¿prefieres una columna separada `Ajuste local` (`Sí`/`No`, 41 columnas) o combinarlo en `Origen` (p. ej. `Manual (Ajuste)`, 40 columnas exactas como la tabla)?
5. **`Factor de actualización` en el CSV:** en pantalla `celdaFactorActualizacion` muestra separador de miles (`1.234,50000000`). En el CSV, ¿confirmas exportarlo **sin separador de miles** (`1234,50000000`) para que Excel lo reconozca siempre como número sin ambigüedad?
6. **Tamaño de página y tope de exportación:** considerando `max_rows = 1000` en `supabase/config.toml` y los límites de memoria vistos en Z-13, se proponen páginas secuenciales de **500 filas** y un tope máximo de **10.000 filas** por exportación. ¿Te parecen bien esos valores o prefieres un tope menor (p. ej. 5.000)?
7. **Borde en `neutralizarFormula` (A03-c):** el Código 6 del EV2 verifica `PELIGROSOS = ['=', '+', '-', '@', '\t', '\r']` sobre `valor[0]`. ¿Mantenemos exactamente esa firma y esos 6 caracteres, o agregamos también `'\n'` y verificación tras espacios iniciales (`valor.trimStart()[0]`)?
8. **Ubicación de `neutralizarFormula`:** el Código 6 del EV2 sugiere `app/src/lib/csv.ts`, que hoy es el lector de carga (HU-11/HU-13). ¿La ponemos en `app/src/lib/csv.ts` tal como cita el EV2 o en un módulo dedicado `app/src/calificaciones/exportar.ts` (o `app/src/lib/exportarCsv.ts`)?

---

## 9. Decisiones de Luis (Tech Lead · 9-dic-2026)

Las 8 dudas de la sección anterior quedan cerradas con las siguientes definiciones vinculantes para la implementación de la HU-15 (en rama nueva `soto/hu15-exportar`, desde el viernes 11-dic):

1. **Formato:** CSV UTF-8 con BOM (`\uFEFF`), separador `;` y salto de línea `\r\n`. Sin librerías `.xlsx`.
2. **Roles:** el botón **«Exportar CSV»** aparece **solo para el auditor** (no para analista ni administrador).
3. **Filtros:** se mantienen exactamente los 3 filtros actuales de HU-05 (Mercado, Origen y Período comercial). No se agrega selector de corredora.
4. **Ajuste local:** columna aparte **`Ajuste local`** (`Sí`/`No`). El CSV queda con exactamente **41 columnas**.
5. **Números:** sin separador de miles (`useGrouping: false`) en `Factor de actualización` ni en `F8`–`F37`, con coma decimal y 8 decimales exactos desde `::text`.
6. **Paginación y orden único:** bloques de **500 filas** y tope de **10.000 filas** definido en una constante con nombre (`TOPE_EXPORTACION`). **Condición obligatoria:** verificar que el orden de la consulta termine en una columna única (`id` de la calificación) como desempate —ya presente en `consulta.ts` líneas 173–178 y obligatoria en la consulta de exportación— para que la paginación no duplique ni salte filas, respaldado por un caso de prueba específico.
7. **`neutralizarFormula`:** exactamente el **Código 6 del EV2** (los 6 caracteres `=`, `+`, `-`, `@`, `\t`, `\r` sobre `valor[0]`), **sin `trimStart()` ni `'\n'`**. Pruebas unitarias con todos los vectores de la tabla 4.5.
8. **Ubicación:** `neutralizarFormula` va en **`app/src/lib/csv.ts`** (como cita el EV2); el armado del CSV y el nombre del archivo van en **`app/src/calificaciones/exportar.ts`**.

**Reglas de ejecución (viernes 11-dic en adelante):**
- Rama nueva `soto/hu15-exportar` desde `main`, siguiendo el plan de la sección 7.
- Sin cambios en la base de datos, sin acceso a la nube del equipo y sin claves en el repositorio.
- Antes de abrir el PR de implementación: `npm run lint`, `npm run typecheck`, `npm test`, `npm run build` en verde y revisión `break-ui` a 375 px y 320 px.
