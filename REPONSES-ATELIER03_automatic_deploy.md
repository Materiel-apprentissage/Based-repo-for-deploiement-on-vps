# 03_automatic_deploy.md : Partie 2 : CI/CD avec un script bash et une GitHub Action
https://gist.github.com/jujuck/9e612102e4a1e32e4a96e6288d5b38b6

Réponses aux questions de compréhension (atelier, sections 5.1 à 5.4).

## Que se passe-t-il si deploy.sh est lui-même modifié par le git pull qu'il exécute ?

Bash lit le script au fur et à mesure qu'il l'exécute. Si le fichier est remplacé pendant le pull, la suite de l'exécution peut porter sur un fichier qui ne correspond plus à ce que bash avait lu : comportement imprévisible. Le script compare donc son propre hash avant et après le pull. S'il a changé, il se relance une fois avec la nouvelle version (`exec bash "$APP_DIR/deploy.sh"`), avec la variable `DEPLOY_REEXEC` pour éviter une boucle infinie.

## Que se passe-t-il pour tes données si tu fais un `docker compose down -v` à chaque déploiement ?

L'option `-v` supprime les volumes nommés, donc le volume `pgdata` qui contient la base PostgreSQL. Chaque déploiement effacerait toutes les données. Le script de déploiement n'utilise jamais `down -v` : il fait `docker compose up -d --build`, qui conserve les volumes. Le `down -v` du workflow ne concerne que le runner de test de la CI, qui part de zéro à chaque exécution.

## À quoi sert `chmod +x ./deploy.sh` ?

Sous Linux, un fichier a des droits d'exécution (le bit `x`) séparés des droits de lecture et d'écriture. Sans ce bit, `./deploy.sh` échoue avec « Permission denied ». `chmod +x` ajoute ce bit. Ce n'est pas nécessaire si l'on lance `bash deploy.sh`, car c'est alors bash qui exécute le fichier. Git conserve le bit d'exécution dans le dépôt : si le fichier est déjà exécutable dans Git, le `git pull` suffit.

## Pourquoi épingler l'action à une version figée (`appleboy/ssh-action@v1.2.0`) et pas `@master` ?

`@master` désigne la dernière version de la branche principale de l'action. Elle peut changer à tout moment, y compris de façon incompatible ou malveillante. Or cette action reçoit la clé SSH qui donne accès au VPS. Une version figée garantit que le code exécuté est celui que tu as relu, et que le comportement ne change pas sans que tu le décides.

## Pourquoi une clé SSH dédiée, unique au déploiement ?

Pour limiter les risques. Si la clé fuit (logs, secrets mal protégés), elle ne donne accès qu'au déploiement, et tu peux la révoquer en retirant sa ligne de `~/.ssh/authorized_keys` sur le VPS, sans toucher à tes autres accès. Une clé personnelle, réutilisée partout, donnerait accès à tout le compte.

## Pourquoi `SSH_KNOWN_HOSTS` ? Que se passerait-il sans ?

Sans connaissance de la clé de l'hôte, la première connexion accepte n'importe quelle machine répondant à l'adresse. Un attaquant qui intercepte la connexion (attaque « man in the middle ») pourrait recevoir la clé SSH et le script de déploiement. Le fichier `known_hosts` fige l'empreinte attendue du serveur : la connexion est refusée si elle ne correspond pas.

## Pourquoi `concurrency` dans le workflow ?

Le groupe `deploy-vps` ne laisse qu'un seul run à la fois. Avec `cancel-in-progress: false`, un second push attend la fin du déploiement en cours au lieu de l'interrompre. Sans cela, deux `docker compose up --build` pourraient tourner en même temps sur le VPS et laisser la stack dans un état incohérent.

## Pourquoi l'ancienne version continue-t-elle de répondre après une erreur dans le Dockerfile ?

Le `docker compose up -d --build` construit d'abord les images. Si la construction échoue, Compose s'arrête avant de recréer les containers : les containers existants continuent de tourner avec l'ancienne image. Le script s'arrête en erreur, le job devient rouge, et l'application reste disponible.

Limite à connaître : si l'image se construit mais que l'application plante au démarrage, Compose remplace l'ancien container par le nouveau. La vérification de santé échoue alors, le job est rouge, mais l'ancienne version n'est plus en service. Dans ce cas, il faut corriger le code et redéployer, ou relancer le déploiement d'un commit précédent.
