-- =====================================================================
-- HU-13 · Z-13, opciones 1 y 2 (adenda 15 de D31)
--
-- La carga de montos deja de mandar las 10.000 filas en un solo JSON de
-- ~10 MB, que en la instancia Nano degrada la API y llegó a reiniciar la
-- máquina (diagnóstico Z-13):
--   · el navegador envía las filas en lotes de hasta 1.000 a la tabla de
--     preparación public.carga_preparacion (preparar_lote_montos);
--   · la base revisa toda la carga desde esa tabla, sin recibir JSON
--     (revisar_carga_preparada), y guarda los errores de cada fila;
--   · la pantalla pide solo la página visible, con sus errores y sus
--     factores calculados (pagina_carga_montos);
--   · grabar_carga_preparada graba en una sola llamada, atómica: vuelve a
--     validar y a calcular todo desde la tabla (C-6: los factores siempre
--     los calcula la base al grabar), exige que estén exactamente las filas
--     1..p_total (un lote perdido nunca se graba como archivo parcial) y
--     borra la carga preparada;
--   · descartar_carga_preparada borra una carga que no se va a grabar.
-- Sin pg_cron: preparar_lote_montos, al empezar una carga nueva, borra las
-- otras cargas del analista y las suyas de más de 2 horas.
--
-- Se eliminan public.previsualizar_carga_montos(jsonb),
-- public.grabar_carga_montos(text, text, jsonb) y la función interna que
-- solo usaba la primera, privado.revisar_carga_montos(jsonb).
--
-- Reglas: ningún SECURITY DEFINER nuevo (todas INVOKER, la RLS manda);
-- search_path fijo; nada para PUBLIC ni anon; todo DELETE y UPDATE con
-- WHERE (safeupdate de la API). Mismos códigos y mensajes de error que
-- las funciones que reemplazan, más CARGA_NO_ENCONTRADA y CARGA_INCOMPLETA.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1 · Tabla de preparación. Una fila por fila del archivo. posicion es el
-- orden en el archivo (1..total) y fila, su número de línea en el CSV.
-- Los campos van como texto, tal como vienen: la revisión y el grabado los
-- validan con las mismas funciones de siempre. errores lo llena la revisión
-- (NULL = sin errores en la última revisión).
-- ---------------------------------------------------------------------
CREATE TABLE public.carga_preparacion (
  carga_id    uuid         NOT NULL,
  posicion    integer      NOT NULL CHECK (posicion BETWEEN 1 AND 10000),
  fila        integer      NOT NULL CHECK (fila BETWEEN 1 AND 999999),
  usuario_id  uuid         NOT NULL DEFAULT auth.uid() REFERENCES public.usuarios (id) ON DELETE CASCADE,
  corredor_id integer      NOT NULL DEFAULT public.mi_corredor() REFERENCES public.corredores (id) ON DELETE CASCADE,
  ejercicio   text         CHECK (length(ejercicio) <= 1000),
  mercado     text         CHECK (length(mercado) <= 1000),
  nemo        text         CHECK (length(nemo) <= 1000),
  fec_pago    text         CHECK (length(fec_pago) <= 1000),
  sec_eve     text         CHECK (length(sec_eve) <= 1000),
  descripcion text         CHECK (length(descripcion) <= 1000),
  montos      jsonb        NOT NULL CHECK (pg_column_size(montos) <= 8192),
  errores     jsonb,
  creado_en   timestamptz  NOT NULL DEFAULT now(),
  PRIMARY KEY (carga_id, posicion),
  UNIQUE (carga_id, fila)
);

COMMENT ON TABLE public.carga_preparacion IS
  'HU-13 · filas de una carga de montos en preparación (adenda 15 de D31). Las escribe y las lee solo su analista; se borran al grabar, al empezar otra carga o al descartar.';

CREATE INDEX carga_preparacion_usuario ON public.carga_preparacion (usuario_id, creado_en);
CREATE INDEX carga_preparacion_corredor ON public.carga_preparacion (corredor_id);

ALTER TABLE public.carga_preparacion ENABLE ROW LEVEL SECURITY;

-- Mismo patrón que calif_insert: solo el analista dueño, en su corredora
CREATE POLICY prep_select ON public.carga_preparacion FOR SELECT TO authenticated
  USING ((SELECT public.es_analista()) AND usuario_id = (SELECT auth.uid()) AND corredor_id = (SELECT public.mi_corredor()));
