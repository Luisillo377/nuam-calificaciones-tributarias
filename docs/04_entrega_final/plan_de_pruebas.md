# Plan de pruebas · Mantenedor de Calificaciones Tributarias nuam

| Campo | Detalle |
|---|---|
| **Actividad / Jira** | **T21 · NUAM-17** (Entrega final EVA 3 / EVA 4 · INACAP TIHV43) |
| **Sistema** | Mantenedor de Calificaciones Tributarias **nuam** |
| **Fecha de corte** | 12 de diciembre de 2026 (34 migraciones aplicadas en producción) |
| **Fuentes principales** | `docs/02_diseno/pruebas/plan_de_pruebas_y_matriz_owasp.md`, `docs/02_decisiones.md`, `docs/03_construccion/auditorias/HU-01` a `HU-15`, `docs/03_construccion/respaldo_restauracion.md`, `docs/04_entrega_final/informe/seccion_4_4_pruebas.md` y `docs/04_entrega_final/memoria_tecnica.md` |

---

## 1. Alcance y objetivo

### Objetivo
Verificar de manera sistemática y trazable que el **Mantenedor de Calificaciones Tributarias nuam** cumple con todos los requisitos funcionales (**RF-01 a RF-19**, distribuidos en las historias de usuario **HU-01 a HU-15**), los requisitos no funcionales críticos (**RNF-01 a RNF-10**: seguridad, precisión numérica de 8 decimales, rendimiento, aislamiento entre corredoras, bitácora inalterable y respaldo) y los controles de seguridad **OWASP Top 10** definidos en el diseño (`docs/02_diseno/pruebas/plan_de_pruebas_y_matriz_owasp.md`).

### Alcance
- **Incluido:** las 15 historias de usuario implementadas (**HU-01 a HU-15**), la seguridad a nivel de base de datos (RLS, triggers y funciones), la API real de Supabase (PostgREST, Auth, Storage, Realtime y Edge Function), la interfaz web en React/TypeScript, las pruebas de rendimiento de cargas y bitácora, la verificación de respaldo y restauración (**T20**), y las evidencias manuales en producción.
- **Fuera de alcance:** la **HU-16** (*envío directo de la declaración jurada al SII y lectura de archivos PDF de la DJ 1948*), priorizada como **Won't** desde el diseño (**D2** en `docs/02_decisiones.md`). Tampoco se exporta la bitácora (**D16** y **D17 X-1**) ni se generan archivos `.xlsx` binarios con librerías externas (`docs/03_construccion/auditorias/HU-15_exportar_auditor.md` §7).

---

## 2. Niveles de prueba

La estrategia combina **cuatro niveles principales de verificación** —complementados por controles automáticos en integración continua (CI) y revisión de *Advisors* de Supabase—, porque la arquitectura del sistema no utiliza un servidor intermedio propio y delega la seguridad y los cálculos críticos directamente en PostgreSQL (`docs/04_entrega_final/memoria_tecnica.md` §1 y `docs/04_entrega_final/informe/seccion_4_4_pruebas.md`):

