-- =====================================================================
-- HU-13 · Adenda 17 de D31 (Z-13): la carga por MONTOS admite hasta 3.000
-- filas. La carga por FACTORES (HU-11) sigue en 10.000 y no cambia.
--
-- Con 10.000 filas la vista previa no cumplía 5 s (mediana 10,0 s por la API,
-- 10-dic, instancia Nano). Medida solo la vista previa (preparar en lotes de
-- 1.000 de a 2, revisar y primera página; sin grabar), 3 corridas por tamaño:
--   4.000 → 7,2 · 4,1 · 5,8 s (mediana 5,8: no cumple)
--   3.500 → 6,8 · 4,9 · 17,9 s (mediana 6,8: no cumple)
--   3.000 → 4,3 · 3,4 · 2,9 s (mediana 3,4: cumple)
-- El grabado ya cumplía con 10.000 (mediana 26,7 s de 45 s).
--
-- Funciones vivas con 10000 en su cuerpo (pg_proc.prosrc, 10-dic), clasificadas:
--   · public.preparar_lote_montos ........ montos   → cambia (CARGA_DEMASIADO_GRANDE)
--   · public.grabar_carga_preparada ...... montos   → cambia (CARGA_INVALIDA:total)
--   · privado.verificar_filas_carga ...... factores → NO cambia: es el tope de
--     validar_carga_factores (y de grabar_carga_factores, que la llama por ella);
--     preparar_lote_montos también la usa, pero con lotes de 1.000 nunca llega
--     a ese tope, y el de montos lo pone su propia regla de posición.
--   · privado.calculo_montos_lote ........ ninguna: solo coincide con 100000000
--     (la escala de 8 decimales), no es un límite de filas.
-- Más el CHECK de posicion de carga_preparacion (montos). No quedan funciones
-- vivas de montos sin uso con este límite.
--
-- Los cuerpos son los de 20261210120000 (iguales a los vivos, comparados el
-- 10-dic); solo cambian el tope, su mensaje y un comentario. CREATE OR REPLACE
-- conserva los permisos.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1 · CHECK de posicion: 1 a 3.000. carga_preparacion es temporal (se vacía al
-- grabar o descartar); si al aplicar quedara alguna carga con posiciones sobre
-- 3.000, el ALTER falla y no se aplica nada.
-- ---------------------------------------------------------------------
ALTER TABLE public.carga_preparacion
  DROP CONSTRAINT carga_preparacion_posicion_check,
  ADD CONSTRAINT carga_preparacion_posicion_check CHECK (posicion BETWEEN 1 AND 3000);

-- ---------------------------------------------------------------------
-- 2 · Grabar la carga preparada: total de 1 a 3.000
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.grabar_carga_preparada(p_nombre_archivo text, p_ruta text, p_carga uuid, p_total integer)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_nombre  text;
  v_n       integer;
  v_dentro  integer;
  v_max     integer;
  v_errores integer;
  v_r       jsonb;
BEGIN
  v_nombre := privado.verificar_archivo_carga(p_nombre_archivo, p_ruta);
  PERFORM privado.verificar_carga_preparada(p_carga);
  IF p_total IS NULL OR p_total < 1 OR p_total > 3000 THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:total: el total de filas va de 1 a 3.000' USING ERRCODE = '22023';
  END IF;

  -- Exactamente las posiciones 1..p_total, sin huecos ni sobrantes (la llave
  -- primaria impide repetidas). v_dentro cuenta las que caen en 1..p_total.
  SELECT count(*), count(*) FILTER (WHERE p.posicion <= p_total), max(p.posicion) INTO v_n, v_dentro, v_max
    FROM carga_preparacion p WHERE p.carga_id = p_carga;
  IF v_n <> p_total OR v_dentro <> p_total OR v_max <> p_total THEN
    RAISE EXCEPTION 'CARGA_INCOMPLETA:%: faltan % de % filas de la carga preparada; vuelve a elegir el archivo',
      p_total - v_dentro, p_total - v_dentro, p_total
      USING ERRCODE = '22023';
  END IF;

  -- carga_filas vacía, con su definición de siempre
  PERFORM privado.cargar_filas_carga('MONTO', '[]'::jsonb);

  -- Cada fila revisada sin error busca la suya en carga_preparacion. OFFSET 0
  -- impide que el planificador aplane el LATERAL y vuelva al Nested Loop que
  -- recorría la revisión entera por cada fila. La búsqueda va por posición y
  -- por fila (las dos salen de la misma fila de carga_preparacion): así es
  -- exacta con cualquiera de los dos índices únicos, aunque el planificador
  -- crea que la tabla está vacía (con solo la posición eligió (carga_id, fila)
  -- y recorría todas las filas de la carga en cada búsqueda).
  WITH r AS MATERIALIZED (
    SELECT * FROM privado.revisar_carga_preparada(p_carga)
  ),
  e AS MATERIALIZED (
    SELECT count(*) FILTER (WHERE r.codigo IS NOT NULL) AS n FROM r
  ),
  cargadas AS (
    INSERT INTO carga_filas (fila, ejercicio, mercado, instrumento, fecha_pago, secuencia, descripcion, factores, montos)
    SELECT p.fila, btrim(p.ejercicio)::smallint, btrim(p.mercado), upper(btrim(p.nemo)),
           make_date(substr(btrim(p.fec_pago), 7, 4)::int, substr(btrim(p.fec_pago), 4, 2)::int, substr(btrim(p.fec_pago), 1, 2)::int),
           btrim(p.sec_eve)::int, btrim(p.descripcion), r.factores, p.montos
      FROM r
     CROSS JOIN LATERAL (SELECT x.* FROM carga_preparacion x
                          WHERE x.carga_id = p_carga AND x.posicion = r.posicion AND x.fila = r.fila
                         OFFSET 0) p
     WHERE r.codigo IS NULL AND r.factores IS NOT NULL
       AND (SELECT e.n FROM e) = 0      -- con un error no se convierte ni se inserta ninguna fila
  )
  SELECT e.n INTO v_errores FROM e;

  IF v_errores > 0 THEN
    RAISE EXCEPTION 'CARGA_CON_ERRORES:%: la carga tiene errores; corrígelos y vuelve a intentarlo', v_errores
      USING ERRCODE = '22023';
  END IF;

  v_r := privado.grabar_filas_carga('MONTO', v_nombre, p_ruta);
  DELETE FROM carga_preparacion p WHERE p.carga_id = p_carga AND p.usuario_id = (SELECT auth.uid());
  RETURN v_r;
END $$;

-- ---------------------------------------------------------------------
-- 3 · Preparar un lote: la carga admite hasta 3.000 filas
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
  -- 10.000 es el de factores; aquí manda el de 1.000 por lote y el de 3.000 por carga)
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
