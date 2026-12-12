# 4.3 Códigos importantes (borrador)

Esta sección muestra siete fragmentos del código del sistema. Cada uno resuelve un requisito difícil del caso nuam. La ruta y las líneas corresponden a la rama `main` del repositorio al 11-dic-2026. Cada fragmento de base de datos cita la última migración que define esa función, política o trigger, y se comparó con la definición vigente en la nube (`pg_get_functiondef`, `pg_get_triggerdef` y `pg_policies`).

| # | Fragmento | Requisito | Archivo |
|---|---|---|---|
| 1 | Cálculo de factores con mayor resto | RF-05, D1 | `supabase/migrations/20261206140000_vista_previa_montos.sql` |
| 2 | Aislamiento por corredora con RLS | HU-02, RNF de seguridad | `supabase/migrations/20261113203003_seguridad_rls.sql` |
| 3 | Bitácora inalterable | HU-03, RNF-05 | `supabase/migrations/20261113202950_logica.sql` y `20261114024232_bitacora_consulta.sql` |
| 4 | Bitácora en bloque para las cargas | HU-11, HU-13 (adenda 16 de D31) | `supabase/migrations/20261210120000_carga_bitacora_en_bloque.sql` |
| 5 | Carga por lotes con revisión en la base | HU-13 (adendas 15 y 16 de D31) | `app/src/calificaciones/carga.ts` |
| 6 | Decimales exactos leídos como texto | RNF-02 | `app/src/lib/formato.ts` y `app/src/lib/csv.ts` |
| 7 | Fórmulas neutralizadas en la exportación CSV | HU-15, RF-19, OWASP A03-c | `app/src/lib/csv.ts` y `app/src/calificaciones/exportar.ts` |

---

## 1. Cálculo de factores con mayor resto

**Ruta:** `supabase/migrations/20261206140000_vista_previa_montos.sql`, líneas 83 a 107 (función `privado.calculo_montos_lote`). Esta es la definición vigente: reemplaza la de `20261206120000_calculo_montos_lote.sql` con las mismas reglas y los mismos resultados, pero ordena el mayor resto dentro de cada fila (a lo más 30 valores) en vez de ordenar todas las filas de la carga juntas (adenda 7 de D31). Se verificó contra la nube con `pg_get_functiondef` el 11-dic.

```sql
  -- Los factores de cada fila que pasa la etapa MONTOS y cuya suma de 8 a 19
  -- no es 0. El mayor resto se ordena dentro de la fila y solo con números
  -- (una columna ausente tiene resto 0 y nunca recibe una unidad).
  factores AS MATERIALIZED (
    SELECT em.posicion, k.presentes, k.calculados, k.fuera_de_rango
      FROM error_montos em
     CROSS JOIN LATERAL (
       SELECT count(*) AS presentes,
              jsonb_object_agg(
                z.columna::text,
                (CASE WHEN z.columna <= 19
                      THEN (z.unidades + CASE WHEN z.puesto <= z.faltan THEN 1 ELSE 0 END) / 100000000.0
                      ELSE round(z.monto / em.total, 8) END)::numeric(18,8)::text) AS calculados,
              min(z.columna) FILTER (WHERE round(z.monto / em.total, 8) > 1) AS fuera_de_rango
         FROM (SELECT y.*,
                      100000000 - sum(y.unidades) OVER () AS faltan,
                      row_number() OVER (ORDER BY y.resto DESC NULLS LAST, y.columna) AS puesto
                 FROM (SELECT c.columna, c.monto,
                              CASE WHEN c.columna <= 19 THEN div(c.monto * 100000000, em.total) END AS unidades,
                              CASE WHEN c.columna <= 19 THEN mod(c.monto * 100000000, em.total) END AS resto
                         FROM unnest(em.columnas, em.montos) AS c(columna, monto)
                       OFFSET 0) y) z
     ) k
     WHERE em.codigo IS NULL AND em.total IS NOT NULL
  ),
```

**Qué hace.** Cada factor es el monto de su columna dividido por la suma de los montos 8 a 19, con 8 decimales. Si se redondea cada factor por separado, la suma puede quedar en 0,99999999 o en 1,00000001. Por eso el cálculo trabaja en unidades de 0,00000001:
- primero da a cada columna la parte entera de su división;
- después reparte las unidades que faltan para llegar a 1 entre las columnas con mayor resto.

