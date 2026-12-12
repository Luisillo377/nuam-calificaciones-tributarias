# Manual de usuario · Mantenedor de Calificaciones Tributarias nuam

**Aplicación:** https://nuam-calificaciones-tributarias.vercel.app

Este manual explica, paso a paso, cómo usar el sistema con cada uno de sus tres perfiles. Los textos entre comillas («…») son los que muestra la aplicación, tal cual aparecen en pantalla.

| Perfil | Persona de ejemplo | Qué hace en el sistema |
|---|---|---|
| **Analista** de una corredora | María Pérez (Corredora X) y Andrés Soto (Corredora Y) | Ingresa, modifica, copia, elimina y carga por archivo las calificaciones de su corredora |
| **Auditor** | Jorge Silva | Consulta todas las calificaciones y la bitácora, y exporta las calificaciones a Excel. No modifica nada |
| **Administradora** de la Bolsa | Paula Díaz | Publica, corrige y retira las calificaciones oficiales, y administra las cuentas de usuario. Entra con segundo factor |

Las cuentas son ficticias. Este manual no incluye correos, contraseñas ni códigos de acceso.

**Marcadores de captura.** Donde dice `[CAPTURA: …]` falta una imagen de pantalla. La tabla de la sección 6 las reúne todas.

---

## 1. Antes de empezar (todos los perfiles)

### 1.1 Activar la cuenta

La administradora registra la cuenta y entrega a la persona un **enlace de activación**.

1. Abre el enlace completo, tal como te lo entregaron.
2. Pulsa **Activar mi cuenta**.
3. Escribe tu **Contraseña nueva** y repítela en **Repite la contraseña**. La pantalla marca qué requisitos se cumplen («Cumple: …») y cuáles faltan («Falta: …»): al menos 12 caracteres, una minúscula, una mayúscula y un número.
4. Pulsa **Guardar contraseña**. Aparece «Cuenta activada. Ya puedes iniciar sesión.»

[CAPTURA: comun_activar_cuenta.png · cualquier perfil nuevo · formulario «Activar cuenta» con los requisitos de la contraseña marcados]

**Mensajes comunes:**
- «Este enlace de activación venció o ya se usó. Pide al administrador que registre tu cuenta de nuevo o que te entregue un enlace nuevo.»
- «Este enlace de activación no es válido. Ábrelo completo, tal como te lo entregó el administrador, o pídele uno nuevo.»
- «Las dos contraseñas no coinciden.»

### 1.2 Iniciar sesión

1. Entra a la aplicación. Verás **Iniciar sesión** y el texto «Ingresa con la cuenta que te asignó el administrador.»
2. Escribe tu **Correo** y tu **Contraseña**. El botón **Mostrar** deja ver la contraseña mientras la escribes.
3. Pulsa **Ingresar**.
4. **Solo la primera vez**, aparece **Antes de comenzar**: explica que tus acciones quedan en una bitácora (Ley 19.628). Marca «Entiendo y acepto el registro de mis acciones» y pulsa **Continuar**.
5. Llegas a **Calificaciones tributarias**.

[CAPTURA: comun_login.png · cualquier perfil · pantalla «Iniciar sesión» vacía]
[CAPTURA: comun_consentimiento.png · cualquier perfil en su primer ingreso · pantalla «Antes de comenzar»]

**Mensajes comunes:**
- «Correo o contraseña incorrectos. Después de varios intentos fallidos el acceso se bloquea por un tiempo.»
- «Por seguridad, bloqueamos temporalmente el inicio de sesión desde este equipo por demasiados intentos. Podrás intentar de nuevo a las HH:MM.»
- «Ya tienes una sesión abierta en [navegador]… Por seguridad solo se permite una sesión a la vez: ciérrala ahí para entrar aquí. Si quedó abierta por error, se cerrará sola tras 30 minutos sin actividad.»
- «Tu cuenta está desactivada. Contacta al administrador de la Bolsa.»

### 1.3 Cerrar sesión y sesión inactiva

- Pulsa **Cerrar sesión**, abajo en el menú lateral, debajo de tu nombre.
- Cada cuenta puede tener **una sola sesión abierta a la vez**.
- Tras **30 minutos sin actividad** la sesión se cierra sola: «Tu sesión se cerró tras 30 minutos sin actividad. Vuelve a ingresar para continuar.»

