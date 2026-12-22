#!/usr/bin/env bash
# Déploie la stack Docker Compose sur le VPS.
#
# Lancé par la GitHub Action (.github/workflows/deploy.yml) ou à la main : bash deploy.sh
# Fonctionne quel que soit le dossier courant : il travaille dans APP_DIR,
# par défaut le dossier qui contient ce script.
#
# Ce script ne fait jamais "docker compose down" : les volumes (base PostgreSQL)
# sont conservés, et les autres containers du serveur ne sont pas touchés.
#
# Le fichier .env n'est jamais dans Git : il doit déjà exister dans APP_DIR.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="${APP_DIR:-$SCRIPT_DIR}"
BRANCH="${BRANCH:-main}"
HEALTH_URL="${HEALTH_URL:-http://127.0.0.1:7700/categories}"
HEALTH_RETRIES="${HEALTH_RETRIES:-30}"

log() { printf '[deploy] %s\n' "$*"; }
die() { printf '[deploy] ERREUR : %s\n' "$*" >&2; exit 1; }

cd "$APP_DIR" || die "dossier $APP_DIR introuvable"
[ -d .git ] || die "$APP_DIR n'est pas un dépôt git"

if [ ! -f .env ]; then
  die "fichier .env absent dans $APP_DIR. Créez-le sur le serveur (il n'est jamais commité)."
fi

# Ne jamais écraser silencieusement du travail local (fichiers suivis modifiés).
if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  die "modifications locales non commitées dans $APP_DIR. Vérifiez avec 'git status' avant de relancer."
fi

# Lors d'une relance (voir plus bas), on garde le commit d'avant le pull d'origine.
before_commit="${DEPLOY_BEFORE_COMMIT:-$(git rev-parse HEAD)}"
before_script=$(git hash-object deploy.sh)

log "Mise à jour du code depuis origin/$BRANCH"
git fetch --prune origin "$BRANCH"
git checkout -q "$BRANCH"
# --ff-only : échoue si la branche locale a des commits qui ne sont pas sur origin.
git pull --ff-only -q origin "$BRANCH" \
  || die "impossible d'avancer sur origin/$BRANCH (historique divergent). Corrigez à la main."

# Si deploy.sh lui-même a changé pendant le pull, bash lit encore l'ancien fichier
# en cours d'exécution : on relance la nouvelle version une seule fois.
if [ "$(git hash-object deploy.sh)" != "$before_script" ] && [ -z "${DEPLOY_REEXEC:-}" ]; then
  log "deploy.sh a changé : relance avec la nouvelle version"
  export DEPLOY_REEXEC=1
  export DEPLOY_BEFORE_COMMIT="$before_commit"
  exec bash "$APP_DIR/deploy.sh"
fi

changed_files=$(git diff --name-only "$before_commit" HEAD)

log "Build et démarrage des containers de la stack"
docker compose up -d --build

# nginx monte default.conf comme fichier en volume : après un pull, le container
# garde l'ancienne version. On le recrée uniquement si le fichier a changé.
if printf '%s\n' "$changed_files" | grep -qx 'default.conf'; then
  log "default.conf modifié : recréation du container nginx"
  docker compose up -d --force-recreate nginx
fi

log "Vérification de santé sur $HEALTH_URL"
for i in $(seq 1 "$HEALTH_RETRIES"); do
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$HEALTH_URL" || true)
  if [ "$code" = "200" ]; then
    log "OK (tentative $i)"
    break
  fi
  if [ "$i" -eq "$HEALTH_RETRIES" ]; then
    log "Échec : $HEALTH_URL répond '$code' après $HEALTH_RETRIES tentatives"
    docker compose ps
    docker compose logs --tail=50 api nginx
    exit 1
  fi
  sleep 2
done

log "Nettoyage des images orphelines (volumes conservés)"
docker image prune -f >/dev/null

log "Déploiement terminé : commit $(git rev-parse --short HEAD)"
