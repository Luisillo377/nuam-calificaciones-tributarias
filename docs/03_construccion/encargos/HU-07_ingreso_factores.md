# Encargo · HU-07 Ingresar o corregir factores directamente

| Campo | Valor |
|---|---|
| De | Tech Lead |
| Para | Agente programador |
| Fecha | 25-nov-2026 |
| Historia | HU-07 · *Como analista tributario, quiero editar los factores calculados o ingresarlos directamente, para reflejar una calificación que ya tengo validada.* |
| Jira | **NUAM-27**, ya en *En progreso*. Subtareas: **NUAM-53** (T1 validación de la suma de factores 8 al 16 en la base) y **NUAM-54** (T2 pestaña de factores con redondeo a ocho decimales). Pon `NUAM-27` en cada commit. |
| Épica / Sprint | E2 · Sprint 3 (parte antes porque la HU-06 está cerrada técnicamente) · 5 pts · Must · T14 |
| Requisitos | **RF-06** Ingresar factores (la suma de 8 al 16 no supera uno) · **D1** · **RNF-02** · escenarios 1 a 3 de la HU-07 del informe diagnóstico · plan de pruebas §4, fila HU-07 |
| Decisiones | **D24** (diseño de esta HU). También D1, D23 y sus dos adendas (Z-4, Z-7), D22 Z-3 (redondeo `halfExpand`) y D20 G-2, G-7 y G-10. Léelas antes de empezar. |
| Entrega | Objetivo: **4-dic**. **La defensa de la EV2 (27-nov) va primero.** Las pruebas manuales M1 a M3 van después del 27-nov (D24 F-7). |

## 0. Reglas que no se negocian

- **Una HU a la vez.** No toques nada de la HU-08 en adelante: editar una calificación grabada, eliminar, copiar, CSV ni publicación oficial.
- **Supabase solo en la nube** (ref `cyyrrhjvzhzykuvetfqg`). Ensaya cada migración **dentro de una transacción revertida** con `pruebas_nube.sql`. Pide el OK del usuario antes de `db push --remote` y antes de `git push`. **Antes del `db push`, el Tech Lead revisa la migración.**
- **RNF-02:** ningún factor ni monto pasa por `Number` ni `parseFloat`. La suma en vivo usa `BigInt` sobre texto escalado (D24 F-6).
- **La matriz RLS no cambia.** Nada de `SECURITY DEFINER` nuevo y nada de `service_role`. Las páginas no importan `lib/supabase` (D20 G-10).
- **Credenciales:** solo en `app/.env.test.local` del usuario (D20 G-7). En las pruebas manuales inicia sesión el usuario; tú solo navegas y capturas.
- **gitleaks:** córrelo en tu máquina antes de hacer commit de evidencias. Si sale un falso positivo, repórtamelo sin tocar `.gitleaksignore`.
- **Cero deuda técnica.** Un defecto se corrige antes de cerrar.
- **No toques** mis archivos: `docs/02_decisiones.md`, `docs/03_construccion/tablero/`, `docs/03_construccion/encargos/` y el informe EV2.
- **UI:**
  - Antes de escribir UI, carga `emil-design-eng`, `apple-design` y `mobile-native`. Si `pick-ui-library` no está, usa componentes nativos y anótalo.
  - Al terminar, corre `break-ui` sobre la pestaña Factores.
  - Prototipo: `docs/02_diseno/prototipo/11_ingreso_factores_calculados.png` (Figura 11) y Figma `GwU05OWEwryzMuWCfNY0Xv`. Cada diferencia es una desviación anotada.
- Termina con la auditoría en `docs/03_construccion/auditorias/HU-07_ingreso_factores.md`, con el mismo formato que la de HU-06.

## 1. Lo que ya existe (verifícalo, no lo rehagas)

| Pieza | Dónde |
|---|---|
| Trigger diferido `ct_validar_suma_factores` → `tg_validar_suma_factores` (`23514`, `SUMA_FACTORES: …`) y `factores_factor_check` (0 a 1) | `20261113202950_logica.sql` · prueba P3 |
| `ingresar_por_montos` endurecida, `validar_montos` y `calcular_factores` | `20261123180000_ingreso_por_montos.sql` |
| Formulario `/calificaciones/nueva`, `ingreso.ts`, `fuenteIngreso.ts`, `CampoMonto` y `montoChilenoATexto` | HU-06 |
| `<Ayuda enfocable={false} idTexto>` (patrón Z-7) | `app/src/componentes/Ayuda.tsx` |
| `columnas_sii.en_suma_validacion` (8 a 16) | catálogo |