### 1.4 La grilla de calificaciones

Todos los perfiles parten en **Calificaciones tributarias**:

1. Elige los filtros **Mercado**, **Origen** y **Período comercial**, y pulsa **Buscar**. **Limpiar** vuelve a los filtros iniciales.
2. La grilla muestra 50 filas por página. Abajo dice «Filas 1–50 de N», con los botones **Anterior** y **Siguiente**.
3. La columna **Origen** indica de dónde viene cada calificación. La leyenda «Qué significa el origen» lo explica:
   - **Sistema**: «Versión oficial publicada por la Bolsa.»
   - **Manual**: ingresada por una corredora.
   - **Archivo**: «Cargada desde un archivo CSV.»
   - **Ajuste**: cambio de una corredora sobre la versión oficial. Solo lo ve esa corredora, y la oficial no cambia.
4. Si los filtros no encuentran nada, aparece «No hay registros».
5. En el celular, los filtros se abren con el botón **Filtros**.

---

## 2. Analista de corredora (María)

María ve las calificaciones oficiales de la Bolsa y las de su corredora («Ves la versión oficial de la Bolsa y los ajustes de Corredora X.»). **No ve** las de otras corredoras.

[CAPTURA: analista_grilla.png · María · grilla con filtros AC / Todos / 2025 y la barra de botones del analista]

Los botones del analista son **Ingresar calificación**, **Carga x Factor**, **Carga x Monto**, **Modificar**, **Copiar** y **Eliminar**. Los tres últimos se activan al seleccionar una fila con el círculo de la izquierda. Sin selección, la nota dice «Selecciona una calificación de la grilla.»

### 2.1 Ingresar una calificación por montos

1. Pulsa **Ingresar calificación**.
2. Completa la cabecera:
   - **Mercado**, **Ejercicio** e **Instrumento** (letras y números, hasta 20);
   - **Fecha de pago** (DD-MM-AAAA), **Descripción** y **Secuencia del evento** (número entero mayor que 0);
   - **ISFUT**, y el **Factor de actualización** si corresponde (opcional).
3. En la pestaña **Montos**, escribe los montos de cada columna (por ejemplo, columna 8: 192.770.580; columna 9: 64.161.878; columna 11: 111.812.860).
4. Pulsa **Calcular**. El sistema calcula los factores a 8 decimales: «Calculados por el sistema a 8 decimales. Revisa los valores y pulsa Grabar, o corrígelos en la pestaña Factores.» Con el ejemplo, F8 = 0,52277431, F9 = 0,17400052 y F11 = 0,30322517.
5. Pulsa **Grabar**. Aparece «Calificación grabada · secuencia N» y la nueva fila queda en la grilla con origen **Manual**.

[CAPTURA: analista_ingreso_montos.png · María · formulario con los montos del ejemplo y los factores calculados (F8 0,52277431)]

**Mensajes comunes:**
- «Ya existe una calificación con ese ejercicio, instrumento, fecha de pago y secuencia.»
- «Ya existe una calificación oficial de la Bolsa con ese ejercicio, instrumento, fecha de pago y secuencia. Para ajustarla, selecciónala en la grilla y usa Modificar.»
- «Cambiaste un dato después de calcular: vuelve a pulsar Calcular.»
- «Los montos de las columnas 8 a 19 suman cero: no es posible calcular los factores.»
- «Este mercado no admite el ingreso por montos.»
- «La fecha de pago debe existir y escribirse como DD-MM-AAAA.»
- «Instrumento no inscrito: se agrega al catálogo al grabar.» Es solo un aviso, no un error.

### 2.2 Ingresar una calificación por factores

1. Pulsa **Ingresar calificación** y completa la cabecera como en 2.1.
2. Cambia a la pestaña **Factores** y escribe los factores, de 0 a 1, con coma decimal y hasta 8 decimales.
3. Revisa la línea «Suma de factores 8 a 16 =»: la suma no puede pasar de 1.
4. Pulsa **Grabar**.

**Mensajes comunes:**
- «La suma de los factores 8 a 16 es X y no puede superar 1.»
- «El factor de la columna N debe estar entre 0 y 1, con hasta 8 decimales.»
- «Todos los factores están en cero: ingresa al menos uno.»

