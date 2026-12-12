# Manual de usuario · Mantenedor de Calificaciones Tributarias nuam

**Aplicación:** https://nuam-calificaciones-tributarias.vercel.app

Este manual explica, paso a paso, cómo usar el sistema con cada uno de sus tres perfiles. Los textos entre comillas («…») son los que muestra la aplicación, tal cual aparecen en pantalla.

| Perfil | Persona de ejemplo | Qué hace en el sistema |
|---|---|---|
| **Analista** de una corredora | María Pérez (Corredora X) y Andrés Soto (Corredora Y) | Ingresa, modifica, copia, elimina y carga por archivo las calificaciones de su corredora |
| **Auditor** | Jorge Silva | Consulta todas las calificaciones y la bitácora, y exporta las calificaciones a Excel. No modifica nada |
| **Administradora** de la Bolsa | Paula Díaz | Publica, corrige y retira las calificaciones oficiales, y administra las cuentas de usuario. Entra con segundo factor |

Las cuentas son ficticias. Este manual no incluye correos, contraseñas ni códigos de acceso.

**Capturas.** Las imágenes son de la aplicación en producción y muestran datos de prueba ficticios. Casi todas se tomaron durante las pruebas de cada historia de usuario; la sección 6 dice de dónde sale cada una.

---

## 1. Antes de empezar (todos los perfiles)

### 1.1 Activar la cuenta

La administradora registra la cuenta y entrega a la persona un **enlace de activación**.

1. Abre el enlace completo, tal como te lo entregaron.
2. Pulsa **Activar mi cuenta**.
3. Escribe tu **Contraseña nueva** y repítela en **Repite la contraseña**. La pantalla marca qué requisitos se cumplen («Cumple: …») y cuáles faltan («Falta: …»): al menos 12 caracteres, una minúscula, una mayúscula y un número.
4. Pulsa **Guardar contraseña**. Aparece «Cuenta activada. Ya puedes iniciar sesión.»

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

![Pantalla «Iniciar sesión».](capturas/comun_login.png)
*Pantalla «Iniciar sesión».*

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

![La grilla de María con sus botones, después de grabar una carga por montos.](capturas/analista_grilla.jpg)
*La grilla de María con sus botones, después de grabar una carga por montos.*

Los botones del analista son **Ingresar calificación**, **Carga x Factor**, **Carga x Monto**, **Modificar**, **Copiar** y **Eliminar**. Los tres últimos se activan al seleccionar una fila con el círculo de la izquierda. Sin selección, la nota dice «Selecciona una calificación de la grilla.»

### 2.1 Ingresar una calificación por montos

1. Pulsa **Ingresar calificación**.
2. Completa la cabecera:
   - **Mercado**, **Ejercicio** e **Instrumento** (letras y números, hasta 20);
   - **Fecha de pago** (DD-MM-AAAA), **Descripción** y **Secuencia del evento** (número entero mayor que 0). Si el instrumento no está inscrito, la secuencia la asigna el sistema al grabar: «Se asigna al grabar», mayor que 10.000 y sin repetirse;
   - **ISFUT**, y el **Factor de actualización** si corresponde (opcional).
3. En la pestaña **Montos**, escribe los montos de cada columna (por ejemplo, columna 8: 192.770.580; columna 9: 64.161.878; columna 11: 111.812.860).
4. Pulsa **Calcular**. El sistema calcula los factores a 8 decimales: «Calculados por el sistema a 8 decimales. Revisa los valores y pulsa Grabar, o corrígelos en la pestaña Factores.» Con el ejemplo, F8 = 0,52277431, F9 = 0,17400052 y F11 = 0,30322517.
5. Pulsa **Grabar**. Aparece «Calificación grabada · secuencia N» y la nueva fila queda en la grilla con origen **Manual**.

![Los factores que calculó el sistema desde los montos del ejemplo (F8 = 0,52277431), revisados en la pestaña Factores.](capturas/analista_ingreso_montos.jpg)
*Los factores que calculó el sistema desde los montos del ejemplo (F8 = 0,52277431), revisados en la pestaña Factores.*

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

![La suma de F8 a F16 supera 1: el aviso se pone rojo y Grabar se desactiva.](capturas/analista_ingreso_factores_error_suma.jpg)
*La suma de F8 a F16 supera 1: el aviso se pone rojo y Grabar se desactiva.*

### 2.3 Modificar una calificación

1. Selecciona la fila en la grilla y pulsa **Modificar**.
2. La llave no se puede cambiar: «La llave (mercado, ejercicio, instrumento, fecha de pago y secuencia) no se modifica.»
3. Cambia los montos o los factores y pulsa **Grabar**. Aparece «Calificación modificada».
4. **Si la fila es una oficial de la Bolsa**, el formulario avisa «Es oficial de la Bolsa: al grabar se creará un ajuste de tu corredora.» Al grabar, la oficial no cambia. Tu corredora pasa a ver su propia versión con la etiqueta **Ajuste**, y las demás corredoras siguen viendo la oficial.