CREATE POLICY prep_insert ON public.carga_preparacion FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.es_analista()) AND usuario_id = (SELECT auth.uid()) AND corredor_id = (SELECT public.mi_corredor()));
CREATE POLICY prep_update ON public.carga_preparacion FOR UPDATE TO authenticated
  USING      ((SELECT public.es_analista()) AND usuario_id = (SELECT auth.uid()) AND corredor_id = (SELECT public.mi_corredor()))
  WITH CHECK ((SELECT public.es_analista()) AND usuario_id = (SELECT auth.uid()) AND corredor_id = (SELECT public.mi_corredor()));
CREATE POLICY prep_delete ON public.carga_preparacion FOR DELETE TO authenticated
  USING ((SELECT public.es_analista()) AND usuario_id = (SELECT auth.uid()) AND corredor_id = (SELECT public.mi_corredor()));

REVOKE ALL ON TABLE public.carga_preparacion FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.carga_preparacion TO authenticated;

-- ---------------------------------------------------------------------
-- 2 · Se eliminan las funciones de la carga en un solo JSON
-- ---------------------------------------------------------------------
DROP FUNCTION public.previsualizar_carga_montos(jsonb);
DROP FUNCTION public.grabar_carga_montos(text, text, jsonb);
DROP FUNCTION privado.revisar_carga_montos(jsonb);

-- ---------------------------------------------------------------------
-- 3 · Errores de una carga preparada (cabecera, llaves y montos), una fila
-- por error, con su posición. Mismas reglas, columnas, órdenes y textos que
-- la revisión de la vista previa: errores_cabecera_lote (con
-- p_exige_calculo) y calculo_montos_lote. Las llaves repetidas se buscan en
-- toda la carga, no por lote. Además entrega los factores de las filas sin
-- error de montos (los usa grabar_carga_preparada).
-- ---------------------------------------------------------------------
CREATE FUNCTION privado.revisar_carga_preparada(p_carga uuid)
RETURNS TABLE (posicion integer, fila integer, orden integer, columna text, codigo text, detalle text, mensaje text, factores jsonb)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
  WITH a AS MATERIALIZED (
    SELECT array_agg(p.posicion ORDER BY p.posicion) AS posicion,
           array_agg(p.fila ORDER BY p.posicion) AS fila,
           array_agg(p.ejercicio ORDER BY p.posicion) AS ejercicio,
           array_agg(p.mercado ORDER BY p.posicion) AS mercado,
           array_agg(p.nemo ORDER BY p.posicion) AS nemo,
           array_agg(p.fec_pago ORDER BY p.posicion) AS fec_pago,
           array_agg(p.sec_eve ORDER BY p.posicion) AS sec_eve,
           array_agg(p.descripcion ORDER BY p.posicion) AS descripcion,
           array_agg(p.montos ORDER BY p.posicion) AS montos
      FROM carga_preparacion p
     WHERE p.carga_id = p_carga
  ),
  l AS MATERIALIZED (
    SELECT a.posicion[c.posicion] AS pos, a.fila[c.posicion] AS fila, c.codigo, c.columna, c.detalle, c.mensaje, c.factores
      FROM a CROSS JOIN LATERAL privado.calculo_montos_lote(a.montos) c
  ),
  pf AS (
    SELECT u.posicion, u.fila FROM a CROSS JOIN LATERAL unnest(a.posicion, a.fila) AS u(posicion, fila)
  )
  SELECT pf.posicion, c.fila, c.orden, c.columna, c.codigo, c.detalle, c.mensaje, NULL::jsonb
    FROM a CROSS JOIN LATERAL privado.errores_cabecera_lote(a.fila, a.ejercicio, a.mercado, a.nemo, a.fec_pago,
                                                            a.sec_eve, a.descripcion, true) c
    JOIN pf ON pf.fila = c.fila
  UNION ALL
  SELECT l.pos, l.fila, 7,
         CASE WHEN l.columna IS NOT NULL THEN 'M' || l.columna
              WHEN l.codigo = 'MONTOS_EN_CERO' THEN 'M8-M19'
              ELSE 'MONTOS' END,
         l.codigo, l.detalle, l.mensaje, NULL::jsonb
    FROM l
   WHERE l.codigo IS NOT NULL
  UNION ALL
  SELECT l.pos, l.fila, NULL, NULL, NULL, NULL, NULL, l.factores
    FROM l
   WHERE l.codigo IS NULL
$$;