[CAPTURA: analista_ingreso_factores_error_suma.png · María · pestaña Factores con la suma de F8 a F16 mayor que 1 y su mensaje]

### 2.3 Modificar una calificación

1. Selecciona la fila en la grilla y pulsa **Modificar**.
2. La llave no se puede cambiar: «La llave (mercado, ejercicio, instrumento, fecha de pago y secuencia) no se modifica.»
3. Cambia los montos o los factores y pulsa **Grabar**. Aparece «Calificación modificada».
4. **Si la fila es una oficial de la Bolsa**, el formulario avisa «Es oficial de la Bolsa: al grabar se creará un ajuste de tu corredora.» Al grabar, la oficial no cambia. Tu corredora pasa a ver su propia versión con la etiqueta **Ajuste**, y las demás corredoras siguen viendo la oficial.

[CAPTURA: analista_ajuste_oficial.png · María · grilla con la oficial AIG y el ajuste de Corredora X (etiqueta Ajuste)]

**Mensajes comunes:**
- «No hay cambios que grabar: modifica algún dato.»
- «Otra persona cambió esta calificación después de que la abriste. Tus cambios no se grabaron: recárgala para ver los datos actuales.»

### 2.4 Copiar una calificación como base

1. Selecciona cualquier fila, también una oficial, y pulsa **Copiar**.
2. El formulario trae los datos de la original: «Copia de [instrumento] · [fecha] · [secuencia]. Se grabará como una calificación nueva de tu corredora.»
3. Cambia lo necesario, al menos la secuencia o la fecha, para que la llave no se repita, y pulsa **Grabar**.

### 2.5 Eliminar una calificación

1. Selecciona una fila **de tu corredora** y pulsa **Eliminar**.
2. Confirma en el diálogo «¿Eliminar esta calificación?» con **Eliminar**.
3. Aparece «Calificación eliminada · secuencia N». La eliminación queda registrada en la bitácora.

- Las oficiales no se pueden eliminar: «Las calificaciones oficiales de la Bolsa no se eliminan.»

[CAPTURA: analista_eliminar_dialogo.png · María · diálogo «¿Eliminar esta calificación?»]

### 2.6 Cargar factores desde un archivo (Carga x Factor)

1. Pulsa **Carga x Factor**.
2. Pulsa **Ver formato** para ver las columnas exigidas, un ejemplo y las reglas («Hasta 10 MB y 3.000 filas de datos.»). El archivo es un CSV separado por punto y coma, como lo guarda Excel en Chile, con este encabezado: EJERCICIO, MERCADO, NEMO, FEC_PAGO, SEC_EVE, DESCRIPCION y F8 a F37.
3. Pulsa **Elegir archivo**. La vista previa muestra cada fila con su estado:
   - **Lista**: la fila está correcta;
   - **Con error: …**: dice qué está mal;
   - **Por revisar**: la base la revisa cuando se corrijan las filas con error.
4. Si todas las filas quedan **Lista** («Listo para grabar: no se encontraron errores.»), pulsa **Grabar**.
5. Aparece «Carga grabada · N nuevas · M actualizadas». Una fila con la misma llave que una calificación existente de tu corredora la actualiza en vez de duplicarla.

[CAPTURA: analista_ver_formato.png · María · diálogo «Formato del archivo» de Carga x Factor]
[CAPTURA: analista_carga_factores_errores.png · María · vista previa de PRUEBAHU11_fila15.csv con filas «Con error»]
[CAPTURA: analista_carga_factores_ok.png · María · vista previa de PRUEBAHU11_valido.csv con 3 filas «Lista» y el mensaje de carga grabada]

**Mensajes comunes:**
- «El archivo debe ser un .csv (separado por punto y coma). Los .xlsx, .txt u otros no se aceptan.»
- «El archivo tiene N filas; el máximo es 3.000.»
- «Corrige las filas marcadas y vuelve a elegir el archivo.»
- «La misma llave ya está en otra fila del archivo.»
- «El instrumento no existe en el catálogo; la carga no crea instrumentos.»
- «La base encontró errores en el archivo; no se grabó nada. Revisa las filas marcadas.»