**Por qué importa:**
- Los factores F8 a F19 siempre suman exactamente 1,00000000, que es lo que exige la normativa.
- Es la **única** definición del cálculo en todo el sistema. El ingreso manual (HU-06) y la carga de montos (HU-13) usan esta misma función, así que nunca pueden dar resultados distintos.
- Con el ejemplo de la HDU da F8 = 0,52277431, F9 = 0,17400052 y F11 = 0,30322517 (prueba P1 de la sección 4.4).

## 2. Aislamiento por corredora con RLS

**Ruta:** `supabase/migrations/20261113203003_seguridad_rls.sql`, líneas 70 a 81 (políticas de la tabla `calificaciones`). Ninguna migración posterior las cambia; coinciden con `pg_policies` en la nube (11-dic).

```sql
CREATE POLICY calif_select ON calificaciones FOR SELECT TO authenticated USING (
  ((SELECT es_analista()) AND (corredor_id = (SELECT mi_corredor()) OR corredor_id IS NULL))
  OR ((SELECT es_admin()) AND corredor_id IS NULL)
  OR (SELECT es_auditor()));
CREATE POLICY calif_insert ON calificaciones FOR INSERT TO authenticated WITH CHECK (
  ((SELECT es_analista()) AND corredor_id = (SELECT mi_corredor()) AND creado_por = (SELECT auth.uid()))
  OR ((SELECT es_admin()) AND corredor_id IS NULL AND creado_por = (SELECT auth.uid())));
CREATE POLICY calif_update ON calificaciones FOR UPDATE TO authenticated
  USING      (((SELECT es_analista()) AND corredor_id = (SELECT mi_corredor())) OR ((SELECT es_admin()) AND corredor_id IS NULL))
  WITH CHECK (((SELECT es_analista()) AND corredor_id = (SELECT mi_corredor())) OR ((SELECT es_admin()) AND corredor_id IS NULL));
CREATE POLICY calif_delete ON calificaciones FOR DELETE TO authenticated USING (
  ((SELECT es_analista()) AND corredor_id = (SELECT mi_corredor())) OR ((SELECT es_admin()) AND corredor_id IS NULL));
```

**Qué hace.** La seguridad a nivel de filas (RLS) de PostgreSQL filtra cada consulta según quién la hace:

| Perfil | Ve | Escribe |
|---|---|---|
| Analista | Las calificaciones oficiales (`corredor_id IS NULL`) y las de su corredora | Solo las de su corredora |
| Administradora | Las oficiales | Las oficiales |
| Auditor | Todas | Nada |

**Por qué importa:**
- El aislamiento lo hace la base de datos, no la pantalla. Una persona que llame a la API directamente con su token tampoco ve los datos de otra corredora.
- Las funciones de rol van dentro de `(SELECT …)`, como recomienda Supabase. Así PostgreSQL las evalúa una vez por consulta y no una vez por fila.
- Lo comprueban las pruebas H1 a H13 y S1 a S2 en la base, y `aislamiento.apitest.ts` por la API real (sección 4.4).

## 3. Bitácora inalterable

**Rutas:**
- `supabase/migrations/20261113202950_logica.sql`, líneas 156 a 164;
- `supabase/migrations/20261114024232_bitacora_consulta.sql`, líneas 11 y 12.

Ninguna migración posterior redefine la función ni los triggers. La única modificación es `20261113205140_endurecimiento_advisors.sql`, línea 24, que fija el `search_path` de la función sin cambiar su cuerpo. La función coincide con `pg_get_functiondef` y los triggers con `pg_get_triggerdef` en la nube (11-dic).

```sql
-- Inalterabilidad: nadie, ni siquiera el dueño de la tabla, modifica o borra la bitácora
CREATE OR REPLACE FUNCTION tg_bitacora_inalterable() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'BITACORA_INALTERABLE: la bitácora es de solo inserción (RNF-05)' USING ERRCODE = '42501';
END $$;
CREATE TRIGGER tr_bitacora_inalterable BEFORE UPDATE OR DELETE ON bitacora
  FOR EACH ROW EXECUTE FUNCTION tg_bitacora_inalterable();
REVOKE UPDATE, DELETE, TRUNCATE ON bitacora FROM PUBLIC, anon, authenticated;

-- (20261114024232_bitacora_consulta.sql)
CREATE TRIGGER tr_bitacora_sin_truncate BEFORE TRUNCATE ON bitacora
  FOR EACH STATEMENT EXECUTE FUNCTION tg_bitacora_inalterable();
```

