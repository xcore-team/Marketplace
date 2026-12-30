# syntax=docker/dockerfile:1
# ── Client React/Vite → nginx statique ─────────────────────────────────────
# Le build sort dans static/dist (voir vite.config.ts outDir) — chemin
# relatif au contexte : /app/static/dist dans le stage builder.

FROM node:20-alpine AS builder
WORKDIR /app
COPY frontend/client/package.json frontend/client/package-lock.json ./
RUN npm ci
COPY frontend/client/ .
RUN npm run build

FROM nginx:1.27-alpine
COPY docker/client.nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=builder /app/static/dist /usr/share/nginx/html
EXPOSE 80
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
    CMD wget -qO- http://localhost/ >/dev/null 2>&1 || exit 1
