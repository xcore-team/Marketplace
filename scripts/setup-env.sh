#!/usr/bin/env bash
# ============================================================
# setup-env.sh — génère les secrets et fichiers .env de dev
#
# À lancer après un clone frais (les .env et conf/*.pem ne sont
# JAMAIS commités — voir .gitignore). Idempotent : ne touche jamais
# un fichier existant, relanceable sans risque.
#
# Produit :
#   backends/conf/private.pem + public.pem   (clés JWT RS256, openssl)
#   backends/conf/.env                      (tous les secrets générés)
#   backends/app/{auth,marketplace,xdeploy,xdevkeys}/.env
#                                           (copie des .env.template)
#
# Usage : ./scripts/setup-env.sh
# ============================================================
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BACKENDS="$ROOT/backends"
CONF="$BACKENDS/conf"

echo "==> Secrets & .env de dev — $ROOT"

# ── 1. Clés JWT RS256 ─────────────────────────────────────────
if [ ! -f "$CONF/private.pem" ] || [ ! -f "$CONF/public.pem" ]; then
    echo "    génération conf/private.pem + public.pem (RSA 2048)"
    openssl genrsa -out "$CONF/private.pem" 2048 2>/dev/null
    openssl rsa -in "$CONF/private.pem" -pubout -out "$CONF/public.pem" 2>/dev/null
else
    echo "    conf/*.pem déjà présents — conservés"
fi

# ── 2. backends/conf/.env ─────────────────────────────────────
if [ -f "$CONF/.env" ]; then
    echo "    conf/.env déjà présent — conservé"
else
    echo "    génération conf/.env"

    hex32()  { openssl rand -hex 32; }
    hex64()  { openssl rand -hex 64; }
    fernet() {
        # Clé Fernet (32 octets base64) pour chiffrer les jetons OAuth
        (cd "$BACKENDS" && uv run python -c \
            "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())" \
            2>/dev/null) || python3 -c \
            "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"
    }

    cat > "$CONF/.env" <<EOF
# Généré par scripts/setup-env.sh — NE PAS committer (gitignoré).
# Secrets de DÉVELOPPEMENT locaux — jamais réutiliser en production.

SECRET_KEY=$(hex32)
SERVER_KEY=$(hex32)

DATABASE_URL=sqlite+aiosqlite:///./db.sqlite3
APP_BASE_URL=http://localhost:8000
WEB_APP_URL=http://localhost:5173

# Clés de chiffrement — hex 64 requis (bytes.fromhex)
DEVKEYS_MASTER_KEY=$(hex64)
XDEPLOY_KEK=$(hex64)
XDEPLOY_SESSION_SECRET=$(hex64)
STORAGE_URL_SECRET=$(hex64)
STORAGE_BACKEND=local

# Supabase — vide = storage local (backend=local dans integration.yaml)
SUPABASE_URL=
SUPABASE_SERVICE_KEY=
SUPABASE_BUCKET=

REDIS_URL=redis://localhost:6379/0
CELERY_BROKER_URL=redis://localhost:6379/0
CELERY_RESULT_BACKEND=redis://localhost:6379/0

# SMTP — vide = emails désactivés (mode dégradé géré par le code)
XAUTH_SMTP_HOST=
XAUTH_SMTP_PORT=587
XAUTH_SMTP_USER=
XAUTH_SMTP_PASSWORD=
XAUTH_SMTP_FROM=
XAUTH_SMTP_FROM_NAME=XCore Marketplace
XAUTH_SMTP_USE_TLS=true

ADMIN_EMAIL=admin@localhost
ADMIN_PASSWORD=$(hex32)
MARKETPLACE_TOKEN=

# Clé Fernet pour le chiffrement des jetons OAuth stockés
XAUTH_OAUTH_TOKEN_KEY=$(fernet)

# Origines web autorisées à recevoir la redirection finale OAuth
# (login GitHub/Google depuis le frontend). Origines exactes, csv.
XAUTH_OAUTH_WEB_REDIRECT_ORIGINS=http://localhost:5173,http://localhost:3001

# GitHub OAuth — remplir avec les credentials de votre OAuth App
# (github.com/settings/developers). Callback attendu :
#   http://localhost:8000/app/auth/oauth/github/callback
XAUTH_OAUTH_GITHUB_CLIENT_ID=
XAUTH_OAUTH_GITHUB_CLIENT_SECRET=

# Marketplace interne (xcorehub.dev) — optionnel en dev
MARKET_APP_NAME=xcore-marketplace
MARKET_APP_BASE_URL=http://localhost:5173
MARKET_SECRET_KEY=$(hex32)
MARKET_SANDBOX_MEMORY_MB=512
MARKET_SANDBOX_CPU_SECONDS=30
MARKET_SANDBOX_TIMEOUT=120
EOF
    chmod 600 "$CONF/.env"
fi

# ── 3. .env des plugins (templates auto-résolus) ──────────────
for plugin in auth marketplace xdeploy xdevkeys; do
    dir="$BACKENDS/app/$plugin"
    if [ -f "$dir/.env.template" ] && [ ! -f "$dir/.env" ]; then
        cp "$dir/.env.template" "$dir/.env"
        echo "    $plugin/.env créé depuis .env.template"
    fi
done

# ── 4. Récapitulatif ──────────────────────────────────────────
echo
echo "Terminé. Récapitulatif :"
ls -la "$CONF"/.env "$CONF"/*.pem 2>/dev/null | awk '{print "   ", $NF}'
echo
echo "Prochaines étapes :"
echo "   make dev          # backend :8000 + worker + client :5173 + admin :3001"
echo "   make test         # pytest + typecheck"
echo
echo "Admin de dev : ADMIN_EMAIL / ADMIN_PASSWORD dans backends/conf/.env"
echo "(seedé au boot par app/auth/src/services/seed.py)"
