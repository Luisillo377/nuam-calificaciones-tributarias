# Encargo · HU-09 Ver el origen de cada calificación

| Campo | Valor |
|---|---|
| De | Tech Lead |
| Para | Agente programador |
| Fecha | 30-nov-2026 |
| Historia | HU-09 · *Como analista tributario, quiero ver el origen de cada calificación en la grilla, para saber si el dato viene de la Bolsa, de un archivo o de un ingreso manual.* |
| Jira | **NUAM-29**, ya en *En progreso*. Subtarea: **NUAM-57** (T1 columna Origen en la grilla). Pon `NUAM-29` en cada commit. |
| Épica / Sprint | E2 · Sprint 3 · 2 pts · Should |
| Requisitos | **RF-03** Consultar calificaciones · criterio de la HU-09 (Anexo B del informe diagnóstico) · plan de pruebas §4, fila HU-09 · D22 C-8 (el detalle del origen se dejó para esta HU) |
| Decisiones | **D26** (diseño de esta HU). También D22 (grilla, Z-8 permisos de vistas, R4 rendimiento) y la Z-7 de D23 (sin paradas de tabulación de más). |
| Entrega | Objetivo: **3-dic**. Es una HU chica: no la agrandes. |

## 0. Reglas que no se negocian

- **Una HU a la vez.** No toques nada de la HU-10 en adelante: copiar, CSV ni publicación.
- **Supabase solo en la nube.** Ensaya la migración **en una transacción revertida**. **Antes del `db push`, el Tech Lead revisa la migración**, y después el usuario da su OK. El `git push` también necesita el OK del usuario.
- **La matriz RLS no cambia.** Las vistas quedan con `security_invoker`, `authenticated` solo con SELECT y `anon` sin permisos (D22 Z-8).
- **Credenciales:** solo en `app/.env.test.local` del usuario. En las pruebas manuales inicia sesión el usuario; tú solo navegas y capturas.
- **gitleaks** antes de hacer commit de evidencias. **Cero deuda técnica.**
- **No toques** mis archivos (`docs/02_decisiones.md`, `docs/03_construccion/tablero/` y `docs/03_construccion/encargos/`) ni los PDF de `docs/02_diseno/`. Agrega solo tus archivos, uno por uno, nunca con `git add -A`.
- **UI:**
  - Antes de escribir UI, carga `emil-design-eng`, `apple-design` y `mobile-native`.
  - Al terminar, corre `break-ui` sobre la grilla con la leyenda.
- Termina con la auditoría en `docs/03_construccion/auditorias/HU-09_ver_origen.md`, con el formato de la HU-08.

## 1. Lo que ya existe (no lo rehagas)

| Pieza | Dónde |
|---|---|
| Columna Origen, `ETIQUETA_ORIGEN` y las clases `origen-sistema`, `origen-manual` y `origen-archivo` | `app/src/calificaciones/consulta.ts`, `CalificacionesPage.tsx` e `index.css` (HU-05) |
| Filtro Origen (Todos, Sistema, Manual y Archivo) | ídem (D22 C-4) |
| `v_calificaciones_vigentes.es_ajuste_local` y `v_grilla_calificaciones` (pivote LATERAL, R4) | migraciones de la HU-05 |
| Datos de prueba con `ARCHIVO` | `app/src/dev/calificacionesFixtures.ts` |

## 2. Tareas

### T1 · Base · migración `<timestamp>_grilla_origen_ajuste.sql` (D26 O-2)
- `CREATE OR REPLACE VIEW v_grilla_calificaciones`, que agrega **al final** `es_ajuste_local`. No cambies ni reordenes las columnas que ya existen.
- Verifica, y deja escrito en la migración si hace falta, que se mantienen `security_invoker` y los permisos `REVOKE ALL` + `GRANT SELECT TO authenticated`.
- Repite el `EXPLAIN ANALYZE` de R4 de la HU-05. No debe empeorar de forma apreciable.

### T1 · Pantalla (NUAM-57) · D26 O-3 y O-4
- Agrega `esAjusteLocal` al tipo de fila y a la consulta de `consulta.ts`.
- En la columna Origen, junto a «Manual», va la segunda etiqueta **«Ajuste»** cuando corresponde. Es texto, no solo color.
- Sobre la grilla va la leyenda `<dl>` con los cuatro significados de O-4:
  - el texto de Manual cambia para el auditor;
  - la leyenda se puede ocultar, y la preferencia se guarda en `localStorage` con `try/catch`;
  - no agrega paradas de tabulación por fila.
- A 375 px, la leyenda no provoca desplazamiento horizontal.

## 3. Pruebas obligatorias

| ID | Tipo | Qué prueba | Archivo |
|---|---|---|---|
| HU09-N1 | BD | Dentro de una transacción revertida: crea un registro en `cargas_masivas` y una calificación `ARCHIVO` de María. Comprueba que `v_grilla_calificaciones` la devuelve con origen `ARCHIVO` y `es_ajuste_local` falso. Comprueba también que, para María, el ajuste 170 o uno creado en la prueba tiene `es_ajuste_local` verdadero, y una oficial lo tiene falso. V1 sigue en verde. | `supabase/pruebas/pruebas_nube.sql` |
| N2 | API real | Con los tokens de María y de Andrés: María ve AGG como ajuste («Manual» + `es_ajuste_local`), y Andrés ve AGG como oficial («Sistema», sin ajuste). Si no hay credenciales, la prueba se omite. | `app/src/api/consulta.apitest.ts` (o el archivo de la grilla) |
| N3 | Unitaria | Etiquetas de los tres orígenes y de «Ajuste», el texto de la leyenda según el rol y la preferencia de ocultarla cuando `localStorage` falla. | junto al componente |
| M1 | Manual (usuario) | María busca Acciones · Todos · 2025. Se ven AIG «Sistema», PRUEBAHU06 «Manual» y AGG y ADP «Manual» + «Ajuste», con la leyenda visible. **Captura.** | evidencia |
| M2 | Manual (usuario) | Andrés hace la misma búsqueda y ve AGG y ADP como «Sistema», sin «Ajuste». **Captura.** | evidencia |
| M3 | Manual (datos de prueba) | En `/_dev/peores-casos`, la grilla muestra filas «Archivo» con la leyenda, a 375 px y en escritorio. **Captura**, anotada como datos de prueba (D26 O-5). | evidencia |

Además, deben pasar todos estos controles, sin hallazgos nuevos:
- `npm run db:test`, incluidas las 163 previas;
- `npm run test:api`, incluidas las 44 previas;
- `npm test`, incluidas las 260 previas;
- lint, typecheck y build;
- los advisors (22);
- gitleaks.

## 4. Definition of Done

- [ ] El criterio de la HU-09 queda demostrado en la base (incluido `ARCHIVO`), en la API y en la pantalla.
- [ ] Los ajustes se distinguen con texto, y la leyenda es accesible y no agrega paradas de tabulación.
- [ ] La vista mantiene sus permisos y su rendimiento (V1 y R4).
- [ ] Documentación al día: auditoría HU-09 y tipos regenerados.
- [ ] Revisión de pares de la E2: **abierta según D15**.

## 5. Qué me entregas

1. **Antes del `db push`:** la migración y el resultado del ensayo revertido, con el EXPLAIN de R4.
2. Un resumen de la auditoría y los comandos exactos que el usuario debe aprobar.
3. Cualquier contradicción. **No la resuelvas en silencio: la decido yo.**
