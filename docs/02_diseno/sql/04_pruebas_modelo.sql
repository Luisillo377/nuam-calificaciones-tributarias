-- =====================================================================
-- 04 · Pruebas del modelo de datos con los ejemplos del HDU y del informe
--      Ejecutar después de 00 a 03. Cada prueba imprime su resultado.
-- =====================================================================
\pset footer off
\pset null '∅'

-- Ayudante: ejecuta sentencias y confirma que la base las RECHAZA
CREATE OR REPLACE FUNCTION pg_temp.debe_fallar(p_nombre text, p_sql text[]) RETURNS text
LANGUAGE plpgsql AS $$
DECLARE s text;
BEGIN
  SET CONSTRAINTS ALL IMMEDIATE;               -- evalúa los triggers diferidos dentro de la prueba
  FOREACH s IN ARRAY p_sql LOOP EXECUTE s; END LOOP;
  RETURN p_nombre || ' → FALLA: la base aceptó la operación';
EXCEPTION WHEN OTHERS THEN
  RETURN p_nombre || ' → OK, rechazada: ' || SQLERRM;
END $$;

\echo '== P1 · Cálculo de factores con los montos de ejemplo del HDU (hoja 3.2) =='
SELECT columna, monto, factor
  FROM calcular_factores('{"8":192770580,"9":64161878,"10":0,"11":111812860,"25":71298705,"30":15837333}')
 WHERE monto <> 0 OR columna = 10;

\echo '== P2 · Ingreso por montos de JEEP (instrumento no inscrito) como María Pérez, Corredora X =='
SELECT set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false);
SELECT ingresar_por_montos(
  '{"ejercicio":2025,"mercado":"AC","instrumento":"JEEP","fecha_pago":"02-01-2025","descripcion":"JEEP ACC 1X1"}',
  '{"8":192770580,"9":64161878,"10":0,"11":111812860,"25":71298705,"30":15837333}') AS id_jeep;
SELECT instrumento, fecha_pago, secuencia_evento, origen, corredor_id, f08, f09, f10, f11, f25, f30,
       (f08+f09+f10+f11+f12+f13+f14+f15+f16) AS suma_f08_f16
  FROM v_grilla_calificaciones WHERE instrumento = 'JEEP';

\echo '== P3 · Validaciones e integridad: la base debe rechazar cada caso =='
SELECT pg_temp.debe_fallar('Suma F8-F16 = 1,05 (RF-06)', ARRAY[
  $q$INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
     VALUES (2025,'AC','AIG','2025-06-30',134999,1,'PRUEBA','MANUAL','11111111-1111-1111-1111-111111111111')$q$,
  $q$INSERT INTO factores (calificacion_id, columna, factor)
     SELECT currval(pg_get_serial_sequence('calificaciones','id')), numero,
            CASE numero WHEN 8 THEN 0.6 WHEN 9 THEN 0.2 WHEN 11 THEN 0.25 ELSE 0 END FROM columnas_sii$q$])
UNION ALL SELECT pg_temp.debe_fallar('Montos 8 a 19 en cero (HU-06 esc. 2)', ARRAY[
  $q$SELECT * FROM calcular_factores('{"8":0,"9":0,"25":1000}')$q$])
UNION ALL SELECT pg_temp.debe_fallar('Llave de negocio duplicada (RF-11)', ARRAY[
  $q$INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
     VALUES (2025,'AC','ADP','2025-04-01',133947,NULL,'DUPLICADA','SISTEMA','44444444-4444-4444-4444-444444444444')$q$])
UNION ALL SELECT pg_temp.debe_fallar('Factor fuera de rango 0..1', ARRAY[
  $q$UPDATE factores SET factor = 1.5 WHERE columna = 8 AND calificacion_id = 1$q$])
UNION ALL SELECT pg_temp.debe_fallar('Columna inexistente (FK a columnas_sii)', ARRAY[
  $q$INSERT INTO factores (calificacion_id, columna, factor) VALUES (1, 40, 0)$q$])
UNION ALL SELECT pg_temp.debe_fallar('Borrar una corredora con datos (ON DELETE RESTRICT)', ARRAY[
  $q$DELETE FROM corredores WHERE id = 1$q$])
UNION ALL SELECT pg_temp.debe_fallar('Analista sin corredora (CHECK)', ARRAY[
  $q$INSERT INTO auth.users (id, email) VALUES ('55555555-5555-5555-5555-555555555555','x@x.cl')$q$,
  $q$INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id) VALUES ('55555555-5555-5555-5555-555555555555','1-9','X','x@x.cl','analista',NULL)$q$])
UNION ALL SELECT pg_temp.debe_fallar('Origen ARCHIVO sin carga asociada (CHECK)', ARRAY[
  $q$INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
     VALUES (2025,'AC','AIG','2025-07-01',135500,1,'SIN CARGA','ARCHIVO','11111111-1111-1111-1111-111111111111')$q$]);

\echo '== P4 · Ajuste local de la Corredora X sobre la calificación oficial de ADP (RF-08) =='
INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen,
                            calificacion_oficial_id, creado_por)
