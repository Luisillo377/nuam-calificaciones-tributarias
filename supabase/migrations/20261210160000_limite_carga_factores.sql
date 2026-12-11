-- =====================================================================
-- HU-11 · Adenda 3 de D27: la carga por FACTORES admite hasta 3.000 filas,
-- igual que la de montos (adenda 17 de D31).
--
-- Con 10.000 filas del peor caso (30 factores con 8 decimales, descripción de
-- 200 caracteres; 8,44 MB por envío) validar_carga_factores no cumplía 5 s
-- por la API: 10,3 · 10,0 · 16,4 s en el servidor (mediana 10,3 s; 10-dic,
-- instancia Nano). El grabado sí cumplía: 24,2 s por SQL (meta 45 s).
--
-- Quién usa privado.verificar_filas_carga (pg_proc.prosrc, solo lectura, 10-dic):
--   · public.validar_carga_factores ...... factores → hereda el tope nuevo
--     (y grabar_carga_factores, que llama a validar_carga_factores)
--   · public.preparar_lote_montos ........ montos   → sus lotes son de 1.000 y
--     su carga de 3.000: nunca llega a este tope. Solo cambia su comentario,
--     que hablaba del tope de 10.000.
--   Ninguna otra función ni vista la usa.
-- Funciones vivas con 10000 en su cuerpo: verificar_filas_carga (el tope),
-- el comentario de preparar_lote_montos y privado.calculo_montos_lote, donde
-- solo coincide con 100000000 (la escala de 8 decimales): no es un límite.
--
-- Los cuerpos son los vivos (md5 de prosrc igual al de 20261206140000 y
-- 20261210140000, comparados el 10-dic); solo cambian el tope, su mensaje y
-- un comentario. CREATE OR REPLACE conserva dueño y permisos, pero NO los SET:
-- los reemplaza por los de esta definición, que repite los vivos
-- (verificar_filas_carga: search_path; preparar_lote_montos: search_path y
-- statement_timeout = '60s').
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1 · El tope de validar_carga_factores (y de grabar_carga_factores): 3.000
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.verificar_filas_carga(p_filas jsonb)
RETURNS void
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
  v_malas     boolean;
  v_distintas bigint;
BEGIN
  IF mi_corredor() IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede cargar calificaciones' USING ERRCODE = '42501';
  END IF;
  IF p_filas IS NULL OR jsonb_typeof(p_filas) <> 'array' OR jsonb_array_length(p_filas) = 0 THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:filas: se espera un arreglo con al menos una fila' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(p_filas) > 3000 THEN
    RAISE EXCEPTION 'CARGA_DEMASIADO_GRANDE: la carga admite hasta 3.000 filas' USING ERRCODE = '22023';
  END IF;
  SELECT bool_or(jsonb_typeof(e) <> 'object' OR coalesce(e ->> 'fila', '') !~ '^[1-9][0-9]{0,5}$'),
         count(DISTINCT e ->> 'fila')
    INTO v_malas, v_distintas
    FROM jsonb_array_elements(p_filas) e;
  IF v_malas OR v_distintas <> jsonb_array_length(p_filas) THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:fila: cada fila lleva su número de línea, sin repetir' USING ERRCODE = '22023';
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- 2 · preparar_lote_montos: el mismo cuerpo; solo el comentario del tope
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.preparar_lote_montos(p_carga uuid, p_inicio integer, p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_n        integer;
  v_total    integer;
  v_usuario  uuid;
  v_corredor integer;
BEGIN
  -- analista, arreglo no vacío, número de línea válido y sin repetir en el lote (su tope de
  -- 3.000 por llamada no alcanza a actuar: aquí mandan el de 1.000 por lote y el de 3.000 por carga)
  PERFORM privado.verificar_filas_carga(p_filas);
  v_n := jsonb_array_length(p_filas);
  IF p_carga IS NULL THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:carga: falta el identificador de la carga' USING ERRCODE = '22023';
  END IF;
  IF v_n > 1000 THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:lote: un lote lleva hasta 1.000 filas' USING ERRCODE = '22023';
  END IF;
  IF p_inicio IS NULL OR p_inicio < 1 OR p_inicio + v_n - 1 > 3000 THEN
    RAISE EXCEPTION 'CARGA_DEMASIADO_GRANDE: la carga admite hasta 3.000 filas' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM carga_preparacion p WHERE p.carga_id = p_carga) THEN
    DELETE FROM carga_preparacion p
     WHERE p.usuario_id = (SELECT auth.uid())
       AND (p.carga_id <> p_carga OR p.creado_en < now() - interval '2 hours');
  END IF;

  -- Los mismos valores que los DEFAULT de la tabla, una vez por lote
  v_usuario := auth.uid();
  v_corredor := mi_corredor();

  BEGIN
    INSERT INTO carga_preparacion (carga_id, posicion, fila, usuario_id, corredor_id, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion, montos)
    SELECT p_carga, p_inicio + x.orden::int - 1, x.fila::int, v_usuario, v_corredor, x.ejercicio, x.mercado, x.nemo, x.fec_pago, x.sec_eve,
           x.descripcion, coalesce(x.montos, '{}'::jsonb)
      FROM ROWS FROM (jsonb_to_recordset(p_filas) AS (fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                                      sec_eve text, descripcion text, montos jsonb))
           WITH ORDINALITY AS x(fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion, montos, orden);
  EXCEPTION
    WHEN unique_violation THEN
      RAISE EXCEPTION 'CARGA_INVALIDA:fila: cada fila lleva su número de línea, sin repetir' USING ERRCODE = '22023';
    WHEN check_violation THEN
      RAISE EXCEPTION 'CARGA_INVALIDA:filas: una fila trae un campo demasiado largo' USING ERRCODE = '22023';
  END;

  SELECT count(*) INTO v_total FROM carga_preparacion p WHERE p.carga_id = p_carga;
  RETURN jsonb_build_object('recibidas', v_n, 'total', v_total);
END $$;
