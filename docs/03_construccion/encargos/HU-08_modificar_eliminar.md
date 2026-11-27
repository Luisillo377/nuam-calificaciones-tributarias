# Encargo · HU-08 Modificar y eliminar una calificación

| Campo | Valor |
|---|---|
| De | Tech Lead |
| Para | Agente programador |
| Fecha | 27-nov-2026 |
| Historia | HU-08 · *Como analista tributario, quiero modificar o eliminar una calificación de mi corredora, para corregir errores.* |
| Jira | **NUAM-28**, ya en *En progreso*. Subtareas: **NUAM-55** (T1 edición con recálculo y fecha de modificación) y **NUAM-56** (T2 eliminación con confirmación). Pon `NUAM-28` en cada commit. |
| Épica / Sprint | E2 · Sprint 3 (parte antes porque la HU-07 está cerrada técnicamente) · 5 pts · Must · T15 |
| Requisitos | **RF-07** Modificar calificación · **RF-08** Ajustar calificación oficial · **RF-09** Eliminar calificación · **RF-10** Bitácora · criterios de la HU-08 (Anexo B del informe diagnóstico) · informe EV2, Tabla 8 y P6 |
| Decisiones | **D25** (diseño de esta HU). También D23, D24 y sus adendas, D22 (grilla, Realtime y `<Ayuda>`) y D20 G-2, G-7 y G-10. Léelas antes de empezar. |
| Entrega | Objetivo: **8-dic**. |

## 0. Reglas que no se negocian

- **Una HU a la vez.** No toques nada de la HU-09 en adelante: copiar, CSV, ni publicar o mantener oficiales.
- **Supabase solo en la nube** (ref `cyyrrhjvzhzykuvetfqg`). Ensaya cada migración **dentro de una transacción revertida** con `pruebas_nube.sql`. **Antes del `db push`, el Tech Lead revisa la migración**, y después el usuario da su OK. Pide también el OK del usuario antes de `git push`.
- **RNF-02:** ningún monto ni factor pasa por `Number`. Reutiliza `montoChilenoATexto`, `factorChilenoATexto` y `sumarFactores`.
- **La matriz RLS no cambia.** Nada de `SECURITY DEFINER` nuevo y nada de `service_role`. Las páginas no importan `lib/supabase` (D20 G-10).
- **Credenciales:** solo en `app/.env.test.local` del usuario (D20 G-7). En las pruebas manuales inicia sesión el usuario; tú solo navegas y capturas.
- **gitleaks:** córrelo en tu máquina antes de hacer commit de evidencias. Si sale un falso positivo, repórtamelo sin tocar `.gitleaksignore`.
- **Cero deuda técnica.** Un defecto se corrige antes de cerrar.
- **No toques** mis archivos: `docs/02_decisiones.md`, `docs/03_construccion/tablero/`, `docs/03_construccion/encargos/` y el informe EV2.
- **UI:**
  - Antes de escribir UI, carga `emil-design-eng`, `apple-design` y `mobile-native`. Si `pick-ui-library` no está, usa componentes nativos y anótalo.
  - Al terminar, corre `break-ui` sobre la grilla con selección, la pantalla de modificación y el diálogo.
  - Prototipo: Figma `GwU05OWEwryzMuWCfNY0Xv`, pantallas 13 a 17 y 15b. Cada diferencia es una desviación anotada.
- Termina con la auditoría en `docs/03_construccion/auditorias/HU-08_modificar_eliminar.md`, con el mismo formato que la de HU-07.

## 1. Lo que ya existe (verifícalo, no lo rehagas)

| Pieza | Dónde |
|---|---|
| RLS `calif_update`, `calif_delete`, `fact_update` y `fact_delete` (analista: solo su corredora) | `20261113203003_seguridad_rls.sql` |
| `tr_calificacion_update` (`modificado_en` y bitácora por campo), `tr_bitacora_factor_update` (bitácora por factor y `modificado_en`), `tr_bitacora_delete` (foto completa) y la cascada de `factores` | `20261113202950_logica.sql` |
| `ajustar_calificacion_oficial(bigint, jsonb, text)` y sus pruebas (P4 y otras) | ídem · `pruebas_nube.sql` |
| `privado.preparar_calificacion`, `validar_montos`, `calcular_factores` y `validar_factores` | HU-06 y HU-07 |
| Aviso Realtime `tr_calificaciones_aviso` (INSERT, UPDATE y DELETE) | HU-05 |
| Formulario `/calificaciones/nueva` con las pestañas Montos y Factores, `ingreso.ts`, `CampoMonto` y los diálogos `<dialog>` de la grilla | HU-05 a HU-07 |