Nada se graba hasta que pulsas **Grabar**, y si hay un error **no se graba ninguna fila**.

### 2.7 Cargar montos desde un archivo (Carga x Monto)

Funciona igual que la carga de factores, pero el archivo trae los **montos** de la DJ 1948. La base calcula los 30 factores de cada fila con la misma regla del ingreso por montos.

1. Pulsa **Carga x Monto** y, si lo necesitas, **Ver formato**.
2. Pulsa **Elegir archivo**. Mientras la base calcula aparece «Calculando los factores en la base… puede tardar hasta un minuto.» Cada fila correcta queda **Calculada**.
3. Revisa los factores (desliza la tabla hacia los lados) y pulsa **Grabar**.

[CAPTURA: analista_carga_montos_mercado.png · María · vista previa de PRUEBAHU13_M_mercado.csv con la fila RF marcada]
[CAPTURA: analista_carga_montos_ok.png · María · vista previa de PRUEBAHU13_M_valido.csv con las filas «Calculada»]

**Mensajes comunes:**
- «Este mercado no calcula factores desde montos (hoy, solo AC).»
- «El archivo trae factores (columnas F8 a F37), no montos. Para cargar factores ya calculados, usa «Carga x Factor».»
- «El monto M10 no puede ser negativo.» Aparece con la columna que corresponda.

### 2.8 Lo que ve otra corredora (Andrés)

Cada corredora ve solo lo suyo y las oficiales. Andrés Soto, analista de Corredora Y:

1. Inicia sesión y abre la grilla con los mismos filtros que usó María.
2. **No ve** ninguna calificación de Corredora X: ni las que María ingresó, ni las que copió o cargó por archivo.
3. Donde María hizo un ajuste sobre una oficial (por ejemplo AIG, en 2.3), Andrés ve el valor de la Bolsa, con origen **Sistema**, y no el ajuste de María.

La base aplica este aislamiento por sí misma: aunque alguien intentara pedir los datos de otra corredora por fuera de la pantalla, no los recibiría.

[CAPTURA: analista_otra_corredora.png · Andrés · grilla de Corredora Y sin las filas de Corredora X, con la oficial AIG en su valor de la Bolsa]

---

## 3. Auditor (Jorge)

Jorge ve **todas** las calificaciones, las oficiales y las de cada corredora, en modo de solo lectura: «Vista de solo lectura de todas las calificaciones (oficiales y de cada corredora).» Su menú tiene **Calificaciones** y **Bitácora**. No tiene botones para ingresar, modificar ni eliminar.

### 3.1 Consultar las calificaciones

1. En **Calificaciones**, elige los filtros y pulsa **Buscar** (ver 1.4).
2. La columna **Corredora** dice «Bolsa» en las oficiales y el nombre de la corredora en las demás.

[CAPTURA: auditor_grilla.png · Jorge · grilla de solo lectura con la columna Corredora y el botón Exportar CSV]

### 3.2 Exportar a Excel (CSV)

1. Con los filtros aplicados, revisa la nota bajo el botón: «Exporta las 10 calificaciones de los filtros aplicados (CSV para Excel).»
2. Pulsa **Exportar CSV**. Mientras lee aparece «Exportando…». Se descarga un archivo con un nombre como `calificaciones_AC_2025_todos_2026-12-11.csv`.
3. Ábrelo con doble clic en Excel: cada dato queda en su columna, con 41 columnas que incluyen **Ajuste local** (Sí/No) y los factores F8 a F37.

**Nota:** Excel muestra `0,6` donde el archivo trae `0,60000000`, porque convierte el texto en número y omite los ceros finales. El valor es el mismo. Para ver los 8 decimales, da a esas columnas el formato numérico de 8 decimales.

[CAPTURA: auditor_exportar.png · Jorge · aviso «Exporta las 10 calificaciones…» y el archivo descargado]
[CAPTURA: auditor_csv_excel.png · Jorge · el CSV abierto en Excel con las columnas separadas]

**Mensajes comunes:**
- «No hay registros para exportar con los filtros actuales.» El botón queda desactivado.
- «El resultado supera 10.000 filas; acota los filtros para exportar.»
- «Los datos cambiaron mientras se exportaba. Intenta de nuevo.»
- «No se pudo exportar el archivo. Revisa tu conexión e intenta de nuevo.»

