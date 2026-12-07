-- =====================================================================
-- HU-13 · Z-11, propuesta C (adenda 8 de D31)
--
-- public.grabar_carga_montos llena la temporal carga_filas con la misma
-- lectura de p_filas que usa para los errores y los factores. Antes la leía
-- dos veces para los datos: una en revisar_carga_montos y otra en
-- cargar_filas_carga('MONTO', …), y después copiaba los factores con un
-- UPDATE desde la temporal carga_revision. Ahora:
--   · una sentencia lee p_filas una vez, en arreglos, como revisar_carga_montos
--     de la Z-9;
--   · cuenta los errores con las mismas dos funciones que usa
--     revisar_carga_montos: errores_cabecera_lote (cabecera y llaves, con
--     p_exige_calculo = true) y calculo_montos_lote (montos), contando solo
--     las filas con código, como hasta hoy;
--   · si no hay errores, en la misma sentencia inserta cada fila en
--     carga_filas con los factores que acaba de calcular la base. Si hay
--     errores no inserta nada, y la función responde CARGA_CON_ERRORES igual
--     que hoy.
-- carga_filas se crea con privado.cargar_filas_carga (llamada con un arreglo
-- vacío), así su definición sigue en un solo lugar. Las conversiones de cada
-- campo son las de cargar_filas_carga.
--
-- Lo que no cambia: la firma, los códigos y los mensajes, el orden de las
-- verificaciones (archivo, filas, errores, grabado), privado.grabar_filas_carga,
-- la vista previa, la matriz RLS, la bitácora, los triggers. Ningún SECURITY
-- DEFINER nuevo; CREATE OR REPLACE conserva los permisos (nada para PUBLIC ni
-- anon, EXECUTE para authenticated). verificar_filas_carga sigue leyendo
-- p_filas antes (desviación de P4 aceptada en la adenda 8).
-- =====================================================================

CREATE OR REPLACE FUNCTION public.grabar_carga_montos(p_nombre_archivo text, p_ruta text, p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_nombre  text;
  v_errores integer;
BEGIN
  v_nombre := privado.verificar_archivo_carga(p_nombre_archivo, p_ruta);
  PERFORM privado.verificar_filas_carga(p_filas);

  -- carga_filas vacía, con su definición de siempre
  PERFORM privado.cargar_filas_carga('MONTO', '[]'::jsonb);

  -- Una lectura de p_filas: los errores y, si no hay, las filas con sus factores
  WITH a AS MATERIALIZED (
    SELECT array_agg(x.fila::int ORDER BY x.posicion) AS fila,
           array_agg(x.ejercicio ORDER BY x.posicion) AS ejercicio,
           array_agg(x.mercado ORDER BY x.posicion) AS mercado,
           array_agg(x.nemo ORDER BY x.posicion) AS nemo,
           array_agg(x.fec_pago ORDER BY x.posicion) AS fec_pago,
           array_agg(x.sec_eve ORDER BY x.posicion) AS sec_eve,
           array_agg(x.descripcion ORDER BY x.posicion) AS descripcion,
           array_agg(coalesce(x.montos, '{}'::jsonb) ORDER BY x.posicion) AS montos
      FROM ROWS FROM (jsonb_to_recordset(p_filas) AS (fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                                      sec_eve text, descripcion text, montos jsonb))
           WITH ORDINALITY AS x(fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion, montos, posicion)
  ),
  l AS MATERIALIZED (
    SELECT c.posicion, c.codigo, c.factores
      FROM a CROSS JOIN LATERAL privado.calculo_montos_lote(a.montos) c
  ),
  e AS MATERIALIZED (
    SELECT (SELECT count(*)
              FROM a CROSS JOIN LATERAL privado.errores_cabecera_lote(a.fila, a.ejercicio, a.mercado, a.nemo, a.fec_pago,
                                                                      a.sec_eve, a.descripcion, true) c
             WHERE c.codigo IS NOT NULL)
         + (SELECT count(*) FROM l WHERE l.codigo IS NOT NULL) AS n
  ),
  cargadas AS (
    INSERT INTO carga_filas (fila, ejercicio, mercado, instrumento, fecha_pago, secuencia, descripcion, factores, montos)
    SELECT u.fila, btrim(u.ejercicio)::smallint, btrim(u.mercado), upper(btrim(u.nemo)),
           make_date(substr(btrim(u.fec_pago), 7, 4)::int, substr(btrim(u.fec_pago), 4, 2)::int, substr(btrim(u.fec_pago), 1, 2)::int),
           btrim(u.sec_eve)::int, btrim(u.descripcion), l.factores, u.montos
      FROM a
     CROSS JOIN LATERAL unnest(a.fila, a.ejercicio, a.mercado, a.nemo, a.fec_pago, a.sec_eve, a.descripcion, a.montos)
           WITH ORDINALITY AS u(fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion, montos, posicion)
      JOIN l ON l.posicion = u.posicion
     WHERE (SELECT e.n FROM e) = 0      -- con un error no se convierte ni se inserta ninguna fila
  )
  SELECT e.n INTO v_errores FROM e;

  IF v_errores > 0 THEN
    RAISE EXCEPTION 'CARGA_CON_ERRORES:%: la carga tiene errores; corrígelos y vuelve a intentarlo', v_errores
      USING ERRCODE = '22023';
  END IF;

  RETURN privado.grabar_filas_carga('MONTO', v_nombre, p_ruta);
END $$;
