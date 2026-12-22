# Runbook : déploiement

Ce runbook décrit comment l'application est déployée sur le VPS, comment vérifier un déploiement, et comment revenir en arrière. Il suppose que le VPS est configuré (voir `runbook-config-vps.md`).

## Vue d'ensemble

```text
push sur main
   │
   ├─ job « test » (GitHub Actions)
   │     lance la stack sur le runner, puis la collection Bruno (bruno/)
   │     │ échec → arrêt : rien n'est déployé
   │     ▼
   └─ job « deploy »
         connexion SSH au VPS, puis : bash deploy.sh (dans APP_DIR)
```

Le workflow `pentest.yml` tourne aussi sur chaque pull request. Il ne déploie rien.

## Déployer (cas normal)

1. Merger la modification dans `main` (par pull request).
2. Suivre l'onglet **Actions** du dépôt : le workflow `CI et déploiement` doit passer au vert.
3. Vérifier la mise en ligne (voir « Vérifier un déploiement » ci-dessous).

Pour relancer sans nouveau commit : onglet **Actions → CI et déploiement → Run workflow** (`workflow_dispatch`).

## Déployer à la main (secours)

Si GitHub Actions est indisponible, sur le VPS :

```bash
cd ~/apps/based-repo-for-deploiement-on-vps
bash deploy.sh
```

`deploy.sh` fait, dans l'ordre :

1. vérifie que `.env` existe ;
2. refuse de continuer s'il y a des modifications locales suivies (`git status`) ;
3. passe sur `main` et fait `git pull --ff-only` ;
4. si `deploy.sh` a changé pendant le pull, se relance une fois avec la nouvelle version ;
5. lance `docker compose up -d --build` ;
6. si `default.conf` a changé, recrée le container `nginx` ;
7. attend une réponse `200` sur `http://127.0.0.1:7700/categories` (30 tentatives, 2 secondes d'intervalle) ;
8. en cas d'échec, affiche `docker compose ps` et les logs de `api` et `nginx`, puis sort avec le code `1` ;
9. supprime les images orphelines (`docker image prune -f`). Les volumes ne sont jamais supprimés.

## Vérifier un déploiement

```bash
cd ~/apps/based-repo-for-deploiement-on-vps
git log -1 --oneline                             # commit déployé
docker compose ps                                # tous les services « Up », db « healthy »
docker compose logs --tail=50 api                # « API démarrée » présent
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:7700/categories
```

Depuis l'extérieur : `https://<domaine>/categories` doit renvoyer `200`.

## Revenir en arrière

Le déploiement suit toujours la branche `main`. Le retour arrière se fait donc dans Git, pas en changeant `deploy.sh`.

**Cas normal : annuler une modification**

1. Créer une branche et annuler le commit fautif : `git revert <sha>`.
2. Ouvrir une pull request, la merger.
3. Le workflow redéploie automatiquement le code annulé.

**Cas d'urgence : la production est cassée et il faut revenir tout de suite**

Sur le VPS, revenir sur un commit précédent et reconstruire sans passer par `deploy.sh` :

```bash
cd ~/apps/based-repo-for-deploiement-on-vps
git fetch origin
git checkout <sha-connu-bon>
docker compose up -d --build
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:7700/categories
```

> Le prochain déploiement automatique remettra `main` en place. Corriger `main` (revert) avant de relancer un déploiement, sinon la version cassée revient.

**Ne jamais** lancer `docker compose down -v` pour « repartir de zéro » en production : cela supprime le volume `pgdata` et toutes les données de la base.

## Problèmes courants

| Symptôme | Cause probable | Action |
|---|---|---|
| Job `test` rouge | Un test Bruno échoue, ou la stack ne démarre pas | Ouvrir le job, lire la sortie du step « Tests de pénétration (Bruno) ». Un 429 signale une limite de débit à contourner dans les tests, pas une faille. |
| Job `deploy` : `Secret ... manquant` | Un secret GitHub n'est pas défini | Ajouter le secret dans Settings → Secrets and variables → Actions |
| `Permission denied (publickey)` | Clé publique absente de `authorized_keys`, ou mauvais `SSH_USER` | Vérifier la clé du VPS et le secret `SSH_PRIVATE_KEY` |
| `Host key verification failed` | `SSH_KNOWN_HOSTS` ne correspond pas au VPS (réinstallation, changement d'IP) | Revérifier l'empreinte, puis mettre à jour le secret |
| `ERREUR : fichier .env absent` | Le `.env` n'a pas été créé dans `APP_DIR` | Le créer sur le VPS (voir runbook de configuration, section 6) |
| `ERREUR : modifications locales non commitées` | Quelqu'un a modifié un fichier suivi directement sur le VPS | `git status` puis `git stash` ou `git checkout -- <fichier>` après vérification |
| `ERREUR : impossible d'avancer ... (historique divergent)` | Des commits locaux sur le VPS ne sont pas dans `origin/main` | Ne pas forcer. Comprendre les commits locaux, puis les supprimer ou les pousser |
| Health check en échec | L'API ne démarre pas (souvent : `.env` incomplet, base non prête) | Lire les logs affichés par le script : `docker compose logs --tail=100 api` |
| Le code change mais pas le comportement de nginx | `default.conf` modifié sans recréation du container | Relancer `docker compose up -d --force-recreate nginx` |

## Données et secrets

- La base PostgreSQL vit dans le volume `pgdata`. Les déploiements ne le touchent pas.
- Le fichier `.env` n'est jamais commité. Ses valeurs sont sur le VPS et dans les secrets GitHub (pour les tests CI, avec des mots de passe dédiés aux tests).
- Faire une sauvegarde de la base avant une migration importante :

```bash
docker compose exec -T db pg_dump -U postgres app > ~/backup-$(date +%F).sql
```
