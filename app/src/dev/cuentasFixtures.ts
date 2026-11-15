/**
 * SOLO DESARROLLO (break-ui HU-04): datos de la pantalla Usuarios sin Supabase.
 * Demo = prototipo EV2 pantalla 29 (RUT con el DV corregido por la adenda de D19).
 * Worst = el peor caso realista según los límites de la tabla usuarios
 * (nombre 100, correo 120, razón social 120) y una lista larga sin paginar.
 */
import type { FuenteCuentas } from '../cuentas/api'
import type { Cuenta } from '../cuentas/administracion'

export const ID_ADMIN_DEMO = 'admin-demo'

const DEMO: Cuenta[] = [
  { id: 'm', nombre: 'María Pérez', rut: '15.234.567-4', correo: 'maria.perez@corredorax.cl', rol: 'analista', corredora: 'Corredora X', activo: true, desactivadoEn: null },
  { id: 'a', nombre: 'Andrés Soto', rut: '16.345.678-8', correo: 'andres.soto@corredoray.cl', rol: 'analista', corredora: 'Corredora Y', activo: true, desactivadoEn: null },
  { id: 'j', nombre: 'Jorge Silva', rut: '12.456.789-0', correo: 'jorge.silva@nuam.example', rol: 'auditor', corredora: null, activo: true, desactivadoEn: null },
  { id: ID_ADMIN_DEMO, nombre: 'Paula Díaz', rut: '13.567.890-2', correo: 'paula.diaz@nuam.example', rol: 'administrador', corredora: null, activo: true, desactivadoEn: null },
  { id: 'c', nombre: 'Camila Rojas', rut: '9.000.008-K', correo: 'camila.rojas@corredorax.cl', rol: 'analista', corredora: 'Corredora X', activo: false, desactivadoEn: '2026-11-15T21:40:00Z' },
]

const RAZON_LARGA = 'Larraín Vial S.A. Corredora de Bolsa y Administradora General de Fondos de Inversión'

const WORST: Cuenta[] = [
  // Nombre real compuesto de 90 caracteres (límite 100) y correo de 102 (límite 120)
  {
    id: 'w1',
    nombre: 'María de los Ángeles Wiśniewska-Kowalczyk Errázuriz de la Fuente y Larraín-Valdés Ossandón',
    rut: '10.000.013-K',
    correo: 'maria.de.los.angeles.wisniewska-kowalczyk.errazuriz@larrainvial-corredora-de-bolsa-y-administradora.cl',
    rol: 'analista',
    corredora: RAZON_LARGA,
    activo: true,
    desactivadoEn: null,
  },
  { id: 'w2', nombre: 'Jo', rut: '5.000.001-K', correo: 'jo@x.cl', rol: 'auditor', corredora: null, activo: false, desactivadoEn: '2026-01-02T03:00:00Z' },
  { id: ID_ADMIN_DEMO, nombre: 'Bartholomew Fitzgerald-Montgomery Ugarte', rut: '13.567.890-2', correo: 'b.fitzgerald-montgomery@nuam.example', rol: 'administrador', corredora: null, activo: true, desactivadoEn: null },
  ...Array.from({ length: 57 }, (_, i): Cuenta => ({
    id: `w${i + 4}`,
    nombre: `Analista ${String(i + 1).padStart(2, '0')} de la corredora con nombre bastante extenso`,
    rut: '12.456.789-0',
    correo: `analista.${i + 1}@corredora-${i % 7}.cl`,
    rol: i % 9 === 0 ? 'administrador' : 'analista',
    corredora: i % 9 === 0 ? null : i % 2 ? RAZON_LARGA : 'BCI',
    activo: i % 5 !== 0,
    desactivadoEn: i % 5 !== 0 ? null : '2026-11-14T12:00:00Z',
  })),
]

// Forma real del enlace (adenda Z-5): token_hash de 56 caracteres hexadecimales
const ENLACE = 'http://localhost:5173/activar-cuenta?token_hash=8f0c2b5e9d1a4f7c3b6e0d9a2c5f8b1e4d7a0c3f6b9e2d5a8c1f4b7e&type=invite'

const esperar = (ms: number) => new Promise((r) => setTimeout(r, ms))

export function fuenteCuentasDePrueba(caso: string): FuenteCuentas {
  const cuentas = caso === 'worst' ? WORST : caso === 'one' ? DEMO.filter((c) => c.id === ID_ADMIN_DEMO) : caso === 'empty' ? [] : DEMO
  return {
    async listar() {
      await esperar(300)
      if (caso === 'error') throw new Error('sin red')
      return cuentas
    },
    async corredoras() {
      return caso === 'worst'
        ? [{ id: 1, nombre: 'BCI' }, { id: 7, nombre: RAZON_LARGA }]
        : [{ id: 9, nombre: 'Corredora X' }, { id: 10, nombre: 'Corredora Y' }]
    },
    async registrar() {
      await esperar(500)
      if (caso === 'worst') return { ok: false, mensaje: 'Ya existe una cuenta con ese correo o ese RUT.' }
      if (caso === 'error') return { ok: false, mensaje: 'No pudimos registrar la cuenta. Inténtalo de nuevo en unos minutos.' }
      return { ok: true, id: 'nuevo', enlace: ENLACE }
    },
    async desactivar() {
      await esperar(400)
      return caso === 'error'
        ? { ok: false, mensaje: 'Tu sesión ya no tiene permiso de administrador. Vuelve a iniciar sesión con tu segundo factor.' }
        : { ok: true, valor: null }
    },
    async cerrarSesiones() {
      await esperar(400)
      return caso === 'error' ? { ok: false, mensaje: 'No pudimos cerrar las sesiones. Inténtalo de nuevo en unos minutos.' } : { ok: true, valor: caso === 'one' ? 1 : 2 }
    },
  }
}
