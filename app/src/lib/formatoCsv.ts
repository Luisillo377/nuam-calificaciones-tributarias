/**
 * HU-12 · El contrato ÚNICO del archivo de factores (D30 F-2 y F-3, adenda 1).
 *
 * Todo lo que describe el archivo sale de aquí:
 *  · `leerCsv` (csv.ts) toma las columnas, los largos y los límites;
 *  · el diálogo «Formato del archivo» muestra las 36 filas y las reglas;
 *  · el párrafo de «Carga x Factor», los avisos y el ejemplo descargable.
 * Las expresiones regulares viven en csv.ts y se arman con estos valores; las
 * pruebas de formatoCsv.test.ts (F-5) fallan si la descripción y el lector se
 * separan. Los valores son los del código de la HU-11 (D27 A-2) y las reglas de
 * la base (D23 M-3); no se cambió ninguna regla.
 */

// ---------- Límites (uno por regla; csv.ts, carga.ts y la página los usan) ----------

/** Tamaño máximo del archivo, en bytes (Z-4: se muestra como «10 MB»). */
export const TAMANO_MAXIMO = 10 * 1024 * 1024
/** Filas de datos de la carga de factores, HU-11 (el encabezado no cuenta). */
export const FILAS_MAXIMAS = 10000
/**
 * HU-13 · Filas de datos de la carga de montos (adenda 17 de D31). Con 10.000 la
 * vista previa no cumplía 5 s: mediana 10,0 s por la API (10-dic, instancia Nano).
 * Se midió solo la vista previa (subir aparte), 3 corridas por tamaño:
 * 4.000 → 7,2 · 4,1 · 5,8 s (mediana 5,8) · 3.500 → 6,8 · 4,9 · 17,9 s (mediana 6,8) ·
 * 3.000 → 4,3 · 3,4 · 2,9 s (mediana 3,4). El grabado ya cumplía con 10.000 (26,7 s).
 */
export const FILAS_MAXIMAS_MONTOS = 3000
export const EJERCICIO_MINIMO = 2000
export const LARGO_MERCADO = 2
export const LARGO_NEMO = 20
/** Z-2: hasta 9 dígitos, como la base (`error_secuencia`). */
export const LARGO_SECUENCIA = 9
export const LARGO_DESCRIPCION = 200
export const DECIMALES_FACTOR = 8
export const SEPARADOR = ';'
/** Los factores van de F8 a F37 (D6). */
export const PRIMER_FACTOR = 8
export const ULTIMO_FACTOR = 37

const numero = (n: number) => n.toLocaleString('es-CL')

/** «10 MB», derivado de TAMANO_MAXIMO (Z-4). */
export const TAMANO_MAXIMO_TEXTO = `${numero(TAMANO_MAXIMO / 1024 / 1024)} MB`
/** «10.000», derivado de FILAS_MAXIMAS. */
export const FILAS_MAXIMAS_TEXTO = numero(FILAS_MAXIMAS)
/** «3.000», derivado de FILAS_MAXIMAS_MONTOS. */
export const FILAS_MAXIMAS_MONTOS_TEXTO = numero(FILAS_MAXIMAS_MONTOS)

// ---------- Las 36 columnas ----------

export type TipoColumna = 'Entero' | 'Texto' | 'Fecha' | 'Decimal'

export interface ColumnaFormato {
  /** Lugar en el encabezado de ejemplo (Z-1: las columnas se reconocen por su nombre). */
  orden: number
  /** Nombre en el encabezado. */
  nombre: string
  tipo: TipoColumna
  /** Largo máximo en caracteres. */
  largo: number
  /** Decimales máximos; null si no es un número. */
  decimales: number | null
  obligatoria: boolean
  /** Lo que va en la fila de ejemplo; '' es una celda vacía. */
  ejemplo: string
  /** La regla en palabras, para el diálogo. */
  regla: string
  /** Solo en las columnas de valor (factores o montos): el número de la columna del SII (8 a 37). */
  factor?: number
}

