#!/usr/bin/env bash
# ============================================================
# setup-docker-env.sh — secrets de la stack Docker
#
#   ./scripts/setup-docker-env.sh         # domaines xcorehub.dev (VPS)
#   ./scripts/setup-docker-env.sh local   # http://localhost
#
# Produit docker/.env et docker/secrets/{private,public}.pem (gitignorés).
# Ne remplace jamais un fichier existant : perdre POSTGRES_PASSWORD ou les
# clés de chiffrement rendrait les données en place illisibles.
# ============================================================
set -euo pipefail
umask 077

DOCKER_DIR="$(cd "$(dirname "$0")/../docker" && pwd)"
ENV_FILE="$DOCKER_DIR/.env"
SECRETS="$DOCKER_DIR/secrets"
XCORE_UID=10001   # utilisateur xcore de docker/backend.Dockerfile

if [ "${1:-vps}" = "local" ]; then
    API_URL=http://localhost:8000
    WEB_URL=http://localhost:8080
    ADMIN_URL=http://localhost:3001
else
    API_URL=https://api.xcorehub.dev
    WEB_URL=https://marketplace.xcorehub.dev
    ADMIN_URL=https://admin.xcorehub.dev
fi

mkdir -p "$SECRETS"
if [ -f "$SECRETS/private.pem" ]; then
    echo "==> clés JWT déjà présentes — conservées"
else
    openssl genrsa -out "$SECRETS/private.pem" 2048 2>/dev/null
    openssl rsa -in "$SECRETS/private.pem" -pubout -out "$SECRETS/public.pem" 2>/dev/null
    echo "==> clés JWT générées"
fi
if [ "$(id -u)" = 0 ]; then
    chown "$XCORE_UID:$XCORE_UID" "$SECRETS"/*.pem
    chmod 400 "$SECRETS"/*.pem
else
    # Sans root, pas de chown : lisibles par le conteneur, mais le dossier
    # (700) les garde inaccessibles aux autres utilisateurs de la machine.
    chmod 444 "$SECRETS"/*.pem
fi

if [ -f "$ENV_FILE" ]; then
    echo "==> docker/.env déjà présent — conservé"
    exit 0
fi

hex() { openssl rand -hex "$1"; }

cat > "$ENV_FILE" <<ENV
# Généré par scripts/setup-docker-env.sh — ne pas committer, à SAUVEGARDER.
POSTGRES_PASSWORD=$(hex 24)

API_WORKERS=1
WORKER_CONCURRENCY=2

# URLs publiques
NEXT_PUBLIC_API_URL=$API_URL
APP_BASE_URL=$API_URL
WEB_APP_URL=$WEB_URL
XAUTH_APP_BASE_URL=$API_URL
XAUTH_WEB_APP_URL=$WEB_URL
MARKET_APP_BASE_URL=$WEB_URL
CORS_EXTRA_ORIGINS=$WEB_URL,$ADMIN_URL
XAUTH_OAUTH_WEB_REDIRECT_ORIGINS=$WEB_URL,$ADMIN_URL

# Secrets applicatifs
SECRET_KEY=$(hex 32)
SERVER_KEY=$(hex 32)
MARKET_SECRET_KEY=$(hex 32)
STORAGE_URL_SECRET=$(hex 32)
# Exactement 64 caractères hex (AES-256)
DEVKEYS_MASTER_KEY=$(hex 32)
XDEPLOY_KEK=$(hex 32)
XDEPLOY_SESSION_SECRET=$(hex 32)
# Clé Fernet
XAUTH_OAUTH_TOKEN_KEY=$(openssl rand -base64 32 | tr '+/' '-_')

# Compte admin créé au premier démarrage
ADMIN_EMAIL=contact@xcorehub.dev
ADMIN_PASSWORD=$(hex 16)

MARKET_APP_NAME=xcore-marketplace
MARKET_SANDBOX_MEMORY_MB=512
MARKET_SANDBOX_CPU_SECONDS=30
MARKET_SANDBOX_TIMEOUT=120
STORAGE_BACKEND=local

# SMTP — vide : aucun email envoyé
XAUTH_SMTP_HOST=
XAUTH_SMTP_PORT=587
XAUTH_SMTP_USER=
XAUTH_SMTP_PASSWORD=
XAUTH_SMTP_FROM=
XAUTH_SMTP_FROM_NAME=XCore Marketplace
XAUTH_SMTP_USE_TLS=true

# OAuth GitHub — callback : $API_URL/app/auth/oauth/github/callback
XAUTH_OAUTH_GITHUB_CLIENT_ID=
XAUTH_OAUTH_GITHUB_CLIENT_SECRET=

MARKETPLACE_TOKEN=
ENV
echo "==> docker/.env généré (mot de passe admin : ADMIN_PASSWORD dans ce fichier)"
