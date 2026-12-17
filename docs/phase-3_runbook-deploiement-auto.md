# RunBook — Phase 3 : déploiement automatique (CD)

> Objectif : chaque merge sur `main` déploie automatiquement l'API sur le VPS, et un échec ne casse jamais la version en ligne.
> Aucun secret ne figure dans ce document.

## 1. Vue d'ensemble

```
push / merge sur main
  → GitHub Actions (.github/workflows/deploy.yml)
  → job pentest (voir phase 4) : s'il échoue, rien n'est déployé
  → job deploy : SSH vers le VPS (clé dédiée + empreinte vérifiée)
  → ./deploy.sh sur le VPS
  → build, relance, vérification que l'API répond
```

| Fichier | Où il tourne | Rôle |
|---|---|---|
| `.github/workflows/deploy.yml` | GitHub Actions | Déclencheur : se connecte au VPS et lance le script |
| `deploy.sh` | VPS | Fait le déploiement et ses contrôles de sécurité |

Workflow Git : on travaille sur `dev`, on fusionne dans `main` par Pull Request sur le fork (`Victoria-31/...`). Le VPS ne suit que `main`.

## 2. Le script `deploy.sh`

Emplacement : racine du repo. Lancement manuel sur le VPS : `bash deploy.sh` (ou `./deploy.sh`).

| Exigence | Mise en œuvre |
|---|---|
| S'arrêter à la première erreur | `set -euo pipefail` |
| Fonctionner depuis n'importe quel dossier | `cd "$(dirname "$0")"` |
| Échouer clairement sans `.env` | Test `[ ! -f .env ]` + message + `exit 1` |
| Ne pas écraser le travail local | Refus si `git diff --quiet HEAD` détecte des modifications ; `git pull --ff-only` refuse si l'historique a divergé |
| Ne pas arrêter les autres conteneurs du serveur | `docker compose` n'agit que sur les conteneurs du projet |
| Prendre en compte `default.conf` (monté en volume) | Comparaison avec le commit précédent ; si modifié, `docker compose restart nginx` |
| Garder l'ancienne version si le build échoue | `docker compose build` avant `docker compose up -d` |
| Vérifier que l'API répond | 10 essais de `curl` sur `/categories` (toutes les 3 s), sinon `docker compose ps` + logs de l'API + `exit 1` |
| Nettoyer sans toucher aux données | `docker image prune -f` (images orphelines uniquement, jamais les volumes) |

Pièges anticipés :
- **`git pull` modifie `deploy.sh` pendant son exécution** : Bash lit un script au fur et à mesure. Tout le code est dans une fonction `main` appelée en dernière ligne : Bash lit la fonction entière avant de l'exécuter.
- **`docker compose down -v`** supprime le volume `pgdata`, donc la base. Le script ne l'utilise jamais.

Droit d'exécution : enregistré dans Git (`git update-index --chmod=+x deploy.sh`) plutôt qu'avec un `chmod` sur le VPS. Un `chmod` local serait vu comme une modification et bloquerait le déploiement.

Idempotence : `bash deploy.sh` lancé deux fois de suite donne le même résultat (`Déploiement OK` et même commit).

## 3. Accès SSH de GitHub au VPS

Le guide prévoyait un mot de passe, mais l'authentification par mot de passe est désactivée depuis la phase 1. On utilise une clé dédiée.

### 3.1 Clé dédiée (poste local)

```bash
ssh-keygen -t ed25519 -C "github-actions-deploy" -f ~/.ssh/id_ed25519_github_deploy -N ""
cat ~/.ssh/id_ed25519_github_deploy.pub | ssh wns-server 'cat >> ~/.ssh/authorized_keys'
ssh -i ~/.ssh/id_ed25519_github_deploy -p <PORT_SSH> ubuntu@<IP_DU_VPS> 'echo ok'
```

- Sans passphrase : GitHub Actions ne peut pas en saisir une.
- Une clé par usage : la clé personnelle (poste → GitHub) n'est jamais réutilisée. Révoquer la clé de déploiement = retirer sa ligne de `~/.ssh/authorized_keys` sur le VPS.

### 3.2 Empreinte du serveur

Le serveur possède plusieurs clés d'hôte (ed25519, ECDSA, RSA). Le client SSH de l'action choisit **ECDSA** : c'est donc cette ligne qu'il faut fournir.

