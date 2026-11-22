-- =====================================================================
-- HU-05 · RF-03 «Consultar calificaciones» (D22 C-3 y adenda del 22-nov, C-7a a C-7d)
--
-- T0.1 · La grilla ordena por la fecha de pago real. v_grilla_calificaciones
--        entrega fecha_pago como texto DD-MM-YYYY (RNF-07), que no sirve para
--        ordenar. Se agrega fecha_pago_orden (date) AL FINAL de
--        v_calificaciones_vigentes: CREATE OR REPLACE VIEW solo permite
--        agregar columnas al final y conserva permisos, dueño y comentarios.
--        La vista sigue con security_invoker: la RLS de calificaciones y
--        factores decide qué filas ve cada usuario. v_grilla_calificaciones
--        no cambia.
--
-- T0.2 · Aviso de cambios por Broadcast privado (adenda de D22).
--        calificaciones NO entra a supabase_realtime: la RLS no se aplica a
--        los DELETE de Postgres Changes, que llegan con el id a cualquier
--        suscriptor, incluso sin sesión (C-7a).
--        En su lugar, un trigger envía un mensaje privado mínimo {op, id} al
--        tema de la fila (C-7b):
--          calificaciones:oficial          si corredor_id es nulo
--          calificaciones:corredor:<id>    si no
--        Un cambio de factor también avisa, porque tg_bitacora_factor_update
--        actualiza calificaciones.modificado_en.
--        Quién puede leer cada tema lo decide la RLS de realtime.messages
--        (C-7c). Nadie publica desde el cliente: no hay política de INSERT.
--
-- La matriz RLS de las tablas del negocio no cambia.
-- =====================================================================

-- ---------- T0.1 · fecha_pago_orden ------------------------------------
CREATE OR REPLACE VIEW v_calificaciones_vigentes WITH (security_invoker = true) AS
SELECT g.*,
       c.calificacion_oficial_id,
       (c.calificacion_oficial_id IS NOT NULL) AS es_ajuste_local,
       c.fecha_pago AS fecha_pago_orden
  FROM v_grilla_calificaciones g
  JOIN calificaciones c ON c.id = g.id
 WHERE NOT (
   g.corredor_id IS NULL
   AND EXISTS (SELECT 1 FROM calificaciones a
                WHERE a.calificacion_oficial_id = g.id
                  AND a.corredor_id = (SELECT mi_corredor()))
 );

-- ---------- T0.2 · Trigger de aviso (C-7b) ------------------------------
-- SECURITY DEFINER: realtime.send() escribe en realtime.messages, donde el
-- cliente no tiene permiso de INSERT. Nombres calificados y search_path vacío.
-- Si el envío falla, solo deja una advertencia: el cambio del negocio sigue.
CREATE OR REPLACE FUNCTION public.tg_calificaciones_aviso() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_id      bigint;
  v_temas   text[];
  v_tema    text;
BEGIN
  IF TG_OP = 'DELETE' THEN
    v_id := OLD.id;
    v_temas := ARRAY[CASE WHEN OLD.corredor_id IS NULL THEN 'calificaciones:oficial'
                          ELSE 'calificaciones:corredor:' || OLD.corredor_id END];
  ELSE
    v_id := NEW.id;
    v_temas := ARRAY[CASE WHEN NEW.corredor_id IS NULL THEN 'calificaciones:oficial'
                          ELSE 'calificaciones:corredor:' || NEW.corredor_id END];
    -- La RLS impide cambiar de corredora, pero si ocurriera se avisa a las dos.
    IF TG_OP = 'UPDATE' AND OLD.corredor_id IS DISTINCT FROM NEW.corredor_id THEN
      v_temas := v_temas || CASE WHEN OLD.corredor_id IS NULL THEN 'calificaciones:oficial'
                                 ELSE 'calificaciones:corredor:' || OLD.corredor_id END;
    END IF;
  END IF;

  FOREACH v_tema IN ARRAY v_temas LOOP
    BEGIN
      PERFORM realtime.send(jsonb_build_object('op', TG_OP, 'id', v_id), 'cambio', v_tema, true);
    EXCEPTION WHEN OTHERS THEN
      RAISE WARNING 'AVISO_REALTIME: no se pudo avisar el cambio de la calificación % (%)', v_id, SQLERRM;
    END;
  END LOOP;
  RETURN NULL;
END $$;

REVOKE EXECUTE ON FUNCTION public.tg_calificaciones_aviso() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER tr_calificaciones_aviso
  AFTER INSERT OR UPDATE OR DELETE ON public.calificaciones
  FOR EACH ROW EXECUTE FUNCTION public.tg_calificaciones_aviso();

-- ---------- T0.2 · Quién lee cada tema (C-7c) ---------------------------
-- Solo SELECT y solo para authenticated; anon no tiene política.
--   calificaciones:oficial        cualquier usuario activo con sesión vigente
--   calificaciones:corredor:<n>   su analista (n = mi_corredor()) o el auditor
CREATE POLICY calif_aviso_select ON realtime.messages FOR SELECT TO authenticated USING (
  realtime.messages.extension = 'broadcast'
  AND (
    ((SELECT realtime.topic()) = 'calificaciones:oficial' AND (SELECT public.mi_rol()) IS NOT NULL)
    OR ((SELECT realtime.topic()) LIKE 'calificaciones:corredor:%'
        AND ((SELECT public.es_auditor())
             OR (SELECT realtime.topic()) = 'calificaciones:corredor:' || (SELECT public.mi_corredor())))
  )
);
