-- =====================================================================
-- HU-13 · Z-7, puntos 1 y 2 (adendas 4 y 5 de D31)
--
--  · Punto 1 · privado.calculo_montos_lote: la ÚNICA definición de las
--    reglas de montos, por conjuntos. Para cada posición del arreglo devuelve
--    el primer error (etapa, código, columna, detalle y mensaje) o, si los
--    montos pasan la etapa MONTOS, sus 30 factores. Mismo orden de detección y
--    mismos textos que la migración 20261205120000.
--    error_montos, error_calculo_montos y factores_de_montos quedan como
--    envolturas de una fila sobre ella, con su firma de hoy.
--  · Sin la defensa con error_factores en la vista previa ni en el grabado de
--    montos (adenda 4): con mayor resto F8 a F19 suman 1, FACTOR_FUERA_DE_RANGO
--    cubre los créditos y ct_validar_suma_factores sigue al grabar.
--  · privado.revisar_carga_montos: los errores y los factores de una carga de
--    montos, una sola vez. La usan la vista previa y el grabado.
--  · Punto 2 · privado.grabar_filas_carga se sigue usando, para los dos tipos.
--    Cambia cómo recibe las filas: la temporal carga_filas, que llena
--    privado.cargar_filas_carga (el mismo INSERT de hoy, sacado de ella). El
--    grabado de montos pone en carga_filas los factores que acaba de calcular
--    la base, sin rearmar el jsonb de la carga.
--
-- Reglas que no cambian: la matriz RLS, la bitácora, los triggers, ningún
-- SECURITY DEFINER nuevo, ningún service_role.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Punto 1 · Reglas de montos por conjuntos.
-- p_montos  un objeto {"columna": "monto"} por posición; NULL o algo que no
--           sea objeto es MONTO_INVALIDO:montos.
-- etapa     'MONTOS'  (reglas de validar_montos: en cada par, en el orden de
--                      jsonb_each, columna, tipo, negativo y formato)
--           'CALCULO' (después: MONTOS_EN_CERO y FACTOR_FUERA_DE_RANGO con la
--                      columna menor)
--           NULL      sin error
-- factores  {"8": "0.52277431", …} cuando la etapa MONTOS pasa y la suma de 8
--           a 19 no es 0 (también con FACTOR_FUERA_DE_RANGO). F8 a F19 por
--           mayor resto (suman exactamente 1; con restos iguales, la columna
--           menor) y F20 a F37 con round(monto / suma, 8).
-- ---------------------------------------------------------------------
CREATE FUNCTION privado.calculo_montos_lote(p_montos jsonb[])
RETURNS TABLE (posicion integer, etapa text, codigo text, columna smallint, detalle text, mensaje text, factores jsonb)
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  WITH entrada AS (
    SELECT u.posicion::int AS posicion, u.montos,
           coalesce(jsonb_typeof(u.montos) = 'object', false) AS es_objeto
      FROM unnest(p_montos) WITH ORDINALITY AS u(montos, posicion)
  ),
  -- Etapa MONTOS: cada par, leído una sola vez, con la primera regla que no cumple
  pares AS MATERIALIZED (
    SELECT e.posicion, p.orden, p.clave, p.texto,
           CASE
             -- atajo del caso común: columna válida y monto positivo con formato (solo string o number calzan)
             WHEN p.clave ~ '^(8|9|[12][0-9]|3[0-7])$' AND p.texto ~ '^[0-9]{1,10}(\.[0-9]{1,8})?$' THEN NULL
             WHEN p.clave !~ '^(8|9|[12][0-9]|3[0-7])$' THEN 1
             WHEN p.tipo NOT IN ('string', 'number') THEN 2
             WHEN p.texto ~ '^-[0-9]+(\.[0-9]+)?$' AND p.texto !~ '^-0+(\.0+)?$' THEN 3
             WHEN p.texto !~ '^-?[0-9]{1,10}(\.[0-9]{1,8})?$' THEN 4
           END AS regla
      FROM entrada e
     CROSS JOIN LATERAL (SELECT j.key AS clave, jsonb_typeof(j.value) AS tipo, btrim(j.value #>> '{}') AS texto, j.orden
                           FROM jsonb_each(e.montos) WITH ORDINALITY AS j(key, value, orden)) p
     WHERE e.es_objeto
  ),
  primer_par AS (
    SELECT DISTINCT ON (pa.posicion) pa.posicion, pa.clave, pa.regla
      FROM pares pa
     WHERE pa.regla IS NOT NULL
     ORDER BY pa.posicion, pa.orden
  ),
  error_montos AS MATERIALIZED (
    SELECT e.posicion,
           CASE WHEN NOT e.es_objeto THEN 'MONTO_INVALIDO'
                WHEN pp.regla = 3 THEN 'MONTO_NEGATIVO'
                WHEN pp.regla IS NOT NULL THEN 'MONTO_INVALIDO' END AS codigo,
           CASE WHEN e.es_objeto AND pp.regla IN (2, 3, 4) THEN pp.clave::smallint END AS columna,
           CASE WHEN NOT e.es_objeto THEN 'montos'
                WHEN pp.regla = 1 THEN left(pp.clave, 10)
                WHEN pp.regla IN (2, 4) THEN pp.clave END AS detalle,
           pp.regla
      FROM entrada e
      LEFT JOIN primer_par pp ON pp.posicion = e.posicion
  ),
  -- Los montos presentes de las filas que pasan la etapa MONTOS (un monto ausente vale 0)
  montos AS MATERIALIZED (
    SELECT pa.posicion, pa.clave::int AS columna, pa.texto::numeric AS monto
      FROM pares pa
      JOIN error_montos em ON em.posicion = pa.posicion AND em.codigo IS NULL
  ),
  totales AS MATERIALIZED (
    SELECT m.posicion, nullif(sum(m.monto) FILTER (WHERE m.columna <= 19), 0) AS total
      FROM montos m
     GROUP BY m.posicion
  ),
  partes AS MATERIALIZED (
    SELECT m.posicion, m.columna, m.monto, t.total,
           CASE WHEN m.columna <= 19 THEN div(m.monto * 100000000, t.total) END AS unidades,
           CASE WHEN m.columna <= 19 THEN mod(m.monto * 100000000, t.total) END AS resto
      FROM montos m
      JOIN totales t ON t.posicion = m.posicion
     WHERE t.total IS NOT NULL
  ),
  -- Mayor resto: una columna ausente tiene resto 0 y nunca recibe una unidad
  -- (las columnas con resto mayor que 0 siempre son más que las unidades que faltan)
  puestos AS (
    SELECT p.*,
           100000000 - sum(p.unidades) OVER (PARTITION BY p.posicion) AS faltan,
           row_number() OVER (PARTITION BY p.posicion ORDER BY p.resto DESC NULLS LAST, p.columna) AS puesto
      FROM partes p
  ),
  -- Los factores calculados de cada fila, una vez
  factores AS MATERIALIZED (
    SELECT p.posicion,
           count(*) AS presentes,
           jsonb_object_agg(
             p.columna::text,
             (CASE WHEN p.columna <= 19
                   THEN (p.unidades + CASE WHEN p.puesto <= p.faltan THEN 1 ELSE 0 END) / 100000000.0
                   ELSE round(p.monto / p.total, 8) END)::numeric(18,8)::text) AS calculados,
           min(p.columna) FILTER (WHERE round(p.monto / p.total, 8) > 1) AS fuera_de_rango
      FROM puestos p
     GROUP BY p.posicion
  ),
  calculo AS (
    SELECT em.posicion,
           f.posicion IS NULL AS en_cero,
           f.fuera_de_rango
      FROM error_montos em
      LEFT JOIN factores f ON f.posicion = em.posicion
     WHERE em.codigo IS NULL
  ),
  errores AS (
    SELECT em.posicion,
           CASE WHEN em.codigo IS NOT NULL THEN 'MONTOS'
                WHEN ca.en_cero OR ca.fuera_de_rango IS NOT NULL THEN 'CALCULO' END AS etapa,
           coalesce(em.codigo,
                    CASE WHEN ca.en_cero THEN 'MONTOS_EN_CERO'
                         WHEN ca.fuera_de_rango IS NOT NULL THEN 'FACTOR_FUERA_DE_RANGO' END) AS codigo,
           CASE WHEN em.codigo IS NOT NULL THEN em.columna
                WHEN NOT ca.en_cero THEN ca.fuera_de_rango::smallint END AS columna,
           CASE WHEN em.codigo IS NOT NULL THEN em.detalle
                WHEN NOT ca.en_cero THEN ca.fuera_de_rango::text END AS detalle,
           em.regla
      FROM error_montos em
      LEFT JOIN calculo ca ON ca.posicion = em.posicion
  )
  SELECT er.posicion, er.etapa, er.codigo, er.columna, er.detalle,
         CASE
           WHEN er.codigo = 'MONTO_INVALIDO' AND er.regla IS NULL
             THEN format('%s:%s: se espera un objeto {"columna": "monto"}', er.codigo, er.detalle)
           WHEN er.regla = 1 THEN format('%s:%s: la columna no existe (8 a 37)', er.codigo, er.detalle)
           WHEN er.regla = 2 THEN format('%s:%s: el monto debe ser un número', er.codigo, er.detalle)
           WHEN er.regla = 3 THEN format('%s: los montos no pueden ser negativos (columna %s)', er.codigo, er.columna)
           WHEN er.regla = 4 THEN format('%s:%s: hasta 10 dígitos enteros y 8 decimales, sin signo', er.codigo, er.detalle)
           WHEN er.codigo = 'MONTOS_EN_CERO'
             THEN format('%s: los montos de las columnas 8 a 19 suman cero; no se pueden calcular los factores', er.codigo)
           WHEN er.codigo = 'FACTOR_FUERA_DE_RANGO'
             THEN format('%s:%s: el monto supera la suma de las columnas 8 a 19 (factor mayor que 1)', er.codigo, er.detalle)
         END,
         -- las 30 columnas: si faltan (montos ausentes), van en 0
         CASE WHEN f.presentes = 30 THEN f.calculados
              WHEN f.posicion IS NOT NULL THEN '{"8": "0.00000000", "9": "0.00000000", "10": "0.00000000", "11": "0.00000000", "12": "0.00000000", "13": "0.00000000", "14": "0.00000000", "15": "0.00000000", "16": "0.00000000", "17": "0.00000000", "18": "0.00000000", "19": "0.00000000", "20": "0.00000000", "21": "0.00000000", "22": "0.00000000", "23": "0.00000000", "24": "0.00000000", "25": "0.00000000", "26": "0.00000000", "27": "0.00000000", "28": "0.00000000", "29": "0.00000000", "30": "0.00000000", "31": "0.00000000", "32": "0.00000000", "33": "0.00000000", "34": "0.00000000", "35": "0.00000000", "36": "0.00000000", "37": "0.00000000"}'::jsonb || f.calculados END
    FROM errores er
    LEFT JOIN factores f ON f.posicion = er.posicion
   ORDER BY er.posicion
$$;

-- ---------------------------------------------------------------------
-- Envolturas de una fila: misma firma y mismo comportamiento que hoy.
-- error_montos: solo la etapa MONTOS (validar_montos, HU-06).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION privado.error_montos(
  p_montos jsonb,
  OUT o_codigo text,
  OUT o_columna smallint,
  OUT o_detalle text,
  OUT o_mensaje text)
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  SELECT CASE WHEN l.etapa = 'MONTOS' THEN l.codigo END,
         CASE WHEN l.etapa = 'MONTOS' THEN l.columna END,
         CASE WHEN l.etapa = 'MONTOS' THEN l.detalle END,
         CASE WHEN l.etapa = 'MONTOS' THEN l.mensaje END
    FROM privado.calculo_montos_lote(ARRAY[p_montos]) l
$$;

-- error_calculo_montos: el primer error de las dos etapas (calcular_factores, HU-06)
CREATE OR REPLACE FUNCTION privado.error_calculo_montos(
  p_montos jsonb,
  OUT o_codigo text,
  OUT o_columna smallint,
  OUT o_detalle text,
  OUT o_mensaje text)
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  SELECT l.codigo, l.columna, l.detalle, l.mensaje
    FROM privado.calculo_montos_lote(ARRAY[p_montos]) l
$$;

-- factores_de_montos: los 30 factores de montos que ya pasaron
-- error_calculo_montos; NULL si la suma de 8 a 19 es 0.
CREATE OR REPLACE FUNCTION privado.factores_de_montos(p_montos jsonb)
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  SELECT l.factores FROM privado.calculo_montos_lote(ARRAY[p_montos]) l
$$;

-- ---------------------------------------------------------------------
-- Errores y factores de una carga de montos, calculados una sola vez.
-- Una fila por error (orden 1 a 6 cabecera, 7 montos, 8 llave) y una fila
-- con los factores de cada fila cuyos montos no tienen error. Un monto
-- ausente vale 0, y una fila sin «montos» se lee como {} (Z-6), como hoy.
-- Quien la llama ya pasó privado.verificar_filas_carga.
-- ---------------------------------------------------------------------
CREATE FUNCTION privado.revisar_carga_montos(p_filas jsonb)
RETURNS TABLE (fila integer, orden integer, columna text, codigo text, detalle text, mensaje text, factores jsonb)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
  WITH m AS MATERIALIZED (
    SELECT x.fila::int AS fila, coalesce(x.montos, '{}'::jsonb) AS montos, x.posicion::int AS posicion
      FROM ROWS FROM (jsonb_to_recordset(p_filas) AS (fila text, montos jsonb)) WITH ORDINALITY AS x(fila, montos, posicion)
  ),
  l AS MATERIALIZED (
    SELECT * FROM privado.calculo_montos_lote((SELECT array_agg(m.montos ORDER BY m.posicion) FROM m))
  )
  SELECT c.fila, c.orden, c.columna, c.codigo, c.detalle, c.mensaje, NULL::jsonb
    FROM privado.errores_cabecera_carga(p_filas, true) c
  UNION ALL
  SELECT m.fila, 7,
         CASE WHEN l.columna IS NOT NULL THEN 'M' || l.columna
              WHEN l.codigo = 'MONTOS_EN_CERO' THEN 'M8-M19'
              ELSE 'MONTOS' END,
         l.codigo, l.detalle, l.mensaje, NULL::jsonb
    FROM m JOIN l ON l.posicion = m.posicion
   WHERE l.codigo IS NOT NULL
  UNION ALL
  SELECT m.fila, NULL, NULL, NULL, NULL, NULL, l.factores
    FROM m JOIN l ON l.posicion = m.posicion
   WHERE l.codigo IS NULL
$$;

-- ---------------------------------------------------------------------
-- C-5 · Vista previa de la carga de montos. Misma firma y misma respuesta:
-- {errores: [{fila, columna, codigo, detalle, mensaje}],
--  factores: [{fila, f: [30 textos, F8 a F37]}]}; solo las filas sin ningún
-- error traen factores. Orden de los errores de una fila: cabecera (1 a 6),
-- montos (7) y llave (8). Sin la defensa de error_factores (adenda 4 de D31).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.previsualizar_carga_montos(p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_resultado jsonb;
BEGIN
  PERFORM privado.verificar_filas_carga(p_filas);

  WITH r AS MATERIALIZED (
    SELECT * FROM privado.revisar_carga_montos(p_filas)
  ),
  errores AS (
    SELECT * FROM r WHERE r.codigo IS NOT NULL
  )
  SELECT jsonb_build_object(
           'errores', coalesce((SELECT jsonb_agg(jsonb_build_object(
                                         'fila', er.fila, 'columna', er.columna, 'codigo', er.codigo,
                                         'detalle', er.detalle, 'mensaje', er.mensaje)
                                       ORDER BY er.fila, er.orden)
                                  FROM errores er), '[]'::jsonb),
           'factores', coalesce((SELECT jsonb_agg(jsonb_build_object(
                                          'fila', fx.fila,
                                          'f', (SELECT jsonb_agg(fx.factores ->> g.n::text ORDER BY g.n)
                                                  FROM generate_series(8, 37) AS g(n)))
                                        ORDER BY fx.fila)
                                   FROM r fx
                                  WHERE fx.factores IS NOT NULL
                                    AND NOT EXISTS (SELECT 1 FROM errores er WHERE er.fila = fx.fila)), '[]'::jsonb))
    INTO v_resultado;
  RETURN v_resultado;
END $$;

-- ---------------------------------------------------------------------
-- Punto 2 · Las filas ya validadas de una carga, en la temporal carga_filas
-- de esta transacción (el INSERT que estaba al comienzo de
-- grabar_filas_carga). Con MONTO no se leen los «factores» del cliente:
-- grabar_carga_montos pone los que calcula la base.
-- ---------------------------------------------------------------------
CREATE FUNCTION privado.cargar_filas_carga(p_tipo text, p_filas jsonb)
RETURNS void
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF p_tipo IS NULL OR p_tipo NOT IN ('FACTOR', 'MONTO') THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:tipo: el tipo de carga es FACTOR o MONTO' USING ERRCODE = '22023';
  END IF;
  CREATE TEMP TABLE IF NOT EXISTS carga_filas (
    fila integer, ejercicio smallint, mercado char(2), instrumento text, fecha_pago date, secuencia integer,
    descripcion text, factores jsonb, montos jsonb, id_propia bigint, id_oficial bigint, nueva boolean NOT NULL DEFAULT false
  ) ON COMMIT DROP;
  TRUNCATE carga_filas;
  INSERT INTO carga_filas (fila, ejercicio, mercado, instrumento, fecha_pago, secuencia, descripcion, factores, montos)
  SELECT x.fila::int, btrim(x.ejercicio)::smallint, btrim(x.mercado), upper(btrim(x.nemo)),
         make_date(substr(btrim(x.fec_pago), 7, 4)::int, substr(btrim(x.fec_pago), 4, 2)::int, substr(btrim(x.fec_pago), 1, 2)::int),
         btrim(x.sec_eve)::int, btrim(x.descripcion),
         CASE WHEN p_tipo = 'FACTOR' THEN coalesce(x.factores, '{}'::jsonb) END,
         CASE WHEN p_tipo = 'MONTO' THEN coalesce(x.montos, '{}'::jsonb) END
    FROM jsonb_to_recordset(p_filas) AS x(fila text, ejercicio text, mercado text, nemo text, fec_pago text,
                                          sec_eve text, descripcion text, factores jsonb, montos jsonb);
END $$;

-- ---------------------------------------------------------------------
-- C-6 · Grabación de una carga ya validada, por conjuntos y en la
-- transacción de quien llama. Lee las filas de carga_filas (llenada con
-- privado.cargar_filas_carga y, con MONTO, con sus factores). El resto es
-- igual que hoy: llave propia, llave oficial y ajuste, INSERT de las nuevas,
-- UPDATE solo de lo que cambia. La corredora sale de la sesión.
-- ---------------------------------------------------------------------
DROP FUNCTION privado.grabar_filas_carga(text, text, text, jsonb);

CREATE FUNCTION privado.grabar_filas_carga(p_tipo text, p_nombre_archivo text, p_ruta text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_corredor integer := mi_corredor();
  v_carga    bigint;
  v_nuevas   integer;
  v_ajustes  integer;
  v_actualizadas integer;
BEGIN
  IF v_corredor IS NULL OR NOT coalesce(es_analista(), false) THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede cargar calificaciones' USING ERRCODE = '42501';
  END IF;
  IF p_tipo IS NULL OR p_tipo NOT IN ('FACTOR', 'MONTO') THEN
    RAISE EXCEPTION 'CARGA_INVALIDA:tipo: el tipo de carga es FACTOR o MONTO' USING ERRCODE = '22023';
  END IF;

  INSERT INTO cargas_masivas (tipo, nombre_archivo, ruta_storage, filas_total, filas_error, estado, usuario_id, corredor_id)
  VALUES (p_tipo, p_nombre_archivo, p_ruta, (SELECT count(*) FROM carga_filas), 0, 'GRABADA', auth.uid(), v_corredor)
  RETURNING id INTO v_carga;

  -- Llave de negocio: primero una calificación de la corredora (propia o su ajuste), luego la oficial
  UPDATE carga_filas t SET id_propia = c.id
    FROM calificaciones c
   WHERE c.corredor_id = v_corredor AND c.ejercicio = t.ejercicio AND c.mercado = t.mercado
     AND c.instrumento = t.instrumento AND c.fecha_pago = t.fecha_pago AND c.secuencia_evento = t.secuencia;
  UPDATE carga_filas t SET id_oficial = c.id
    FROM calificaciones c
   WHERE t.id_propia IS NULL AND c.corredor_id IS NULL AND c.ejercicio = t.ejercicio AND c.mercado = t.mercado
     AND c.instrumento = t.instrumento AND c.fecha_pago = t.fecha_pago AND c.secuencia_evento = t.secuencia;

  -- RF-08 · la llave de una oficial sin ajuste: se crea el ajuste (Z-3 de D27) y se actualiza como propio
  UPDATE carga_filas t SET id_propia = a.ajuste_id, nueva = true
    FROM privado.crear_ajustes((SELECT array_agg(id_oficial) FROM carga_filas WHERE id_oficial IS NOT NULL)) a
   WHERE t.id_oficial = a.oficial_id;
  GET DIAGNOSTICS v_ajustes = ROW_COUNT;

  -- Filas nuevas: INSERT por conjunto, origen ARCHIVO
  WITH insertadas AS (
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, carga_id, creado_por)
    SELECT t.ejercicio, t.mercado, t.instrumento, t.fecha_pago, t.secuencia, v_corredor,
           t.descripcion, false, 0, 'ARCHIVO', v_carga, auth.uid()
      FROM carga_filas t
     WHERE t.id_propia IS NULL
    RETURNING id, ejercicio, mercado, instrumento, fecha_pago, secuencia_evento)
  UPDATE carga_filas t SET id_propia = i.id, nueva = true
    FROM insertadas i
   WHERE t.id_propia IS NULL AND i.ejercicio = t.ejercicio AND i.mercado = t.mercado AND i.instrumento = t.instrumento
     AND i.fecha_pago = t.fecha_pago AND i.secuencia_evento = t.secuencia;
  GET DIAGNOSTICS v_nuevas = ROW_COUNT;

  INSERT INTO factores (calificacion_id, columna, monto, factor)
  SELECT t.id_propia, s.numero,
         CASE WHEN p_tipo = 'MONTO' THEN coalesce(nullif(btrim(t.montos ->> s.numero::text), '')::numeric, 0)::numeric(18,8) END,
         coalesce(nullif(btrim(t.factores ->> s.numero::text), '')::numeric, 0)::numeric(18,8)
    FROM carga_filas t
   CROSS JOIN columnas_sii s
   WHERE t.nueva AND t.id_oficial IS NULL;

  -- Filas que ya existían (y los ajustes recién creados): cabecera, montos y factores que cambian
  UPDATE calificaciones c
     SET descripcion = t.descripcion, origen = 'ARCHIVO', carga_id = v_carga
    FROM carga_filas t
   WHERE c.id = t.id_propia AND (t.id_oficial IS NOT NULL OR NOT t.nueva);
  UPDATE factores f
     SET monto = n.monto, factor = n.factor
    FROM (SELECT t.id_propia AS id, s.numero AS columna,
                 CASE WHEN p_tipo = 'MONTO' THEN coalesce(nullif(btrim(t.montos ->> s.numero::text), '')::numeric, 0)::numeric(18,8) END AS monto,
                 coalesce(nullif(btrim(t.factores ->> s.numero::text), '')::numeric, 0)::numeric(18,8) AS factor
            FROM carga_filas t CROSS JOIN columnas_sii s
           WHERE t.id_oficial IS NOT NULL OR NOT t.nueva) n
   WHERE f.calificacion_id = n.id AND f.columna = n.columna
     AND (f.monto IS DISTINCT FROM n.monto OR f.factor IS DISTINCT FROM n.factor);

  SELECT count(*) FILTER (WHERE NOT nueva) INTO v_actualizadas FROM carga_filas;
  RETURN jsonb_build_object('carga_id', v_carga, 'insertadas', v_nuevas + v_ajustes, 'actualizadas', v_actualizadas);
END $$;

-- ---------------------------------------------------------------------
-- grabar_carga_factores (HU-11): misma firma, mismos códigos y el mismo
-- comportamiento; las filas pasan por carga_filas.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.grabar_carga_factores(p_nombre_archivo text, p_ruta text, p_filas jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = public
SET statement_timeout = '60s'
AS $$
DECLARE
  v_nombre  text;
  v_errores jsonb;
BEGIN
  v_nombre := privado.verificar_archivo_carga(p_nombre_archivo, p_ruta);
  -- Se vuelve a validar todo: con un error, nada se graba
  v_errores := validar_carga_factores(p_filas);
  IF jsonb_array_length(v_errores) > 0 THEN
    RAISE EXCEPTION 'CARGA_CON_ERRORES:%: la carga tiene errores; corrígelos y vuelve a intentarlo', jsonb_array_length(v_errores)
      USING ERRCODE = '22023';
  END IF;
  -- Con FACTOR se ignora cualquier «montos» y el monto queda en NULL, como hoy
  PERFORM privado.cargar_filas_carga('FACTOR', p_filas);
  RETURN privado.grabar_filas_carga('FACTOR', v_nombre, p_ruta);
END $$;

-- ---------------------------------------------------------------------
-- C-6 · Grabado de la carga de montos. Vuelve a validar todo y a calcular
-- los factores en la misma transacción, una sola vez; nunca usa factores del
-- cliente. Con un error responde CARGA_CON_ERRORES y no graba nada.
-- ---------------------------------------------------------------------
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

  -- Los errores y los factores de la base, una sola vez
  CREATE TEMP TABLE IF NOT EXISTS carga_revision (fila integer, codigo text, factores jsonb) ON COMMIT DROP;
  TRUNCATE carga_revision;
  INSERT INTO carga_revision (fila, codigo, factores)
  SELECT r.fila, r.codigo, r.factores FROM privado.revisar_carga_montos(p_filas) r;

  SELECT count(*) INTO v_errores FROM carga_revision WHERE codigo IS NOT NULL;
  IF v_errores > 0 THEN
    RAISE EXCEPTION 'CARGA_CON_ERRORES:%: la carga tiene errores; corrígelos y vuelve a intentarlo', v_errores
      USING ERRCODE = '22023';
  END IF;

  -- Cada fila con los factores que acaba de calcular la base
  PERFORM privado.cargar_filas_carga('MONTO', p_filas);
  UPDATE carga_filas t SET factores = r.factores
    FROM carga_revision r
   WHERE r.fila = t.fila AND r.factores IS NOT NULL;

  RETURN privado.grabar_filas_carga('MONTO', v_nombre, p_ruta);
END $$;

-- ---------------------------------------------------------------------
-- C-7 · Permisos: nada para PUBLIC ni anon; EXECUTE para authenticated en
-- las funciones nuevas o redefinidas (mismo patrón que la HU-11 y la HU-13).
-- ---------------------------------------------------------------------
REVOKE ALL ON FUNCTION
  privado.calculo_montos_lote(jsonb[]),
  privado.error_montos(jsonb),
  privado.error_calculo_montos(jsonb),
  privado.factores_de_montos(jsonb),
  privado.revisar_carga_montos(jsonb),
  privado.cargar_filas_carga(text, jsonb),
  privado.grabar_filas_carga(text, text, text),
  public.previsualizar_carga_montos(jsonb),
  public.grabar_carga_factores(text, text, jsonb),
  public.grabar_carga_montos(text, text, jsonb)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION
  privado.calculo_montos_lote(jsonb[]),
  privado.error_montos(jsonb),
  privado.error_calculo_montos(jsonb),
  privado.factores_de_montos(jsonb),
  privado.revisar_carga_montos(jsonb),
  privado.cargar_filas_carga(text, jsonb),
  privado.grabar_filas_carga(text, text, text),
  public.previsualizar_carga_montos(jsonb),
  public.grabar_carga_factores(text, text, jsonb),
  public.grabar_carga_montos(text, text, jsonb)
TO authenticated;