export const COLUMNAS_CABECERA = ['EJERCICIO', 'MERCADO', 'NEMO', 'FEC_PAGO', 'SEC_EVE', 'DESCRIPCION'] as const
export type ColumnaCabecera = (typeof COLUMNAS_CABECERA)[number]

/** Z-5: la fila de ejemplo usa AC · AIG · 2025 · 30-09-2025 · 900030 y una descripción marcada. */
export const DESCRIPCION_EJEMPLO = 'EJEMPLO, reemplazar por la descripción real'

const CABECERA: Record<ColumnaCabecera, Omit<ColumnaFormato, 'orden' | 'nombre'>> = {
  EJERCICIO: {
    tipo: 'Entero',
    largo: 4,
    decimales: 0,
    obligatoria: true,
    ejemplo: '2025',
    regla: `Año de 4 dígitos, entre ${EJERCICIO_MINIMO} y el actual.`,
  },
  MERCADO: {
    tipo: 'Texto',
    largo: LARGO_MERCADO,
    decimales: null,
    obligatoria: true,
    ejemplo: 'AC',
    regla: `${LARGO_MERCADO} letras en mayúsculas; hoy solo existe AC.`,
  },
  NEMO: {
    tipo: 'Texto',
    largo: LARGO_NEMO,
    decimales: null,
    obligatoria: true,
    ejemplo: 'AIG',
    regla: `Solo letras y números, hasta ${LARGO_NEMO}; da lo mismo si van en mayúsculas o minúsculas. Tiene que existir en ese mercado: la carga no crea instrumentos.`,
  },
  FEC_PAGO: {
    tipo: 'Fecha',
    largo: 10,
    decimales: null,
    obligatoria: true,
    ejemplo: '30-09-2025',
    regla: 'DD-MM-AAAA, con día y mes de 2 dígitos, y una fecha que exista.',
  },
  SEC_EVE: {
    tipo: 'Entero',
    largo: LARGO_SECUENCIA,
    decimales: 0,
    obligatoria: true,
    ejemplo: '900030',
    regla: `Número entero mayor que 0, hasta ${LARGO_SECUENCIA} dígitos. Se aceptan ceros a la izquierda.`,
  },
  DESCRIPCION: {
    tipo: 'Texto',
    largo: LARGO_DESCRIPCION,
    decimales: null,
    obligatoria: true,
    ejemplo: DESCRIPCION_EJEMPLO,
    regla: `Texto de 1 a ${numero(LARGO_DESCRIPCION)} caracteres. Se guarda tal cual, sin evaluar fórmulas.`,
  },
}

/** Ejemplos de los factores: F8 + F9 + F11 = 1 (el cálculo de la HU-06); el resto en 0. */
const EJEMPLO_FACTOR: Record<number, string> = { 8: '0,52277431', 9: '0,17400052', 11: '0,30322517' }

const REGLA_FACTOR = `Entre 0 y 1, con coma decimal y hasta ${DECIMALES_FACTOR} decimales. No se redondea. Vacío vale 0.`

export const FORMATO_CABECERA: readonly ColumnaFormato[] = COLUMNAS_CABECERA.map((nombre, i) => ({ orden: i + 1, nombre, ...CABECERA[nombre] }))

export const FORMATO_FACTORES: readonly ColumnaFormato[] = Array.from({ length: ULTIMO_FACTOR - PRIMER_FACTOR + 1 }, (_, i) => {
  const factor = PRIMER_FACTOR + i
  return {
    orden: COLUMNAS_CABECERA.length + i + 1,
    nombre: `F${factor}`,
    tipo: 'Decimal' as const,
    largo: DECIMALES_FACTOR + 2, // «0,12345678» o «1,00000000»
    decimales: DECIMALES_FACTOR,
    obligatoria: false,
    ejemplo: EJEMPLO_FACTOR[factor] ?? '0',
    regla: REGLA_FACTOR,
    factor,
  }
})

/** Las 36 columnas en el orden del ejemplo. */
export const FORMATO_CSV: readonly ColumnaFormato[] = [...FORMATO_CABECERA, ...FORMATO_FACTORES]