-- La carga debe existir y ser del analista (la RLS solo deja ver las propias)
CREATE FUNCTION privado.verificar_carga_preparada(p_carga uuid)
RETURNS void
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
BEGIN
  IF mi_corredor() IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede cargar calificaciones' USING ERRCODE = '42501';
  END IF;
  IF p_carga IS NULL OR NOT EXISTS (SELECT 1 FROM carga_preparacion p WHERE p.carga_id = p_carga) THEN
    RAISE EXCEPTION 'CARGA_NO_ENCONTRADA: la carga ya no está preparada; vuelve a elegir el archivo' USING ERRCODE = 'P0002';
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- 4 · Preparar un lote. p_inicio es la posición de la primera fila del lote
-- en el archivo (1, 1001, 2001, …). Al empezar una carga nueva borra las
-- otras cargas del analista y las suyas de más de 2 horas.
-- ---------------------------------------------------------------------
CREATE FUNCTION public.preparar_lote_montos(p_carga uuid, p_inicio integer, p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_n     integer;
  v_total integer;
BEGIN
  -- analista, arreglo no vacío, hasta 10.000, número de línea válido y sin repetir en el lote
  PERFORM privado.verificar_filas_carga(p_filas);
  v_n := jsonb_array_length(p_filas);
  IF p_carga IS NULL THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:carga: falta el identificador de la carga' USING ERRCODE = '22023';
  END IF;
  IF v_n > 1000 THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:lote: un lote lleva hasta 1.000 filas' USING ERRCODE = '22023';
  END IF;
  IF p_inicio IS NULL OR p_inicio < 1 OR p_inicio + v_n - 1 > 10000 THEN
    RAISE EXCEPTION 'CARGA_DEMASIADO_GRANDE: la carga admite hasta 10.000 filas' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM carga_preparacion p WHERE p.carga_id = p_carga) THEN
    DELETE FROM carga_preparacion p
     WHERE p.usuario_id = (SELECT auth.uid())
       AND (p.carga_id <> p_carga OR p.creado_en < now() - interval '2 hours');
  END IF;

  BEGIN
    INSERT INTO carga_preparacion (carga_id, posicion, fila, ejercicio, mercado, nemo, fec_pago, sec_eve, descripcion, montos)
    SELECT p_carga, p_inicio + x.orden::int - 1, x.fila::int, x.ejercicio, x.mercado, x.nemo, x.fec_pago, x.sec_eve,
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

-- ---------------------------------------------------------------------
-- 5 · Revisar toda la carga preparada (opción 2: la respuesta es corta).
-- Guarda los errores de cada fila y responde el resumen; los errores y
-- los factores de cada fila se piden por página.
-- ---------------------------------------------------------------------
CREATE FUNCTION public.revisar_carga_preparada(p_carga uuid)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_filas   integer;
  v_errores integer;
  v_lista   integer[];
BEGIN
  PERFORM privado.verificar_carga_preparada(p_carga);

  UPDATE carga_preparacion p SET errores = NULL WHERE p.carga_id = p_carga AND p.errores IS NOT NULL;

  WITH r AS MATERIALIZED (
    SELECT * FROM privado.revisar_carga_preparada(p_carga) x WHERE x.codigo IS NOT NULL
  ),
  por_fila AS (
    SELECT r.posicion,
           jsonb_agg(jsonb_build_object('fila', r.fila, 'columna', r.columna, 'codigo', r.codigo,
                                        'detalle', r.detalle, 'mensaje', r.mensaje) ORDER BY r.orden) AS errores
      FROM r GROUP BY r.posicion
  )
  UPDATE carga_preparacion p SET errores = pf.errores
    FROM por_fila pf
   WHERE p.carga_id = p_carga AND p.posicion = pf.posicion;

  SELECT count(*), coalesce(sum(jsonb_array_length(p.errores)), 0),
         coalesce(array_agg(p.fila ORDER BY p.posicion) FILTER (WHERE p.errores IS NOT NULL), '{}')
    INTO v_filas, v_errores, v_lista
    FROM carga_preparacion p
   WHERE p.carga_id = p_carga;

  RETURN jsonb_build_object('filas', v_filas, 'filas_con_error', cardinality(v_lista),
                            'errores', v_errores, 'filas_error', to_jsonb(v_lista));
END $$;

-- ---------------------------------------------------------------------
-- 6 · Una página de la vista previa: hasta 200 filas desde la posición
-- p_desde. Misma forma que la vista previa de antes: errores (de la última
-- revisión) y los 30 factores, F8 a F37, de las filas sin error, que se
-- calculan aquí solo para la página.
-- ---------------------------------------------------------------------
CREATE FUNCTION public.pagina_carga_montos(p_carga uuid, p_desde integer, p_cantidad integer)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
  v_resultado jsonb;
