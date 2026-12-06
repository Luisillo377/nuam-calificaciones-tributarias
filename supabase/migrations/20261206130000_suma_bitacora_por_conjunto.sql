-- =====================================================================
-- HU-13 · Z-8 · Suma F8–F16 y bitácora de INSERT por conjunto (NUAM-33)
-- Adenda 6 de D31: S1 y B1 aprobadas con condiciones; F2 rechazada.
--
-- Hoy, al confirmar un grabado de 10.000 calificaciones, se disparan 90.000
-- veces ct_validar_suma_factores (una por factor de F8 a F16, que recalcula la
-- suma de toda la calificación) y 10.000 veces ct_bitacora_insert (un INSERT
-- de una fila en bitácora cada vez). Los triggers siguen siendo los mismos:
-- de restricción, diferidos y por fila. Solo cambia el cuerpo de las dos
-- funciones, y unos triggers por sentencia (INVOKER) anotan en colas
-- temporales qué cambió. El primer disparo del COMMIT hace el trabajo de
-- todas las calificaciones de la cola en una sola sentencia; los demás
-- comprueban que la suya ya está hecha y salen.
--
-- Colas (tablas temporales: solo existen en esta sesión y se borran en el
-- COMMIT o en el ROLLBACK de la transacción o del SAVEPOINT que las creó):
--   pg_temp.suma_factores_cola       calificaciones con cambios en F8–F16 que
--                                    falta revisar, en el orden de sus disparos;
--   pg_temp.suma_factores_en_curso   una fila nula por cada sentencia sobre
--                                    factores que está corriendo, y las
--                                    calificaciones revisadas mientras corría;
--   pg_temp.bitacora_insert_cola     calificaciones insertadas, con la
--                                    corredora y el origen con que se
--                                    insertaron, en el orden de sus disparos.
-- Las crea el trigger por sentencia con el rol que escribe y se dan a PUBLIC:
-- en una misma transacción el rol puede cambiar (SET ROLE), y ninguna otra
-- sesión puede abrir las tablas temporales de esta.
--
-- S1 · tg_validar_suma_factores, por cada disparo de su calificación K:
--   · Si hay una sentencia sobre factores en curso, el disparo es inmediato
--     (SET CONSTRAINTS … IMMEDIATE): corre al terminar la sentencia y antes del
--     trigger por sentencia que encola, así que no puede confiar en la cola.
--     Revisa K sola, como siempre, y anota que la revisó.
--   · Si no, toda sentencia ya terminó y encoló sus calificaciones. Si K no
--     está en la cola, ya se revisó después de su último cambio: sale. Si
--     está, revisa de una vez todas las de la cola y la vacía.
--   · Ante varias inválidas informa la del primer disparo pendiente, como hoy:
--     la cola guarda el orden de los disparos. Mismo SQLSTATE (23514) y mismo
--     mensaje.
-- B1 · tg_bitacora_insert, por cada disparo de su calificación:
--   · Si su entrada INSERT ya existe, sale.
--   · Si no, escribe en un solo INSERT las entradas de la cola que todavía no
--     existen, en el orden de sus disparos, y vacía la cola. Si su propia
--     entrada sigue faltando (disparo inmediato, antes de encolar), la escribe
--     sola, como siempre.
--   · Cada entrada es la de hoy: el usuario (auth.uid()), la corredora y el
--     origen con que se insertó la fila, la hora de la transacción y la foto
--     tomada al disparar (en el COMMIT). Una calificación insertada y borrada
--     antes del COMMIT deja la entrada INSERT con la foto nula, igual que hoy
--     (prueba B1-0).
--
-- No se crea ningún SECURITY DEFINER nuevo: las dos funciones de los triggers
-- de restricción ya lo eran; las tres nuevas son INVOKER. No cambian la RLS,
-- las políticas, las llaves foráneas ni los índices.
-- Equivalencia: supabase/pruebas/equivalencia_z8.sql (0 diferencias).
-- =====================================================================

