# Encargo · HU-06 Ingresar por montos y calcular factores

| Campo | Valor |
|---|---|
| De | Tech Lead |
| Para | Agente programador |
| Fecha | 23-nov-2026 |
| Historia | HU-06 · *Como analista tributario, quiero ingresar los montos de un dividendo y que el sistema calcule los factores, para no tener que calcularlos manualmente.* |
| Jira | **NUAM-26**, ya en *En progreso*. Subtareas: **NUAM-50** (T1 función SQL con el ejemplo del HDU), **NUAM-51** (T2 formulario) y **NUAM-52** (T3 secuencia mayor a 10.000). Pon `NUAM-26` en cada commit. |
| Épica / Sprint | E2 · Sprint 3 (parte antes del 30-nov porque la HU-05 quedó cerrada técnicamente) · 8 pts · Must · T11 + T13 |
| Requisitos | **RF-04** Ingresar calificación (instrumento no inscrito, secuencia > 10.000 sin repetirse) · **RF-05** Calcular factores por montos (fórmula oficial, 8 decimales, acciones DJ 1949) · **RNF-02** · **RNF-09** · escenarios 1 a 3 de la HU-06 del informe diagnóstico · plan de pruebas §4, fila HU-06 |
| Decisiones | **D23** (diseño de esta HU). También D6, D20 G-2 y G-10, y D22 (grilla, `<Ayuda>` y `lib/formato.ts`). Léelas antes de empezar. |
| Entrega | Objetivo: **2-dic**. Si el usuario necesita algo para la defensa de la EV2 (27-nov), eso va primero. |

## 0. Reglas que no se negocian

- **Una HU a la vez.** No toques nada de HU-07 en adelante. Eso incluye la pestaña de factores, modificar, eliminar, copiar y la publicación oficial.
- **Supabase solo en la nube** (ref `cyyrrhjvzhzykuvetfqg`). Ensaya cada migración **dentro de una transacción revertida** con `pruebas_nube.sql`. Pide el OK del usuario antes de `db push --remote` y antes de `git push`.
- **El cálculo vive en la base** (RNF-02, D23 M-2). Ningún factor se calcula en JavaScript y ningún monto pasa por `Number` (D23 M-6).
- **La matriz RLS no cambia.** Nada de `SECURITY DEFINER` nuevo y nada de `service_role`. Las páginas no importan `lib/supabase` (D20 G-10).
- **Credenciales:** solo en `app/.env.test.local` del usuario (D20 G-7). En las pruebas manuales, inicia sesión el usuario.
- **gitleaks:** córrelo en tu máquina antes de hacer commit de evidencias. Si sale un falso positivo, repórtamelo sin tocar `.gitleaksignore`.
- **Cero deuda técnica.** Un defecto se corrige antes de cerrar.
- **No toques** mis archivos: `docs/02_decisiones.md`, `docs/03_construccion/tablero/`, `docs/03_construccion/encargos/` y el informe EV2.
- **UI:**
  - Antes de escribir UI, carga `emil-design-eng`, `apple-design` y `mobile-native`. Si `pick-ui-library` no está, usa componentes nativos y anótalo.
  - Al terminar, corre `break-ui` sobre el formulario.
  - Prototipo: Figma `GwU05OWEwryzMuWCfNY0Xv`, pantallas 08 a 10 y 12, y `docs/02_diseno/prototipo/11_ingreso_factores_calculados.png`. Cada diferencia es una desviación anotada.
- Termina con la auditoría en `docs/03_construccion/auditorias/HU-06_ingreso_montos.md`, con el mismo formato que la de HU-05.

## 1. Lo que ya existe (verifícalo, no lo rehagas)

| Pieza | Dónde |
|---|---|
| `calcular_factores(p_montos jsonb)`: rechaza montos negativos y montos 8 a 19 en cero; redondea a 8 decimales | `20261113202950_logica.sql` |
| `ingresar_por_montos(p_cabecera jsonb, p_montos jsonb)`: sin validación de entrada (D23, «Verificado») | ídem |
| `seq_evento_no_inscrito` (parte en 100.000.809) | ídem |
| Trigger de la suma F8 a F16 ≤ 1 (`ct_validar_suma_factores`) y bitácora de INSERT (`ct_bitacora_insert`) | ídem |
| RLS `calif_insert`, `fact_insert` e `instr_insert` | `20261113203003_seguridad_rls.sql` |
| Prueba P1 con el ejemplo del HDU | `supabase/pruebas/pruebas_nube.sql` |
| Grilla, `<Ayuda>`, `lib/formato.ts` y el aviso Realtime | HU-05 |