export const COLUMNAS_FACTORES: readonly string[] = FORMATO_FACTORES.map((c) => c.nombre)
export const COLUMNAS_CSV: readonly string[] = FORMATO_CSV.map((c) => c.nombre)
export const ENCABEZADO_EJEMPLO = COLUMNAS_CSV.join(SEPARADOR)

// ---------- Reglas del archivo (F-3 y Z-1) ----------

export const REGLAS_ARCHIVO: readonly string[] = [
  'Texto en UTF-8, con o sin BOM.',
  `Separado por punto y coma (${SEPARADOR}), como lo guarda Excel en Chile.`,
  'El encabezado va en la fila 1 y no distingue mayúsculas. Faltan, sobran o se repiten columnas: el archivo no se lee.',
  'Las columnas se reconocen por su nombre y pueden ir en otro orden.',
  'Los factores van con coma decimal. Un factor vacío vale 0 y ninguno se redondea.',
  'En cada fila, la suma de F8 a F16 no puede pasar de 1, y al menos un factor debe ser distinto de 0.',
  `Hasta ${TAMANO_MAXIMO_TEXTO} y ${FILAS_MAXIMAS_TEXTO} filas de datos.`,
  'Las celdas se leen como texto y nunca se evalúan como fórmulas.',
  'Una fila con la misma llave (ejercicio, mercado, instrumento, fecha de pago y secuencia) que una calificación de tu corredora la actualiza en vez de duplicarla. Dentro del archivo, la llave no se puede repetir.',
  'El instrumento (NEMO) tiene que existir en ese mercado.',
]

/** El párrafo de «Carga x Factor» (antes escrito a mano en la página). */
export const PARRAFO_ARCHIVO = `CSV separado por punto y coma (como lo guarda Excel en Chile), con este encabezado en la primera fila. Los factores van con coma decimal, de 0 a 1 y hasta ${DECIMALES_FACTOR} decimales; un factor vacío vale 0. Hasta ${TAMANO_MAXIMO_TEXTO} y ${FILAS_MAXIMAS_TEXTO} filas.`

// ---------- Textos del diálogo «Formato del archivo» (F-3, F-6) ----------

export const TITULO_FORMATO = 'Formato del archivo'
export const AVISO_SIN_NOMBRES = 'No se pudieron leer los nombres oficiales de los factores; se muestra solo su columna.'

export function textoObligatoria(c: ColumnaFormato): string {
  return c.obligatoria ? 'Sí' : 'No (vacío = 0)'
}

// ---------- Textos de cada campo (antes CAMPO en carga.ts) ----------

export const MENSAJE_CAMPO: Record<ColumnaCabecera, string> = {
  EJERCICIO: `El ejercicio debe ser un año entre ${EJERCICIO_MINIMO} y el actual.`,
  MERCADO: 'El mercado no es válido.',
  NEMO: `El instrumento lleva solo letras y números, hasta ${LARGO_NEMO}.`,
  FEC_PAGO: 'La fecha de pago debe existir y escribirse como DD-MM-AAAA.',
  SEC_EVE: `La secuencia es un número entero mayor que 0, hasta ${LARGO_SECUENCIA} dígitos.`,
  DESCRIPCION: `Indica la descripción (hasta ${numero(LARGO_DESCRIPCION)} caracteres).`,
}

export const MENSAJE_DEMASIADAS_FILAS = `El archivo tiene más de ${FILAS_MAXIMAS_TEXTO} filas.`
export const MENSAJE_DEMASIADAS_FILAS_MONTOS = `El archivo tiene más de ${FILAS_MAXIMAS_MONTOS_TEXTO} filas.`
export const MENSAJE_SUBIDA = `No se pudo subir el archivo. Revisa que sea un .csv de hasta ${TAMANO_MAXIMO_TEXTO} e intenta de nuevo.`

/** «El archivo tiene 10.001 filas; el máximo es 10.000.» con el máximo de cada carga. */
export function mensajeFilasDeMas(filas: number, maximo: number = FILAS_MAXIMAS): string {
  return `El archivo tiene ${numero(filas)} filas; el máximo es ${numero(maximo)}.`
}