-- ---------- S1 · Al empezar una sentencia sobre factores --------------
CREATE OR REPLACE FUNCTION public.tg_suma_factores_inicio() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
BEGIN
  IF to_regclass('pg_temp.suma_factores_cola') IS NULL THEN
    CREATE TEMP TABLE suma_factores_cola (
      orden                 bigint  GENERATED ALWAYS AS IDENTITY,
      calificacion_id       bigint  NOT NULL,
      revisada_en_sentencia boolean NOT NULL
    ) ON COMMIT DROP;
    CREATE INDEX ON pg_temp.suma_factores_cola (calificacion_id);
    GRANT SELECT, INSERT, DELETE ON pg_temp.suma_factores_cola TO PUBLIC;
  END IF;
  IF to_regclass('pg_temp.suma_factores_en_curso') IS NULL THEN
    CREATE TEMP TABLE suma_factores_en_curso (calificacion_id bigint) ON COMMIT DROP;
    GRANT SELECT, INSERT, DELETE ON pg_temp.suma_factores_en_curso TO PUBLIC;
  END IF;
  INSERT INTO pg_temp.suma_factores_en_curso (calificacion_id) VALUES (NULL);   -- una sentencia más en curso
  RETURN NULL;
END $$;

-- ---------- S1 · Al terminar una sentencia sobre factores: encolar ----
-- Una fila por calificación con algún factor de F8 a F16 insertado o
-- actualizado (los mismos que disparan ct_validar_suma_factores), en el orden
-- de su primer factor en la sentencia. revisada_en_sentencia: ya la revisó un
-- disparo inmediato de esta sentencia; sigue pendiente (se vuelve a revisar),
-- pero no cuenta para decidir el orden de los errores.
CREATE OR REPLACE FUNCTION public.tg_suma_factores_encolar() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
BEGIN
  INSERT INTO pg_temp.suma_factores_cola (calificacion_id, revisada_en_sentencia)
  SELECT n.calificacion_id,
         EXISTS (SELECT 1 FROM pg_temp.suma_factores_en_curso e WHERE e.calificacion_id = n.calificacion_id)
    FROM (SELECT t.calificacion_id, min(t.posicion) AS primera
            FROM (SELECT x.calificacion_id, x.columna, row_number() OVER () AS posicion FROM nuevas x) t
           WHERE t.columna BETWEEN 8 AND 16
           GROUP BY t.calificacion_id) n
   ORDER BY n.primera;
  DELETE FROM pg_temp.suma_factores_en_curso WHERE calificacion_id IS NOT NULL;
  DELETE FROM pg_temp.suma_factores_en_curso                                    -- una sentencia menos en curso
   WHERE ctid = (SELECT e.ctid FROM pg_temp.suma_factores_en_curso e WHERE e.calificacion_id IS NULL LIMIT 1);
  RETURN NULL;
END $$;

-- ---------- S1 · El disparo diferido por fila (mismo trigger de hoy) --
CREATE OR REPLACE FUNCTION public.tg_validar_suma_factores() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_suma numeric;
  v_id   bigint;
BEGIN
  -- Sentencia en curso (disparo inmediato) o sin cola: esta calificación sola, como siempre
  IF to_regclass('pg_temp.suma_factores_cola') IS NULL
     OR to_regclass('pg_temp.suma_factores_en_curso') IS NULL
     OR EXISTS (SELECT 1 FROM pg_temp.suma_factores_en_curso e WHERE e.calificacion_id IS NULL) THEN
    SELECT coalesce(sum(f.factor), 0) INTO v_suma
      FROM public.factores f JOIN public.columnas_sii c ON c.numero = f.columna AND c.en_suma_validacion
     WHERE f.calificacion_id = NEW.calificacion_id;
    IF v_suma > 1 THEN
      RAISE EXCEPTION 'SUMA_FACTORES: la suma de los factores 8 al 16 es % y no puede superar 1',
        replace(v_suma::numeric(18,8)::text, '.', ',') USING ERRCODE = '23514';
    END IF;
    IF to_regclass('pg_temp.suma_factores_en_curso') IS NOT NULL THEN
      INSERT INTO pg_temp.suma_factores_en_curso (calificacion_id) VALUES (NEW.calificacion_id);
    END IF;
    RETURN NULL;
  END IF;

  -- Fuera de la cola: ya se revisó después de su último cambio
  IF NOT EXISTS (SELECT 1 FROM pg_temp.suma_factores_cola q WHERE q.calificacion_id = NEW.calificacion_id) THEN
    RETURN NULL;
  END IF;

  -- En la cola: se revisan todas las pendientes de una vez; la primera inválida
  -- en el orden de los disparos es la que se informa
  SELECT s.calificacion_id, s.suma INTO v_id, v_suma
    FROM (SELECT p.calificacion_id, p.primera, sum(f.factor) AS suma
            FROM (SELECT q.calificacion_id,
                         coalesce(min(q.orden) FILTER (WHERE NOT q.revisada_en_sentencia), min(q.orden)) AS primera
                    FROM pg_temp.suma_factores_cola q
                   GROUP BY q.calificacion_id) p
            JOIN public.factores f ON f.calificacion_id = p.calificacion_id
            JOIN public.columnas_sii c ON c.numero = f.columna AND c.en_suma_validacion
           GROUP BY p.calificacion_id, p.primera) s
   WHERE s.suma > 1
   ORDER BY s.primera
   LIMIT 1;
  DELETE FROM pg_temp.suma_factores_cola;
  IF v_id IS NOT NULL THEN
    RAISE EXCEPTION 'SUMA_FACTORES: la suma de los factores 8 al 16 es % y no puede superar 1',
      replace(v_suma::numeric(18,8)::text, '.', ',') USING ERRCODE = '23514';
  END IF;
  RETURN NULL;