## 2. Tareas

### T1 · Función SQL (NUAM-50 y NUAM-52) · migración `<timestamp>_ingreso_por_montos.sql`
1. Crea `validar_montos(p_montos jsonb)` (`SECURITY INVOKER`, `search_path` igual a las demás funciones de cálculo) con las reglas de D23 M-3:
   - solo claves `8` a `37`;
   - valores de texto decimal ≥ 0, con 8 decimales como máximo y dentro de `NUMERIC(18,8)`;
   - si algo no cumple, responde `MONTO_INVALIDO:<columna>`.
2. Redefine `calcular_factores` con la misma firma: primero llama a `validar_montos` y mantiene los mensajes `MONTO_NEGATIVO` y `MONTOS_EN_CERO`.
3. Redefine `ingresar_por_montos` con la misma firma y `SECURITY INVOKER`, según D23 M-1, M-3 y M-4:
   - exige `es_analista()` y, si no, responde `42501`;
   - valida la cabecera campo por campo (`CABECERA_INCOMPLETA:<campo>`);
   - exige un mercado con cálculo automático (`MERCADO_SIN_CALCULO`);
   - instrumento no inscrito, sea nuevo o ya existente: la secuencia la asigna `seq_evento_no_inscrito`;
   - instrumento inscrito: usa la secuencia del cliente (entero > 0);
   - instrumento de otro mercado: responde `INSTRUMENTO_OTRO_MERCADO`;
   - llave duplicada: responde `CALIFICACION_DUPLICADA`;
   - la corredora sale del usuario y nunca de la cabecera;
   - devuelve el `id`.

   **Si necesitas devolver también la secuencia asignada**, cambia el tipo de retorno solo con mi aprobación (contradicción Z), porque cambia la firma.
4. Mantén `REVOKE` a `anon` y a `PUBLIC` y `GRANT EXECUTE` a `authenticated` en las tres funciones.

**Criterio:** el ejemplo del HDU da exactamente F8 0,52277431, F9 0,17400052, F10 0, F11 0,30322517, F25 0,19335488 y F30 0,04294924 (P1). Ningún error de entrada llega al cliente como `22P02`, `23502` o `23505`. Los advisors siguen en 23.

### T2 · Formulario (NUAM-51) · `/calificaciones/nueva` (D23 M-5 y M-6)
- Módulo de datos `app/src/calificaciones/ingreso.ts`, con dos funciones:
  - `calcular(montos)`: RPC a `calcular_factores`;
  - `grabar(cabecera, montos)`: RPC a `ingresar_por_montos`.

  Ambas traducen los códigos de error a mensajes humanos que dicen qué campo corregir.
- `app/src/lib/formato.ts`: agrega la conversión de un monto escrito en formato chileno a texto decimal exacto, con sus pruebas. Debe rechazar letras, más de 8 decimales, negativos y más de 10 dígitos enteros.
- Pantalla, solo para el analista:
  - **Cabecera:**
    - mercado: solo los mercados con cálculo automático; por defecto `AC`;
    - ejercicio: por defecto el año actual − 1;
    - instrumento, en mayúsculas;
    - fecha de pago: `DD-MM-YYYY`;
    - secuencia: si el instrumento no está inscrito, el campo dice «Se asigna al grabar» y no se puede editar; consúltalo en `instrumentos`;
    - descripción, ISFUT y factor de actualización.
  - **Montos 8 a 37:** cada uno con su nombre oficial en `<Ayuda>`.
  - **Calcular:** muestra la tabla de los 30 factores con 8 decimales. Con montos 8 a 19 en cero dice que no es posible calcular, y Grabar no se habilita.
  - **Grabar:** se habilita solo después de un Calcular exitoso, y se deshabilita si cambia cualquier campo. Al grabar vuelve a la grilla con el aviso «Calificación grabada · secuencia N».
  - Validación en vivo de la cabecera, con el mensaje junto al campo (escenario 2 del informe EV2: «indica el campo faltante»).
  - Estados de cargando y error, foco visible y uso completo con teclado. En el celular, el formulario va en una columna.
- En la grilla (HU-05), el botón **«Ingresar calificación»** se muestra solo al analista. No pongas botones deshabilitados para los demás roles.

## 3. Pruebas obligatorias