| Nivel | Ubicación y comando | Qué revisa | Cuándo se ejecuta |
|---|---|---|---|
| **1. Base de datos** | `supabase/pruebas/pruebas_nube.sql` · `npm run db:test` | Reglas de negocio, cálculos exactos (`NUMERIC(18,8)` y mayor resto), suma F8–F16 ≤ 1, políticas RLS por rol y corredora, consentimiento, sesión única e inactividad, ajuste local de oficiales, inalterabilidad de la bitácora, validación de RUT, cargas masivas todo-o-nada, inyección SQL, compatibilidad con `safeupdate` y configuración segura de funciones `SECURITY DEFINER`. Corre dentro de una transacción que siempre se revierte al finalizar (no deja datos residuales). | Antes de cada `db push` (ensayo revertido), tras aplicar cada migración y al cerrar cada HU. No corre en CI por resguardo de credenciales (D20 G-3). |
| **2. API real** | `app/src/api/*.apitest.ts` · `npm run test:api` (`app/vitest.api.config.ts`) | El mismo recorrido que hace el navegador —o un atacante con un token válido— contra PostgREST, Realtime, Storage y la Edge Function `admin-crear-usuario`, iniciando sesión real con el JWT de cada perfil ficticio (incluido segundo factor TOTP de la administradora). Corre un archivo a la vez por la regla de sesión única (D12). | Al cerrar cada HU y antes de cada entrega. No corre en CI porque exige credenciales locales ignoradas por git. |
| **3. Aplicación (unitarias y de pantalla)** | `app/src/**/*.test.ts(x)` · `npm test` (Vitest) | Lógica del frontend sin conexión a red: lectura y validación de CSV (factores y montos), neutralización de fórmulas (OWASP A03-c), armado de CSV de exportación, formato chileno a 8 decimales sin punto flotante, mensajes de error, sesión única, bloqueo por intentos, permisos visuales y rutas por rol, y renderizado de componentes. | En cada cambio local y automáticamente en GitHub Actions (job `app` en cada push y Pull Request). |
| **4. Manual en producción** | Capturas en `docs/03_construccion/auditorias/evidencias/` (131 archivos) y selección en `docs/04_entrega_final/capturas/` | Flujos completos de extremo a extremo que requieren navegador real y verificación visual/humana: inicio de sesión con TOTP, filtros y hoja móvil, ingreso/edición/eliminación/copia, cargas CSV válidas y con error, publicación/corrección/retiro de oficiales, consulta de bitácora, descarga y apertura del CSV en Excel, y pruebas responsivas `break-ui` (1280, 375 y 320 px). | Al cerrar cada HU y durante el recorrido previo a la entrega (`docs/04_entrega_final/recorrido_eva3.md`). |

**Controles complementarios continuos** (`docs/02_diseno/pruebas/plan_de_pruebas_y_matriz_owasp.md` §1.1 y `.github/workflows/ci.yml`):
- **Controles estáticos en CI:** `oxlint` (incluida la regla `react/no-danger`), comprobación de tipos TypeScript (`tsc -b`), compilación de producción (`vite build`), auditoría de dependencias (`npm audit --omit=dev --audit-level=high`), escaneo de secretos en el historial con **Gitleaks** (job `secretos`) y revisión semanal con **Dependabot**.
- **Advisors de Supabase:** revisión de seguridad y rendimiento tras cada cambio en la base de datos.

---

## 3. Entorno y datos de prueba

### Entorno
- **Backend y base de datos:** proyecto único en **Supabase en la nube** (plan gratuito, instancia Nano, PostgreSQL 17, límite de 512 MB de almacenamiento y `max_rows = 1000` en PostgREST; `docs/04_entrega_final/memoria_tecnica.md` §1 y §3). Las pruebas destructivas de restauración y el ensayo del script consolidado desde cero se ejecutan siempre en proyectos Supabase independientes y temporales, nunca sobre la base del equipo (`docs/03_construccion/respaldo_restauracion.md`).
- **Frontend en producción:** aplicación estática desplegada en **Vercel** (`https://nuam-calificaciones-tributarias.vercel.app`), con encabezados de seguridad y política de contenido (CSP) en `app/vercel.json`, y alternativa contenerizada con `app/Dockerfile` + nginx (`docs/04_entrega_final/memoria_tecnica.md` §4).
- **Navegadores de validación:** Chrome, Edge y Firefox actuales (RNF-10; `docs/02_diseno/pruebas/plan_de_pruebas_y_matriz_owasp.md` §1.4).

### Datos y perfiles ficticios
Todas las pruebas utilizan exclusivamente **datos ficticios** (catálogos, instrumentos, montos, factores y cuentas creadas para demostración en `supabase/seed.sql`; `docs/04_entrega_final/informe/seccion_4_4_pruebas.md`):

- **Corredora X:** analista **María** (opera calificaciones propias, ajustes locales y cargas CSV de Corredora X).
- **Corredora Y:** analista **Andrés** (permite demostrar el aislamiento entre corredoras frente a Corredora X).
- **Auditoría:** auditor **Jorge** (acceso global de solo lectura a todas las corredoras, bitácora y exportación CSV).
- **Administración de la Bolsa:** administradora **Paula** (gestión de cuentas y publicación/corrección/retiro de calificaciones oficiales con segundo factor TOTP).

