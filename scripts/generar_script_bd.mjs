import { mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const __dirname = dirname(fileURLToPath(import.meta.url))
const RAIZ = resolve(__dirname, '..')
const DIR_MIGRACIONES = join(RAIZ, 'supabase', 'migrations')
const RUTA_SEED = join(RAIZ, 'supabase', 'seed.sql')
const RUTA_SALIDA = join(RAIZ, 'docs', '04_entrega_final', 'script_sql', 'script_bd_nuam.sql')

const migraciones = readdirSync(DIR_MIGRACIONES)
  .filter((nombre) => nombre.endsWith('.sql'))
  .sort((a, b) => (a < b ? -1 : a > b ? 1 : 0))

if (migraciones.length === 0) {
  throw new Error(`No se encontraron migraciones .sql en ${DIR_MIGRACIONES}`)
}

const ultima = migraciones[migraciones.length - 1]
const coincidencia = /^(\d{4})(\d{2})(\d{2})/.exec(ultima)
const fechaUltima = coincidencia ? `${coincidencia[1]}-${coincidencia[2]}-${coincidencia[3]}` : 'sin-fecha'

const cabecera = [
  '-- =====================================================================',
  '-- Script SQL único (DDL + DML) · Mantenedor de Calificaciones Tributarias nuam',
  '-- Asignatura: INACAP TIHV43 · Entrega Final (EVA 4, ítem 5 y sección 4.2)',
  `-- Fecha (última migración): ${fechaUltima} (${ultima})`,
  `-- Contenido: ${migraciones.length} migraciones de supabase/migrations/ en orden + supabase/seed.sql`,
  '-- Regenerar con: npm run db:script',
  '--',
  '-- REQUISITOS ANTES DE EJECUTAR (en un proyecto Supabase nuevo):',
  '--   1. Crear los 4 usuarios ficticios en Authentication -> Users -> Add user',
  '--      (con "Auto Confirm User" marcado y contraseñas propias; nunca en git):',
  '--        · maria.perez@corredorax.cl   (analista · Corredora X)',
  '--        · andres.soto@corredoray.cl   (analista · Corredora Y)',
  '--        · jorge.silva@nuam.example    (auditor)',
  '--        · paula.diaz@nuam.example     (administrador)',
  '--   2. Ejecutar este archivo completo en SQL Editor -> New query -> Run.',
  '-- =====================================================================',
  '',
].join('\n')

const bloques = [cabecera]

for (const archivo of migraciones) {
  const contenido = readFileSync(join(DIR_MIGRACIONES, archivo), 'utf8')
  const fin = contenido.endsWith('\n') ? '' : '\n'
  bloques.push(`-- ===== ${archivo} =====\n${contenido}${fin}`)
}

const contenidoSeed = readFileSync(RUTA_SEED, 'utf8')
const finSeed = contenidoSeed.endsWith('\n') ? '' : '\n'
bloques.push(`-- ===== seed.sql =====\n${contenidoSeed}${finSeed}`)

mkdirSync(dirname(RUTA_SALIDA), { recursive: true })
const salida = bloques.join('\n')
writeFileSync(RUTA_SALIDA, salida, 'utf8')

console.log(`Generado ${RUTA_SALIDA} (${migraciones.length} migraciones + seed.sql, ${Buffer.byteLength(salida, 'utf8')} bytes)`)
