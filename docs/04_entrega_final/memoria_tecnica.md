# Memoria técnica · Mantenedor de Calificaciones Tributarias nuam

**Aplicación en producción:** https://nuam-calificaciones-tributarias.vercel.app · **Repositorio:** `Luisillo377/nuam-calificaciones-tributarias` · 12-dic-2026

## 1. Qué es y cómo está armado

El sistema reemplaza las planillas con que cada corredora mantenía sus calificaciones tributarias (factores de la DJ 1949). Lo usan tres perfiles: el analista de una corredora, el auditor y la administradora de la Bolsa. Su uso se explica en el [manual de usuario](manual_usuario.md). La aplicación tiene dos piezas:

- **Pantallas (frontend):** React 19 y Vite 8, escritas en TypeScript y publicadas como sitio estático en **Vercel**. Muestran la grilla y los formularios, leen los CSV en el navegador y validan antes de enviar.
- **Datos y reglas (backend):** **Supabase** en la nube, plan gratuito: PostgreSQL 17, autenticación, almacenamiento de archivos y una función del servidor. Guarda los datos, aplica los permisos de cada perfil, calcula los factores y lleva la bitácora.

No hay un servidor intermedio propio: el navegador habla directo con Supabase. Por eso **la seguridad no depende de las pantallas, sino de la base de datos**:

- **Permisos en cada fila (Row Level Security, RLS).** Las 11 tablas tienen reglas que la base aplica a cada consulta, por ejemplo: «un analista solo ve las oficiales y las filas de su corredora». Aunque alguien llame a la API sin pasar por las pantallas, recibe solo lo que su perfil permite. Las 30 reglas están en el [inventario del esquema](modelo_datos/inventario_esquema.md).
- **Reglas de negocio en la base.** El cálculo de los factores desde los montos, la suma F8 a F16 ≤ 1 y la llave única se revisan en la base. La pantalla repite las reglas para avisar antes, pero quien decide es la base.
- **Bitácora inalterable.** Cada alta, cambio o baja de una calificación o de un factor queda registrada por un *trigger* (un procedimiento que la base ejecuta sola), con quién, cuándo, el origen y los valores anteriores y nuevos. La tabla solo admite inserciones: `UPDATE`, `DELETE` y `TRUNCATE` están prohibidos por permisos y por un trigger que responde `BITACORA_INALTERABLE`.
- **Números exactos.** Factores y montos se guardan como `NUMERIC(18,8)` y viajan como texto. Nunca pasan por los decimales de JavaScript, que redondean (`0,1 + 0,2 = 0,30000000000000004`). Así se cumplen los 8 decimales exactos (RNF-02).

Los diagramas están en `docs/02_diseno/diagramas/`; los de componentes y despliegue son `06_desarrollo_componentes` y `07_fisica_despliegue`. Los fragmentos de código más importantes están en la [sección 4.3](informe/seccion_4_3_codigos.md).

## 2. Decisiones clave

Cada decisión (D1 a D32) quedó registrada con su contexto, las opciones y la elegida, en `docs/02_decisiones.md`. Estas son las que más definen el sistema:

| Decisión | Qué se decidió | Por qué |
|---|---|---|
| **D1** | La suma de F8 a F16 no supera 1. Los factores calculados desde montos se redondean por **mayor resto** | Lo exige la HDU. Redondear cada factor por separado puede dar 1,00000001 |
| **D8** | Un único proyecto Supabase en la nube, sin base local | El equipo comparte los mismos datos y reglas desde el primer día |
| **D9** | La clave **publicable** de Supabase va en el repositorio; la secreta, nunca | La publicable va en el navegador por diseño; la seguridad la da la RLS |
| **D10 y D12** | Cerrar sesión invalida el acceso en la base. **Una sesión por cuenta**, que se cierra tras **30 minutos** sin actividad | Con bitácora, cada cuenta debe operar desde un solo lugar |
| **D11** | Consentimiento en el primer ingreso | Ley 19.628: la persona sabe qué se registra |
| **D13** | Límite de intentos de Supabase por equipo (IP). La pantalla se bloquea e informa la hora de reintento | Frena el adivinado de contraseñas sin bloquear cuentas ajenas |
| **D14** | **Ajuste local:** si una corredora modifica una oficial, se crea su propia versión; la oficial y las demás corredoras no cambian | RF-08: la versión de la corredora manda solo para ella |
| **D16 y D17** | Bitácora filtrable por fecha, usuario, acción y corredora, con la llave **vigente en el momento del cambio** | El auditor reconstruye lo ocurrido aunque la calificación ya no exista |
| **D19** | La administradora crea las cuentas con una función del servidor, que entrega un enlace de activación de un solo uso | Crear usuarios exige la clave secreta, que nunca llega al navegador |
| **D27 y D31** | Cargas en dos capas: el navegador valida el CSV y la base valida de nuevo y graba **todo o nada** | Ninguna carga queda a medias |
| **D29** | Solo la administradora, con segundo factor, publica, corrige y retira oficiales. Una oficial con ajustes no se retira | RNF-01; retirarla dejaría los ajustes sin referencia |