## 2. Tareas

### T1 · Modificar (NUAM-55) · migración `<timestamp>_modificar_eliminar.sql` (D25 E-2 a E-4)
1. **`privado.obtener_ajuste(p_oficial_id bigint) RETURNS bigint`**: obtiene o crea el ajuste de la corredora del usuario. Hazlo con la lógica que hoy está dentro de `ajustar_calificacion_oficial`. Redefine `ajustar_calificacion_oficial` para que la use, **con la misma firma y el mismo comportamiento**: sus pruebas pasan sin cambiar ninguna línea.
2. **`modificar_por_montos(p_id bigint, p_cambios jsonb, p_montos jsonb) RETURNS bigint`** y **`modificar_por_factores(p_id bigint, p_cambios jsonb, p_factores jsonb) RETURNS bigint`**, según D25 E-3:
   - solo el analista;
   - `CAMPO_NO_EDITABLE:<campo>`, `CALIFICACION_NO_ENCONTRADA` y `CALIFICACION_DESACTUALIZADA`, con el control de `version`;
   - si `p_id` es una oficial, se modifica el ajuste que entrega `obtener_ajuste`;
   - la validación reutiliza `validar_montos`/`calcular_factores` y `validar_factores`;
   - **solo con `UPDATE`**, y solo de las filas que cambian.
3. Si necesitas una función auxiliar compartida para validar `p_cambios`, ponla en `privado`. No dupliques las reglas de D23 M-3: si hace falta, extrae a `privado` las validaciones de descripción, ISFUT y factor de actualización que hoy están en `preparar_calificacion`. Mantén su comportamiento y cuéntamelo en la auditoría.
4. Permisos: `REVOKE` a `PUBLIC` y `anon` y `GRANT EXECUTE` a `authenticated` en todas las funciones nuevas o redefinidas.

### T2 · Eliminar (NUAM-56) · en la misma migración (D25 E-5)
- **`eliminar_calificacion(p_id bigint, p_version text) RETURNS void`**:
  - solo el analista;
  - `CALIFICACION_NO_ENCONTRADA`, `OFICIAL_NO_SE_ELIMINA` y `CALIFICACION_DESACTUALIZADA`;
  - `DELETE` físico.

### T3 · Pantallas (NUAM-55 y NUAM-56) · D25 E-6 a E-8
- **Módulo de datos `app/src/calificaciones/mantencion.ts`:**
  - `cargarCalificacion(id)`: cabecera, montos, factores como texto exacto, y `version` y `modificado_en`;
  - `modificarPorMontos`, `modificarPorFactores` y `eliminar`, con la traducción de los códigos nuevos a mensajes humanos.
  - Lo que ya está en `ingreso.ts` se reutiliza, no se copia.
- **Grilla:** para el analista, selección de una fila (columna de selección, clic y teclado) y los botones **Modificar** y **Eliminar**, con los estados de D25 E-6. Si la fila seleccionada desaparece, la selección se limpia.
- **`/calificaciones/:id/modificar`:** el formulario de las HU-06 y HU-07 en modo modificación, según D25 E-7:
  - la llave en modo lectura y la «Última modificación»;
  - el aviso de ajuste si es una oficial;
  - Grabar habilitado solo si hay un cambio válido;
  - con `CALIFICACION_DESACTUALIZADA`, la opción de recargar.

  No dupliques la página: extrae lo común en componentes.
- **Diálogo de eliminación** según D25 E-8, con el foco inicial en Cancelar.
- El ingreso (`/calificaciones/nueva`) no cambia de comportamiento: M1 a M3 de las HU-06 y HU-07 deben seguir siendo válidas.

## 3. Pruebas obligatorias

