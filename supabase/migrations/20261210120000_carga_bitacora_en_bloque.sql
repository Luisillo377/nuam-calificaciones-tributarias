-- =====================================================================
-- HU-13 · Z-13 · adenda 16 de D31: optimizar y medir (NUAM-33)
--
-- Medido el 10-dic con 10.000 filas nuevas por montos (30 montos de 19
-- caracteres), como analista y dentro de BEGIN … ROLLBACK (nada quedó).
-- Tiempos del servidor, sin red:
--
--   grabar_carga_preparada (sin los diferidos) ......... 45,9 s
--     · revisar + llenar carga_filas ............ 29,5–32,3 s  ← (2)
--     · INSERT de 300.000 factores ................ 9,0–11,0 s
--       (4,8 s son las dos llaves foráneas, fila por fila)
--   diferido ct_bitacora_insert .................. 12,3–17,1 s  ← (1) y (4)
--     · fotos con fn_foto_calificacion ............... 1,24 s
--     · las mismas fotos por conjunto ................ 0,67 s (0 diferencias)
--     · INSERT en la tabla bitacora real ...... 11,5–13,9 s
--       (en una copia con el mismo índice GIN vacío: 0,9 s)
--     · los 10.000 disparos, con su entrada ya escrita: 0,13–0,29 s
--   diferido ct_validar_suma_factores ............. 1,9–3,6 s
--   preparar_lote_montos (1.000 filas) .......... 0,36–0,54 s  ← (3)
--   revisar_carga_preparada ........................ 3,1 s
--     · calculo_montos_lote ......................... 2,5 s
--     · errores_cabecera_lote ....................... 0,3 s
--
-- (1) Bitácora de la carga en bloque. Desde la Z-8 el primer disparo de
--     ct_bitacora_insert ya escribe todas las entradas INSERT de la
--     transacción en un solo INSERT. Ahora además toma las fotos por
--     conjunto, con la misma expresión de fn_foto_calificacion escrita
--     en línea, sin una llamada por calificación. Lo hace el trigger que ya
--     existe, que es SECURITY DEFINER: authenticated no puede escribir en
--     bitacora, y la regla de siempre es no crear SECURITY DEFINER nuevos.
--     La foto se sigue tomando en el COMMIT: las entradas son las de hoy.
--     Las operaciones de una sola calificación pasan por la misma rama de
--     siempre. Equivalencia: prueba B9 de pruebas_nube.sql.
-- (2) grabar_carga_preparada: el JOIN entre carga_preparacion y la revisión
--     (10.000 filas en un CTE) se resolvía con un Nested Loop: 99.990.000
--     filas descartadas y 7,6 millones de bloques temporales releídos. El
--     planificador estima 1 fila en carga_preparacion, que casi siempre está
--     vacía. Ahora cada fila revisada busca la suya por la llave primaria
--     (LATERAL con OFFSET 0, que el planificador no puede reordenar).
--     Mismas filas, mismo resultado.
-- (3) preparar_lote_montos: usuario_id y corredor_id se calculan una vez por
--     lote y no con los DEFAULT de cada fila (mi_corredor() revisa la
--     sesión vigente en cada llamada). La RLS de INSERT sigue exigiendo
--     que sean los del analista.
-- (4) ix_bitacora_jsonb: DECISIÓN DEL TECH LEAD, ver la sección 4.
--
-- Reglas: ningún SECURITY DEFINER nuevo; mismos nombres, firmas, permisos,
-- códigos y mensajes de error; search_path fijo; todo DELETE y UPDATE con
-- WHERE (safeupdate de la API).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1 · Bitácora de INSERT en bloque, con fotos por conjunto
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.tg_bitacora_insert() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.bitacora b WHERE b.calificacion_id = NEW.id AND b.accion = 'INSERT') THEN
    RETURN NULL;
  END IF;
  IF to_regclass('pg_temp.bitacora_insert_cola') IS NOT NULL THEN
    -- La foto es la de fn_foto_calificacion, en línea: la fila sin creado_en ni
    -- modificado_en, más sus factores distintos de 0 ordenados por columna.
    -- Si la calificación ya no existe (insertada y borrada antes del COMMIT),
    -- la foto es nula, igual que fn_foto_calificacion.
    INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
    SELECT auth.uid(), q.corredor_id, 'INSERT', q.origen, q.calificacion_id, NULL,
           CASE WHEN c.id IS NOT NULL THEN
             to_jsonb(c) - 'creado_en' - 'modificado_en'
             || jsonb_build_object('factores',
                  (SELECT coalesce(jsonb_object_agg(f.columna, f.factor ORDER BY f.columna) FILTER (WHERE f.factor <> 0), '{}'::jsonb)
                     FROM public.factores f WHERE f.calificacion_id = c.id))
           END
      FROM pg_temp.bitacora_insert_cola q
      LEFT JOIN public.calificaciones c ON c.id = q.calificacion_id
     WHERE NOT EXISTS (SELECT 1 FROM public.bitacora b WHERE b.calificacion_id = q.calificacion_id AND b.accion = 'INSERT')
     ORDER BY q.orden;
    DELETE FROM pg_temp.bitacora_insert_cola WHERE true;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.bitacora b WHERE b.calificacion_id = NEW.id AND b.accion = 'INSERT') THEN
    INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
    VALUES (auth.uid(), NEW.corredor_id, 'INSERT', NEW.origen, NEW.id, NULL, public.fn_foto_calificacion(NEW.id));
  END IF;
  RETURN NULL;
END $$;

-- ---------------------------------------------------------------------
-- 2 · Grabar la carga preparada sin Nested Loop (cuerpo de 20261208120000;
-- solo cambia el INSERT en carga_filas)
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

  -- Cada fila revisada sin error busca la suya en carga_preparacion. OFFSET 0
  -- impide que el planificador aplane el LATERAL y vuelva al Nested Loop que
  -- recorría la revisión entera por cada fila. La búsqueda va por posición y
  -- por fila (las dos salen de la misma fila de carga_preparacion): así es
  -- exacta con cualquiera de los dos índices únicos, aunque el planificador
  -- crea que la tabla está vacía (con solo la posición eligió (carga_id, fila)
  -- y recorría las 10.000 filas de la carga en cada búsqueda).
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
-- 3 · Preparar un lote con el usuario y la corredora calculados una vez
-- (cuerpo de 20261208120000; solo cambia el INSERT)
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

-- ---------------------------------------------------------------------
-- 4 · DECISIÓN DEL TECH LEAD: ix_bitacora_jsonb
-- Índice GIN (jsonb_path_ops) sobre valor_nuevo, de 38 MB y 0 usos: la app
-- filtra la bitácora por fecha, acción, usuario, corredora y calificación,
-- nunca por el contenido de la foto. Cada carga de 10.000 filas lo mantiene
-- dentro de la transacción del usuario: el INSERT en bloque de la bitácora
-- tomó 11,5–13,9 s con el índice; 3,4 s sin él; y 2,9 s con una lista de
-- pendientes de 64 MB (opción B, que deja el resto del trabajo a VACUUM).
--   Opción A (la que va aquí): se elimina.
--   Opción B: ALTER INDEX public.ix_bitacora_jsonb SET (gin_pending_list_limit = 65536);
-- Si el Tech Lead elige conservarlo tal cual, se borra esta sección.
-- ---------------------------------------------------------------------
DROP INDEX public.ix_bitacora_jsonb;
