-- =====================================================================
-- HU-02 · RF-08 «Ajustar calificación oficial» (D14)
--
-- Escenario 1 del informe: la Bolsa publica una calificación; la corredora X
-- la modifica; X ve su propia versión con origen MANUAL y la corredora Y
-- sigue viendo la versión de la Bolsa. La versión de la corredora «prima
-- sobre la oficial solo para ella» (RF-08). La oficial nunca se modifica.
--
-- Todo es SECURITY INVOKER: las políticas RLS existentes (calif_insert,
-- fact_insert, calif_select…) siguen decidiendo quién puede hacer qué.
-- =====================================================================

-- ---------- T1 · Crear (o actualizar) el ajuste local de una oficial --------
-- p_factores: {"8": 0.5, "11": 0.5, ...} solo con las columnas que cambian;
-- las demás se copian de la oficial. Devuelve el id de la versión de la corredora.
CREATE OR REPLACE FUNCTION ajustar_calificacion_oficial(
  p_oficial_id  bigint,
  p_factores    jsonb DEFAULT '{}'::jsonb,
  p_descripcion text  DEFAULT NULL
) RETURNS bigint
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = public AS $$
DECLARE
  v_corredor  integer := mi_corredor();
  v_oficial   calificaciones%ROWTYPE;
  v_ajuste_id bigint;
  v_clave     text;
BEGIN
  IF v_corredor IS NULL OR NOT es_analista() THEN
    RAISE EXCEPTION 'SOLO_ANALISTA: solo un analista de corredora puede ajustar una calificación oficial'
      USING ERRCODE = '42501';
  END IF;

  IF p_factores IS NULL OR jsonb_typeof(p_factores) <> 'object' THEN
    RAISE EXCEPTION 'FACTORES_INVALIDOS: se espera un objeto {"columna": factor}' USING ERRCODE = '22023';
  END IF;
  FOR v_clave IN SELECT jsonb_object_keys(p_factores) LOOP
    -- «8», no «08»: así se busca la columna después en p_factores
    IF v_clave !~ '^[1-9][0-9]?$' OR NOT EXISTS (SELECT 1 FROM columnas_sii WHERE numero = v_clave::smallint) THEN
      RAISE EXCEPTION 'COLUMNA_INEXISTENTE: la columna % no existe (8 a 37)', v_clave USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(p_factores -> v_clave) <> 'number' THEN
      RAISE EXCEPTION 'FACTOR_INVALIDO: el factor de la columna % debe ser numérico', v_clave USING ERRCODE = '22023';
    END IF;
  END LOOP;

  -- La oficial debe existir y ser visible para el usuario (RLS).
  SELECT * INTO v_oficial FROM calificaciones WHERE id = p_oficial_id AND corredor_id IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'OFICIAL_NO_ENCONTRADA: la calificación % no es una calificación oficial', p_oficial_id
      USING ERRCODE = 'P0002';
  END IF;

  SELECT id INTO v_ajuste_id FROM calificaciones
   WHERE calificacion_oficial_id = p_oficial_id AND corredor_id = v_corredor;

  IF v_ajuste_id IS NULL THEN
    -- Primera vez: se crea la versión de la corredora con los factores ya combinados,
    -- así la bitácora registra un solo INSERT con la foto completa.
    INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id,
                                descripcion, isfut, factor_actualizacion, origen, calificacion_oficial_id, creado_por)
    VALUES (v_oficial.ejercicio, v_oficial.mercado, v_oficial.instrumento, v_oficial.fecha_pago,
            v_oficial.secuencia_evento, v_corredor, left(coalesce(p_descripcion, v_oficial.descripcion), 200),
            v_oficial.isfut, v_oficial.factor_actualizacion, 'MANUAL', v_oficial.id, auth.uid())
    RETURNING id INTO v_ajuste_id;

    INSERT INTO factores (calificacion_id, columna, monto, factor)
    SELECT v_ajuste_id, s.numero, f.monto,
           coalesce(round((p_factores ->> s.numero::text)::numeric, 8), f.factor, 0)
      FROM columnas_sii s
      LEFT JOIN factores f ON f.calificacion_id = v_oficial.id AND f.columna = s.numero;
  ELSE
    -- Ya existe: se actualiza su versión (la bitácora registra cada cambio).
    UPDATE factores f
       SET factor = round((p_factores ->> f.columna::text)::numeric, 8)
     WHERE f.calificacion_id = v_ajuste_id
       AND p_factores ? f.columna::text
       AND f.factor IS DISTINCT FROM round((p_factores ->> f.columna::text)::numeric, 8);
    IF p_descripcion IS NOT NULL THEN
      UPDATE calificaciones SET descripcion = left(p_descripcion, 200) WHERE id = v_ajuste_id;
    END IF;
  END IF;

  RETURN v_ajuste_id;
END $$;

REVOKE EXECUTE ON FUNCTION ajustar_calificacion_oficial(bigint, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION ajustar_calificacion_oficial(bigint, jsonb, text) TO authenticated;

-- ---------- T2 · Versión vigente para cada usuario ----------------------------
-- Igual que v_grilla_calificaciones, pero si la corredora del usuario ajustó una
-- oficial, la oficial se oculta y queda solo su versión (RF-08: «prima solo para
-- ella»). Auditor y administrador no tienen corredora: no se oculta nada.
-- security_invoker: la RLS de calificaciones/factores aplica también aquí.
CREATE OR REPLACE VIEW v_calificaciones_vigentes WITH (security_invoker = true) AS
SELECT g.*,
       c.calificacion_oficial_id,
       (c.calificacion_oficial_id IS NOT NULL) AS es_ajuste_local
  FROM v_grilla_calificaciones g
  JOIN calificaciones c ON c.id = g.id
 WHERE NOT (
   g.corredor_id IS NULL
   AND EXISTS (SELECT 1 FROM calificaciones a
                WHERE a.calificacion_oficial_id = g.id
                  AND a.corredor_id = (SELECT mi_corredor()))
 );

REVOKE ALL ON v_calificaciones_vigentes FROM PUBLIC, anon;
GRANT SELECT ON v_calificaciones_vigentes TO authenticated;