### 3.3 Revisar la bitácora

La bitácora registra cada cambio sobre las calificaciones: quién lo hizo, cuándo, la acción y los valores anteriores y nuevos. **Nadie puede modificarla ni borrarla.**

1. Pulsa **Bitácora** en el menú. Al abrir, muestra los últimos 7 días, del más reciente al más antiguo.
2. Usa los filtros **Desde**, **Hasta**, **Usuario**, **Acción** (Creó, Modificó, Eliminó), **Corredora** e **ID de calificación**.
3. Pulsa la flecha (›) al inicio de una fila para ver su detalle. La tabla «Valores anteriores y nuevos» muestra cada campo con su **Valor anterior** y su **Valor nuevo**. La misma flecha lo oculta.

[CAPTURA: auditor_bitacora.png · Jorge · bitácora filtrada por María]
[CAPTURA: auditor_bitacora_detalle.png · Jorge · detalle de una modificación de F8 con el valor anterior y el nuevo]

**Mensajes comunes:**
- «No hay cambios en este rango.»
- «La fecha «Desde» no puede ser posterior a «Hasta».»
- «No se pudo cargar la bitácora. Revisa tu conexión e intenta de nuevo.»

---

## 4. Administradora de la Bolsa (Paula)

Paula administra la versión oficial de la Bolsa («Administras la versión oficial de la Bolsa.») y las cuentas de usuario. Su menú tiene **Calificaciones**, **Bitácora** y **Usuarios**. La bitácora se usa igual que en 3.3. Por seguridad, **siempre entra con segundo factor**.

### 4.1 Entrar con segundo factor

1. Inicia sesión con correo y contraseña (ver 1.2).
2. **La primera vez** aparece **Activa la verificación en dos pasos**:
   - escanea el código QR con una app autenticadora (Google Authenticator, Microsoft Authenticator u otra);
   - si no puedes escanearlo, usa «¿No puedes escanear? Ingresa la clave a mano»;
   - escribe el código de 6 dígitos y pulsa **Activar y continuar**.
3. **Las veces siguientes** aparece **Verificación en dos pasos**: «Ingresa el código de 6 dígitos de tu app autenticadora.» Escríbelo y pulsa **Verificar**.

[CAPTURA: admin_verificacion.png · Paula · pantalla «Verificación en dos pasos» (sin mostrar el QR ni la clave)]

**Mensajes comunes:**
- «El código no es válido o ya expiró. Revisa que la hora de tu teléfono esté sincronizada.»
- «El código expiró. Ingresa el código que muestra ahora tu app autenticadora.»

### 4.2 Publicar una calificación oficial

1. En la grilla, pulsa **Publicar calificación**.
2. Completa el formulario **Publicar calificación oficial** como en 2.1 o 2.2. Solo se aceptan instrumentos inscritos: «Letras y números, hasta 20. Solo instrumentos inscritos.»
3. Pulsa **Publicar**. Aparece «Publicada.», y todas las corredoras ven la nueva oficial con origen **Sistema**.
4. Si una corredora ya tenía una calificación propia con la misma llave, el mensaje dice «Publicada. 1 corredora ya la tenía y la conserva como su ajuste.»

[CAPTURA: admin_publicar.png · Paula · formulario «Publicar calificación oficial» con una oficial ficticia (AIG, 2025, secuencia 900020)]

**Mensajes comunes:**
- «No está en el catálogo: solo se publican instrumentos inscritos.»
- «Ya existe una calificación oficial de la Bolsa con ese ejercicio, instrumento, fecha de pago y secuencia…»

### 4.3 Corregir una calificación oficial

1. Selecciona una oficial en la grilla y pulsa **Corregir**.
2. El formulario **Corregir calificación oficial** avisa: «Corriges la oficial de la Bolsa en el mismo registro: los ajustes de las corredoras no cambian.»
3. Cambia los valores y pulsa **Grabar**. Aparece «Calificación oficial corregida».

- Solo se pueden corregir las oficiales: «Solo se corrigen y retiran las calificaciones oficiales de la Bolsa.»

### 4.4 Retirar una calificación oficial