![Las filas con la etiqueta Ajuste son versiones de Corredora X sobre una oficial de la Bolsa.](capturas/analista_ajuste_oficial.jpg)
*Las filas con la etiqueta Ajuste son versiones de Corredora X sobre una oficial de la Bolsa.*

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

![Diálogo «¿Eliminar esta calificación?».](capturas/analista_eliminar_dialogo.jpg)
*Diálogo «¿Eliminar esta calificación?».*

### 2.6 Cargar factores desde un archivo (Carga x Factor)

1. Pulsa **Carga x Factor**.
2. Pulsa **Ver formato** para ver las columnas exigidas, un ejemplo y las reglas («Hasta 10 MB y 3.000 filas de datos.»). El archivo es un CSV separado por punto y coma, como lo guarda Excel en Chile, con este encabezado: EJERCICIO, MERCADO, NEMO, FEC_PAGO, SEC_EVE, DESCRIPCION y F8 a F37.
3. Pulsa **Elegir archivo**. La vista previa muestra cada fila con su estado:
   - **Lista**: la fila está correcta;
   - **Con error: …**: dice qué está mal;
   - **Por revisar**: la base la revisa cuando se corrijan las filas con error.
4. Si todas las filas quedan **Lista** («Listo para grabar: no se encontraron errores.»), pulsa **Grabar**.
5. Aparece «Carga grabada · N nuevas · M actualizadas». Una fila con la misma llave que una calificación existente de tu corredora la actualiza en vez de duplicarla.

![Las reglas del archivo, en el diálogo «Ver formato».](capturas/analista_ver_formato.png)
*Las reglas del archivo, en el diálogo «Ver formato».*
![La vista previa marca la fila 15, cuya fecha de pago no existe (31-02-2025), y no deja grabar.](capturas/analista_carga_factores_errores.jpg)
*La vista previa marca la fila 15, cuya fecha de pago no existe (31-02-2025), y no deja grabar.*
![Vista previa de PRUEBAHU11_valido.csv: 3 filas «Lista», 0 con errores y «Listo para grabar». Nada se graba hasta pulsar Grabar.](capturas/analista_carga_factores_ok.png)
*Vista previa de PRUEBAHU11_valido.csv: 3 filas «Lista», 0 con errores y «Listo para grabar». Nada se graba hasta pulsar Grabar.*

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

![Una fila del mercado RF, que no calcula factores desde montos, queda «Con error».](capturas/analista_carga_montos_mercado.png)
*Una fila del mercado RF, que no calcula factores desde montos, queda «Con error».*
![Carga por montos de 150 filas sin errores: cada fila muestra el monto y el factor que calculó la base.](capturas/analista_carga_montos_ok.jpg)
*Carga por montos de 150 filas sin errores: cada fila muestra el monto y el factor que calculó la base.*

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

![Andrés (Corredora Y) ve solo las oficiales, con origen Sistema: ninguna fila de Corredora X.](capturas/analista_otra_corredora.jpg)
*Andrés (Corredora Y) ve solo las oficiales, con origen Sistema: ninguna fila de Corredora X.*

---

## 3. Auditor (Jorge)

Jorge ve **todas** las calificaciones, las oficiales y las de cada corredora, en modo de solo lectura: «Vista de solo lectura de todas las calificaciones (oficiales y de cada corredora).» Su menú tiene **Calificaciones** y **Bitácora**. No tiene botones para ingresar, modificar ni eliminar.

### 3.1 Consultar las calificaciones

1. En **Calificaciones**, elige los filtros y pulsa **Buscar** (ver 1.4).
2. La columna **Corredora** dice «Bolsa» en las oficiales y el nombre de la corredora en las demás.

![Jorge ve las calificaciones de todas las corredoras, con la columna Corredora y el botón Exportar CSV.](capturas/auditor_grilla.png)
*Jorge ve las calificaciones de todas las corredoras, con la columna Corredora y el botón Exportar CSV.*

### 3.2 Exportar a Excel (CSV)

1. Con los filtros aplicados, revisa la nota bajo el botón: «Exporta las 10 calificaciones de los filtros aplicados (CSV para Excel).»
2. Pulsa **Exportar CSV**. Mientras lee aparece «Exportando…». Se descarga un archivo con un nombre como `calificaciones_AC_2025_todos_2026-12-11.csv`.
3. Ábrelo con doble clic en Excel: cada dato queda en su columna, con 41 columnas que incluyen **Ajuste local** (Sí/No) y los factores F8 a F37.