**Qué hace.** La bitácora se protege con tres barreras:
- Los usuarios de la aplicación no tienen permiso para modificar, borrar ni vaciar la tabla (`REVOKE`).
- Un trigger rechaza cualquier `UPDATE` o `DELETE`, aunque venga de un usuario con permisos.
- Otro trigger rechaza el `TRUNCATE`, que no activa los triggers por fila.

**Por qué importa:**
- Ante una fiscalización, el auditor necesita confiar en que nadie alteró el historial de cambios (HU-03).
- La protección está en la base, así que ni siquiera el dueño de la tabla puede vaciarla por error.
- Lo comprueban las pruebas B2 y B8 (sección 4.4).

## 4. Bitácora en bloque para las cargas

**Ruta:** `supabase/migrations/20261210120000_carga_bitacora_en_bloque.sql`, líneas 61 a 78 (función `tg_bitacora_insert`). Es la última de las cinco migraciones que definen esta función y coincide con `pg_get_functiondef` en la nube (11-dic).

```sql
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
```

**Qué hace.** Antes, una carga de 10.000 filas llamaba 10.000 veces a la función que arma la «foto» de cada calificación para la bitácora. Ahora la carga deja las calificaciones en una cola temporal, y la bitácora se escribe con **una sola sentencia** para toda la cola.

**Por qué importa:**
- Con esta optimización, el grabado de 10.000 filas bajó de unos 60 s a unos 27 s (adenda 16 de D31).
- La bitácora queda **idéntica** a la del camino anterior: una entrada por calificación, con la misma acción, el mismo origen y la misma foto. La prueba B9 compara las dos formas y encuentra 0 diferencias.
- El `WHERE true` del `DELETE` es necesario porque la API de Supabase rechaza cualquier `DELETE` sin `WHERE` (extensión safeupdate). La prueba SU1 revisa que ninguna función lo olvide.

## 5. Carga por lotes con revisión en la base

**Ruta:** `app/src/calificaciones/carga.ts`, líneas 243 a 264 (función `prepararYRevisarMontos`).

```ts
  const inicios = Array.from({ length: Math.ceil(filas.length / lote) }, (_, i) => i * lote)
  // Sin filas, un solo envío vacío: la base responde el mismo error que con cualquier carga vacía
  if (inicios.length === 0) inicios.push(0)
  let siguiente = 0
  const corte: { error: { message?: string; code?: string } | null; estado: number } = { error: null, estado: 400 }
  await Promise.all(
    Array.from({ length: Math.min(aLaVez, inicios.length) }, async () => {
      // Un lote fallido detiene a los demás: no tiene sentido seguir enviando
      while (!corte.error && siguiente < inicios.length) {
        const i = inicios[siguiente++]
        const r = await cliente.rpc('preparar_lote_montos', {
          p_carga: carga,
          p_inicio: i + 1,
          p_filas: filas.slice(i, i + lote) as unknown as Json,
        })
        if (r.error && !corte.error) {
          corte.error = r.error
          corte.estado = r.status
        }
      }
    }),
  )
```

**Qué hace.** La carga de montos no envía el archivo completo en un solo mensaje:
- Lo divide en lotes de 1.000 filas y los envía a una tabla de preparación, de a 2 lotes al mismo tiempo (`LOTES_A_LA_VEZ = 2`).
- Si un lote falla, los demás dejan de enviarse.
- Al terminar, la base revisa la carga completa: calcula los factores con el fragmento 1, revisa los instrumentos y detecta las llaves repetidas entre lotes. A la pantalla solo le devuelve el resumen; las filas se piden por páginas.

**Por qué importa:**
- La instancia gratuita de Supabase (Nano) no soportaba un mensaje de 10 MB con 10.000 filas.
- La pantalla nunca calcula factores. Todo cálculo y toda validación de negocio ocurre en la base, que es la única fuente de verdad.
- Si un lote se pierde, la carga nunca se graba a medias: la base responde `CARGA_INCOMPLETA` (prueba P13-C (3)).
- Con 2 lotes simultáneos se obtuvo el mejor tiempo medido. Con más lotes, la instancia se saturaba (adenda 16 de D31).

## 6. Decimales exactos leídos como texto

**Rutas:**
- `app/src/lib/formato.ts`, líneas 130 a 142 y 159 a 164;
- `app/src/lib/csv.ts`, línea 261.

