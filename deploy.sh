#!/usr/bin/env bash
# Déploiement de l'application sur le VPS.
# Usage : bash deploy.sh

# Arrête le script dès qu'une commande échoue
set -e

# Se placer dans le dossier du script
cd "$(dirname "$0")"

# 1. Vérifier que le fichier .env existe
if [ ! -f .env ]; then
  echo "ERREUR : fichier .env manquant."
  echo "Fais : cp .env.example .env, puis remplis-le."
  exit 1
fi

# 2. Récupérer le dernier code
echo "==> Mise à jour du code"
git pull origin main

# 3. Construire et démarrer les containers
echo "==> Démarrage des containers"
docker compose up -d --build

# 4. Recharger Nginx (sa config est un fichier monté : docker ne détecte pas ses changements)
echo "==> Rechargement de Nginx"
docker compose exec -T nginx nginx -s reload

# 5. Vérifier que l'application répond
echo "==> Vérification (attente de 10 secondes)"
sleep 10

if curl -fs http://127.0.0.1:7700/auth > /dev/null; then
  echo "OK : l'application répond !"
else
  echo "ERREUR : l'application ne répond pas."
  echo "Regarde les logs avec : docker compose logs api nginx"
  exit 1
fi