1. Selecciona la oficial y pulsa **Retirar**.
2. Lee el diálogo «¿Retirar esta calificación oficial?»: «Dejará de verse para todas las corredoras. El retiro no se puede deshacer y queda registrado en la bitácora. Si alguna corredora la ajustó, no se puede retirar.»
3. Confirma con **Retirar**. Aparece «Calificación retirada · secuencia N».

[CAPTURA: admin_retirar_dialogo.png · Paula · diálogo «¿Retirar esta calificación oficial?»]

**Mensaje común:** «No se puede retirar: hay corredoras que la ajustaron.»

### 4.5 Registrar una cuenta

1. Pulsa **Usuarios** en el menú. La pantalla **Usuarios y roles** lista las cuentas, con las activas primero.
2. Pulsa **Registrar usuario** y completa **Nombre completo**, **RUT** (con dígito verificador, por ejemplo 12.345.678-5), **Correo**, **Rol** y, solo si es analista, **Corredora**.
3. Pulsa **Registrar**. El diálogo **Cuenta registrada** muestra el **Enlace de activación**, que «se muestra **una sola vez**».
4. Pulsa **Copiar** («Enlace copiado.») y entrégalo a la persona por un canal seguro.

[CAPTURA: admin_usuarios.png · Paula · lista «Usuarios y roles» con la cuenta desactivada de Camila]
[CAPTURA: admin_registrar.png · Paula · diálogo «Registrar usuario» con datos ficticios, antes de enviar]

**Mensajes comunes:**
- «Ya existe una cuenta con ese correo o ese RUT.»
- «El dígito verificador no corresponde a este RUT.»
- «Un analista debe pertenecer a una corredora.» y «Solo los analistas pertenecen a una corredora.»
- «Revisa los datos marcados: hay campos incompletos o con un formato que no corresponde.»

### 4.6 Desactivar una cuenta y cerrar sus sesiones

- **Desactivar:**
  1. En la fila de la cuenta, pulsa **Desactivar cuenta**.
  2. Confirma en «¿Desactivar la cuenta de [nombre]?». Aparece «La cuenta de [nombre] quedó desactivada.»
  3. La persona ya no puede entrar. Sus calificaciones y su historial no se borran.
- **Cerrar sesiones:** pulsa **Cerrar sesiones** en la fila de la cuenta. Aparece «Se cerró 1 sesión de [nombre].» Sirve, por ejemplo, cuando alguien dejó la sesión abierta en otro equipo.

[CAPTURA: admin_cerrar_sesiones.png · Paula · mensaje «Se cerró 1 sesión de Jorge Silva.»]

**Mensajes comunes:**
- «No puedes desactivar tu propia cuenta.»
- «No se puede desactivar al último administrador activo.»
- «Para cerrar tu propia sesión usa «Cerrar sesión» en el menú.»

---

## 5. Problemas frecuentes

| Qué pasa | Qué hacer |
|---|---|
| «Ya tienes una sesión abierta…» | Cierra la sesión en el otro navegador o equipo. Si no puedes, espera 30 minutos o pide a la administradora que use **Cerrar sesiones** |
| «No se pudo conectar con el servidor. Revisa tu conexión e intenta de nuevo.» | Revisa la conexión a internet y repite |
| El archivo CSV se ve en una sola columna al abrirlo | Ábrelo con doble clic en Excel en español. Si lo editas, guárdalo como «CSV (delimitado por punto y coma)» |
| Excel muestra 0,6 en vez de 0,60000000 | Es solo el formato de Excel: el archivo trae los 8 decimales (ver 3.2) |
| No veo un botón que debería ver | Cada perfil ve solo sus botones. Revisa con qué cuenta entraste: tu nombre y tu perfil aparecen abajo en el menú |

---

## 6. Capturas pendientes

Todas las capturas van en `docs/04_entrega_final/capturas/`, con el nombre indicado. Deben tomarse en producción con las cuentas ficticias, y **no deben mostrar** correos, contraseñas, el código QR ni la clave del segundo factor.

### Auditor → Cerda

