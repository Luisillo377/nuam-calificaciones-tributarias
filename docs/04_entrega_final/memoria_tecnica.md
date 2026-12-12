# Memoria técnica · Mantenedor de Calificaciones Tributarias nuam

**Aplicación en producción:** https://nuam-calificaciones-tributarias.vercel.app · **Repositorio:** `Luisillo377/nuam-calificaciones-tributarias` · 12-dic-2026

## 1. Qué es y cómo está armado

El sistema reemplaza las planillas con que cada corredora mantenía sus calificaciones tributarias (factores de la DJ 1949). Lo usan tres perfiles: el analista de una corredora, el auditor y la administradora de la Bolsa. El [manual de usuario](manual_usuario.md) explica su uso.

La aplicación tiene dos piezas:

| Pieza | Tecnología | Dónde corre | Qué hace |
|---|---|---|---|
| **Pantallas** (frontend) | React 19 y Vite 8, escritas en TypeScript | **Vercel** (sitio estático) | Muestra la grilla y los formularios, lee los CSV en el navegador y valida antes de enviar |
| **Datos y reglas** (backend) | **Supabase**: PostgreSQL 17, autenticación, almacenamiento de archivos y una función del servidor | Nube de Supabase (plan gratuito) | Guarda los datos, aplica los permisos de cada perfil, calcula los factores y lleva la bitácora |

No hay un servidor intermedio propio: el navegador habla directo con Supabase. Por eso **la seguridad no depende de las pantallas**, sino de la base de datos:

- **Permisos en cada fila (Row Level Security, RLS).** Las 11 tablas tienen reglas que la base aplica a cada consulta, por ejemplo: «un analista solo ve las oficiales y las filas de su corredora» y «solo el auditor y la administradora leen la bitácora». Aunque alguien llame a la API sin pasar por las pantallas, recibe solo lo que su perfil permite. Son 30 reglas, documentadas en el [inventario del esquema](modelo_datos/inventario_esquema.md).
- **Reglas de negocio en la base.** El cálculo de los factores desde los montos, la suma F8 a F16 ≤ 1 y la llave única de cada calificación se revisan en la base de datos, no solo en la pantalla. La pantalla repite las reglas para avisar antes, pero quien decide es la base.
- **Bitácora inalterable.** Cada alta, cambio o baja de una calificación o de un factor queda registrada automáticamente por un *trigger* (un procedimiento que la base ejecuta sola). Guarda quién, cuándo, el origen y los valores anteriores y nuevos. La tabla solo admite inserciones: `UPDATE`, `DELETE` y `TRUNCATE` están prohibidos por permisos y por un trigger que rechaza el intento con `BITACORA_INALTERABLE`.
- **Números exactos.** Factores y montos se guardan como `NUMERIC(18,8)` y viajan como texto. La aplicación nunca los convierte a número decimal de JavaScript, que redondea (`0,1 + 0,2 = 0,30000000000000004`). Así se cumplen los 8 decimales exactos (RNF-02).

Los diagramas del diseño están en `docs/02_diseno/diagramas/` (componentes: `06_desarrollo_componentes.drawio`; despliegue: `07_fisica_despliegue.drawio`). Los fragmentos de código más importantes, con su ruta y sus líneas, están en la [sección 4.3](informe/seccion_4_3_codigos.md).

## 2. Decisiones clave

Todas las decisiones se registraron con número (D1 a D32), su contexto, las opciones evaluadas y la elegida. Estas son las que más definen el sistema:

| Decisión | Qué se decidió | Por qué |
|---|---|---|
| **D1** | La suma de F8 a F16 no puede superar 1. Los factores calculados desde montos se redondean con el método del **mayor resto**, para que sumen exacto | Lo exige el escenario de la HDU. Sin el mayor resto, tres factores redondeados por separado pueden sumar 1,00000001 |
| **D8** | Un único proyecto Supabase en la nube, sin base local | Un equipo de tres personas comparte los mismos datos y las mismas reglas desde el primer día |
| **D9** | La clave **publicable** de Supabase va en el repositorio; la clave secreta nunca | La publicable es pública por diseño (va en el navegador). La seguridad la da la RLS |
| **D10 y D12** | Cerrar sesión invalida el acceso en la base. **Una sola sesión por cuenta** y cierre tras **30 minutos sin actividad** | En un sistema tributario con bitácora, cada cuenta debe operar desde un solo lugar a la vez |
| **D11** | Consentimiento en el primer ingreso | Ley 19.628: la persona sabe qué se registra de sus acciones |
| **D13** | Se usa el límite de intentos de Supabase, que cuenta por equipo (IP). Al alcanzarlo, la pantalla bloquea el formulario e informa la hora en que se puede volver a intentar | HU-01, escenario 2: protección contra el adivinado de contraseñas, sin bloquear cuentas ajenas |
| **D14** | El **ajuste local**: si una corredora modifica una oficial, se crea su propia versión. La oficial no cambia y las demás corredoras siguen viéndola | RF-08: «la versión de la corredora manda» solo para esa corredora |
| **D16 y D17** | Bitácora consultable por fecha, usuario, acción y corredora. Cada fila muestra la llave de la calificación **vigente en el momento del cambio** | El auditor reconstruye qué pasó aunque la calificación ya no exista o haya cambiado |
| **D19** | Las cuentas las crea la administradora con una función del servidor (Edge Function), que entrega un enlace de activación de un solo uso | Crear usuarios requiere la clave secreta, y esa clave nunca puede llegar al navegador |
| **D27 y D31** | Cargas masivas en dos capas: el navegador lee y valida el CSV, y la base vuelve a validar y graba **todo o nada**. La carga por montos procesa por lotes | Ninguna carga queda a medias. Se aprovecha el mismo cálculo del ingreso manual |
| **D29** | Solo la administradora, con segundo factor, publica, corrige y retira oficiales. Una oficial con ajustes de corredoras no se puede retirar | RNF-01. Retirarla dejaría sin referencia los ajustes de las corredoras |

El registro completo está en `docs/02_decisiones.md`.

## 3. Límites del plan gratuito y cómo se respetan

El proyecto usa el plan gratuito de Supabase. Sus límites condicionaron decisiones concretas:

| Límite | Valor | Cómo se respeta |
|---|---|---|
| **Tamaño de la base** | 0,5 GB (512 MB). Al superarlo, Supabase deja la base en **solo lectura** | La base pesa 357 MB (12-dic), con 228.000 registros de bitácora. El 6-dic, unas pruebas de rendimiento repetidas la llevaron a 716 MB y quedó en solo lectura. Desde entonces se mide el tamaño antes y después de cada prueba pesada |
| **Filas por carga** | Tope del equipo: **3.000 filas** por archivo (D27 adenda 6, D31 adenda 16) | Una carga de 10.000 filas en una sola transacción superaba los tiempos y el espacio temporal del plan. Las dos cargas (factores y montos) tienen el mismo tope, el diálogo «Ver formato» lo anuncia y la base lo vuelve a verificar |
| **Tiempo por consulta** | 8 segundos para los usuarios conectados | Las consultas grandes usan índices diseñados para ellas. Por ejemplo, la página de la bitácora bajó de 175 ms a 12 ms (migración `20261211140000`). Cuando la sesión no es válida, la consulta se corta al inicio en vez de recorrer la tabla |
| **Filas por respuesta de la API** | 1.000 (`max_rows`) | La grilla pagina de a 50 filas. La exportación CSV del auditor lee de a 500, con un tope de 10.000 |

Lo que no cubre el plan gratuito, y queda como recomendación para un uso real: copias de seguridad automáticas con restauración a un punto en el tiempo, más espacio y protección contra contraseñas filtradas (está desactivada en el plan gratuito; la marca el asesor de seguridad de Supabase).

## 4. Despliegue