## 3. Límites del plan gratuito y cómo se respetan

| Límite | Valor | Cómo se respeta |
|---|---|---|
| **Tamaño de la base** | 512 MB; al superarlo, la base queda en **solo lectura** | Pesa 357 MB (12-dic), con 228.000 registros de bitácora. El 6-dic, pruebas de rendimiento repetidas la llevaron a 716 MB y quedó en solo lectura; desde entonces se mide el tamaño antes y después de cada prueba pesada |
| **Filas por carga** | **3.000 filas** por archivo, tope del equipo (adendas 6 de D27 y 16 de D31) | 10.000 filas en una transacción superaban el tiempo y el espacio temporal del plan. Las dos cargas tienen el mismo tope; «Ver formato» lo anuncia y la base lo verifica |
| **Tiempo por consulta** | 8 segundos | Índices para las consultas grandes: la página de la bitácora bajó de 175 ms a 12 ms (migración `20261211140000`) |
| **Filas por respuesta** | 1.000 (`max_rows`) | La grilla pagina de a 50. La exportación del auditor lee de a 500, con un tope de 10.000 |

Para un uso real se recomienda un plan pagado. El gratuito no incluye respaldos automáticos con restauración a un punto en el tiempo, ni la protección contra contraseñas filtradas, que el asesor de seguridad de Supabase marca como desactivada.

## 4. Despliegue

- **Pantallas.** Vercel publica cada cambio que entra a `main`. Solo necesita dos variables: la URL de Supabase y la clave publicable. `app/vercel.json` agrega los encabezados de seguridad: la política de contenido (CSP) solo admite el propio sitio y el Supabase del proyecto, y nadie puede incrustar la página. `app/Dockerfile` permite correrla sin Vercel, con nginx.
- **Base de datos.** Cada cambio es una **migración** numerada en `supabase/migrations/` (34 al 12-dic) y se aplica con `supabase db push` después de la revisión del Tech Lead, sin sesiones abiertas. Luego corren las **220 pruebas** de la base (`npm run db:test`), dentro de transacciones que se revierten. [`script_bd_nuam.sql`](script_sql/script_bd_nuam.sql) crea la base completa desde cero.
- **Calidad continua.** Cada cambio pasa por un Pull Request revisado. GitHub Actions corre el análisis de código, los tipos, **523 pruebas automáticas** y la búsqueda de claves filtradas (gitleaks). Las 64 pruebas contra la API real (`npm run test:api`) corren al cerrar cada historia de usuario. El resumen está en la [sección 4.4](informe/seccion_4_4_pruebas.md).

El paso a paso está en el [README](../../README.md), secciones «Paso a paso para empezar» y «Despliegue».

## 5. Respaldo y restauración

- **Respaldo.** `scripts/respaldo.ps1` descarga los roles, el esquema, los datos y el historial de migraciones. Antes de escribir, comprueba que la carpeta de destino esté excluida del repositorio, porque contiene datos personales.
- **Restauración probada el 11-dic-2026** en un proyecto Supabase aparte, borrado después. Comparada con producción:
  - 22 de 26 conteos fueron idénticos; las 4 diferencias son actividad posterior al respaldo;
  - las definiciones y los permisos fueron idénticos;
  - la bitácora siguió rechazando cambios;
  - F8 dio 0,52277431;
  - pasaron 209 de 212 pruebas; las 3 restantes dependen de un servicio que la copia no tenía activo.
- **Fuera del respaldo** quedan la configuración de autenticación, la función del servidor con sus secretos y los CSV subidos: se configuran aparte.

El procedimiento y los resultados están en [`respaldo_restauracion.md`](../03_construccion/respaldo_restauracion.md). Las auditorías de cada historia de usuario están en [`docs/03_construccion/auditorias/`](../03_construccion/auditorias/).
