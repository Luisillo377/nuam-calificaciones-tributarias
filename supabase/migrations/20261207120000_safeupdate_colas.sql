-- =====================================================================
-- HU-13 · Z-12 · Colas de la Z-8 compatibles con safeupdate (NUAM-33)
-- Adenda 11 de D31.
--
-- El rol authenticator de la nube carga safeupdate
-- (session_preload_libraries=supautils, safeupdate), que rechaza todo DELETE
-- y UPDATE sin WHERE con el error 21000, también dentro de las funciones.
-- La Z-8 (20261206130000) dejó dos DELETE sin WHERE que vacían las colas
-- temporales en el COMMIT, y por eso falla por la API toda transacción que
-- inserta calificaciones o inserta o modifica factores.
--
-- Esta migración redefine SOLO las dos funciones de trigger, con el cuerpo
-- idéntico al que tiene hoy la nube (pg_get_functiondef), salvo dos líneas:
--   tg_validar_suma_factores: DELETE FROM pg_temp.suma_factores_cola WHERE true;
--   tg_bitacora_insert:       DELETE FROM pg_temp.bitacora_insert_cola WHERE true;
-- CREATE OR REPLACE conserva el dueño (postgres) y los permisos (EXECUTE solo
-- para postgres y service_role); siguen SECURITY DEFINER y search_path ''.
-- No se usa TRUNCATE (bloqueo exclusivo; falla si la tabla está en uso en la
-- misma sesión). No se edita la Z-8.
-- =====================================================================

CREATE OR REPLACE FUNCTION public.tg_validar_suma_factores()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  DELETE FROM pg_temp.suma_factores_cola WHERE true;
  IF v_id IS NOT NULL THEN
    RAISE EXCEPTION 'SUMA_FACTORES: la suma de los factores 8 al 16 es % y no puede superar 1',
      replace(v_suma::numeric(18,8)::text, '.', ',') USING ERRCODE = '23514';
  END IF;
  RETURN NULL;
END $function$;

CREATE OR REPLACE FUNCTION public.tg_bitacora_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    DELETE FROM pg_temp.bitacora_insert_cola WHERE true;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.bitacora b WHERE b.calificacion_id = NEW.id AND b.accion = 'INSERT') THEN
    INSERT INTO public.bitacora (usuario_id, corredor_id, accion, origen, calificacion_id, valor_anterior, valor_nuevo)
    VALUES (auth.uid(), NEW.corredor_id, 'INSERT', NEW.origen, NEW.id, NULL, public.fn_foto_calificacion(NEW.id));
  END IF;
  RETURN NULL;
END $function$;