| ID | Tipo | Qué prueba | Archivo |
|---|---|---|---|
| HU08-K1 | BD | **Criterio 1.** Como María, `modificar_por_montos` sobre una calificación propia, creada dentro de la transacción: <br>• los factores se recalculan y `modificado_en` se actualiza; <br>• la bitácora registra un UPDATE por cada factor o monto que cambió, con su valor anterior y el nuevo, y un UPDATE de la cabecera si cambió la descripción; <br>• los factores que no cambiaron no generan registro. | `supabase/pruebas/pruebas_nube.sql` |
| HU08-K2 | BD | `modificar_por_factores`: los montos quedan en null; una suma de 1,05 responde `SUMA_FACTORES_EXCEDE` y **nada cambia**, ni la fila ni la bitácora. | ídem |
| HU08-K3 | BD | **Oficial (RF-08).** Modificar la oficial crea el ajuste de Corredora X: la oficial queda intacta, Andrés sigue viendo la oficial y una segunda modificación actualiza **el mismo** ajuste. Las pruebas de `ajustar_calificacion_oficial` siguen en verde sin cambios. | ídem |
| HU08-K4 | BD | Quién y qué: <br>• Jorge y Paula reciben `42501`; <br>• Andrés no puede modificar ni eliminar una calificación de María (`CALIFICACION_NO_ENCONTRADA`); <br>• `p_cambios` con `instrumento`, `corredor_id` u `origen` da `CAMPO_NO_EDITABLE`; <br>• una `version` antigua da `CALIFICACION_DESACTUALIZADA`. | ídem |
| HU08-K5 | BD | **Criterio 2.** `eliminar_calificacion` sobre una propia: <br>• desaparece solo esa fila y sus factores; <br>• la bitácora registra un DELETE con la foto completa; <br>• sobre una oficial responde `OFICIAL_NO_SE_ELIMINA`; <br>• si se elimina un ajuste, la oficial vuelve a verse. | ídem |
| K6 | API real | Con el token de María: <br>• ingresa una calificación, la modifica por montos y por factores, y la elimina; <br>• Andrés no ve ninguno de los pasos. <br>Si no hay credenciales, la prueba se omite. Anota los registros de bitácora que deja cada ejecución. | `app/src/api/mantencion.apitest.ts` |
| K7 | Unitaria | `mantencion.ts`: traducción de cada código nuevo; Grabar sin cambios deshabilitado; la `version` viaja exacta, sin pasar por `Date`. | `app/src/calificaciones/mantencion.test.ts` |
| K8 | Unitaria | Selección de la grilla: estados de Modificar y Eliminar (sin selección, con una propia y con una oficial), y la selección se limpia si la fila desaparece. | junto al componente |
| M1 | Manual (usuario) | **Criterio 1.** María selecciona **PRUEBAHU06**, pulsa Modificar, cambia la columna 9 a **64.161.879** y la descripción, calcula y graba. Vuelve a la grilla con «Calificación modificada». Al abrirla de nuevo, se ve la nueva «Última modificación». **Captura.** | evidencia |
| M2 | Manual (usuario) | **Oficial.** María selecciona la oficial **AGG**: Eliminar está deshabilitado, y Modificar avisa que se creará un ajuste. Cambia un factor, con una suma ≤ 1, y graba. La fila AGG de María queda con origen Manual. Andrés sigue viendo la oficial sin cambios. **Captura.** | evidencia |
| M3 | Manual (usuario) | **Criterio 2.** María selecciona **PRUEBAHU07** y pulsa Eliminar. El diálogo muestra sus datos, con el foco en Cancelar. Confirma, y la fila desaparece con «Calificación eliminada». Sin selección, Modificar y Eliminar están deshabilitados. **Captura.** | evidencia |

Después de M1 a M3, verifica con SQL de solo lectura:
- la bitácora tiene los UPDATE de M1 y M2 (con valores anteriores y nuevos) y el DELETE de M3 con la foto completa;
- `auth.sessions` y `sesiones_actividad` en 0.

Además, deben pasar todos estos controles, sin hallazgos nuevos:
- `npm run db:test`, incluidas las 155 previas;
- `npm run test:api`, incluidas las 39 previas;
- `npm test`, incluidas las 236 previas;
- lint, typecheck y build;
- los advisors (23);
- gitleaks local.

## 4. Definition of Done (informe)

- [ ] Criterios 1 y 2, la regla de la oficial (Tabla 8 del informe EV2) y P6, con evidencia en la base, la API y la pantalla.
- [ ] HU08-K1 a K5, K6 a K8 y M1 a M3 en verde, sin regresiones; las pruebas de `ajustar_calificacion_oficial` y de las HU-06 y HU-07 sin cambios.
- [ ] La bitácora registra cada valor anterior y nuevo (RF-10), y la eliminación guarda la foto.
- [ ] La matriz RLS no cambia y la oficial nunca se modifica ni se elimina desde la corredora.
- [ ] Documentación al día: auditoría HU-08, tipos regenerados y README si cambia algún comando.
- [ ] Revisión de pares de la E2: **abierta según D15**.

## 5. Qué me entregas

1. **Antes del `db push`:** la migración, para que yo la revise, junto con el resultado del ensayo revertido.
2. Un resumen de la auditoría: trazabilidad RF-07 / RF-08 / RF-09 / RF-10 y criterios, hallazgos con severidad y pendientes.
3. Los comandos exactos que el usuario debe aprobar: `db push --remote` y `git push`.
4. Cualquier contradicción entre el informe, D25, el código o el prototipo. **No la resuelvas en silencio: la decido yo.**
