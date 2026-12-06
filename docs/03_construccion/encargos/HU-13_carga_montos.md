# Encargo · HU-13 Carga masiva de montos (DJ 1948)

| | |
|---|---|
| Jira | NUAM-33 (HU-13) · subtareas NUAM-63 (T1, cálculo de factores en la vista previa) y NUAM-64 (T2, reutilizar la grabación de la HU-11) |
| Requisitos | **RF-12** · RF-05 · RNF-02 · RNF-09 · D1 · D2 · D5 · D23 · D27 · D30 · **D31** (diseño) |
| Rama | `main`, con commits locales. El `git push` lo hace el Tech Lead con el OK del usuario |
| Auditoría | `docs/03_construccion/auditorias/HU-13_carga_montos.md` |

## 1. Reglas de trabajo

- **Responde y reporta siempre en español.**
- **Una HU a la vez.** No toques la HU-15.
- **Cero deuda técnica.** Si encuentras un defecto, lo corriges o lo reportas antes de cerrar.
- **Una sola migración.** Antes de cualquier `db push` la reviso yo. Después van el `--dry-run` y el OK del usuario. No hagas `db push` por tu cuenta.
- Supabase solo en la nube: no levantes Supabase local.
- No toques mis archivos (`docs/02_decisiones.md`, `docs/03_construccion/tablero/`, `docs/03_construccion/encargos/`), el informe EV2 ni los PDF de `docs/02_diseno/`.
- Agrega los archivos uno por uno, nunca con `git add -A`. Corre gitleaks antes de cada commit con evidencias. No hagas `git push`.
- **Sin atajos de sesión:** nada de `service_role`, tokens copiados ni «entrar como». En las pruebas manuales el usuario inicia la sesión; tú solo navegas y capturas.
- **Datos de prueba ficticios.** No toques las 4 oficiales existentes. Todo lo que crees se elimina al final, con Eliminar.

## 2. Revisión antes de programar (repórtala primero)

Lee:
- en la nube, `calcular_factores`, `validar_montos`, `grabar_carga_factores`, `validar_carga_factores` y `privado.error_*`;
- en la app, `lib/formatoCsv.ts`, `lib/csv.ts`, `calificaciones/carga.ts`, `fuenteCarga.ts` y `paginas/CargaFactoresPage.tsx`.

Responde con evidencia:
1. **Cómo sacar la grabación de la HU-11 a `privado` (C-6)** sin cambiar `grabar_carga_factores`: qué parte se mueve, qué recibe y cómo se distingue `FACTOR` de `MONTO`.
2. **Cómo extraer `error_montos` y `factores_de_montos` (C-4)** manteniendo los códigos, los mensajes y el orden de detección de `validar_montos` y `calcular_factores`.
3. **Tamaño de la respuesta de `previsualizar_carga_montos`** con 10.000 filas (C-5) y si te parece razonable para la API.
4. **El caso de borde de D1:** con factores redondeados, ¿F8 a F16 puede pasar de 1? Da un ejemplo real o demuestra que no puede ocurrir.
5. **Cómo generalizar `CargaFactoresPage`** sin cambiar lo que ve el usuario de «Carga x Factor».

Si algo de D31 no calza con el código, **repórtalo como Z con tu propuesta y no elijas tú**. Si todo calza, dilo y sigue.

**Revisión hecha el 5-dic-2026:** las Z-1 a Z-6 quedaron decididas en la adenda 1 de D31. La Z-3 cambia el redondeo a mayor resto (adenda de D1, decidida por el usuario). Lo que sigue es la migración T0, que **me mandas para revisar antes de cualquier `--dry-run`**.

## 3. Qué construir (D31)

| T | Qué |
|---|---|
| T0 | Migración: `privado.error_montos`, `privado.factores_de_montos` y la grabación interna en `privado`, más `previsualizar_carga_montos` y `grabar_carga_montos` (C-4, C-5, C-6 y C-7). `validar_montos`, `calcular_factores` y `grabar_carga_factores` pasan a usarlas, sin cambiar su firma ni su comportamiento. |
| T1 (NUAM-63) | Contrato con dos formatos (C-2, C-3), lector de montos y vista previa con los 30 factores calculados por la base y los errores de las dos capas (C-5). |
| T2 (NUAM-64) | Página de carga generalizada, botón «Carga x Monto» en la grilla, ruta solo para el analista y grabado con `grabar_carga_montos` (C-6, C-8). Incluye «Ver formato» y «Descargar ejemplo» de montos. |