## 2. Tareas

### T1 · Base (NUAM-53) · migración `<timestamp>_ingreso_por_factores.sql`
1. Crea el esquema **`privado`** (D24 F-2). Dale `USAGE` a `authenticated` y revócalo a `PUBLIC` y `anon`. Verifica que la API no lo expone: la configuración de esquemas expuestos debe seguir siendo `public` y `graphql_public`.
2. Crea `privado.preparar_calificacion(p_cabecera jsonb, p_exige_calculo boolean)` con la lógica de cabecera que hoy está en `ingresar_por_montos`:
   - analista;
   - corredora de la sesión;
   - cada campo (`CABECERA_INCOMPLETA:<campo>`);
   - mercado existente y, solo si `p_exige_calculo`, con cálculo (`MERCADO_SIN_CALCULO`);
   - instrumento no inscrito y secuencia (D23 M-4);
   - `INSTRUMENTO_OTRO_MERCADO`;
   - la comprobación previa de `CALIFICACION_DUPLICADA`.

   Debe devolver lo que haga falta para el `INSERT`; tú eliges la forma (un `record`, un tipo compuesto o `jsonb`) y la justificas en la auditoría.
3. Redefine `ingresar_por_montos` para que use esa función, **con la misma firma y el mismo comportamiento**. HU06-I1 a I5 deben pasar sin cambiar ni una línea de esas pruebas.
4. Crea `validar_factores(p_factores jsonb)` según D24 F-4: `FACTOR_INVALIDO:<columna>`, `FACTORES_EN_CERO` y `SUMA_FACTORES_EXCEDE:<suma>`. La suma usa `en_suma_validacion` del catálogo y no las columnas escritas en el código.
5. Crea `ingresar_por_factores(p_cabecera jsonb, p_factores jsonb) RETURNS bigint` según D24 F-3:
   - origen `MANUAL`;
   - 30 filas de `factores` con `monto` en null;
   - el `unique_violation` del `INSERT` se traduce a `CALIFICACION_DUPLICADA`, como en la HU-06.
6. Permisos: `REVOKE` a `PUBLIC` y `anon` y `GRANT EXECUTE` a `authenticated` en todas las funciones nuevas o redefinidas.

**Criterio:**
- Factores 8 a 16 que suman 1,00000000 se graban.
- Si suman 1,05000000, la respuesta es `SUMA_FACTORES_EXCEDE:1.05000000` y no queda ninguna fila.
- Ningún error de entrada llega como `22P02`, `23502`, `23505` ni `23514`.
- Los advisors siguen en 23, o cualquier advisor nuevo queda explicado y aceptado por mí antes del push.

### T2 · Pestaña Factores (NUAM-54) · D24 F-5 y F-6
- **`lib/formato.ts`:** agrega `factorChilenoATexto`, que convierte «0,123456789» en «0.12345679» con redondeo `halfExpand` y solo con texto.
  - Rechaza letras, negativos y valores mayores que 1. Por ejemplo, «1,000000001» se redondea a «1.00000000» y se acepta, mientras que «1,00000001» se rechaza.
  - Agrega también la suma exacta de factores con `BigInt`.
- **`ingreso.ts`:**
  - agrega `grabarPorFactores(cabecera, factores)`, que hace la RPC a `ingresar_por_factores`;
  - traduce los tres códigos nuevos a mensajes humanos que dicen qué columna corregir, o la suma;
  - agrega el estado de Grabar para la pestaña Factores.
- **Pantalla:**
  - pestañas Montos y Factores con `role="tablist"`, `tab` y `tabpanel`, y flechas del teclado;
  - 30 campos F8 a F37 con el patrón Z-7;
  - redondeo **al salir del campo**;
  - la línea en vivo «Suma de factores 8 a 16 = X», en error si X > 1;
  - el botón «Corregir factores» después de Calcular;
  - el aviso de que los montos no se guardan;
  - Grabar sigue a la pestaña activa;
  - el selector de mercado muestra todos los mercados (D24 F-5).
- La pestaña Montos y su flujo de la HU-06 no cambian. M1 a M3 de la HU-06 deben seguir siendo válidos.

## 3. Pruebas obligatorias

