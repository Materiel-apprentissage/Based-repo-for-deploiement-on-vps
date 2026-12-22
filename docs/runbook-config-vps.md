# Runbook : configuration du VPS

Objectif : préparer un VPS Linux pour héberger la stack Docker de l'API (`api`, `db`, `nginx`, `adminer`) et accepter les déploiements lancés par GitHub Actions.

Les valeurs entre `< >` sont à remplacer. Les commandes supposent Debian ou Ubuntu.

## 1. Accès et utilisateur de déploiement

Se connecter en root (ou avec un utilisateur sudo) la première fois.

```bash
adduser deploy                     # utilisateur dédié aux déploiements
usermod -aG sudo deploy            # uniquement si les déploiements doivent passer par sudo
```

Sur le poste d'administration, créer une clé dédiée au déploiement (ne pas réutiliser une clé personnelle) :

```bash
ssh-keygen -t ed25519 -C "github-deploy" -f ~/.ssh/id_deploy_vps -N ""
```

Copier la clé publique sur le VPS, dans `/home/deploy/.ssh/authorized_keys` (droits `700` sur `.ssh`, `600` sur le fichier).

Désactiver la connexion par mot de passe dans `/etc/ssh/sshd_config` :

```text
PasswordAuthentication no
PermitRootLogin no
```

Puis `sudo systemctl reload ssh`. Garder une session ouverte pendant le test, pour ne pas se couper de la machine.

## 2. Pare-feu

Autoriser SSH, HTTP et HTTPS, rien d'autre :

```bash
sudo ufw allow OpenSSH        # ou le port SSH si modifié : sudo ufw allow <port>/tcp
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw enable
sudo ufw status verbose
```

Le port `7700` (API) et le port `8080` (Adminer) ne doivent pas être ouverts : ils sont liés à `127.0.0.1` dans `docker-compose.yml`.

## 3. Docker, Compose et Git

Installer Docker Engine et le plugin Compose en suivant la documentation officielle de Docker pour la distribution du VPS. Puis :

```bash
sudo apt-get install -y git
docker --version
docker compose version
git --version
```

Ajouter l'utilisateur de déploiement au groupe `docker` :

```bash
sudo usermod -aG docker deploy
```

> Attention : le groupe `docker` donne des droits équivalents à root sur la machine. N'ajouter que l'utilisateur de déploiement, jamais un compte utilisé pour autre chose.

Se reconnecter pour que le groupe soit pris en compte, puis vérifier avec `docker ps`.

## 4. Mémoire et swap

```bash
free -h
```

Si la RAM est faible (moins de 2 Go), créer un swap de 2 Go :

```bash
sudo fallocate -l 2G /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
swapon --show
```

## 5. Dépôt de l'application

```bash
mkdir -p ~/apps
cd ~/apps
git clone <URL-du-depot> based-repo-for-deploiement-on-vps
cd based-repo-for-deploiement-on-vps
git checkout main
```

La valeur de `APP_DIR` dans les secrets GitHub doit être ce chemin absolu, par exemple `/home/deploy/apps/based-repo-for-deploiement-on-vps`. Vérifier avec `pwd`.

## 6. Fichier `.env`

Le fichier `.env` n'est jamais dans Git. Il doit exister dans `APP_DIR` avant le premier déploiement. `deploy.sh` s'arrête avec une erreur claire s'il est absent.

```bash
cd ~/apps/based-repo-for-deploiement-on-vps
cp .env.example .env
nano .env
```

Renseigner :

| Variable | Valeur |
|---|---|
| `DB_PASSWORD` | Mot de passe PostgreSQL long (`openssl rand -hex 16`) |
| `JWT_SECRET` | Au moins 32 caractères (`openssl rand -hex 32`) |
| `SEED_ADMIN_PASSWORD` | Mot de passe du compte `admin@example.com` |
| `SEED_USER_PASSWORD` | Mot de passe du compte `user@example.com` |

Restreindre les droits du fichier : `chmod 600 .env`.

## 7. Nginx de l'hôte et HTTPS

La stack expose l'API sur `127.0.0.1:7700`. C'est le Nginx installé sur le VPS (et non le container `nginx`) qui reçoit le trafic public et gère le SSL.

```bash
sudo apt-get install -y nginx certbot python3-certbot-nginx
```

Créer un bloc de site pour le domaine `<domaine>` :

```nginx
server {
    listen 80;
    server_name <domaine>;

    location / {
        proxy_pass http://127.0.0.1:7700;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    }
}
```

Activer le site, tester et recharger :

```bash
sudo ln -s /etc/nginx/sites-available/<domaine> /etc/nginx/sites-enabled/
sudo nginx -t && sudo systemctl reload nginx
sudo certbot --nginx -d <domaine>
```

> Ce bloc est un modèle, à adapter à ta configuration réelle. Le fichier `default.conf` du dépôt est celui du container `nginx`, il n'est pas utilisé par le Nginx de l'hôte.

## 8. Accès à GitHub Actions

Dans le dépôt GitHub : **Settings → Secrets and variables → Actions → Repository secrets**.

| Secret | Contenu |
|---|---|
| `SSH_HOST` | Adresse IP ou nom DNS du VPS |
| `SSH_PORT` | Port SSH (22 par défaut) |
| `SSH_USER` | `deploy` |
| `SSH_PRIVATE_KEY` | Contenu intégral de `~/.ssh/id_deploy_vps` (clé privée) |
| `SSH_KNOWN_HOSTS` | Ligne de clé d'hôte du VPS (voir ci-dessous) |
| `APP_DIR` | Chemin absolu du dépôt sur le VPS |
| `SEED_ADMIN_PASSWORD` | Mot de passe admin des tests CI |
| `SEED_USER_PASSWORD` | Mot de passe user des tests CI |

Pour obtenir la ligne `SSH_KNOWN_HOSTS`, depuis le poste d'administration :

```bash
ssh-keyscan -p <port> <SSH_HOST>
```

Vérifier l'empreinte affichée par `ssh-keygen -lf` **avant** de la copier, en la comparant à celle que le fournisseur du VPS indique (ou à une connexion SSH faite à la main). Ne pas copier une empreinte sans l'avoir vérifiée.

## 9. Premier démarrage

Sur le VPS, en tant que `deploy` :

```bash
cd ~/apps/based-repo-for-deploiement-on-vps
bash deploy.sh
```

Attendu : le message `Seed ... créé` puis `API démarrée` dans `docker compose logs api`, et `OK` après la vérification de santé. Lancer une seconde fois : le résultat doit être identique.

## Contrôles finaux

```bash
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:7700/categories   # 200
curl -s -o /dev/null -w '%{http_code}\n' https://<domaine>/categories         # 200
curl -s -o /dev/null -w '%{http_code}\n' https://<domaine>/books             # 401 (jeton requis)
docker compose ps
```

Depuis le poste d'administration, Adminer doit être **inaccessible** directement et accessible uniquement par tunnel SSH :

```bash
ssh -L 8080:127.0.0.1:8080 -p <port> deploy@<SSH_HOST>
# puis ouvrir http://localhost:8080 sur le poste
```