Antes de escribir la interfaz, carga las skills `emil-design-eng` y `apple-design`, y aplica `mobile-native`. Al terminar, corre `break-ui` sobre la vista previa.

## 4. Pruebas

| ID | Tipo | Qué demuestra | Dónde |
|---|---|---|---|
| P13-B | Base, en `pruebas_nube.sql` | (1) Los factores de `previsualizar_carga_montos` para los montos del ejemplo del HDU son los de RF-05 (F8 = 0,52277431 y los demás de P1) e iguales a los de `calcular_factores`. <br>(2) Una fila con los montos 8 a 19 en cero da `MONTOS_EN_CERO` en esa fila. <br>(3) Una fila de un mercado sin cálculo da `MERCADO_SIN_CALCULO`; un instrumento que no existe, `INSTRUMENTO_NO_EXISTE`; un monto con 9 decimales, un monto negativo y un crédito mayor que la suma dan su código en su columna. <br>(4) La vista previa no escribe nada. <br>(5) `grabar_carga_montos` con un solo error no graba nada (`CARGA_CON_ERRORES`). <br>(6) Grabar guarda montos y factores, crea `cargas_masivas` con tipo `MONTO` y deja origen `ARCHIVO` con su `carga_id`. <br>(7) Cargar dos veces el mismo archivo no duplica nada, y la segunda vez solo actualiza lo que cambió. <br>(8) Una llave de una oficial crea el ajuste y la oficial no cambia. <br>(9) El auditor, el administrador y `anon` no pueden usar las RPC, y la ruta de otra corredora da `ARCHIVO_NO_ENCONTRADO`. <br>(10) La bitácora registra los INSERT y UPDATE, y Realtime manda un número constante de avisos. <br>(11) El caso de borde de D1 del §2.4. | `supabase/pruebas/pruebas_nube.sql` |
| P13-U | Unitarias | (a) El ejemplo de montos pasa `leerCsv` sin errores. <br>(b) Cada columna tiene un valor que rompe su regla y da error en esa misma columna. <br>(c) El encabezado del diálogo de montos es el que exige el lector. <br>(d) Un archivo de factores en «Carga x Monto», y al revés, da error de archivo con el mensaje que indica la carga correcta. <br>(e) Ningún monto pasa por `Number` ni por `parseFloat`. <br>(f) La vista previa une los errores de las dos capas sin repetir pares (fila, columna) y muestra los factores de la base. <br>(g) «Carga x Factor» sigue igual. | `app/src` |
| P13-API | API | Una carga chica de punta a punta como María: vista previa, subida, grabado, recarga sin duplicados y limpieza con Eliminar. Sigue el patrón de las pruebas de API existentes, sin imprimir secretos. | `app/src/api/` |
| Rendimiento | Base (y API si corresponde) | Las metas de C-9, medidas con 10.000 filas ficticias. Si una no se cumple, se reporta como Z antes de seguir. | auditoría |
| Previas | Todas | `npm test`, `db:test` y `test:api` en verde; lint, tipos y build pasan. Si cambia una prueba previa, la auditoría muestra el antes, el después y por qué no queda más débil. | — |
| break-ui | Manual | Vista previa a 375 y 320 px, con 10.000 filas, nombres largos, filas con error y con teclado. | `HU-13_break_ui.md` y capturas |
| M1 a M3 | Manual (usuario) | **Antes de empezar, avísame y espera mi OK.** <br>**M1.** María entra por «Carga x Monto», abre «Ver formato», descarga el ejemplo, lo elige y ve sus factores calculados, iguales a RF-05. **No graba.** <br>**M2.** Elige un archivo con una fila en cero, una de un mercado sin cálculo y un monto mal escrito; cada error aparece en su celda y Grabar queda deshabilitado. <br>**M3.** Graba un archivo chico de filas ficticias, vuelve a cargar el mismo archivo (0 nuevas) y al final **elimina con Eliminar** todo lo que creó. <br>Toma capturas de cada paso. Al final, revisa con SQL de solo lectura que las calificaciones de la nube vuelvan a 10 y que no queden sesiones abiertas. | evidencia |

## 5. Cierre

Escribe la auditoría `HU-13_carga_montos.md` con:
- la trazabilidad de C-1 a C-10 y las respuestas del §2;
- las pruebas con sus números;
- los tiempos;
- el informe de break-ui y las capturas de M1 a M3;
- lo que queda por diseño (registros de `cargas_masivas`, objetos en Storage y la bitácora);
- el estado de la nube, revisado con SQL de solo lectura.

Haz un commit local por paso, con `NUAM-33`.
