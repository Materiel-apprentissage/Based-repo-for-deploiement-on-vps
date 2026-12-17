# RunBook — Phase 2 : déploiement manuel de l'API

> Objectif : déployer l'API REST (Docker Compose) sur le VPS sécurisé en phase 1 et la rendre accessible en ligne.
> Aucun secret (mots de passe, JWT) ne figure dans ce document.

## 1. Architecture

```
Client → <IP_DU_VPS>:<PORT_HTTP> → VM:80 (Nginx hôte) → 127.0.0.1:7700 (Nginx conteneur) → api:3000 → db:5432
```

| Service | Rôle | Exposition |
|---|---|---|
| Nginx hôte | Point d'entrée public, reverse proxy | Port 80 de la VM (routé depuis `:<PORT_HTTP>`) |
| `nginx` (conteneur) | Proxy vers l'API | `127.0.0.1:7700` (local uniquement) |
| `api` | API REST Node / TypeScript | Réseau Docker interne (`3000`) |
| `db` | PostgreSQL 16 | Réseau Docker interne (`5432`) |
| `adminer` | Interface d'administration de la base | `127.0.0.1:8080` (tunnel SSH) |

URL publique : `http://<IP_DU_VPS>:<PORT_HTTP>`

## 2. Prérequis

- Accès SSH au VPS par clé (voir RunBook phase 1) : `ssh wns-server`
- Fork du dépôt : `https://github.com/Victoria-31/Based-repo-for-deploiement-on-vps`

## 3. Préparer le serveur

### 3.1 Docker (dépôt officiel)

Le paquet officiel fournit le plugin `docker compose`.

```bash
sudo apt install -y ca-certificates curl
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
```

```bash
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo $VERSION_CODENAME) stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
```

```bash
sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo usermod -aG docker ubuntu
```

Se déconnecter puis se reconnecter (les groupes sont chargés à la connexion), puis :

```bash
docker --version
docker compose version
docker run hello-world
```

### 3.2 Swap (2 Go)

La VM a 1,9 Go de RAM : sans swap, le build Docker peut être tué par manque de mémoire.

```bash
sudo fallocate -l 2G /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
free -h
```

### 3.3 Git

Déjà présent sur Ubuntu 24.04 : `git --version`.

## 4. Récupérer le code

