# Guion · M1 a M3 de la HU-14 (NUAM-34)

| Campo | Valor |
|---|---|
| Base | Encargo HU-14 §4 (M1 a M3) · D29 P-8 (datos ficticios) · adenda 4 de D29 |
| Datos | **AIG · Acciones · ejercicio 2025 · fecha 30-09-2025 · secuencia 900020** (ficticio). No se tocan las 4 oficiales que ya existen (ids 41 a 44) |
| Personas | **Paula** (administradora, con segundo factor) · **María** (analista, corredora X) · **Andrés** (analista, corredora Y) |
| Entorno | Navegador integrado, `http://localhost:5173` contra la nube |
| Estado | **Aprobado.** C-1 resuelta por el Tech Lead en la adenda 5 de D29, que también corrige la fila M2 del encargo (§1) |

## Reglas

- **El usuario** inicia cada sesión en la pantalla de inicio, con el segundo factor de Paula. **El programador** navega, hace los clics, cierra las sesiones y toma las capturas.
- El programador no lee `.env.test.local`, no escribe contraseñas ni códigos y no usa tokens ni `service_role`.
- Si una pantalla pide contraseña o código, el programador se detiene y se lo pide al usuario. Ninguna captura muestra una contraseña ni un código.
- Las capturas se guardan en `evidencias/HU-14_M*.jpg`. Antes de commitearlas se corre gitleaks.

## 0. Antes de empezar (SQL de solo lectura, 4-dic)

10 calificaciones · `auth.sessions` = 0 · 0 filas con la secuencia 900020 · bitácora = **60.612** · las oficiales 41 a 44 con `modificado_en` nulo.

## 1. Contradicción reportada y resuelta

| # | Qué decía el encargo | Problema | Decisión del TL (adenda 5 de D29) |
|---|---|---|---|
| C-1 | M1 publica F8 = 0,6 y **F11 = 0,4**. En M2, Paula corrige **solo F8 = 0,7** | La suma de los factores 8 a 16 queda en 1,1. La regla de la HU-07 (F-5) deshabilita Grabar con «La suma de los factores 8 a 16 supera 1: corrígela para grabar.», y la base también la rechaza. Con ese guion, M2 no se puede completar | **Aceptada.** Paula corrige **F8 = 0,7 y F11 = 0,3** (suma 1,0), igual que P14-C (b) (`publicacion.apitest.ts:204`), y Andrés ve la oficial con esos dos valores. El ajuste de María queda con **F8 = 0,5 y F11 = 0,4** (suma 0,9) |

## 2. Pasos

| Paso | Quién inicia sesión | Qué se hace | Qué debe verse | Captura |
|---|---|---|---|---|
| **M1.1** | Paula (usuario, con segundo factor) | Grilla → «Publicar calificación» → Acciones, 2025, AIG, 30-09-2025, secuencia 900020, una descripción ficticia → pestaña Factores: F8 = 0,60000000 y F11 = 0,40000000 | El botón dice **«Publicar»** y la nota «Listo para publicar los factores.» (W-3) | `HU-14_M1_1_formulario_publicar.jpg` |
| **M1.2** | Paula | Publicar | Vuelve a la grilla con **«Publicada.»** (ninguna corredora la tenía: 0 vinculadas) | `HU-14_M1_2_publicada.jpg` |
| **M1.3** | María (usuario) | Grilla filtrada por AIG | La fila 30-09-2025 · 900020 aparece como **«Sistema»** | `HU-14_M1_3_maria_ve_sistema.jpg` |
| **M2.1** | María | Selecciona la fila → Modificar → F8 = 0,50000000 → Grabar | Se crea su ajuste: la grilla muestra **«Manual» + «Ajuste»** con F8 = 0,5 y F11 = 0,4 | `HU-14_M2_1_maria_ajuste.jpg` |
| **M2.2** | Paula | Selecciona la oficial → **Corregir** → **F8 = 0,70000000 y F11 = 0,30000000** (C-1) → **Grabar** | El botón dice «Grabar» (W-3), y la grilla dice «Calificación oficial corregida · secuencia 900020» | `HU-14_M2_2_paula_corrige.jpg` |
| **M2.3** | María | Grilla filtrada por AIG | Sigue viendo su ajuste con **F8 = 0,5 y F11 = 0,4** («Manual» + «Ajuste»): la corrección no lo tocó (T2) | `HU-14_M2_3_maria_ajuste_intacto.jpg` |
| **M2.4** | Andrés (usuario) | Grilla filtrada por AIG | Ve la oficial con **F8 = 0,7 y F11 = 0,3**, como «Sistema» | `HU-14_M2_4_andres_oficial_corregida.jpg` |
| **M2.5** | Paula | Selecciona la oficial → Retirar → confirma en el diálogo | **«No se puede retirar: hay corredoras que la ajustaron.»**; la fila sigue en la grilla | `HU-14_M2_5_retirar_con_ajustes.jpg` |
| **M3.1** | María | Grilla | **No** ve Corregir, Retirar ni «Publicar calificación»; ve sus botones de analista | `HU-14_M3_1_maria_sin_botones_admin.jpg` |
| **M3.2** | María | Selecciona su ajuste → Eliminar → confirma | El ajuste desaparece y vuelve a verse la oficial como «Sistema» | `HU-14_M3_2_maria_elimina_ajuste.jpg` |
| **M3.3** | Paula | Selecciona la oficial → Retirar → confirma | «Calificación retirada · secuencia 900020»; la fila ya no está | `HU-14_M3_3_paula_retira.jpg` |
| **Cierre** | — | Cada persona cierra su sesión al terminar su parte | — | — |

## 3. Al terminar (SQL de solo lectura)

Se espera:

- **10 calificaciones**;
- **0 filas** con la secuencia 900020;
- `auth.sessions` = 0 y `sesiones_actividad` = 0;
- las oficiales 41 a 44 con `modificado_en` nulo;
- en la bitácora, las trazas nuevas de AIG 900020, en este orden:
  1. INSERT de la oficial (M1.2);
  2. INSERT del ajuste (M2.1);
  3. UPDATE de la oficial (M2.2);
  4. DELETE del ajuste (M3.2);
  5. DELETE de la oficial (M3.3).

M2.5 no deja traza, porque el retiro se rechaza antes de borrar. El conteo exacto de la bitácora se anota en la auditoría.

Si algo falla a mitad de camino, no se borra nada por SQL. La limpieza se hace por la pantalla: María elimina su ajuste y Paula retira la oficial. Si eso no alcanza, se reporta al TL.