**Reglas de resguardo de credenciales y datos:**
- Este documento y el repositorio **no contienen correos electrónicos ni contraseñas** de acceso ni claves secretas (`service_role`).
- Las credenciales locales para `npm run test:api` se almacenan únicamente en archivos ignorados por git en el equipo de quien ejecuta la suite; la aplicación rechaza arrancar si se configura una clave secreta en el frontend (`app/src/lib/env.ts`, D9).
- Las pruebas manuales se realizan con inicio de sesión real (sin atajos de sesión) y al finalizar se cierran todas las sesiones abiertas (sesión única, D12). Los respaldos generados por `scripts/respaldo.ps1` quedan excluidos de git (`.gitignore`) y se eliminan tras la verificación (`docs/03_construccion/respaldo_restauracion.md` §1).

---

## 4. Criterios de aprobación y de rechazo

Basados en el plan de pruebas de diseño (`docs/02_diseno/pruebas/plan_de_pruebas_y_matriz_owasp.md` §1.2–§1.3) y el criterio de cierre técnico por historia de usuario (**D15** en `docs/02_decisiones.md`):

### Criterios de aprobación (salida)
1. **Base de datos (`npm run db:test`):** el 100 % de las pruebas finaliza con `REPORTE N de N pruebas OK (todo revertido)` y **0 fallas**, sin dejar datos ni sesiones de prueba.
2. **API real (`npm run test:api`):** el 100 % de las pruebas funcionales activas pasa en verde (omitiendo únicamente las mediciones pesadas condicionadas por variable de entorno), con 0 sesiones abiertas y 0 usuarios temporales al terminar.
3. **Aplicación y CI:** `npm test` (Vitest), `npm run lint`, `npm run typecheck`, `npm run build`, `npm audit` y `gitleaks` en verde (0 errores y 0 secretos filtrados).
4. **Seguridad y Advisors:** sin hallazgos nuevos en *Advisors* de Supabase fuera de los avisos ya documentados y aceptados; toda función `SECURITY DEFINER` fija `search_path` vacío y toda tabla en `public` tiene RLS activa.
5. **Evidencia manual y trazabilidad:** cada historia cerrada cuenta con sus escenarios manuales documentados y capturados en `docs/03_construccion/auditorias/`, revisión por Pull Request y deuda técnica en cero.
6. **Rendimiento:** la vista previa de cargas CSV cumple la meta de **≤ 5 s** (mediana de 3 corridas), el grabado cumple **≤ 45 s** y las páginas de grilla/bitácora responden por debajo de 1 s sin superar el `statement_timeout` de 8 s ni el umbral preventivo de 380 MB de la base.

### Criterios de rechazo (bloqueo de avance o de entrega)
Se rechaza un cambio, una migración o el cierre de una historia si ocurre cualquiera de las siguientes condiciones:
- Al menos una falla en `db:test`, `test:api`, `vitest`, compilación, `oxlint`, `tsc` o `gitleaks`.
- Cualquier vulneración de aislamiento entre corredoras, alteración de la bitácora, pérdida de precisión en 8 decimales (uso de `Number` o `parseFloat` sobre factores/montos) o acción de escritura accesible a un rol no autorizado.
- Un hallazgo nuevo no justificado en *Advisors* de Supabase o una sentencia `DELETE`/`UPDATE` sin cláusula `WHERE` (rechazada por `safeupdate`).
- Superación de las metas de rendimiento sin ajuste formal aprobado en `docs/02_decisiones.md` o superación del límite de tamaño seguro de la base (riesgo de modo solo lectura al llegar a 512 MB).
- Ausencia de evidencia manual cuando el escenario requiere verificación visual/interactiva en producción.

---

## 5. Matriz de trazabilidad (RF → HU → Pruebas → Evidencia)

Construida a partir de las auditorías de cierre en `docs/03_construccion/auditorias/` (`HU-01` a `HU-15`) y de la decisión **D2** en `docs/02_decisiones.md` para **HU-16**:

| Requisitos | HU | Estado | Pruebas de BD (`supabase/pruebas/pruebas_nube.sql`) | Pruebas de API y aplicación (`app/src/`) | Auditoría y evidencias (`docs/03_construccion/auditorias/`) |
|---|---|---|---|---|---|
| **RF-01, RF-02** (RNF-01, RNF-06, D10–D13) | **HU-01** · Iniciar y cerrar sesión según rol | Cerrada | `S0–S8`, `C1–C5`, `U1–U7`, `Z1` | `estado.test.ts`, `errores.test.ts`, `navegacion.test.ts`, `bloqueoLogin.test.ts`, `sesionUnica.test.ts`, `env.test.ts` | `HU-01_iniciar_sesion.md` · prueba manual con los 4 perfiles (13-nov, TOTP y cierre de sesión) · captura `04_entrega_final/capturas/comun_login.png` |
| **RF-08** (RNF-04) | **HU-02** · Aislar información por corredor | Cerrada | `S1`, `S2`, `H1–H13`, `I1–I3` | `aislamiento.apitest.ts` | `HU-02_aislar_corredor.md` · aislamiento verificado en producción en `evidencias/HU-06_M3_6_andres_no_ve_pruebahu06.jpg`, `HU-09_M2_andres_oficiales.jpg`, `HU-11_M3_3_andres_no_ve.jpg` |
| **RF-17** (RNF-02, RNF-05) | **HU-03** · Registrar y consultar bitácora inalterable | Cerrada | `B1`, `B2`, `B3`, `B3b–B3g`, `B7`, `B8`, `B9`, `B11`, `B12` | `bitacora.apitest.ts` · `bitacora/consulta.test.ts`, `diferencias.test.ts`, `opciones.test.ts` | `HU-03_bitacora.md` · `evidencias/HU-03_B7_bitacora_ajuste_ADP.png`, `HU-03_bitacora_500_post_push_auditor.jpg` |
| **RF-15, RF-16** (RNF-01, D19) | **HU-04** · Administrar cuentas de usuario | Cerrada | `R1–R3`, `A1–A6` | `cuentas.apitest.ts` (A7, A8, G-2) · `registro.test.ts`, `validacion.test.ts`, `mensajes.test.ts`, `activacionApi.test.ts`, `activarCuenta.test.tsx` | `HU-04_cuentas.md` · `evidencias/HU-04_M1_1_camila_registrada.png`, `M1_3_camila_calificaciones.png`, `M2_4` a `M2_7` (6 capturas) |
| **RF-03** (RNF-02, RNF-07) | **HU-05** · Consultar calificaciones con filtros | Cerrada | `G1–G4`, `V1` (+ `rendimiento_r4.sql`) | `consulta.apitest.ts` (G5–G7) · `calificaciones/consulta.test.ts`, `formato.test.ts`, `Ayuda.test.tsx` | `HU-05_consulta.md` · `evidencias/HU-05_M1_1` a `M3_7` (7 capturas) y `HU-05_R4_explain_*.txt` (3 planes) |
| **RF-04, RF-05** (RNF-02, RNF-09) | **HU-06** · Ingresar por montos y calcular factores | Cerrada | `P1`, `HU06-I1` a `HU06-I5` | `ingreso.apitest.ts` (I6) · `formato.test.ts` (I7), `ingreso.test.ts`, `CampoMonto.test.tsx` | `HU-06_ingreso_montos.md` · `evidencias/HU-06_M1_1_maria_factores_hdu.jpg` a `M4_2` (8 capturas) |
| **RF-06** (RNF-02, D1) | **HU-07** · Ingresar o corregir factores directamente | Cerrada | `P3`, `HU07-J1` a `HU07-J5` | `ingresoFactores.apitest.ts` (J6) · `formato.test.ts` (J7), `ingreso.test.ts` (J8) | `HU-07_ingreso_factores.md` · `evidencias/HU-07_M1_1` a `M3_2` (5 capturas) |
| **RF-07, RF-08, RF-09** (RNF-02, D3) | **HU-08** · Modificar y eliminar calificación | Cerrada | `HU08-K1` a `HU08-K5`, `H13` | `mantencion.apitest.ts` (K6) · `mantencion.test.ts` (K7), `seleccion.test.ts` | `HU-08_modificar_eliminar.md` · `evidencias/HU-08_M1_1` a `M3_2` (7 capturas) |
| **RF-03** (D26) | **HU-09** · Ver el origen de cada calificación | Cerrada | `HU09-N1`, `V1` | `consulta.apitest.ts` (N2) · `origen.test.tsx` (N3) | `HU-09_ver_origen.md` · `evidencias/HU-09_M1` a `M3_2` (4 capturas) |
| **RF-10** (Could, D28) | **HU-10** · Copiar calificación como base | Cerrada | `HU10-C1 (a–e)` | `copia.apitest.ts` (C2) · `copia.test.ts` (C3), `seleccion.test.ts` | `HU-10_copiar_calificacion.md` · `evidencias/HU-10_M1_1` a `M3_3` (10 capturas) |
| **RF-11** (RNF-02, RNF-03, RNF-05, D27) | **HU-11** · Carga masiva de factores por CSV | Cerrada | `HU11-Q1` a `Q5`, `P11`, `B9`, `G4` | `carga.apitest.ts` (Q6), `rendimiento_hu11.apitest.ts` · `csv.test.ts`, `carga.test.ts`, `csvMontos.test.ts` | `HU-11_carga_factores_csv.md` · `evidencias/HU-11_M1` a `M3_3` y `HU-11_adenda6_ver_formato_3000.png` (6 capturas) |
| **RF-13** (RNF-02, D30) | **HU-12** · Ver formato del archivo de carga | Cerrada | Sin migración (regresión `db:test` verificada) | `formatoCsv.test.ts`, `formato.test.tsx` | `HU-12_ver_formato.md`, `HU-12_break_ui.md` · `evidencias/HU-12_M1_1` a `M1_5` (5 capturas) y `HU-12_BU_1` a `BU_12` (13 capturas) |
| **RF-12** (RF-05, RNF-02, RNF-09, D2, D31) | **HU-13** · Carga masiva de montos DJ 1948 | Cerrada | `P13-B (1–12)`, `P13-C (1–8)`, `B9`, `SU1` | `cargaMontos.apitest.ts` (P13-API), `rendimiento_hu13.apitest.ts` · `csvMontos.test.ts`, `carga.test.ts`, `estadoFila.test.tsx`, `formato.test.tsx` | `HU-13_cierre.md`, `HU-13_break_ui.md` · `evidencias/HU-13_Z13_1` a `5`, `HU-13_cierre_1` a `11`, `HU-13_etiqueta_1` a `6`, `HU-13_mercado_sin_calculo_produccion.png` |
| **RF-14** (RNF-01, RNF-02, D29) | **HU-14** · Publicar, corregir y retirar oficiales | Cerrada | `HU14-B (a–j)` | `publicacion.apitest.ts` (P14-C) · `publicacion.test.tsx` (P14-U), `seleccion.test.ts` | `HU-14_publicar_oficiales.md`, `HU-14_break_ui.md` · `evidencias/HU-14_M1_1` a `M3_3` y `HU-14_BU_1` a `BU_9` |
| **RF-18, RF-19** (RNF-02, RNF-07, OWASP A03-c) | **HU-15** · Consultar todas las corredoras y exportar CSV (auditor) | Cerrada | Sin migración (RLS previa de `HU-02`/`HU-05`; `db:test` 220/220) | `exportar.apitest.ts` (3) · `exportar.test.tsx` (30), `csv.test.ts` (vectores A03-c) | `HU-15_exportar_auditor.md` · `evidencias/HU-15_M1_grilla_auditor.png`, `HU-15_M2_exportar_csv.png`, `HU-15_M3_csv_en_excel.png` |
| — | **HU-16** · Envío directo de DJ al SII / lectura PDF | **Won't (D2)** | No aplica (fuera de alcance) | No aplica | `docs/02_decisiones.md` (D2 y tablero Jira): descartada explícitamente en diseño |