- **Pantallas.** Vercel publica automáticamente cada cambio que entra a la rama `main`. El sitio se compila con `npm run build` y solo necesita dos variables: la URL del proyecto Supabase y su clave publicable. `app/vercel.json` agrega los encabezados de seguridad: la política de contenido (CSP) solo permite el propio sitio y el Supabase del proyecto, e impide que la página se incruste en otra.
- **Base de datos.** Cada cambio es una **migración** numerada en `supabase/migrations/` (34 al 12-dic). Se aplica con `supabase db push` solo después de la revisión del Tech Lead. Antes de cada aplicación se verifica que no haya sesiones abiertas, y después se corren las pruebas de la base: **220 pruebas** (`npm run db:test`), todas dentro de transacciones que se revierten.
- **Contenedor.** `app/Dockerfile` permite correr las pantallas sin Vercel, con nginx y la misma política de seguridad.
- **Calidad continua.** Cada cambio pasa por un Pull Request revisado. GitHub Actions corre la revisión de dependencias, el análisis de código, la verificación de tipos, **523 pruebas automáticas** y la búsqueda de claves filtradas en todo el historial (gitleaks). Las pruebas contra la API real (`npm run test:api`, 64 pruebas) se corren al cerrar cada historia de usuario.

El paso a paso de instalación y despliegue está en el [README](../../README.md), en las secciones «Paso a paso para empezar» y «Despliegue». El script que crea la base completa desde cero está en [`script_sql/script_bd_nuam.sql`](script_sql/script_bd_nuam.sql).

## 5. Respaldo y restauración

- **Respaldo.** `scripts/respaldo.ps1` descarga los roles, el esquema, los datos y el historial de migraciones. Antes de escribir, comprueba que la carpeta de destino esté excluida del repositorio, porque el respaldo contiene datos personales y credenciales cifradas.
- **Restauración probada el 11-dic-2026.** El respaldo se restauró en un proyecto Supabase aparte, creado solo para la prueba y borrado después. Se comparó con producción:
  - 22 de 26 conteos idénticos: calificaciones, factores, usuarios, reglas de permisos, triggers y migraciones. Las 4 diferencias son actividad posterior al respaldo;
  - definiciones y permisos idénticos;
  - la bitácora siguió rechazando cambios;
  - el cálculo de F8 dio 0,52277431;
  - 209 de 212 pruebas de la base pasaron. Las 3 restantes dependen de un servicio que la copia no tenía activo.
- **Lo que no está en el respaldo** y se configura aparte: la configuración de autenticación, la función del servidor y sus secretos, y los archivos CSV ya subidos.

El procedimiento completo y los resultados están en [`respaldo_restauracion.md`](../03_construccion/respaldo_restauracion.md).

## 6. Dónde está cada cosa

| Documento | Ruta |
|---|---|
| Manual de usuario | [`docs/04_entrega_final/manual_usuario.md`](manual_usuario.md) |
| Modelo de datos e inventario del esquema | [`docs/04_entrega_final/modelo_datos/`](modelo_datos/inventario_esquema.md) |
| Códigos importantes (sección 4.3) | [`docs/04_entrega_final/informe/seccion_4_3_codigos.md`](informe/seccion_4_3_codigos.md) |
| Pruebas (sección 4.4) | [`docs/04_entrega_final/informe/seccion_4_4_pruebas.md`](informe/seccion_4_4_pruebas.md) |
| Recorrido de la demostración | [`docs/04_entrega_final/recorrido_eva3.md`](recorrido_eva3.md) |
| Auditorías por historia de usuario | [`docs/03_construccion/auditorias/`](../03_construccion/auditorias/) |
| Respaldo y restauración | [`docs/03_construccion/respaldo_restauracion.md`](../03_construccion/respaldo_restauracion.md) |
| Plan de pruebas y matriz OWASP | [`docs/02_diseno/pruebas/plan_de_pruebas_y_matriz_owasp.md`](../02_diseno/pruebas/plan_de_pruebas_y_matriz_owasp.md) |
