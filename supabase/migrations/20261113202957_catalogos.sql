-- Origen: docs/02_diseno/sql/03_datos_prueba.sql (solo catálogos oficiales: mercados y columnas SII 8-37).
-- Son datos de referencia que también necesita producción. Corredoras, usuarios y calificaciones de prueba van en supabase/seed.sql.
-- Solo AC está confirmado en el mockup; los códigos de CFI y fondos mutuos
-- quedan pendientes de confirmar con el cliente (hallazgo 4 del informe).
INSERT INTO mercados (codigo, nombre, declaracion, calculo_automatico) VALUES
  ('AC', 'Acciones', 'DJ1949', true);

-- Nombres oficiales de las columnas 8 a 37 (HDU, hoja 3.2)
INSERT INTO columnas_sii (numero, nombre_oficial, tipo, en_suma_validacion) VALUES
  (8,  'Con crédito por IDPC generados a contar del 01.01.2017', 'FACTOR', true),
  (9,  'Con crédito por IDPC acumulados hasta el 31.12.2016', 'FACTOR', true),
  (10, 'Con derecho a crédito por pago de IDPC voluntario', 'FACTOR', true),
  (11, 'Sin derecho a crédito', 'FACTOR', true),
  (12, 'Rentas del registro RAP y diferencia inicial (ex Art. 14 TER A) LIR)', 'FACTOR', true),
  (13, 'Otras rentas percibidas sin prioridad en su orden de imputación', 'FACTOR', true),
  (14, 'Exceso distribuciones desproporcionadas (N°9 Art. 14 A)', 'FACTOR', true),
  (15, 'Utilidades afectadas con ISFUT Ley N°20.780', 'FACTOR', true),
  (16, 'Rentas hasta el 31.12.1983 y/o utilidades con ISFUT Ley N°21.210', 'FACTOR', true),
  (17, 'Rentas exentas de IGC (Art. 11 Ley 18.401), afectas a Impuesto Adicional', 'FACTOR', false),
  (18, 'Rentas exentas de IGC y/o Impuesto Adicional', 'FACTOR', false),
  (19, 'Ingresos no constitutivos de renta', 'FACTOR', false),
  (20, 'Rentas afectas · no sujetos a restitución hasta 31.12.2019 · sin derecho a devolución', 'CREDITO', false),
  (21, 'Rentas afectas · no sujetos a restitución hasta 31.12.2019 · con derecho a devolución', 'CREDITO', false),
  (22, 'Rentas afectas · no sujetos a restitución desde 01.01.2020 · sin derecho a devolución', 'CREDITO', false),
  (23, 'Rentas afectas · no sujetos a restitución desde 01.01.2020 · con derecho a devolución', 'CREDITO', false),
  (24, 'Rentas afectas · sujetos a restitución · sin derecho a devolución', 'CREDITO', false),
  (25, 'Rentas afectas · sujetos a restitución · con derecho a devolución', 'CREDITO', false),
  (26, 'Rentas exentas · sujetos a restitución · sin derecho a devolución', 'CREDITO', false),
  (27, 'Rentas exentas · sujetos a restitución · con derecho a devolución', 'CREDITO', false),
  (28, 'Crédito por IPE (acumulados desde 01.01.2017)', 'CREDITO', false),
  (29, 'Rentas afectas · sin derecho a devolución (hasta 31.12.2016)', 'CREDITO', false),
  (30, 'Rentas afectas · con derecho a devolución (hasta 31.12.2016)', 'CREDITO', false),
  (31, 'Rentas exentas (Art. 11 Ley 18.401) · sin derecho a devolución', 'CREDITO', false),
  (32, 'Rentas exentas (Art. 11 Ley 18.401) · con derecho a devolución', 'CREDITO', false),
  (33, 'Crédito por IPE (acumulados hasta 31.12.2016)', 'CREDITO', false),
  (34, 'Crédito por impuesto tasa adicional, Ex Art. 21 LIR', 'CREDITO', false),
  (35, 'Tasa efectiva del crédito del FUT (TEF)', 'CREDITO', false),
  (36, 'Tasa efectiva del crédito del FUNT (TEX)', 'CREDITO', false),
  (37, 'Devolución de capital Art. 17 N°7 LIR', 'CREDITO', false);
