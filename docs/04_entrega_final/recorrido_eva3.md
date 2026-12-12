# Recorrido en producción para la EVA 3

Guion de la demostración en producción (`https://nuam-calificaciones-tributarias.vercel.app`) con los 4 perfiles. **Lo hace el usuario**: el programador no inicia sesión en producción.

## Antes de empezar

- **Cuentas:** las 4 son ficticias y sus datos de acceso están en `app/.env.test.local`. Paula necesita además su app de segundo factor (TOTP).

  | Perfil | Cuenta | Corredora |
  |---|---|---|
  | Analista | María Pérez | Corredora X |
  | Analista | Andrés | Corredora Y |
  | Auditor | Jorge | — |
  | Administradora | Paula | — |

- **Una sesión por cuenta:** cierra sesión al terminar cada perfil. Si una cuenta queda abierta en otro navegador, el inicio responde «otra sesión» (HU-01).
- **Archivos de prueba:** están en `app/src/dev/csv/` y solo traen datos ficticios.
- **Estado de partida de la nube:** 10 calificaciones. El paso 15 la deja igual.

## Pasos (15)

| # | Perfil | Qué hacer | Qué se ve | HU |
|---|---|---|---|---|
| 1 | María | Iniciar sesión. En la grilla, filtrar por mercado AC, origen y ejercicio, y después Limpiar | Solo las oficiales y las de Corredora X. La columna Origen dice Sistema, Manual o Archivo | HU-01, HU-05, HU-09 |
| 2 | María | **Ingresar calificación** por montos con el ejemplo de la HDU (por ejemplo ADP, ejercicio 2024; M8 192.770.580, M9 64.161.878, M11 111.812.860), cambiar a mano un factor sin que la suma F8–F16 pase de 1, y Grabar | Antes de grabar, F8 = 0,52277431, F9 = 0,17400052 y F11 = 0,30322517. Si la suma pasa de 1, la pantalla no deja grabar | HU-06, HU-07 |
| 3 | María | Seleccionar la oficial **AIG** (secuencia 134636, sin ajuste de Corredora X) y **Modificar** el F8 | Se crea el ajuste de Corredora X (origen Manual). La oficial queda intacta | HU-02, HU-08 |
| 4 | María | Seleccionar la calificación del paso 2, **Copiar**, cambiar la secuencia y Grabar | La copia trae los datos de la original y se graba como nueva | HU-10 |
| 5 | María | **Carga x Factor** → **Ver formato**. Después subir `PRUEBAHU11_fila15.csv` | El diálogo muestra el formato y la regla «Hasta 10 MB y 3.000 filas de datos.». La vista previa marca la fila 15 en su celda y Grabar queda deshabilitado. **Captura:** el diálogo abierto, como `evidencias/HU-11_adenda6_ver_formato_3000.png` | HU-12, HU-11 |
| 6 | María | Subir `PRUEBAHU11_valido.csv` y Grabar | 3 filas «Lista». Las 3 ya existen en la nube, así que se actualizan y no se duplican (0 nuevas) | HU-11 |
| 7 | María | **Carga x Monto** con `PRUEBAHU13_M_mercado.csv` y después con `PRUEBAHU13_M_valido.csv`. Grabar la válida | La fila RF dice «Este mercado no calcula factores desde montos (hoy, solo AC).» y no trae factores. La válida dice «Calculada», con F8 = 0,52277431. **Captura:** la vista previa con la fila RF, como `evidencias/HU-13_mercado_sin_calculo_produccion.png` | HU-13 |
| 8 | María | Cerrar sesión | Vuelve a la pantalla de inicio | HU-01 |
| 9 | Andrés | Iniciar sesión, ver la grilla y cerrar sesión | No ve nada de lo que creó María. En la oficial del paso 3 ve el valor de la Bolsa, no el ajuste | HU-02 |
| 10 | Jorge | Iniciar sesión y abrir **Bitácora**. Filtrar por María y abrir el detalle del paso 3 | Ve quién, cuándo, la acción y el origen, con el valor anterior y el nuevo de F8. No hay botones para editar ni borrar | HU-03 |
| 11 | Jorge | Abrir la grilla, pulsar **Exportar CSV**, abrir el archivo en Excel y cerrar sesión | Ve las oficiales y las de cada corredora, sin botones de ingreso. El aviso dice «Exporta las 10 calificaciones de los filtros aplicados (CSV para Excel).» y se descarga `calificaciones_AC_2025_todos_<fecha>.csv`. En Excel salen las filas en columnas, con Ajuste local Sí/No. Excel muestra 0,6 donde el archivo trae 0,60000000, porque convierte el texto en número | HU-05, HU-15 |
| 12 | Paula | Iniciar sesión con el segundo factor y **Publicar** una oficial ficticia (por ejemplo AIG, ejercicio 2025, secuencia 900020; ninguna corredora la ajusta). Después **Corregir** su F8 | La oficial queda publicada con origen Sistema. La corrección no toca los ajustes de las corredoras | HU-01, HU-14 |
| 13 | Paula | Abrir **Usuarios**: mostrar el formulario **Registrar**, la cuenta desactivada de Camila y **Cerrar sesiones** sobre Jorge. Después seleccionar **solo** la oficial del paso 12, **Retirar** y cerrar sesión. No tocar las 4 oficiales de la nube | El formulario valida el RUT. Camila aparece como desactivada. «Retirar» borra la oficial ficticia (`eliminar_calificacion`): no queda como registro inactivo, desaparece de la grilla y la bitácora guarda su eliminación con la foto completa. Si alguna corredora la hubiera ajustado, la base no la deja retirar (`OFICIAL_CON_AJUSTES`) | HU-04, HU-14 |
| 14 | María | Iniciar sesión, **Eliminar** las 4 calificaciones creadas: la del paso 2, el ajuste de AIG del paso 3, la copia del paso 4 y la de montos del paso 7 y cerrar sesión | Se piden confirmaciones. La grilla vuelve a mostrar solo lo de antes | HU-08 |
| 15 | Programador | Revisar la nube con SQL de solo lectura | Siguen las 10 calificaciones (4 oficiales y 6 de corredoras), las 4 oficiales sin cambios, 0 calificaciones de la secuencia 900020, ninguna sesión abierta y la base no está en solo lectura | — |

## Notas

- **No hay ningún paso de la HU-16**: es Won't, y leer el PDF de la DJ 1948 queda fuera del alcance (D2).
- **Bitácora:** todo lo que se crea y se elimina en el recorrido deja registros en la bitácora, que es inalterable. Son pocos registros y no afectan el límite de tamaño.
- **HU-04:** el paso 13 no registra ni desactiva ninguna cuenta. Si el Tech Lead quiere mostrar el registro completo, hay que usar una cuenta ficticia nueva y desactivarla al final.