SELECT ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, 1, descripcion, 'MANUAL', id, '11111111-1111-1111-1111-111111111111'
  FROM calificaciones WHERE instrumento = 'ADP' AND corredor_id IS NULL;
INSERT INTO factores (calificacion_id, columna, factor)
SELECT c.id, s.numero, 0 FROM calificaciones c CROSS JOIN columnas_sii s WHERE c.instrumento = 'ADP' AND c.corredor_id = 1;
UPDATE factores SET factor = 1 WHERE columna = 8
   AND calificacion_id = (SELECT id FROM calificaciones WHERE instrumento = 'ADP' AND corredor_id = 1);
SELECT instrumento, coalesce('Corredora ' || chr(87 + corredor_id), 'Bolsa (oficial)') AS version, origen, f08
  FROM v_grilla_calificaciones WHERE instrumento = 'ADP' ORDER BY corredor_id NULLS FIRST;

\echo '== P5 · Carga masiva: registro del archivo y upsert por llave de negocio (RF-11) =='
INSERT INTO cargas_masivas (tipo, nombre_archivo, ruta_storage, filas_total, estado, usuario_id, corredor_id)
VALUES ('FACTOR', 'factores_2025_corregido.csv', 'cargas-csv/1/2026-11-09_factores_2025_corregido.csv', 120, 'GRABADA',
        '11111111-1111-1111-1111-111111111111', 1);
INSERT INTO instrumentos (nemo, mercado, nombre) VALUES ('AGUAS-A', 'AC', 'AGUAS ANDINAS A');
INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, carga_id, creado_por)
VALUES (2025,'AC','AGUAS-A','2025-05-02',100000810,1,'DIVIDENDO DEFINITIVO','ARCHIVO',1,'11111111-1111-1111-1111-111111111111')
ON CONFLICT ON CONSTRAINT uq_calificacion_llave DO UPDATE SET descripcion = EXCLUDED.descripcion;
-- segunda vez el mismo archivo: no duplica, actualiza
INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, carga_id, creado_por)
VALUES (2025,'AC','AGUAS-A','2025-05-02',100000810,1,'DIVIDENDO DEFINITIVO N°45','ARCHIVO',1,'11111111-1111-1111-1111-111111111111')
ON CONFLICT ON CONSTRAINT uq_calificacion_llave DO UPDATE SET descripcion = EXCLUDED.descripcion;
INSERT INTO factores (calificacion_id, columna, factor)
SELECT c.id, s.numero, CASE s.numero WHEN 8 THEN 0.45 WHEN 9 THEN 0.30 WHEN 11 THEN 0.25 ELSE 0 END
  FROM calificaciones c CROSS JOIN columnas_sii s WHERE c.instrumento = 'AGUAS-A';
SELECT count(*) AS filas_aguas_a, max(descripcion) AS descripcion_final FROM calificaciones WHERE instrumento = 'AGUAS-A';
SELECT id, tipo, nombre_archivo, ruta_storage, filas_total, estado FROM cargas_masivas;

\echo '== P6 · Eliminar JEEP: los factores se borran en cascada y la bitácora conserva la foto =='
DELETE FROM calificaciones WHERE instrumento = 'JEEP';
SELECT (SELECT count(*) FROM factores f WHERE NOT EXISTS (SELECT 1 FROM calificaciones c WHERE c.id = f.calificacion_id)) AS factores_huerfanos;

\echo '== P7 · Bitácora en JSONB (datos semiestructurados) =='
SELECT b.id, to_char(b.fecha_hora, 'DD-MM-YYYY HH24:MI') AS fecha, u.nombre AS usuario, b.accion, b.origen,
       left(coalesce(b.valor_anterior, '{}')::text, 70) AS valor_anterior,
       left(coalesce(b.valor_nuevo, '{}')::text, 70)    AS valor_nuevo
  FROM bitacora b LEFT JOIN usuarios u ON u.id = b.usuario_id
 WHERE b.calificacion_id IN (SELECT id FROM calificaciones WHERE instrumento IN ('ADP','AGUAS-A')) OR b.accion = 'DELETE'
 ORDER BY b.id;
\echo '-- Foto completa guardada al eliminar JEEP:'
SELECT jsonb_pretty(valor_anterior) AS foto_eliminada FROM bitacora WHERE accion = 'DELETE';
\echo '-- Consulta sobre el JSON: cambios que dejaron el factor 8 en 1'
SELECT id, accion, valor_anterior ->> 'factor' AS antes, valor_nuevo ->> 'factor' AS despues
  FROM bitacora WHERE valor_nuevo @> '{"columna": 8, "factor": 1.00000000}';

\echo '== P8 · La bitácora no se puede modificar ni borrar (RNF-05) =='
SELECT pg_temp.debe_fallar('UPDATE sobre la bitácora', ARRAY[$q$UPDATE bitacora SET accion = 'INSERT'$q$])
UNION ALL SELECT pg_temp.debe_fallar('DELETE sobre la bitácora', ARRAY[$q$DELETE FROM bitacora$q$]);