| ID | Tipo | Qué prueba | Archivo |
|---|---|---|---|
| HU07-J1 | BD | **Escenario 1.** Como María, factores 8 a 16 que suman 1,00000000 (por ejemplo, 0,52277431, 0,17400052 y 0,30322517) se graban: origen `MANUAL`, su corredora, `creado_por` María, 30 filas con `monto` null y un INSERT en la bitácora. | `supabase/pruebas/pruebas_nube.sql` |
| HU07-J2 | BD | **Escenario 2.** Si la suma es 1,05000000, la respuesta es `SUMA_FACTORES_EXCEDE:1.05000000` y no se crean filas ni instrumentos. Una suma de 0,90000000 se graba, porque D1 solo prohíbe superar 1. | ídem |
| HU07-J3 | BD | `validar_factores`: clave `7`, `38`, `08` o `x`; valor negativo, mayor que 1 o con 9 decimales; texto no numérico; todo en cero. Cada caso da su código de D24 F-4. | ídem |
| HU07-J4 | BD | Quién y aislamiento: Jorge y Paula reciben `42501`, y la corredora no se puede falsear desde la cabecera. Mercado sin cálculo automático, creado dentro de la transacción: `ingresar_por_factores` lo acepta e `ingresar_por_montos` lo rechaza. | ídem |
| HU07-J5 | BD | `privado.preparar_calificacion` **no** se puede llamar por la API. Lo verifica I6 y, en la base, la configuración de esquemas expuestos. HU06-I1 a I5 siguen en verde sin cambios. | ídem |
| J6 | API real | Con el token de María: graba por factores, Andrés no ve la fila, y se borra al final. Una llamada a `/rpc/preparar_calificacion` responde que no existe. Si no hay credenciales, la prueba se omite. Anota los registros de bitácora que deja. | `app/src/api/ingresoFactores.apitest.ts` |
| J7 | Unitaria | `factorChilenoATexto` y la suma con `BigInt`: 9 decimales redondeados (incluido el caso 0,000000005 → 0,00000001), 1,000000001, vacío, letras y negativos, sin `Number`. Incluye una prueba que lee el código fuente, como I7. | `app/src/lib/formato.test.ts` |
| J8 | Unitaria | `ingreso.ts`: traducción de los códigos nuevos; Grabar en la pestaña Factores (suma > 1, todo en cero, factor inválido, cabecera inválida); «Corregir factores» copia los 30 calculados; Grabar sigue a la pestaña activa. | `app/src/calificaciones/ingreso.test.ts` |
| M1 | Manual (usuario, **después del 27-nov**) | **Escenario 1.** María, en la pestaña Factores, ingresa con el instrumento `PRUEBAHU07` factores 8 a 16 que suman 1,00000000. Graba, y la fila aparece en la grilla con origen Manual. | evidencia |
| M2 | Manual (usuario) | **Escenario 2.** Con una suma de 1,05000000, la línea de suma muestra el error y Grabar está deshabilitado. | evidencia |
| M3 | Manual (usuario) | **Escenario 3.** Escribe 0,123456789 y sale del campo: se muestra 0,12345679. Además, prueba «Corregir factores» desde un cálculo de la pestaña Montos, sin grabar. | evidencia |

La fila de M1 queda en la nube como dato de demostración de la HU-07 hasta la HU-08; anótalo en la auditoría.

Además, deben pasar todos estos controles, sin hallazgos nuevos:
- `npm run db:test`, incluidas las 148 previas;
- `npm run test:api`, incluidas las 34 previas;
- `npm test`, incluidas las 214 previas;
- lint, typecheck y build;
- los advisors (23);
- gitleaks local.

## 4. Definition of Done (informe)

- [ ] Escenarios 1 a 3 con evidencia en la base, la API y la pantalla.
- [ ] HU07-J1 a J5, J6 a J8 y M1 a M3 en verde, sin regresiones; HU06-I1 a I5 sin cambios.
- [ ] Ningún factor pasa por `Number`; la base no redondea y la pantalla sí.
- [ ] La matriz RLS no cambia, la corredora no se puede falsear y `privado` no se expone.
- [ ] Documentación al día: auditoría HU-07, tipos regenerados y README si cambia algún comando.
- [ ] Revisión de pares de la E2: **abierta según D15**.

## 5. Qué me entregas

1. **Antes del `db push`:** la migración, para que yo la revise, junto con el resultado del ensayo revertido.
2. Un resumen de la auditoría: trazabilidad RF-06 / D1 / RNF-02 / escenarios 1 a 3, hallazgos con severidad y pendientes.
3. Los comandos exactos que el usuario debe aprobar: `db push --remote` y `git push`.
4. Cualquier contradicción entre el informe, D24, el código o el prototipo. **No la resuelvas en silencio: la decido yo.**
