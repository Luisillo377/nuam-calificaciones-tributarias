/**
 * Orígenes de la app que pueden llamar a admin-crear-usuario (CORS) y en los
 * que se arma el enlace de activación. Comparación exacta, sin comodines:
 *  · localhost, para desarrollo;
 *  · el dominio de producción en Vercel.
 * Las URL de vista previa de Vercel (…-git-…vercel.app) quedan fuera a propósito.
 * Vive aparte de index.ts para que las pruebas (vitest) usen esta misma lista.
 */
export const ORIGENES_APP: readonly string[] = ['http://localhost:5173', 'https://nuam-calificaciones-tributarias.vercel.app']