```ts
export const UNO_ESCALADO = 100_000_000n

/** Entero escalado (× 10⁸) → texto decimal con 8 decimales: 105000000n → «1.05000000». */
export function escaladoATexto(valor: bigint): string {
  const s = valor.toString().padStart(9, '0')
  return `${s.slice(0, -8)}.${s.slice(-8)}`
}

/** Texto decimal exacto con hasta 8 decimales («0.5», «1.00000000») → entero escalado × 10⁸. */
export function textoAEscalado(texto: string): bigint {
  const [entero, fraccion = ''] = texto.split('.')
  return BigInt(entero + fraccion.padEnd(8, '0').slice(0, 8))
}

/** Suma exacta de factores en texto decimal («0.52277431», …) con BigInt; los nulos valen 0. */
export function sumarFactores(textos: ReadonlyArray<string | null | undefined>): bigint {
  let suma = 0n
  for (const t of textos) if (t) suma += textoAEscalado(t)
  return suma
}

// csv.ts, línea 261: el monto del archivo pasa de coma a punto como texto, sin convertirlo a número
      montos[col.slice(1)] = t.replace(',', '.')
```

**Qué hace.** En JavaScript, `0.1 + 0.2` da `0.30000000000000004`, porque los números son de punto flotante. Para evitarlo, la aplicación nunca convierte un factor ni un monto a `number`:
- los lee y los envía como texto;
- cuando debe sumarlos (la regla F8 a F16 ≤ 1), los convierte en enteros grandes (`BigInt`) multiplicados por 10⁸.

En la base, los valores son `NUMERIC(18,8)`. Al leerlos, la bitácora los devuelve como texto exacto con la función `json_numeros_exactos`.

**Por qué importa:**
- El requisito RNF-02 exige 8 decimales exactos.
- Un error de redondeo en un factor tributario cambia el crédito que recibe el inversionista.
- Lo comprueban la prueba B3f (la vista entrega `"0.40000000"` y `"9999999999.99999999"` como texto) y las pruebas de `formato.test.ts` y `csv.test.ts`.

## 7. Fórmulas neutralizadas en la exportación CSV

**Rutas:**
- `app/src/lib/csv.ts`, líneas 109 a 117;
- `app/src/calificaciones/exportar.ts`, líneas 44 a 55.

```ts
const PELIGROSOS = ['=', '+', '-', '@', '\t', '\r']

/** HU-15 · OWASP A03-c (Código 6 EV2): evita que Excel ejecute una celda como fórmula (CSV injection). */
export function neutralizarFormula(valor: string): string {
  if (valor.length > 0 && PELIGROSOS.includes(valor[0])) {
    return `'${valor}`
  }
  return valor
}

// exportar.ts, líneas 44 a 55
/** Escapado RFC 4180 para separador «;»: encierra entre comillas si hay ;, ", CR o LF. */
export function escaparCeldaCsv(valor: string): string {
  if (/[;"\r\n]/.test(valor)) {
    return `"${valor.replace(/"/g, '""')}"`
  }
  return valor
}

/** Aplica neutralización de fórmulas (A03-c) y luego escapado RFC 4180 a una celda de texto. */
export function celdaTextoCsv(valor: string): string {
  return escaparCeldaCsv(neutralizarFormula(valor))
}
```

**Qué hace.** El auditor exporta las calificaciones a un CSV que abre en Excel (RF-19). Excel ejecuta como fórmula cualquier celda que empiece con `=`, `+`, `-` o `@`, aunque venga en un CSV. Para evitarlo:
- `neutralizarFormula` antepone un apóstrofo cuando el texto empieza con uno de esos caracteres, o con un tabulador o un retorno de carro;
- Excel muestra entonces el valor como texto y no lo evalúa;
- `celdaTextoCsv` neutraliza primero y después escapa la celda según RFC 4180, de modo que `=SUM(A1;B1)` sale como `"'=SUM(A1;B1)"`.

Se aplica a todo texto libre del archivo: corredora, mercado, instrumento y descripción. Es el Código 6 del informe EV2, sin cambios.

**Por qué importa:**
- Una descripción como `=HYPERLINK("http://evil.example","clic")`, grabada por una corredora, podría abrir un sitio externo en el equipo del auditor (OWASP A03, amenaza 10 de la Tabla 20 del EV2).
- Lo comprueban las pruebas de `csv.test.ts` y `exportar.test.tsx` con los vectores `=CMD|' /C calc'!A0`, `+1+1`, `-2+3`, `@SUM(1+1)`, tabulador y retorno de carro, y también que un `-` en medio del texto no se toque.