/** «El archivo pesa 10,1 MB y el máximo es 10 MB.» Hacia arriba: 10 MB y 1 byte no se lee «pesa 10,0 MB». */
export function mensajeDemasiadoGrande(bytes: number): string {
  const mb = Math.ceil((bytes / 1024 / 1024) * 10) / 10
  return `El archivo pesa ${mb.toLocaleString('es-CL', { minimumFractionDigits: 1, maximumFractionDigits: 1 })} MB y el máximo es ${TAMANO_MAXIMO_TEXTO}.`
}

// ---------- El ejemplo descargable (F-4) ----------

export const NOMBRE_EJEMPLO = 'ejemplo_carga_factores.csv'
export const FILA_EJEMPLO = FORMATO_CSV.map((c) => c.ejemplo).join(SEPARADOR)

/** El archivo de ejemplo: UTF-8 con BOM (para que Excel muestre bien los acentos), encabezado y una fila. */
export function textoEjemplo(): string {
  return `﻿${ENCABEZADO_EJEMPLO}\r\n${FILA_EJEMPLO}\r\n`
}

/** El ejemplo como archivo: el texto de textoEjemplo() en UTF-8 (el BOM queda como EF BB BF). */
export function blobEjemplo(): Blob {
  return new Blob([textoEjemplo()], { type: 'text/csv;charset=utf-8' })
}

// =====================================================================
// HU-13 · D31 C-2 y C-3: dos formatos con la misma cabecera.
// Las 6 columnas de la llave (FORMATO_CABECERA) se definen una sola vez; cada
// formato agrega sus 30 columnas de valor. Lo de arriba (FORMATO_CSV,
// ENCABEZADO_EJEMPLO, PARRAFO_ARCHIVO…) sigue siendo el formato de factores,
// sin cambios, para que «Carga x Factor» y las pruebas de la HU-12 sigan igual.
// =====================================================================

export type TipoCarga = 'factores' | 'montos'

/** C-2: hasta 10 enteros y 8 decimales, como factores.monto numeric(18,8) y el ingreso de la HU-06. */
export const ENTEROS_MONTO = 10
export const DECIMALES_MONTO = 8

/** Los montos del ejemplo del HDU (prueba P1 de la HU-06): F8 0,52277431 … F30 0,04294924 (RF-05). */
const EJEMPLO_MONTO: Record<number, string> = { 8: '192770580', 9: '64161878', 11: '111812860', 25: '71298705', 30: '15837333' }

const REGLA_MONTO = `De 0 en adelante, entero o con coma decimal: hasta ${ENTEROS_MONTO} enteros y ${DECIMALES_MONTO} decimales, sin puntos de miles. No se redondea. Vacío vale 0.`

export const FORMATO_MONTOS: readonly ColumnaFormato[] = Array.from({ length: ULTIMO_FACTOR - PRIMER_FACTOR + 1 }, (_, i) => {
  const columna = PRIMER_FACTOR + i
  return {
    orden: COLUMNAS_CABECERA.length + i + 1,
    nombre: `M${columna}`,
    tipo: 'Decimal' as const,
    largo: ENTEROS_MONTO + 1 + DECIMALES_MONTO, // «9999999999,99999999»
    decimales: DECIMALES_MONTO,
    obligatoria: false,
    ejemplo: EJEMPLO_MONTO[columna] ?? '0',
    regla: REGLA_MONTO,
    factor: columna,
  }
})

export interface FormatoCarga {
  tipo: TipoCarga
  /** El nombre de la pantalla: «Carga x Factor» o «Carga x Monto». */
  titulo: string
  /** Las 36 columnas en el orden del ejemplo. */
  columnas: readonly ColumnaFormato[]
  /** Las 30 columnas de valor (F8…F37 o M8…M37). */
  columnasValor: readonly string[]
  columnasCsv: readonly string[]
  encabezado: string
  filaEjemplo: string
  reglas: readonly string[]
  parrafo: string
  nombreEjemplo: string
  /** El caption de la tabla del diálogo «Formato del archivo». */
  leyendaTabla: string
  /** Filas de datos que admite la carga: 10.000 en factores, 3.000 en montos (adenda 17). */
  filasMaximas: number
}