| # | Archivo | Qué mostrar | Sección |
|---|---|---|---|
| 1 | `auditor_grilla.png` | Grilla de solo lectura con la columna Corredora y el botón Exportar CSV | 3.1 |
| 2 | `auditor_exportar.png` | Aviso «Exporta las 10 calificaciones…» y el archivo descargado | 3.2 |
| 3 | `auditor_csv_excel.png` | El CSV abierto en Excel con las columnas separadas | 3.2 |
| 4 | `auditor_bitacora.png` | Bitácora filtrada por María | 3.3 |
| 5 | `auditor_bitacora_detalle.png` | Detalle de una modificación de F8 con el valor anterior y el nuevo | 3.3 |

Las capturas 1 a 3 pueden partir de las evidencias M1 a M3 de la HU-15 (`docs/03_construccion/auditorias/evidencias/HU-15_M*.png`).

### Soto → Andrés (analista de Corredora Y)

| # | Archivo | Qué mostrar | Sección |
|---|---|---|---|
| 6 | `analista_otra_corredora.png` | Grilla de Corredora Y sin las filas de Corredora X, con la oficial AIG en su valor de la Bolsa | 2.8 |

Conviene tomarla justo después de que María haga su ajuste sobre AIG (2.3), para que se note la diferencia.

### Luis → María (analista)

| # | Archivo | Qué mostrar | Sección |
|---|---|---|---|
| 7 | `comun_login.png` | Pantalla «Iniciar sesión» vacía | 1.2 |
| 8 | `comun_consentimiento.png` | Pantalla «Antes de comenzar» (primer ingreso) | 1.2 |
| 9 | `comun_activar_cuenta.png` | Formulario «Activar cuenta» con los requisitos marcados | 1.1 |
| 10 | `analista_grilla.png` | Grilla con filtros AC / Todos / 2025 y los botones del analista | 2 |
| 11 | `analista_ingreso_montos.png` | Ingreso por montos con el ejemplo y F8 0,52277431 | 2.1 |
| 12 | `analista_ingreso_factores_error_suma.png` | Pestaña Factores con la suma de F8 a F16 mayor que 1 | 2.2 |
| 13 | `analista_ajuste_oficial.png` | La oficial AIG y el ajuste de Corredora X (etiqueta Ajuste) | 2.3 |
| 14 | `analista_eliminar_dialogo.png` | Diálogo «¿Eliminar esta calificación?» | 2.5 |
| 15 | `analista_ver_formato.png` | Diálogo «Formato del archivo» de Carga x Factor | 2.6 |
| 16 | `analista_carga_factores_errores.png` | Vista previa de `PRUEBAHU11_fila15.csv` con filas «Con error» | 2.6 |
| 17 | `analista_carga_factores_ok.png` | Vista previa de `PRUEBAHU11_valido.csv` con 3 filas «Lista» y la carga grabada | 2.6 |
| 18 | `analista_carga_montos_mercado.png` | Vista previa de `PRUEBAHU13_M_mercado.csv` con la fila RF marcada | 2.7 |
| 19 | `analista_carga_montos_ok.png` | Vista previa de `PRUEBAHU13_M_valido.csv` con las filas «Calculada» | 2.7 |

La captura 9 necesita una cuenta recién registrada; se puede tomar al registrar una cuenta de prueba en 4.5.

### Luis → Paula (administradora)

| # | Archivo | Qué mostrar | Sección |
|---|---|---|---|
| 20 | `admin_verificacion.png` | Pantalla «Verificación en dos pasos», sin el QR ni la clave | 4.1 |
| 21 | `admin_publicar.png` | Formulario «Publicar calificación oficial» con AIG, 2025, secuencia 900020 | 4.2 |
| 22 | `admin_retirar_dialogo.png` | Diálogo «¿Retirar esta calificación oficial?» | 4.4 |
| 23 | `admin_usuarios.png` | Lista «Usuarios y roles» con la cuenta desactivada de Camila | 4.5 |
| 24 | `admin_registrar.png` | Diálogo «Registrar usuario» con datos ficticios, antes de enviar | 4.5 |
| 25 | `admin_cerrar_sesiones.png` | Mensaje «Se cerró 1 sesión de Jorge Silva.» | 4.6 |

**Total: 25 capturas:**
- 5 del auditor;
- 1 de Andrés;
- 13 de María, incluidas las comunes;
- 6 de Paula.

Si se publica una oficial de prueba (captura 21), hay que retirarla al terminar (captura 22) para dejar la nube como estaba: 10 calificaciones, 4 de ellas oficiales.