---

## 6. Resultados consolidados al 12 de diciembre de 2026

### 6.1 Resumen de suites y controles

| Verificación | Resultado al 12-dic-2026 | Fuente en el repositorio |
|---|---|---|
| **Base de datos (`npm run db:test`)** | **220 / 220 OK** (todo revertido, 0 datos residuales) | `docs/03_construccion/auditorias/HU-15_exportar_auditor.md` §6 · `docs/04_entrega_final/memoria_tecnica.md` §4 · PR #33 |
| **API real (`npm run test:api`)** | **64 OK y 3 omitidas** (12 archivos funcionales pasados; 2 archivos de medición —`rendimiento_hu11.apitest.ts` y `rendimiento_hu13.apitest.ts`— omitidos por defecto) | `docs/03_construccion/auditorias/HU-15_exportar_auditor.md` §6 · `docs/03_construccion/auditorias/HU-13_cierre.md` §1.4 · PR #33 |
| **Aplicación (`npm test`, Vitest)** | **523 / 523 OK** en 31 archivos de prueba | `docs/03_construccion/auditorias/HU-15_exportar_auditor.md` §6 · `docs/04_entrega_final/memoria_tecnica.md` §4 (verificado también localmente) |
| **Advisors de Supabase** | **18 avisos** (12 de seguridad y 6 de rendimiento), **sin hallazgos nuevos** (bajaron desde 23 → 22 → 19 → 18 al retirar `ix_bitacora_jsonb` en la migración #30) | `docs/03_construccion/auditorias/HU-13_cierre.md` §2.2 · PR #33 |
| **Controles estáticos y CI** | `oxlint`, `tsc -b`, `vite build`, `npm audit` y `gitleaks` en verde | `docs/04_entrega_final/memoria_tecnica.md` §4 · `docs/03_construccion/auditorias/HU-15_exportar_auditor.md` §6 |
| **Respaldo y restauración (T20, NUAM-16)** | **Probado de punta a punta el 11-dic-2026** en un proyecto Supabase limpio e independiente (`2 min` de carga): 22 de 26 conteos idénticos (4 diferencias explicadas por actividad posterior), definiciones (`pg_get_functiondef`, políticas, triggers, vistas, índices, `proconfig`) y 509 permisos `aclexplode` idénticos tras `scripts/restauracion_permisos.sql`; bitácora inalterable (`BITACORA_INALTERABLE`); cálculo HDU exacto (`F8 = 0,52277431`); `pruebas_nube.sql` 209/212 (3 fallas únicamente por ausencia de partición de Realtime sin clientes conectados) | `docs/03_construccion/respaldo_restauracion.md` §4–§5 · `docs/04_entrega_final/memoria_tecnica.md` §5 |

### 6.2 Resultados de rendimiento

1. **Carga masiva por montos — HU-13 (adendas 16 y 17 de D31 en `docs/02_decisiones.md` y `docs/04_entrega_final/informe/seccion_4_4_pruebas.md` §PR-6):**
   - Tras optimizar la bitácora en bloque, eliminar el *Nested Loop* y retirar `ix_bitacora_jsonb` (migración `20261210120000`), la medición oficial con **10.000 filas** por la API (3 corridas) dio:
     - **Grabado:** 28,4 s · 26,7 s · 26,4 s → mediana **26,7 s** (**cumple** meta ≤ 45 s).
     - **Vista previa:** 14,9 s · 9,8 s · 10,0 s → mediana **10,0 s** (no cumple meta ≤ 5 s).
   - Al medir solo vista previa (3 corridas por tamaño) para fijar el límite viable en la instancia gratuita Nano:
     - **4.000 filas:** 7,2 · 4,1 · 5,8 s → mediana **5,8 s** (no cumple).
     - **3.500 filas:** 6,8 · 4,9 · 17,9 s → mediana **6,8 s** (no cumple).
     - **3.000 filas:** 4,3 · 3,4 · 2,9 s → mediana **3,4 s** (**cumple** ≤ 5 s).
   - Se fijó el tope en **3.000 filas** (`20261210140000_limite_carga_montos.sql`).

2. **Carga masiva por factores — HU-11 (adenda 6 de D27 en `docs/02_decisiones.md` y `docs/04_entrega_final/informe/seccion_4_4_pruebas.md` §PR-6):**
   - En el peor caso (30 factores con 8 decimales, descripción de 200 caracteres y NEMO de 20):
     - Con **10.000 filas** (8,44 MB por envío): validar dio mediana **10,3 s** en el servidor (no cumple ≤ 5 s); grabar en transacción revertida dio **24,2 s** (cumple ≤ 45 s).
     - Con **3.000 filas** (2,53 MB por envío): validar dio **3,76 · 3,38 · 4,11 s** en navegador (**2,25 · 2,49 · 2,33 s** en servidor; mediana **3,76 s** total / **2,33 s** servidor, **cumple** ≤ 5 s).
   - Se unificó el límite en **3.000 filas** para ambas cargas (`20261210160000_limite_carga_factores.sql`).

3. **Bitácora del auditor — HU-03 (`supabase/migrations/20261211140000_bitacora_llave_indice.sql`, PR #32 y `docs/04_entrega_final/memoria_tecnica.md` §3):**
   - La página de solo `UPDATE` (7 días) registraba **828 ms** por la API antes de la optimización (`20261211140000_bitacora_llave_indice.sql` línea 4) y bajó a **287 ms** en producción tras crear el índice parcial `ix_bitacora_calif_llave` y reescribir `v_bitacora` con subconsultas propias y corte temprano por rol (reducción de ~65 %).
   - En la copia restaurada con caché caliente (medido en la cabecera de la misma migración y en el PR #32): solo `UPDATE` (7 días) bajó de **175 ms / 4.350 bloques** a **11,8–12,5 ms / 1.122–1.132 bloques**; `UPDATE` de la calificación 170 bajó de **238 ms / 9.647 bloques** a **11,1–11,3 ms / 1.143 bloques**; y la consulta con sesión no vigente (30 días, que antes fallaba con 500 por `statement_timeout` de 8 s) bajó de **33,4 s / 72.003 bloques** a **1,2 ms / 4 bloques** (protegida por las pruebas `B11` y `B12` en `pruebas_nube.sql`).

---

## 7. Pruebas no automatizadas y riesgos conocidos

| Área | Limitación o riesgo conocido | Mitigación actual y fuente |
|---|---|---|
| **Fórmula maliciosa en Excel (OWASP A03-c)** | No se probó en producción grabando una descripción maliciosa (p. ej. `=CMD\|...`) para no contaminar la base compartida; se cubre únicamente con pruebas unitarias. | `csv.test.ts` y `exportar.test.tsx` cubren todos los vectores del Código 6 (`=`, `+`, `-`, `@`, `\t`, `\r`) y el escapado RFC 4180 (`HU-15_exportar_auditor.md` §4–§5). |
| **Visualización de decimales al abrir CSV en Excel** | Al abrir con doble clic el CSV exportado, Excel convierte el texto numérico a formato general y omite ceros finales (`0,6` en lugar de `0,60000000`), aunque el archivo contiene los 8 decimales exactos. | Verificado en `exportar.test.tsx` (8 decimales exactos en el archivo) y documentado para el auditor (`HU-15_exportar_auditor.md` §5). |
| **Límite de 3.000 filas en cargas CSV** | Restricción derivada del plan gratuito de Supabase (instancia Nano y cuota de 512 MB), no del diseño. La instancia Nano presenta variabilidad entre corridas iguales (p. ej., 17,9 s en una corrida de 3.500 filas). | Tope unificado de 3.000 filas validado en navegador y base (`P11`, `P13-C (7b)`, `csvMontos.test.ts`). Migrando a un plan de pago puede elevarse nuevamente a 10.000 filas cambiando la constante y las migraciones de tope (`seccion_4_4_pruebas.md` §PR-6, `memoria_tecnica.md` §3). |
| **Cuota de almacenamiento de 512 MB** | Al superar 512 MB, Supabase pasa la base a solo lectura (incidente registrado el 6-dic al llegar a 716 MB por mediciones repetidas; al 12-dic pesa 357 MB). | Las 3 pruebas pesadas de rendimiento (`rendimiento_hu11.apitest.ts` y `rendimiento_hu13.apitest.ts`) quedan omitidas por defecto y exigen variable explícita; se controla el tamaño antes y después de cada prueba (`memoria_tecnica.md` §3, `HU-13_cierre.md` §1.4). |
| **Suites con credenciales fuera de CI** | `npm run db:test` y `npm run test:api` no corren en GitHub Actions para no exponer tokens de la nube ni credenciales de prueba en terceros. | Ejecución obligatoria en cada cierre de HU y tras cada `db push`, documentada en las auditorías (`plan_de_pruebas_y_matriz_owasp.md` D20 G-3). |
| **Dispositivos táctiles reales y navegadores adicionales** | Las pruebas `break-ui` (375 y 320 px) validaron el diseño en emulación de escritorio, que no reproduce gestos táctiles de hardware real. | Queda registrada la validación en teléfono real como verificación manual complementaria (`HU-13_break_ui.md`). |
| **Controles del plan gratuito y alcance del respaldo SQL** | El plan Free conserva los registros de Auth solo 1 día, no habilita la protección contra contraseñas filtradas (aviso aceptado en Advisors) ni PITR automático; además, el volcado SQL no incluye configuración de Auth, Edge Functions ni binarios de Storage. | Procedimiento documentado de reconfiguración y redespliegue en `docs/03_construccion/respaldo_restauracion.md` §5 y `docs/04_entrega_final/memoria_tecnica.md` §3 y §5. |
