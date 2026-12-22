# syntax=docker/dockerfile:1.7

########## Etapa 1: compilación ##########
FROM node:22-alpine AS build
WORKDIR /app

# Instalación reproducible desde package-lock.json; la caché de npm acelera
COPY package.json package-lock.json ./
RUN --mount=type=cache,target=/root/.npm \
    npm ci --no-audit --no-fund

COPY angular.json tsconfig.json tsconfig.app.json ./
COPY src ./src
RUN npm run build

########## Etapa 2: servidor estático ##########
FROM nginxinc/nginx-unprivileged:1.30.6-alpine-slim AS runtime

# Parches de seguridad del SO.
USER root
RUN apk upgrade --no-cache

# Los archivos estáticos pertenecen a root: nginx (uid 101) solo los lee.
COPY --chown=root:root nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build --chown=root:root /app/dist/parking-frontend/browser /usr/share/nginx/html

USER 101
EXPOSE 8080

HEALTHCHECK --interval=10s --timeout=3s --start-period=5s --retries=3 \
  CMD wget -q -O /dev/null http://127.0.0.1:8080/healthz || exit 1

# La imagen base ya usa STOPSIGNAL SIGQUIT para que nginx termine de forma ordenada.
