#!/usr/bin/env bash
# Déploie la stack Docker Compose sur le VPS.
# Lancé à distance par la GitHub Action (.github/workflows/deploy.yml),
# ou à la main sur le serveur : ./deploy.sh
#
# Le fichier .env n'est jamais dans Git : il doit déjà exister dans APP_DIR.
set -euo pipefail

APP_DIR="${APP_DIR:-$HOME/apps/based-repo-for-deploiement-on-vps}"
BRANCH="${BRANCH:-main}"
HEALTH_URL="${HEALTH_URL:-http://127.0.0.1:7700/categories}"
HEALTH_RETRIES="${HEALTH_RETRIES:-30}"

log() { printf '[deploy] %s\n' "$*"; }

cd "$APP_DIR"

if [ ! -f .env ]; then
  log "Fichier .env absent dans $APP_DIR. Créez-le sur le serveur (il n'est jamais commité)."
  exit 1
fi

log "Mise à jour du code : origin/$BRANCH"
git fetch --prune origin "$BRANCH"
# .env et les autres fichiers ignorés ne sont pas touchés par ce reset.
git reset --hard "origin/$BRANCH"

log "Build et démarrage des containers"
docker compose up -d --build --remove-orphans

log "Vérification de santé sur $HEALTH_URL"
for i in $(seq 1 "$HEALTH_RETRIES"); do
  code=$(curl -s -o /dev/null -w '%{http_code}' "$HEALTH_URL" || true)
  if [ "$code" = "200" ]; then
    log "OK (tentative $i)"
    break
  fi
  if [ "$i" -eq "$HEALTH_RETRIES" ]; then
    log "Échec : $HEALTH_URL répond $code après $HEALTH_RETRIES tentatives"
    docker compose ps
    docker compose logs --tail=50 api
    exit 1
  fi
  sleep 2
done

log "Nettoyage des images inutilisées"
docker image prune -f >/dev/null

log "Déploiement terminé : commit $(git rev-parse --short HEAD)"
