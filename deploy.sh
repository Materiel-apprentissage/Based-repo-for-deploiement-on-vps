#!/usr/bin/env bash
set -euo pipefail

main() {
  cd "$(dirname "$0")"

  if [ ! -f .env ]; then
    echo "Erreur : fichier .env introuvable dans $(pwd)" >&2
    exit 1
  fi

  if ! git diff --quiet HEAD; then
    echo "Erreur : modifications locales non commitées, déploiement annulé" >&2
    git status --short
    exit 1
  fi

  old_commit=$(git rev-parse HEAD)
  git pull --ff-only origin main

  docker compose build
  docker compose up -d --remove-orphans

  if ! git diff --quiet "$old_commit" HEAD -- default.conf; then
    docker compose restart nginx
  fi

  for i in {1..10}; do
    if curl -fsS http://127.0.0.1:7700/categories > /dev/null; then
      echo "Déploiement OK ($(git rev-parse --short HEAD))"
      docker image prune -f
      exit 0
    fi
    sleep 3
  done

  echo "Erreur : l'application ne répond pas après le déploiement" >&2
  docker compose ps
  docker compose logs --tail 50 api
  exit 1
}

main "$@"