function armarFormato(f: Omit<FormatoCarga, 'columnasValor' | 'columnasCsv' | 'encabezado' | 'filaEjemplo'>): FormatoCarga {
  const columnasCsv = f.columnas.map((c) => c.nombre)
  return {
    ...f,
    columnasValor: f.columnas.filter((c) => c.factor !== undefined).map((c) => c.nombre),
    columnasCsv,
    encabezado: columnasCsv.join(SEPARADOR),
    filaEjemplo: f.columnas.map((c) => c.ejemplo).join(SEPARADOR),
  }
}

/** El formato de la HU-11 y la HU-12, armado con las mismas constantes de arriba. */
export const FORMATO_CARGA_FACTORES: FormatoCarga = armarFormato({
  tipo: 'factores',
  titulo: 'Carga x Factor',
  columnas: FORMATO_CSV,
  reglas: REGLAS_ARCHIVO,
  parrafo: PARRAFO_ARCHIVO,
  nombreEjemplo: NOMBRE_EJEMPLO,
  leyendaTabla: 'Columnas del archivo de factores',
  filasMaximas: FILAS_MAXIMAS,
})

export const FORMATO_CARGA_MONTOS: FormatoCarga = armarFormato({
  tipo: 'montos',
  titulo: 'Carga x Monto',
  columnas: [...FORMATO_CABECERA, ...FORMATO_MONTOS],
  reglas: [
    ...REGLAS_ARCHIVO.slice(0, 4),
    'Los montos van en pesos, sin puntos de miles, enteros o con coma decimal. Un monto vacío vale 0 y ninguno se redondea.',
    'En cada fila, los montos de M8 a M19 no pueden sumar cero, y ninguno puede superar esa suma. Los factores los calcula la base, con la misma regla del ingreso por montos.',
    'El mercado tiene que tener cálculo automático (hoy, AC).',
    `Hasta ${TAMANO_MAXIMO_TEXTO} y ${FILAS_MAXIMAS_MONTOS_TEXTO} filas de datos.`,
    ...REGLAS_ARCHIVO.slice(7),
  ],
  parrafo: `CSV separado por punto y coma (como lo guarda Excel en Chile), con este encabezado en la primera fila. Los montos van en pesos, sin puntos de miles, enteros o con coma decimal, hasta ${DECIMALES_MONTO} decimales; un monto vacío vale 0. Hasta ${TAMANO_MAXIMO_TEXTO} y ${FILAS_MAXIMAS_MONTOS_TEXTO} filas.`,
  nombreEjemplo: 'ejemplo_carga_montos.csv',
  leyendaTabla: 'Columnas del archivo de montos',
  filasMaximas: FILAS_MAXIMAS_MONTOS,
})

export const FORMATOS_CARGA: Record<TipoCarga, FormatoCarga> = { factores: FORMATO_CARGA_FACTORES, montos: FORMATO_CARGA_MONTOS }

/** C-2: un archivo de la otra carga se rechaza con un mensaje que dice cuál usar. */
export function mensajeOtraCarga(formato: FormatoCarga): string {
  return formato.tipo === 'factores'
    ? 'El archivo trae montos (columnas M8 a M37), no factores. Para calcular los factores desde montos, usa «Carga x Monto».'
    : 'El archivo trae factores (columnas F8 a F37), no montos. Para cargar factores ya calculados, usa «Carga x Factor».'
}

/** El ejemplo de cada formato: UTF-8 con BOM, encabezado y una fila (F-4). */
export function textoEjemploDe(formato: FormatoCarga): string {
  return `﻿${formato.encabezado}\r\n${formato.filaEjemplo}\r\n`
}

export function blobEjemploDe(formato: FormatoCarga): Blob {
  return new Blob([textoEjemploDe(formato)], { type: 'text/csv;charset=utf-8' })
}
