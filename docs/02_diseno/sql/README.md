# Modelo de datos · scripts SQL (EV2, apartado 2.4)

| Archivo | Contenido |
|---|---|
| `00_stub_supabase_local.sql` | Simula `auth.users`, `auth.uid()` y los roles de Supabase. **Solo para pruebas locales**; no se ejecuta en Supabase Cloud. |
| `01_modelo.sql` | Tablas, claves, restricciones e índices (Figura 3 del informe). |
| `02_logica.sql` | `calcular_factores`, validación de la suma F8–F16 ≤ 1, `ingresar_por_montos`, triggers de bitácora, inalterabilidad y vista `v_grilla_calificaciones`. |
| `03_datos_prueba.sql` | Datos ficticios: corredoras X e Y, las 30 columnas oficiales (HDU hoja 3.2), 4 usuarios y las calificaciones oficiales del mockup. |
| `04_pruebas_modelo.sql` | Pruebas P1 a P8 con el ejemplo del HDU. |
| `resultado_pruebas_modelo.txt` | Salida de la última ejecución (PostgreSQL 15.19). |
| `05_seguridad_rls.sql` | Funciones de rol (`mi_corredor`, `es_admin` con MFA…), privilegios y políticas RLS de todas las tablas y del bucket `cargas-csv` (Figura 4 del informe, apartado 2.5). |
| `06_pruebas_seguridad.sql` | Pruebas S0 a S7: cada rol inicia sesión y se comprueba qué ve y qué se le rechaza. Se ejecuta sobre 00, 01, 02, 03 y 05 (sin 04). |
| `resultado_pruebas_seguridad.txt` | Salida de la última ejecución. |
| `08_pruebas_rendimiento.sql` | Pruebas R1 a R5: carga de 10.000 calificaciones (300.000 factores) con RLS y triggers activos, recarga sin duplicar, consulta de la grilla y aislamiento a escala. Se ejecuta sobre 00, 01, 02, 03 y 05. |
| `resultado_pruebas_rendimiento.txt` | Salida de la última ejecución, con la línea base antes de optimizar. |
| `../pruebas/prueba_rendimiento_csv.html` | Prueba del navegador: lectura con PapaParse y validación de un CSV de 10.000 filas (vista previa, RNF-03). Abrir en Chrome y ejecutar `medir(10000, 7)` en la consola. |

## Cómo repetir las pruebas (Docker)

```bash
docker run -d --name nuam-pg-test -e POSTGRES_PASSWORD=solo_prueba_local postgres:15
```

```bash
for f in 00_stub_supabase_local.sql 01_modelo.sql 02_logica.sql 03_datos_prueba.sql; do docker exec -i nuam-pg-test psql -U postgres -q -v ON_ERROR_STOP=1 < "$f"; done
```

```bash
docker exec -i nuam-pg-test psql -U postgres -q < 04_pruebas_modelo.sql
```

Para las pruebas de seguridad, en un contenedor nuevo ejecuta 00, 01, 02, 03 y luego:

```bash
docker exec -i nuam-pg-test psql -U postgres -q -v ON_ERROR_STOP=1 < 05_seguridad_rls.sql
```

```bash
docker exec -i nuam-pg-test psql -U postgres -q < 06_pruebas_seguridad.sql
```

Para las pruebas de rendimiento, en una base nueva con 00, 01, 02, 03 y 05:

```bash
docker exec -i nuam-pg-test psql -U postgres -q < 08_pruebas_rendimiento.sql
```

```bash
docker rm -f nuam-pg-test
```
