# Encargo · HU-10 Copiar una calificación como base

| Campo | Valor |
|---|---|
| De | Tech Lead |
| Para | Agente programador |
| Fecha | 3-dic-2026 |
| Historia | HU-10 · *Como analista tributario, quiero copiar una calificación existente como base de una nueva, para no ingresar de nuevo los mismos datos.* |
| Jira | **NUAM-30**, ya en *En progreso*. Subtareas: **NUAM-58** (T1, botón Copiar con nueva secuencia) y **NUAM-68** (T2, la base rechaza la llave de una oficial). Pon `NUAM-30` en cada commit. |
| Épica / Sprint | E2 · Sprint 3 · 3 pts · Could |
| Requisitos | Plan de pruebas §4, fila HU-10: «formulario con los datos copiados y secuencia nueva». También RF-04 (secuencia), RF-06 (factores) y RF-09 (lo local manda sobre la Bolsa), según la numeración del informe U1. |
| Decisiones | **D28**, el diseño de esta HU con la regla propuesta por el equipo (supuesto S-10 para el cliente). También D23 M-4 y M-5, D24, y D25 E-6 y E-7. Aplica la lección de Z-13 de D27. |
| Entrega | Objetivo: **5-dic**. Es una HU chica: no la agrandes. |

## 0. Reglas que no se negocian

- **Responde y reporta siempre en español.**
- **Una HU a la vez.** No toques la HU-12 en adelante, ni nada que no pida este encargo.
- **Supabase solo en la nube.**
  - Ensaya la migración **en una transacción revertida**.
  - **Antes del `db push`, el Tech Lead revisa la migración**, y después el usuario da su OK.
  - El `git push` también necesita el OK del usuario.
- **Credenciales:** solo en `app/.env.test.local` del usuario. En las pruebas manuales inicia sesión el usuario; tú solo navegas y capturas. Nada de tokens copiados, `service_role` ni «entrar como».
- **Datos de prueba ficticios.** Las copias de M1 a M3 se eliminan al final (D28 C-9).
- Corre **gitleaks** antes de hacer commit de evidencias. **Cero deuda técnica.**
- **No toques** mis archivos (`docs/02_decisiones.md`, `docs/03_construccion/tablero/` y `docs/03_construccion/encargos/`) ni los PDF de `docs/02_diseno/`. Agrega solo tus archivos, uno por uno, nunca con `git add -A`.
- **UI:**
  - Antes de escribir UI, carga `emil-design-eng`, `apple-design` y `mobile-native`.
  - Al terminar, corre `break-ui` sobre el formulario en modo copia.
- Termina con la auditoría en `docs/03_construccion/auditorias/HU-10_copiar_calificacion.md`, con el formato de la HU-11.

## 1. Lo que ya existe (no lo rehagas)

| Pieza | Dónde |
|---|---|
| Formulario de ingreso con las pestañas Montos y Factores, y el modo `edicion` | `app/src/paginas/IngresoCalificacionPage.tsx` (HU-06, HU-07 y HU-08) |
| Página que carga una fila y reutiliza el formulario (redirige al ajuste, como pide H-1) | `app/src/paginas/ModificarCalificacionPage.tsx` |
| `cargarCalificacion`, `cabeceraDesde`, `montosDesde` y `factoresDesde` | `app/src/calificaciones/mantencion.ts` |
| `grabar`, `grabarPorFactores`, `traducirError` y `secuenciaAutomatica` | `app/src/calificaciones/ingreso.ts` |
| Selección de una fila y `estadoAcciones` (Modificar y Eliminar) | `app/src/calificaciones/seleccion.ts` y `CalificacionesPage.tsx` |
| `privado.preparar_calificacion`, la cabecera compartida de los dos ingresos | migración de la HU-07 (D24 F-2) |

## 2. Tareas

### T2 · Base (NUAM-68) · migración `<timestamp>_ingreso_rechaza_llave_oficial.sql` (D28 C-6)

Hazla **primero**. Es la única migración de esta HU.