END $$;

-- ---------- B1 · Al terminar un INSERT en calificaciones: encolar -----
CREATE OR REPLACE FUNCTION public.tg_bitacora_encolar() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
BEGIN
  IF to_regclass('pg_temp.bitacora_insert_cola') IS NULL THEN
    CREATE TEMP TABLE bitacora_insert_cola (
      orden           bigint  GENERATED ALWAYS AS IDENTITY,
      calificacion_id bigint  NOT NULL,
      corredor_id     integer,
      origen          public.origen_calif
    ) ON COMMIT DROP;
    GRANT SELECT, INSERT, DELETE ON pg_temp.bitacora_insert_cola TO PUBLIC;
  END IF;
  INSERT INTO pg_temp.bitacora_insert_cola (calificacion_id, corredor_id, origen)
  SELECT t.id, t.corredor_id, t.origen
    FROM (SELECT x.id, x.corredor_id, x.origen, row_number() OVER () AS posicion FROM nuevas x) t
   ORDER BY t.posicion;
  RETURN NULL;
END $$;

-- ---------- B1 · El disparo diferido por fila (mismo trigger de hoy) --
CREATE OR REPLACE FUNCTION public.tg_bitacora_insert() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.bitacora b WHERE b.calificacion_id = NEW.id AND b.accion = 'INSERT') THEN
    RETURN NULL;
  END IF;
  IF to_regclass('pg_temp.bitacora_insert_cola') IS NOT NULL THEN
    INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
    SELECT auth.uid(), q.corredor_id, 'INSERT', q.origen, q.calificacion_id, NULL, public.fn_foto_calificacion(q.calificacion_id)
      FROM pg_temp.bitacora_insert_cola q
     WHERE NOT EXISTS (SELECT 1 FROM public.bitacora b WHERE b.calificacion_id = q.calificacion_id AND b.accion = 'INSERT')
     ORDER BY q.orden;
    DELETE FROM pg_temp.bitacora_insert_cola;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.bitacora b WHERE b.calificacion_id = NEW.id AND b.accion = 'INSERT') THEN
    INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
    VALUES (auth.uid(), NEW.corredor_id, 'INSERT', NEW.origen, NEW.id, NULL, public.fn_foto_calificacion(NEW.id));
  END IF;
  RETURN NULL;
END $$;

-- ---------- Triggers por sentencia -----------------------------------
CREATE TRIGGER tr_factores_suma_inicio
  BEFORE INSERT OR UPDATE ON public.factores
  FOR EACH STATEMENT EXECUTE FUNCTION public.tg_suma_factores_inicio();
CREATE TRIGGER tr_factores_suma_cola_insert
  AFTER INSERT ON public.factores REFERENCING NEW TABLE AS nuevas
  FOR EACH STATEMENT EXECUTE FUNCTION public.tg_suma_factores_encolar();
CREATE TRIGGER tr_factores_suma_cola_update
  AFTER UPDATE ON public.factores REFERENCING NEW TABLE AS nuevas
  FOR EACH STATEMENT EXECUTE FUNCTION public.tg_suma_factores_encolar();
CREATE TRIGGER tr_calificaciones_bitacora_cola
  AFTER INSERT ON public.calificaciones REFERENCING NEW TABLE AS nuevas
  FOR EACH STATEMENT EXECUTE FUNCTION public.tg_bitacora_encolar();

-- Funciones de trigger: nadie las llama directamente (mismo patrón que tg_calificaciones_aviso)
REVOKE EXECUTE ON FUNCTION public.tg_suma_factores_inicio(), public.tg_suma_factores_encolar(),
                           public.tg_bitacora_encolar()
  FROM PUBLIC, anon, authenticated;
