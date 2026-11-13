# Diagramas 4+1 · EV2 (Diseño de la solución)

Arquitectura elegida: **Opción 2 de la guía 4+1 (Serverless / BaaS: React + Supabase)**, según el Informe Diagnóstico. Por eso no hay diagrama de clases UML: la vista lógica es el modelo de datos más la matriz RLS.

Los `.drawio` se editan en draw.io. Las imágenes listas para el informe están en `png/` (escala 2x).

| # | Archivo | Vista 4+1 | Sección del informe EV2 | Criterio de la rúbrica |
|---|---|---|---|---|
| 1 | `01_escenarios_casos_de_uso` | Escenarios (+1) | 2.2 Arquitectura | 2.1.2.3 |
| 2 | `02_logica_modelo_de_datos` | Lógica | 2.2 y 2.4 Modelo de datos | 2.1.2.3 · 2.1.4.8 · 2.1.4.9 |
| 3 | `03_logica_matriz_rls` | Lógica | 2.2 y 2.5 Seguridad | 2.1.2.3 · 2.1.5.10 |
| 4 | `04_procesos_secuencia_carga_csv` | Procesos (Realtime) | 2.2 Arquitectura | 2.1.2.3 |
| 5 | `05_procesos_secuencia_login_rls` | Procesos (login, MFA, RLS, 401) | 2.2 y 2.5 | 2.1.2.3 · 2.1.5.10 · 2.1.5.11 |
| 6 | `06_desarrollo_componentes` | Desarrollo | 2.2 Arquitectura | 2.1.2.3 · 2.1.5.12 |
| 7 | `07_fisica_despliegue` | Física | 2.2 Arquitectura e infraestructura | 2.1.2.3 · 2.1.2.4 |

Para la defensa (4 diagramas obligatorios): 2 (lógica), 6 (desarrollo), 4 (procesos) y 7 (física).

## Decisiones de diseño que agregan algo al informe

Todo lo demás sale del Informe Diagnóstico (RF, RNF, HU y la Figura 1). Esto es nuevo y conviene explicarlo en el informe de la EV2:

1. **Realtime**: la guía 4+1 (Opción 2) exige un flujo con WebSocket. La grilla se suscribe a `calificaciones` y se actualiza sin recargar cuando se graba una carga o la Bolsa publica (HU-14). RLS filtra los eventos por corredor.
2. **Edge Function `admin-crear-usuario`**: crear cuentas necesita la clave `service_role`, que el informe prohíbe en el frontend. Por eso esa operación vive en una función del servidor.
3. **Supabase Storage (bucket `cargas-csv`)**: guarda el CSV original de cada carga. Con la bitácora en JSONB, cubre el criterio 2.1.4.9 (datos estructurados y no estructurados).
4. **Tablas de catálogo** (`mercados`, `instrumentos`, `columnas_sii`) y `cargas_masivas`: normalizan el modelo y guardan los nombres oficiales de las columnas del SII (RNF-07).