| ID | Tipo | Qué prueba | Archivo |
|---|---|---|---|
| I1 | BD | **Escenario 1.** Como María, `ingresar_por_montos` con el ejemplo del HDU graba 30 factores y F8, F9 y F11 coinciden con P1. La fila queda con origen `MANUAL`, la corredora de María y `creado_por` María. Hay un INSERT en la bitácora. | `supabase/pruebas/pruebas_nube.sql` |
| I2 | BD | **Escenario 2.** Montos 8 a 19 en cero: `MONTOS_EN_CERO` en `calcular_factores` y en `ingresar_por_montos`, sin filas nuevas. | ídem |
| I3 | BD | **Escenario 3 (RF-04).** Dos ingresos seguidos con instrumentos no inscritos: un instrumento nuevo y otro ya registrado como no inscrito. Ambos reciben una secuencia > 10.000 y distinta, y se ignora la secuencia que mandó el cliente. | ídem |
| I4 | BD | Quién: Jorge (auditor) y Paula (administradora, aal2) reciben `42501`. La corredora no se puede falsear desde la cabecera (`corredor_id` de Y en el JSON → queda la de María). | ídem |
| I5 | BD | Validación: cada campo obligatorio faltante, ejercicio fuera de rango, fecha `31-02-2025`, instrumento con caracteres inválidos, mercado sin cálculo automático (créalo dentro de la transacción), instrumento de otro mercado, clave de monto `7`, `38` o `x`, monto con 9 decimales, monto negativo o demasiado grande, y llave duplicada. Cada caso da su código de D23 M-3. | ídem |
| I6 | API real | Con el token de María: calcular, grabar, comprobar que Andrés **no ve** la fila (aislamiento) y borrarla al final (María puede borrar lo suyo según la RLS `calif_delete`). Una descripción con texto de inyección SQL dentro del largo permitido se guarda tal cual (D20 G-2). Sin credenciales, la prueba se omite. Anota en la auditoría los registros de bitácora que deja cada ejecución. | `app/src/api/ingreso.apitest.ts` |
| I7 | Unitaria | La conversión de montos chilenos a texto exacto (casos con miles, decimales, `0`, vacío, letras y 9 decimales) **sin** usar `Number`. | `app/src/lib/formato.test.ts` |
| I8 | Unitaria | `ingreso.ts`: traducción de cada código de error, el estado de Grabar (deshabilitado hasta Calcular, se invalida al cambiar algo) y la validación de la cabecera. | `app/src/calificaciones/ingreso.test.ts` |
| M1 | Manual (usuario) | **Escenario 1.** María ingresa el ejemplo del HDU con el instrumento no inscrito `PRUEBAHU06`: 192.770.580 en la columna 8, 64.161.878 en la 9 y 111.812.860 en la 11. Pulsa **Calcular** y ve 0,52277431, 0,17400052 y 0,30322517. Grabar se habilita. | evidencia |
| M2 | Manual (usuario) | **Escenario 2.** Con todos los montos 8 a 19 en cero, Calcular informa que no es posible y Grabar no se habilita. Cambiar un monto después de calcular vuelve a deshabilitar Grabar. | evidencia |
| M3 | Manual (usuario) | **Escenario 3.** Graba la calificación de M1: vuelve a la grilla con «secuencia N», N > 10.000, y la fila aparece con origen Manual. Andrés no la ve. | evidencia |

Las pruebas manuales las hace el usuario, que también inicia sesión. Tú solo navegas y capturas. La fila de M1 y M3 queda en la nube como dato de demostración de la HU-06 hasta la HU-08; anótalo en la auditoría.

Además, deben pasar todos estos controles, sin hallazgos nuevos:
- `npm run db:test`, incluidas las 142 previas;
- `npm run test:api`, incluidas las 28 previas;
- `npm test`, incluidas las 183 previas;
- lint;
- typecheck;
- build;
- los advisors (23);
- gitleaks local.

## 4. Definition of Done (informe)

- [ ] Escenarios 1 a 3 con evidencia en la base, la API y la pantalla.
- [ ] I1 a I8 y M1 a M3 en verde, sin regresiones.
- [ ] El cálculo solo en la base; ningún monto pasa por `Number`.
- [ ] La matriz RLS no cambia y la corredora no se puede falsear.
- [ ] Documentación al día: auditoría HU-06, tipos regenerados y README si cambia algún comando.
- [ ] Revisión de pares de la E2: **abierta según D15**.

## 5. Qué me entregas

1. Un resumen de la auditoría: trazabilidad RF-04 / RF-05 / RNF-02 / RNF-09 / escenarios 1 a 3, hallazgos con severidad y pendientes.
2. Los comandos exactos que el usuario debe aprobar: `db push --remote` y `git push`.
3. Cualquier contradicción entre el informe, D23, el código o el prototipo. **No la resuelvas en silencio: la decido yo.**