```bash
ssh-keyscan -p <PORT_SSH> <IP_DU_VPS> 2>/dev/null | grep ecdsa
```

Résultat attendu : `[<IP_DU_VPS>]:<PORT_SSH> ecdsa-sha2-nistp256 AAAA...`

## 4. Secrets GitHub

Repo → **Settings** → **Secrets and variables** → **Actions** :

| Secret | Valeur |
|---|---|
| `SSH_HOST` | `<IP_DU_VPS>` |
| `SSH_PORT` | `<PORT_SSH>` |
| `SSH_USER` | `ubuntu` |
| `SSH_PRIVATE_KEY` | Contenu de `~/.ssh/id_ed25519_github_deploy` (lignes `BEGIN` / `END` incluses) |
| `SSH_KNOWN_HOSTS` | Ligne ECDSA obtenue au 3.2 |
| `APP_DIR` | `/home/ubuntu/apps/Based-repo-for-deploiement-on-vps` |

## 5. Le workflow `deploy.yml`

| Exigence | Mise en œuvre |
|---|---|
| Push sur `main` et lancement manuel | `on: push: branches: [main]` + `workflow_dispatch` |
| Action SSH à version figée | `appleboy/ssh-action@v1.2.5` (`@master` peut changer à tout moment, y compris avec du code malveillant) |
| Clé SSH et hôtes connus | Étape 1 : écrit `known_hosts` depuis `SSH_KNOWN_HOSTS` et en calcule l'empreinte. Étape 2 : l'action reçoit la clé (`key`) et l'empreinte (`fingerprint`) |
| Connexion IP, user, clé, port | Secrets `SSH_HOST`, `SSH_USER`, `SSH_PRIVATE_KEY`, `SSH_PORT` |
| Lancer `deploy.sh` au bon endroit | `cd "$APP_DIR"` puis `./deploy.sh` |
| Job rouge si le script échoue | Le code de sortie du script remonte jusqu'au job |
| Pas de déploiements en parallèle | `concurrency` (`cancel-in-progress: false` : un déploiement en cours n'est jamais interrompu) |
| Déployer seulement si le pentest passe | Job `pentest` (`uses: ./.github/workflows/pentest.yml`) puis job `deploy` avec `needs: pentest` |

Pourquoi convertir `known_hosts` en empreinte : `appleboy/ssh-action` ne lit pas de fichier `known_hosts`, seulement une empreinte. Sans elle, l'action ne vérifie pas l'identité du serveur (risque d'attaque *man-in-the-middle*).

Pourquoi `env:` pour le secret dans l'étape `run` : la valeur passe par une variable d'environnement au lieu d'être insérée dans le code Bash.

## 6. Validations réalisées

| Test | Résultat attendu | Résultat obtenu |
|---|---|---|
| `bash deploy.sh` deux fois sur le VPS | Même sortie, `Déploiement OK` | OK |
| Merge sur `main` | Job vert | OK |
| Ajout d'un livre dans le seed, merge | Livre visible via `GET /books` | OK (« The Pragmatic Programmer ») |
| Dockerfile cassé (`RUN npm cii`) | Job rouge, ancienne version en ligne | Job rouge (`Unknown command: "cii"`), `GET /categories` → `200` |
| `git revert` du commit cassé | Job vert | OK |

## 7. Dépannage

| Symptôme | Cause | Action |
|---|---|---|
| `ssh: host key fingerprint mismatch` | `SSH_KNOWN_HOSTS` contient la clé ed25519 au lieu de l'ECDSA | Remplacer par la ligne ECDSA (3.2) |
| `unable to authenticate` | Clé privée mal copiée ou clé publique absente du VPS | Recopier `SSH_PRIVATE_KEY` ; vérifier `~/.ssh/authorized_keys` |
| `modifications locales non commitées` | Fichier modifié directement sur le VPS | `git status` sur le VPS, annuler ou commiter la modification |
| `git pull --ff-only` échoue | Historique du VPS divergent de `main` | Inspecter avec `git log`, ne jamais forcer sans comprendre |
| `l'application ne répond pas` | API plantée au démarrage | Lire les logs affichés dans le job (`docker compose logs api`) |
| PR ouverte vers le repo du formateur | GitHub propose le repo d'origine comme base | Fermer la PR ; choisir `Victoria-31/...` comme base repository |
| Rien ne se déploie après un push | Push sur `dev`, pas sur `main` | Fusionner `dev` dans `main` |
