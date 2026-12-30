# ============================================================
# XCore Marketplace — orchestration des 3 services
#   backend  : FastAPI/xcore      → http://localhost:8000
#   client   : React/Vite         → http://localhost:5173
#   admin    : Next.js dashboard  → http://localhost:3001
# ============================================================

SHELL := /bin/bash
RUN_DIR := .run

BACKEND_DIR := backends
CLIENT_DIR  := frontend/client
ADMIN_DIR   := frontend/admin

BACKEND_LOG := $(RUN_DIR)/backend.log
CLIENT_LOG  := $(RUN_DIR)/client.log
ADMIN_LOG   := $(RUN_DIR)/admin.log
WORKER_LOG  := $(RUN_DIR)/worker.log

.PHONY: help install dev build test logs clean worker

help: ## Afficher les commandes disponibles
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) \
		| sort \
		| awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'

# ── Installation ─────────────────────────────────────────────

install: ## Installe les dépendances des 3 services
	cd $(BACKEND_DIR) && uv sync
	cd $(CLIENT_DIR) && npm install
	cd $(ADMIN_DIR) && npm install

# ── Développement ────────────────────────────────────────────

dev: ## Lance backend + worker + client + admin (Ctrl+C arrête tout)
	@mkdir -p $(RUN_DIR)
	@test -f $(BACKEND_DIR)/conf/.env || { \
		echo "[!] $(BACKEND_DIR)/conf/.env absent — copiez conf/.env.template et remplissez les secrets"; \
		echo "    (SECRET_KEY, DATABASE_URL, REDIS_URL, MARKETPLACE_TOKEN, SMTP…)"; \
	}
	@test -d $(CLIENT_DIR)/node_modules || echo "[!] $(CLIENT_DIR)/node_modules absent — lancez 'make install' d'abord"
	@echo "==> Backend  → http://localhost:8000  (log: $(BACKEND_LOG))"
	@echo "==> Client   → http://localhost:5173  (log: $(CLIENT_LOG))"
	@echo "==> Admin    → http://localhost:3001  (log: $(ADMIN_LOG))"
	@echo "==> Worker   → celery (log: $(WORKER_LOG))"
	@echo "==> Ctrl+C pour tout arrêter"
	@(cd $(BACKEND_DIR) && exec uv run uvicorn main:app --host 0.0.0.0 --port 8000) > $(BACKEND_LOG) 2>&1 & BPID=$$!; \
	(cd $(CLIENT_DIR)  && exec npm run dev) > $(CLIENT_LOG)  2>&1 & CPID=$$!; \
	(cd $(ADMIN_DIR)   && exec npm run dev) > $(ADMIN_LOG)   2>&1 & APID=$$!; \
	(cd $(BACKEND_DIR) && exec uv run xcore-cli worker start celery -Q default,result,submissions -c 4) > $(WORKER_LOG) 2>&1 & WPID=$$!; \
	kill_tree() { local p=$$1; pkill -TERM -P $$p 2>/dev/null; kill $$p 2>/dev/null; }; \
	trap 'kill_tree $$BPID; kill_tree $$CPID; kill_tree $$APID; kill_tree $$WPID' INT TERM EXIT; \
	wait

worker: ## Lance uniquement le worker Celery (si backend déjà up)
	@mkdir -p $(RUN_DIR)
	@(cd $(BACKEND_DIR) && exec uv run xcore-cli worker start celery -Q default,result,submissions -c 4) > $(WORKER_LOG) 2>&1

logs: ## Suit les logs des 4 services
	@tail -f $(BACKEND_LOG) $(CLIENT_LOG) $(ADMIN_LOG) $(WORKER_LOG)

# ── Build ────────────────────────────────────────────────────

build: build-backend build-client build-admin ## Build les 3 services

build-backend: ## Sync l'environnement backend (uv)
	cd $(BACKEND_DIR) && uv sync

build-client: ## Build l'app utilisateur (tsc + vite)
	cd $(CLIENT_DIR) && npm run build

build-admin: ## Build le dashboard admin (next build)
	cd $(ADMIN_DIR) && npm run build

# ── Tests ────────────────────────────────────────────────────

test: test-backend test-client test-admin ## Lance les tests des 3 services

test-backend: ## Tests backend (pytest, SQLite in-memory)
	cd $(BACKEND_DIR) && uv run pytest

test-client: ## Typecheck client (pas de suite de tests — tsc -b)
	@if [ -d $(CLIENT_DIR)/node_modules ]; then \
		cd $(CLIENT_DIR) && npx tsc -b; \
	else \
		echo "[skip] $(CLIENT_DIR)/node_modules absent — lancez 'make install'"; \
	fi

test-admin: ## Typecheck admin (pas de suite de tests — tsc --noEmit)
	@if [ -d $(ADMIN_DIR)/node_modules ]; then \
		cd $(ADMIN_DIR) && npx tsc --noEmit; \
	else \
		echo "[skip] $(ADMIN_DIR)/node_modules absent — lancez 'make install'"; \
	fi

# ── Nettoyage ────────────────────────────────────────────────

clean: ## Supprime les logs et artefacts de build
	rm -rf $(RUN_DIR) static
	cd $(CLIENT_DIR) && rm -rf dist
	cd $(ADMIN_DIR) && rm -rf .next
