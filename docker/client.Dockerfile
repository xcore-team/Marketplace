# syntax=docker/dockerfile:1
# ── Client React/Vite → nginx statique ─────────────────────────────────────
# vite.config.ts écrit dans ../../static/dist : on garde l'arborescence du
# dépôt (frontend/client) pour que la sortie tombe dans /app/static/dist.

FROM node:20-alpine AS builder
WORKDIR /app/frontend/client
COPY frontend/client/package.json frontend/client/package-lock.json ./
RUN npm ci
COPY frontend/client/ .
RUN npm run build

FROM nginx:1.27-alpine
COPY docker/client.nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=builder /app/static/dist /usr/share/nginx/html
EXPOSE 80
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
    CMD wget -qO- http://127.0.0.1/ >/dev/null 2>&1 || exit 1