- Cambia `privado.preparar_calificacion` con `CREATE OR REPLACE`. Mantén la misma firma, `SECURITY INVOKER` y `search_path`.
- Después del `IF EXISTS` del duplicado en la propia corredora, que no cambia, agrega otro `IF EXISTS`:
  - busca una fila con la misma llave (`ejercicio`, `mercado`, `instrumento`, `fecha_pago` y `secuencia_evento`) y `corredor_id IS NULL`;
  - si la encuentra, `RAISE EXCEPTION 'CALIFICACION_OFICIAL_EXISTE: …' USING ERRCODE = '22023'`.
- No toques `ingresar_por_montos`, `ingresar_por_factores`, la carga por CSV ni las funciones de modificar.
- Verifica, y deja escrito en la migración y en la auditoría, qué funciones llaman a `preparar_calificacion`. Consulta `pg_proc` y busca en las migraciones. Deben ser solo las dos de ingreso.
- Los permisos no cambian: `REVOKE` a `PUBLIC` y `anon`, y `EXECUTE` a `authenticated`, como en D24 F-2.
- Regenera los tipos solo si cambian. No deberían cambiar.

### T1 · Pantalla (NUAM-58) · D28 C-1 a C-5 y C-7

- **`seleccion.ts`:** `estadoAcciones` agrega `copiar`.
  - Sin selección, queda deshabilitado con `NOTA_SIN_SELECCION`.
  - Con cualquier fila seleccionada, incluida una oficial, se habilita con la nota «Copiar `<instrumento · fecha>` como base de una calificación nueva.».
- **`CalificacionesPage.tsx`:** agrega el botón **Copiar** junto a Modificar y Eliminar, solo para el analista. Lleva a `/calificaciones/:id/copiar`.
- **Ruta `/calificaciones/:id/copiar`** en `App.tsx`, con `SoloRoles ['analista']`.
  - Agrega una página `CopiarCalificacionPage.tsx` que siga el patrón de `ModificarCalificacionPage`:
    - valida el id, y si no es válido vuelve a la grilla;
    - carga la fila con `cargarCalificacion`;
    - si recibe `ajusteId`, carga ese ajuste;
    - si la fila no existe o no se puede ver, muestra el aviso de siempre.
  - Agrégala también a `PeoresCasos`.
- **`IngresoCalificacionPage`:** agrega un modo `copia` al formulario. No dupliques la página.
  - Valores iniciales:
    - la cabecera de la fila, con la **secuencia vacía**;
    - si la fila tiene algún monto, la pestaña Montos con los montos copiados;
    - si no tiene montos, la pestaña Factores con los 30 factores.
  - La llave **se puede editar**, a diferencia del modo `edicion`.
  - Grabar usa el ingreso normal: `grabar` después de un Calcular exitoso (D23 M-5), o `grabarPorFactores`.
  - Si el instrumento no está inscrito, el campo de secuencia muestra «Se asigna al grabar», como ya hace hoy.
  - **Título:** «Copiar calificación».
  - **Bajo el título:** «Copia de `<instrumento · fecha · secuencia>`. Se grabará como una calificación nueva de tu corredora.».
- Pon la lógica pura en una función probada, por ejemplo `valoresParaCopia(c: CalificacionCargada)` en `mantencion.ts` o en un módulo nuevo `copia.ts`. Esa función decide la cabecera sin secuencia, la pestaña y los valores.
- **`traducirError`:** agrega `CALIFICACION_OFICIAL_EXISTE` con el mensaje de D28 C-6. Va al campo secuencia si eso encaja con cómo `traducirError` ya ubica `CALIFICACION_DUPLICADA`; si no, como error general.
- **Accesibilidad:**
  - el botón Copiar anuncia su nota con `aria-describedby`, como Modificar;
  - a 375 px no hay desplazamiento horizontal;
  - no agrega paradas de tabulación de más.

## 3. Pruebas obligatorias