Cloner en HTTPS (la VM n'a pas de clé SSH GitHub ; le fork est public) :

```bash
mkdir -p ~/apps && cd ~/apps
git clone https://github.com/Victoria-31/Based-repo-for-deploiement-on-vps.git
cd Based-repo-for-deploiement-on-vps
```

## 5. Configurer les secrets (`.env`)

`.env` est listé dans `.gitignore` : il n'est jamais commité.

```bash
cp .env.example .env
chmod 600 .env
sed -i "s|^DB_PASSWORD=.*|DB_PASSWORD=$(openssl rand -hex 24)|" .env
sed -i "s|^JWT_SECRET=.*|JWT_SECRET=$(openssl rand -hex 32)|" .env
sed -i "s|^SEED_ADMIN_PASSWORD=.*|SEED_ADMIN_PASSWORD=$(openssl rand -base64 18)|" .env
sed -i "s|^SEED_USER_PASSWORD=.*|SEED_USER_PASSWORD=$(openssl rand -base64 18)|" .env
grep -c change-me .env
```

Attendu : `0`. Conserver les mots de passe `SEED_*` dans un gestionnaire de mots de passe.

## 6. Démarrer l'application

```bash
docker compose up -d --build
docker compose ps
docker compose logs api
```

Attendu :
- 4 services `Up`, `db` en `healthy`
- Logs : seed terminé, connexion PostgreSQL, `API démarrée`

## 7. Tests locaux (sur la VM)

```bash
curl -i http://127.0.0.1:7700/categories
```

```bash
PASS=$(grep ^SEED_USER_PASSWORD= .env | cut -d= -f2-)
curl -i -X POST http://127.0.0.1:7700/auth/login \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"user@example.com\",\"password\":\"$PASS\"}"
```

Attendu : `200` et liste des catégories, puis `200` avec un `token`. Un mauvais mot de passe renvoie `401 Identifiants invalides`.

## 8. Exposer l'API (Nginx hôte)

```bash
sudo apt install -y nginx
```

```bash
sudo tee /etc/nginx/sites-available/api > /dev/null <<'CONF'
server {
    listen 80 default_server;
    server_name _;

    location / {
        proxy_pass http://127.0.0.1:7700;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
CONF
```

```bash
sudo ln -s /etc/nginx/sites-available/api /etc/nginx/sites-enabled/api
sudo rm /etc/nginx/sites-enabled/default
sudo sed -i 's/# server_tokens off;/server_tokens off;/' /etc/nginx/nginx.conf
sudo nginx -t && sudo systemctl reload nginx
```

`server_tokens off` masque la version de Nginx dans les réponses.

Test depuis le poste local :

```bash
curl -i http://<IP_DU_VPS>:<PORT_HTTP>/categories
```

## 9. Vérifications fonctionnelles

### 9.1 Postman

| Requête | Token | Attendu |
|---|---|---|
| `GET /categories` | non | `200` |
| `POST /auth/login` | non | `200` + `token` |
| `GET /books` | Bearer (user) | `200` |
| `GET /books` | aucun | `401` |

Règles d'accès : catégories publiques, livres en lecture pour les utilisateurs connectés, écriture des livres réservée aux admins. Le JWT expire après 1 h.

### 9.2 Adminer (tunnel SSH)

Depuis le poste local, laisser le terminal ouvert :

```bash
ssh -L 8080:127.0.0.1:8080 wns-server
```

Ouvrir `http://localhost:8080` :

| Champ | Valeur |
|---|---|
| Système | PostgreSQL |
| Serveur | `db` |
| Utilisateur | `postgres` |
| Mot de passe | `DB_PASSWORD` du `.env` |
| Base | `app` |

Contrôles : tables `users`, `books`, `categories` présentes ; mots de passe hachés dans `users`.

## 10. Mettre à jour l'application (manuel)

```bash
cd ~/apps/Based-repo-for-deploiement-on-vps
git pull
docker compose up -d --build
```

Sera automatisé en phase 3.

## 11. Questions de compréhension

**Pourquoi `127.0.0.1:7700:80` et pas `7700:80` ?**
`127.0.0.1` = accessible seulement depuis la machine. Sans IP, le port est ouvert sur Internet et contourne le Nginx de l'hôte. Docker écrit ses propres règles iptables : `ufw` ne bloque pas un port publié sur `0.0.0.0`.

**Les données survivent-elles à `docker compose down` ?**
Oui, grâce au volume `pgdata`. Conteneur = jetable, volume = permanent. Attention : `docker compose down -v` supprime les volumes.

**Le seed crée-t-il des doublons à chaque démarrage ?**
Non, il est idempotent : il vérifie si l'utilisateur existe avant de le créer. Relancer ne change rien.

**Pourquoi des migrations plutôt que `synchronize` ?**
`synchronize` modifie la base automatiquement pour suivre le code et peut supprimer des données. Les migrations sont des fichiers versionnés, relus et appliqués une seule fois. `synchronize` en dev, migrations en prod.

**Comment le `.env` arrive-t-il jusqu'à l'API ?**
`.env` → Compose remplace les `${...}` → variables d'environnement du conteneur → `process.env` dans le code. Le fichier n'entre jamais dans l'image. `${VAR:?message}` bloque le démarrage si une variable manque.

## 12. Limites connues

- Pas de HTTPS : aucun nom de domaine, donc pas de certificat Let's Encrypt.
- Adminer tourne en permanence : en production, le démarrer uniquement au besoin (`docker compose up -d adminer` / `docker compose stop adminer`).

## 13. Dépannage

| Symptôme | Cause probable | Action |
|---|---|---|
| `permission denied ... docker.sock` | Groupe `docker` non chargé | Se déconnecter / reconnecter |
| `git clone` : `Permission denied (publickey)` | URL SSH sans clé GitHub sur la VM | Cloner en HTTPS |
| Build interrompu sans message clair | Manque de mémoire | Vérifier le swap (`free -h`) |
| Compose refuse de démarrer : `Copie .env.example vers .env` | `.env` absent ou incomplet | Créer / compléter `.env` |
| `502 Bad Gateway` | Conteneurs arrêtés | `docker compose ps`, `docker compose logs api` |
