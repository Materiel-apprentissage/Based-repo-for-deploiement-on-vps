# 02_manual_deploy.md : Atelier : déployer, automatiser et attaquer une API :
https://gist.github.com/jujuck/49248cd7879dde43bfe1718c8de54fe2#file-02_manual_deploy-md

Réponses aux questions de compréhension (atelier, section 4.8)

## Pourquoi le port 7700 est-il publié sur 127.0.0.1 et pas sur 0.0.0.0 ?

Sur 127.0.0.1, seul l'hôte peut atteindre le port : c'est donc le Nginx de l'hôte, qui gère le SSL, qui expose l'application. Avec 0.0.0.0, l'API serait joignable directement depuis Internet, sans SSL ni le filtrage du Nginx de l'hôte.

## Où sont stockées les données de PostgreSQL ? Que se passe-t-il si tu lances `docker compose down -v` ?

Les données sont dans un volume Docker nommé (`pgdata`). `docker compose down -v` supprime ce volume, donc toutes les données de la base.

## Que se passe-t-il si tu redémarres `api` : le seed recrée-t-il les utilisateurs ? Pourquoi ?

Non. Le seed est idempotent : un redémarrage ne recrée pas les utilisateurs existants et ne crée pas de doublons.

## Pourquoi les migrations sont-elles préférées à `synchronize: true` en production ?

`synchronize: true` modifie automatiquement la base pour la faire correspondre aux entités, ce qui peut supprimer des colonnes sans prévenir. Les migrations sont versionnées dans le code et relues avant d'être appliquées, ce qui rend chaque changement de schéma explicite et traçable.

## Pourquoi `.env` n'est-il pas dans Git ? Comment l'application le reçoit-elle ?

Le fichier `.env` contient les secrets (mots de passe, clé JWT) : il est listé dans `.gitignore` et n'est jamais commité. Docker Compose lit `.env` pour substituer les variables du fichier `docker-compose.yml` (`${JWT_SECRET}`, etc.), puis transmet ces valeurs aux containers par le bloc `environment:`. Sur le VPS, le fichier `.env` doit être créé à la main dans le dossier de l'application.