**Nota:** Excel muestra `0,6` donde el archivo trae `0,60000000`, porque convierte el texto en número y omite los ceros finales. El valor es el mismo. Para ver los 8 decimales, da a esas columnas el formato numérico de 8 decimales.

![Aviso con el número de calificaciones que se exportan y el archivo descargado.](capturas/auditor_exportar.png)
*Aviso con el número de calificaciones que se exportan y el archivo descargado.*
![El CSV abierto en Excel: cada dato en su columna.](capturas/auditor_csv_excel.png)
*El CSV abierto en Excel: cada dato en su columna.*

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

![La bitácora de los últimos 7 días, del cambio más reciente al más antiguo.](capturas/auditor_bitacora.jpg)
*La bitácora de los últimos 7 días, del cambio más reciente al más antiguo.*
![El detalle de un registro: cada campo con su valor anterior y su valor nuevo. En una creación, el valor anterior aparece como «—».](capturas/auditor_bitacora_detalle.png)
*El detalle de un registro: cada campo con su valor anterior y su valor nuevo. En una creación, el valor anterior aparece como «—».*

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

![Pantalla «Verificación en dos pasos»: Paula escribe el código de 6 dígitos de su app autenticadora.](capturas/admin_verificacion.png)
*Pantalla «Verificación en dos pasos»: Paula escribe el código de 6 dígitos de su app autenticadora.*

**Mensajes comunes:**
- «El código no es válido o ya expiró. Revisa que la hora de tu teléfono esté sincronizada.»
- «El código expiró. Ingresa el código que muestra ahora tu app autenticadora.»

### 4.2 Publicar una calificación oficial

1. En la grilla, pulsa **Publicar calificación**.
2. Completa el formulario **Publicar calificación oficial** como en 2.1 o 2.2. Solo se aceptan instrumentos inscritos: «Letras y números, hasta 20. Solo instrumentos inscritos.»
3. Pulsa **Publicar**. Aparece «Publicada.», y todas las corredoras ven la nueva oficial con origen **Sistema**.
4. Si una corredora ya tenía una calificación propia con la misma llave, el mensaje dice «Publicada. 1 corredora ya la tenía y la conserva como su ajuste.»

![Formulario «Publicar calificación oficial», con la suma de F8 a F16 igual a 1.](capturas/admin_publicar.jpg)
*Formulario «Publicar calificación oficial», con la suma de F8 a F16 igual a 1.*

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

![Diálogo «¿Retirar esta calificación oficial?» con el mensaje que aparece cuando una corredora la ajustó.](capturas/admin_retirar_dialogo.jpg)
*Diálogo «¿Retirar esta calificación oficial?» con el mensaje que aparece cuando una corredora la ajustó.*

**Mensaje común:** «No se puede retirar: hay corredoras que la ajustaron.»

### 4.5 Registrar una cuenta

1. Pulsa **Usuarios** en el menú. La pantalla **Usuarios y roles** lista las cuentas, con las activas primero.
2. Pulsa **Registrar usuario** y completa **Nombre completo**, **RUT** (con dígito verificador, por ejemplo 12.345.678-5), **Correo**, **Rol** y, solo si es analista, **Corredora**.
3. Pulsa **Registrar**. El diálogo **Cuenta registrada** muestra el **Enlace de activación**, que «se muestra **una sola vez**».
4. Pulsa **Copiar** («Enlace copiado.») y entrégalo a la persona por un canal seguro.

![La lista «Usuarios y roles» con la cuenta de Camila desactivada. La columna de correos se tapó para este manual.](capturas/admin_usuarios.png)
*La lista «Usuarios y roles» con la cuenta de Camila desactivada. La columna de correos se tapó para este manual.*

![Diálogo «Registrar usuario» con datos ficticios, antes de pulsar Registrar.](capturas/admin_registrar.png)
*Diálogo «Registrar usuario» con datos ficticios, antes de pulsar Registrar.*

**Cómo se valida el RUT.** El RUT debe tener su dígito verificador correcto, calculado con el módulo 11, y no puede repetirse entre cuentas. Se revisa en tres lugares, así que un RUT malo no entra aunque alguien se salte la pantalla:
- **en el navegador**, mientras se escribe, para avisar antes de enviar;
- **en la función del servidor** que crea la cuenta (`admin-crear-usuario`), con la misma regla;
- **en la base de datos**, con la restricción `CHECK ck_usuarios_rut` para el dígito verificador y una restricción de valor único en la columna `rut`.

Si el RUT ya existe, la función no deja nada a medias: borra la cuenta que alcanzó a crear en la autenticación.

