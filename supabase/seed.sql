-- =====================================================================
-- Datos ficticios de prueba para el proyecto Supabase del equipo.
-- Nunca datos reales de inversionistas. Origen: docs/02_diseno/sql/03_datos_prueba.sql
--
-- Se aplica con:  npm run db:seed   (supabase db push --remote --include-seed)
--
-- ANTES de aplicarlo, crea estos 4 usuarios en el dashboard de Supabase
-- (Authentication → Users → Add user → Create new user, con "Auto Confirm User"):
--   maria.perez@corredorax.cl   analista · Corredora X
--   andres.soto@corredoray.cl   analista · Corredora Y
--   jorge.silva@nuam.example    auditor
--   paula.diaz@nuam.example     administrador (debe enrolar TOTP para obtener aal2)
-- Las contraseñas se eligen en el dashboard y NO se guardan en el repositorio.
-- Este script enlaza cada usuario por su correo; si falta alguno, se detiene.
--
-- Es idempotente: se puede ejecutar dos veces sin duplicar datos.
-- =====================================================================

DO $$
DECLARE
  v_faltan text;
BEGIN
  SELECT string_agg(e, ', ') INTO v_faltan
    FROM unnest(ARRAY['maria.perez@corredorax.cl', 'andres.soto@corredoray.cl',
                      'jorge.silva@nuam.example', 'paula.diaz@nuam.example']) AS e
   WHERE NOT EXISTS (SELECT 1 FROM auth.users u WHERE lower(u.email) = e);
  IF v_faltan IS NOT NULL THEN
    RAISE EXCEPTION 'SEED: faltan usuarios en Authentication → Users: %', v_faltan;
  END IF;
END $$;

INSERT INTO corredores (rut, razon_social) VALUES
  ('76.000.001-1', 'Corredora X'),
  ('76.000.002-2', 'Corredora Y')
ON CONFLICT (rut) DO NOTHING;

INSERT INTO usuarios (id, rut, nombre, correo, rol, corredor_id, consentimiento_en)
SELECT a.id, s.rut, s.nombre, s.correo, s.rol::rol_usuario,
       (SELECT c.id FROM corredores c WHERE c.rut = s.rut_corredora), now()
  FROM (VALUES
    ('15.234.567-8', 'María Pérez', 'maria.perez@corredorax.cl', 'analista',      '76.000.001-1'),
    ('16.345.678-9', 'Andrés Soto', 'andres.soto@corredoray.cl', 'analista',      '76.000.002-2'),
    ('12.456.789-0', 'Jorge Silva', 'jorge.silva@nuam.example',  'auditor',       NULL),
    ('13.567.890-1', 'Paula Díaz',  'paula.diaz@nuam.example',   'administrador', NULL)
  ) AS s(rut, nombre, correo, rol, rut_corredora)
  JOIN auth.users a ON lower(a.email) = s.correo
ON CONFLICT (id) DO NOTHING;

-- Instrumentos y calificaciones oficiales de la Bolsa (filas del mockup del HDU)
INSERT INTO instrumentos (nemo, mercado, nombre) VALUES
  ('ADP', 'AC', 'ADP'), ('ADPCL', 'AC', 'ADP CL'), ('AGG', 'AC', 'AGG'), ('AIG', 'AC', 'AIG')
ON CONFLICT (nemo) DO NOTHING;

-- La bitácora registra a la administradora como autora de las calificaciones oficiales
SELECT set_config('request.jwt.claim.sub',
                  (SELECT id::text FROM usuarios WHERE correo = 'paula.diaz@nuam.example'), true);

INSERT INTO calificaciones (ejercicio, mercado, instrumento, fecha_pago, secuencia_evento, corredor_id, descripcion, origen, creado_por)
SELECT v.ejercicio, 'AC', v.nemo, v.fecha::date, v.sec, NULL, v.descripcion, 'SISTEMA',
       (SELECT id FROM usuarios WHERE correo = 'paula.diaz@nuam.example')
  FROM (VALUES
    (2025::smallint, 'ADP',   '2025-04-01', 133947, 'DIVIDENDO US$ 1,54'),
    (2025::smallint, 'ADPCL', '2025-04-01', 133948, 'DIVIDENDO INF US$ 1,54'),
    (2025::smallint, 'AGG',   '2025-03-06', 135010, 'DIVIDENDO US$ 0,304188'),
    (2025::smallint, 'AIG',   '2025-03-31', 134636, 'DIVIDENDO US$ 0,4')
  ) AS v(ejercicio, nemo, fecha, sec, descripcion)
ON CONFLICT ON CONSTRAINT uq_calificacion_llave DO NOTHING;

INSERT INTO factores (calificacion_id, columna, factor)
SELECT c.id, s.numero, 0
  FROM calificaciones c CROSS JOIN columnas_sii s
 WHERE c.corredor_id IS NULL
ON CONFLICT (calificacion_id, columna) DO NOTHING;