| ID | Tipo | Qué prueba | Archivo |
|---|---|---|---|
| HU10-C1 | BD | Dentro de una transacción revertida, como María:<br>(a) `ingresar_por_montos` con la llave exacta de la oficial AIG (31-03-2025, secuencia 134636) responde `CALIFICACION_OFICIAL_EXISTE`;<br>(b) lo mismo con `ingresar_por_factores`;<br>(c) la llave de una calificación propia, como su ajuste de ADP, sigue respondiendo `CALIFICACION_DUPLICADA`;<br>(d) un instrumento no inscrito con cualquier secuencia se graba con una secuencia nueva;<br>(e) AIG con una secuencia nueva, por ejemplo 900010, se graba con `calificacion_oficial_id` nulo y origen MANUAL. | `supabase/pruebas/pruebas_nube.sql` |
| C2 | API real | Con los tokens de María y Andrés:<br>(a) María carga la oficial AIG con `cargarCalificacion` y graba una copia con la secuencia 900010. La fila nueva es de la Corredora X, de origen MANUAL y sin vínculo, y la oficial AIG no cambia: compara sus 30 factores antes y después.<br>(b) Andrés no ve la copia.<br>(c) Con la llave de la oficial, la copia responde el mensaje de C-6.<br>(d) **Limpieza:** María elimina la copia.<br>Busca siempre por id o por la llave completa, nunca solo por instrumento (Z-13 de D27). Si no hay credenciales, la prueba se omite. | `app/src/api/` (archivo nuevo o `ingreso.apitest.ts`) |
| C3 | Unitaria | `valoresParaCopia`: secuencia vacía, pestaña según si hay montos, y qué campos no se copian.<br>`estadoAcciones` con `copiar`.<br>La traducción de `CALIFICACION_OFICIAL_EXISTE`.<br>La ruta con un id inválido. | junto a cada módulo |
| M1 | Manual (usuario) | Hoy **ninguna** calificación de la nube tiene montos: PRUEBAHU06 quedó solo con factores después de la carga 47. Por eso María:<br>1. **ingresa por montos** una PRUEBAHU06 nueva, con fecha 02-02-2025 y montos ficticios (HU-06); la base le asigna la secuencia;<br>2. la selecciona y presiona Copiar.<br>El formulario debe abrir en **Montos**, con los montos copiados y la secuencia en «Se asigna al grabar». María calcula, graba y la copia aparece como «Manual», con otra secuencia. **Capturas** del formulario y de la grilla. | evidencia |
| M2 | Manual (usuario) | María copia la oficial AIG, que no tiene montos, así que el formulario abre en **Factores**.<br>• Primero intenta grabar con la secuencia 134636 y ve el mensaje de C-6.<br>• Después graba con 900010: aparece la fila nueva y la oficial AIG sigue igual.<br>**Capturas.** | evidencia |
| M3 | Manual (usuario) | Sin selección, Copiar queda deshabilitado. Jorge, que es auditor, no ve el botón. Al final, **María elimina con Eliminar las 3 filas que dejaron M1 y M2**: la PRUEBAHU06 nueva, su copia y la copia de AIG. **Capturas.** | evidencia |

Además, deben pasar todos estos controles, sin hallazgos nuevos:
- `npm run db:test`, incluidas las 168 previas;
- `npm run test:api`, incluidas las 48 previas, más las 2 omitidas de la medición;
- `npm test`, incluidas las 289 previas;
- lint, typecheck y build;
- los advisors (19);
- gitleaks.

Antes de `test:api`, confirma que María y Andrés no tienen sesión abierta. Al final, `auth.sessions` y `sesiones_actividad` deben quedar en 0, y en la nube deben quedar las mismas 10 calificaciones de antes.

## 4. Definition of Done

- [ ] Los 4 escenarios de D28 quedan demostrados en la base, en la API y en la pantalla.
- [ ] El ingreso manual (HU-06, HU-07 y HU-10) ya no puede grabar la llave de una oficial (C-6), y las pruebas previas siguen en verde.
- [ ] La copia nunca es un ajuste y nunca cambia la fila copiada.
- [ ] La nube queda sin restos: 10 calificaciones y 0 sesiones.
- [ ] Documentación al día: la auditoría de la HU-10, con el supuesto S-10 anotado.
- [ ] Revisión de pares de la E2: **abierta según D15**.

## 5. Qué me entregas

1. **Antes del `db push`:** la migración, el resultado del ensayo revertido y la lista de funciones que llaman a `preparar_calificacion`.
2. Un resumen de la auditoría y los comandos exactos que el usuario debe aprobar.
3. Cualquier contradicción. **No la resuelvas en silencio: la decido yo.**
