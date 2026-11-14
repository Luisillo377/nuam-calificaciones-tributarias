import { loadEnv } from 'vite'
import { defineConfig } from 'vitest/config'

/**
 * Pruebas contra la API REAL de Supabase (npm run test:api).
 * No corren en `npm test` ni en el CI: necesitan credenciales de usuarios de
 * prueba en app/.env.test.local (archivo local, ignorado por git).
 */
export default defineConfig(({ mode }) => ({
  test: {
    include: ['src/**/*.apitest.ts'],
    environment: 'node',
    // Un archivo a la vez: varios archivos inician sesión con el mismo usuario y
    // la sesión única (D12) rechaza la segunda si corren en paralelo («otra_sesion»).
    fileParallelism: false,
    testTimeout: 30_000,
    hookTimeout: 30_000,
    // Lee .env.local (URL y clave publicable) y .env.test.local (credenciales de prueba)
    env: loadEnv(mode === 'test' ? 'test' : mode, process.cwd(), ''),
  },
}))
