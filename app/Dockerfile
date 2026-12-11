# syntax=docker/dockerfile:1
# =====================================================================
# Frontend nuam en un contenedor (T20, NUAM-16)
#
# Etapa 1: compila la app con Node LTS.
# Etapa 2: sirve dist/ con nginx, con la regla de SPA y las mismas
#          cabeceras de seguridad (CSP incluida) que app/vercel.json.
#
# El lockfile está en la raíz del monorepo (workspaces de npm), así que
# la raíz entra como contexto con nombre «raiz». Desde la raíz del repo:
#
#   docker build --build-context raiz=. \
#     --build-arg VITE_SUPABASE_URL=... \
#     --build-arg VITE_SUPABASE_PUBLISHABLE_KEY=... \
#     -t nuam-app app
#   docker run --rm -p 8080:8080 nuam-app
#
# Las VITE_* entran solo como argumentos de build: no se escriben en
# este archivo. Vite las incrusta en el JS del navegador, por eso solo
# se acepta la clave PUBLICABLE; nunca la secret key ni service_role.
# =====================================================================

FROM node:26-alpine AS build
WORKDIR /repo

# Primero solo los manifiestos, para aprovechar la caché de npm ci.
COPY --from=raiz package.json package-lock.json ./
COPY package.json app/package.json
RUN npm ci --workspace app --include-workspace-root=false --no-audit --no-fund

COPY . app/
# La app reutiliza validaciones compartidas con las Edge Functions
# (por ejemplo, supabase/functions/_shared/cuentas.ts).
COPY --from=raiz supabase/functions supabase/functions

ARG VITE_SUPABASE_URL
ARG VITE_SUPABASE_PUBLISHABLE_KEY
RUN test -n "$VITE_SUPABASE_URL" && test -n "$VITE_SUPABASE_PUBLISHABLE_KEY" \
      || { echo "Faltan los build args VITE_SUPABASE_URL y VITE_SUPABASE_PUBLISHABLE_KEY" >&2; exit 1; }
RUN VITE_SUPABASE_URL="$VITE_SUPABASE_URL" \
    VITE_SUPABASE_PUBLISHABLE_KEY="$VITE_SUPABASE_PUBLISHABLE_KEY" \
    npm run build --workspace app

FROM nginx:stable-alpine AS web
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /repo/app/dist /usr/share/nginx/html
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://127.0.0.1:8080/ >/dev/null || exit 1