BEGIN
  PERFORM privado.verificar_carga_preparada(p_carga);
  IF p_desde IS NULL OR p_desde < 1 OR p_cantidad IS NULL OR p_cantidad < 1 OR p_cantidad > 200 THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:pagina: se piden de 1 a 200 filas desde la posición 1' USING ERRCODE = '22023';
  END IF;

  WITH p AS MATERIALIZED (
    SELECT x.posicion, x.fila, x.montos, x.errores
      FROM carga_preparacion x
     WHERE x.carga_id = p_carga AND x.posicion BETWEEN p_desde AND p_desde + p_cantidad - 1
  ),
  a AS MATERIALIZED (
    SELECT array_agg(p.fila ORDER BY p.posicion) AS fila, array_agg(p.montos ORDER BY p.posicion) AS montos
      FROM p WHERE p.errores IS NULL
  ),
  fx AS (
    SELECT a.fila[c.posicion] AS fila, c.factores
      FROM a CROSS JOIN LATERAL privado.calculo_montos_lote(a.montos) c
     WHERE a.montos IS NOT NULL AND c.codigo IS NULL
  )
  SELECT jsonb_build_object(
           'errores', coalesce((SELECT jsonb_agg(e ORDER BY p.posicion, o.n)
                                  FROM p CROSS JOIN LATERAL jsonb_array_elements(p.errores) WITH ORDINALITY AS o(e, n)
                                 WHERE p.errores IS NOT NULL), '[]'::jsonb),
           'factores', coalesce((SELECT jsonb_agg(jsonb_build_object(
                                          'fila', fx.fila,
                                          'f', jsonb_build_array(
                                                 fx.factores ->> '8',  fx.factores ->> '9',  fx.factores ->> '10',
                                                 fx.factores ->> '11', fx.factores ->> '12', fx.factores ->> '13',
                                                 fx.factores ->> '14', fx.factores ->> '15', fx.factores ->> '16',
                                                 fx.factores ->> '17', fx.factores ->> '18', fx.factores ->> '19',
                                                 fx.factores ->> '20', fx.factores ->> '21', fx.factores ->> '22',
                                                 fx.factores ->> '23', fx.factores ->> '24', fx.factores ->> '25',
                                                 fx.factores ->> '26', fx.factores ->> '27', fx.factores ->> '28',
                                                 fx.factores ->> '29', fx.factores ->> '30', fx.factores ->> '31',
                                                 fx.factores ->> '32', fx.factores ->> '33', fx.factores ->> '34',
                                                 fx.factores ->> '35', fx.factores ->> '36', fx.factores ->> '37'))
                                        ORDER BY fx.fila)
                                   FROM fx), '[]'::jsonb))
    INTO v_resultado;
  RETURN v_resultado;
END $$;

-- ---------------------------------------------------------------------
-- 7 · Grabar la carga preparada, en una sola llamada y atómica. Orden de
-- las verificaciones: archivo, carga, filas completas, errores, grabado.
-- Vuelve a validar y a calcular todo desde la tabla (no usa errores ni
-- factores guardados) y, si graba, borra la carga preparada.
-- ---------------------------------------------------------------------
CREATE FUNCTION public.grabar_carga_preparada(p_nombre_archivo text, p_ruta text, p_carga uuid, p_total integer)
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
  IF p_total IS NULL OR p_total < 1 OR p_total > 10000 THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:total: el total de filas va de 1 a 10.000' USING ERRCODE = '22023';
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
      FROM carga_preparacion p
      JOIN r ON r.posicion = p.posicion AND r.codigo IS NULL AND r.factores IS NOT NULL
     WHERE p.carga_id = p_carga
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
-- 8 · Descartar una carga preparada (otro archivo, salir de la página)
-- ---------------------------------------------------------------------
CREATE FUNCTION public.descartar_carga_preparada(p_carga uuid)
RETURNS void
LANGUAGE sql
SET search_path = public
AS $$
  DELETE FROM carga_preparacion p WHERE p.carga_id = p_carga AND p.usuario_id = (SELECT auth.uid());
$$;

-- ---------------------------------------------------------------------
-- 9 · Permisos: nada para PUBLIC ni anon; EXECUTE para authenticated
-- ---------------------------------------------------------------------
REVOKE ALL ON FUNCTION
  privado.revisar_carga_preparada(uuid),
  privado.verificar_carga_preparada(uuid),
  public.preparar_lote_montos(uuid, integer, jsonb),
  public.revisar_carga_preparada(uuid),
  public.pagina_carga_montos(uuid, integer, integer),
  public.grabar_carga_preparada(text, text, uuid, integer),
  public.descartar_carga_preparada(uuid)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION
  privado.revisar_carga_preparada(uuid),
  privado.verificar_carga_preparada(uuid),
  public.preparar_lote_montos(uuid, integer, jsonb),
  public.revisar_carga_preparada(uuid),
  public.pagina_carga_montos(uuid, integer, integer),
  public.grabar_carga_preparada(text, text, uuid, integer),
  public.descartar_carga_preparada(uuid)
TO authenticated;
