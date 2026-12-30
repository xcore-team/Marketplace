# syntax=docker/dockerfile:1
# ── Admin dashboard Next.js 14 (contexte = racine du repo) ─────────────────
# NEXT_PUBLIC_API_URL est figé au BUILD (Next.js inline les NEXT_PUBLIC_*).
# Dokploy : passez-le en build arg ou laissez le défaut — dans compose il
# pointe vers le service `api` interne ; pour un domaine public, mettez
# l'URL https:// complète (et ajoutez-la à CORS_EXTRA_ORIGINS côté api).

ARG NEXT_PUBLIC_API_URL=http://localhost:8000

FROM node:20-alpine AS deps
WORKDIR /app
COPY frontend/admin/package.json frontend/admin/package-lock.json ./
RUN npm ci

FROM node:20-alpine AS builder
ARG NEXT_PUBLIC_API_URL
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules
COPY frontend/admin/ .
ENV NEXT_TELEMETRY_DISABLED=1 \
    NEXT_PUBLIC_API_URL=${NEXT_PUBLIC_API_URL}
RUN npm run build

FROM node:20-alpine AS runner
WORKDIR /app
RUN addgroup --system --gid 1001 nodejs && \
    adduser --system --uid 1001 nextjs
COPY --from=builder /app/public ./public
COPY --from=builder /app/.next/standalone ./
COPY --from=builder /app/.next/static ./.next/static
USER nextjs
ENV NODE_ENV=production \
    NEXT_TELEMETRY_DISABLED=1 \
    PORT=3001 \
    HOSTNAME=0.0.0.0
EXPOSE 3001
CMD ["node", "server.js"]