**Mensajes comunes:**
- «El dígito verificador no corresponde a este RUT.»
- «Ya existe una cuenta con ese correo o ese RUT.»
- «Un analista debe pertenecer a una corredora.» y «Solo los analistas pertenecen a una corredora.»
- «Revisa los datos marcados: hay campos incompletos o con un formato que no corresponde.»

### 4.6 Desactivar una cuenta y cerrar sus sesiones

- **Desactivar:**
  1. En la fila de la cuenta, pulsa **Desactivar**.
  2. Confirma en «¿Desactivar la cuenta de [nombre]?» con **Desactivar cuenta**. Aparece «La cuenta de [nombre] quedó desactivada.»
  3. La persona ya no puede entrar. Sus calificaciones y su historial no se borran.
- **Cerrar sesiones:** pulsa **Cerrar sesiones** en la fila de la cuenta. Aparece «Se cerró 1 sesión de [nombre].» Sirve, por ejemplo, cuando alguien dejó la sesión abierta en otro equipo.

![Mensaje después de pulsar «Cerrar sesiones» en la fila de Andrés.](capturas/admin_cerrar_sesiones.png)
*Mensaje después de pulsar «Cerrar sesiones» en la fila de Andrés.*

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

## 6. Capturas

Las capturas están en `docs/04_entrega_final/capturas/`. Todas son de producción. 19 salen de las evidencias de las auditorías (`docs/03_construccion/auditorias/evidencias/`) y 4 se tomaron el 12-dic para este manual. Se descartaron las que mostraban una versión anterior de la pantalla, por ejemplo «Hasta 10.000 filas» o la barra del analista sin «Carga x Monto».

### Origen de cada captura

| Captura | Evidencia de origen | Ajuste |
|---|---|---|
| `auditor_grilla.png` | `HU-15_M1_grilla_auditor.png` | — |
| `auditor_exportar.png` | `HU-15_M2_exportar_csv.png` | — |
| `auditor_csv_excel.png` | `HU-15_M3_csv_en_excel.png` | — |
| `auditor_bitacora.jpg` | `HU-03_bitacora_500_post_push_auditor.jpg` | — |
| `auditor_bitacora_detalle.png` | `HU-04_M2_7_bitacora_camila.png` | — |
| `analista_otra_corredora.jpg` | `HU-14_M2_4b_andres_ve_sistema.jpg` | Recortada arriba: la barra de botones era anterior a «Carga x Monto» |
| `analista_grilla.jpg` | `HU-13_Z13_2_carga_normal_grabada.jpg` | — |
| `analista_ingreso_montos.jpg` | `HU-07_M3_2_maria_corregir_factores.jpg` | — |
| `analista_ingreso_factores_error_suma.jpg` | `HU-07_M2_1_maria_suma_excede.jpg` | — |
| `analista_ajuste_oficial.jpg` | `HU-14_M2_1_maria_ajuste.jpg` | — |
| `analista_eliminar_dialogo.jpg` | `HU-14_M3_2a_dialogo_eliminar_ajuste.jpg` | Recortada al diálogo, por la misma barra de botones |
| `analista_ver_formato.png` | `HU-11_adenda6_ver_formato_3000.png` | — |
| `analista_carga_factores_errores.jpg` | `HU-11_M2_maria_fila15_fec_pago.jpg` | — |
| `analista_carga_montos_mercado.png` | `HU-13_mercado_sin_calculo_produccion.png` | — |
| `analista_carga_montos_ok.jpg` | `HU-13_Z13_1_carga_normal_vista_previa.jpg` | — |
| `admin_publicar.jpg` | `HU-14_M1_1_formulario_publicar.jpg` | — |
| `admin_retirar_dialogo.jpg` | `HU-14_M2_5_retirar_con_ajustes.jpg` | — |
| `admin_usuarios.png` | `HU-04_M2_4_camila_desactivada.png` | Se tapó la columna Correo |
| `admin_cerrar_sesiones.png` | `HU-04_M2_6_cerrar_sesiones_andres.png` | — |

**Sin captura, a propósito:** activar la cuenta (1.1) y la pantalla de consentimiento (1.2). Las dos exigen una cuenta recién creada, y para no escribir en producción se describen solo con texto.

### Tomadas en producción el 12-dic-2026 para este manual

| Captura | Qué muestra | Sección |
|---|---|---|
| `comun_login.png` | Pantalla «Iniciar sesión» | 1.2 |
| `analista_carga_factores_ok.png` | Vista previa de `PRUEBAHU11_valido.csv`, sin grabar | 2.6 |
| `admin_verificacion.png` | Pantalla «Verificación en dos pasos», sin el QR ni la clave | 4.1 |
| `admin_registrar.png` | Diálogo «Registrar usuario» con datos ficticios, sin enviar | 4.5 |

No falta ninguna captura.
