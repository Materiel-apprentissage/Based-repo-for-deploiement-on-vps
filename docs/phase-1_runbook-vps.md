# RunBook — Phase 1 : prise en main et sécurisation du VPS

> Objectif : accéder au VPS livré nu, passer à une authentification par clé SSH, interdire les mots de passe et protéger SSH contre le brute force.
> Les identifiants (mot de passe initial, passphrase) ne figurent jamais dans ce document.
> L'IP et les ports (`<IP_DU_VPS>`, `<PORT_SSH>`, `<PORT_HTTP>`) sont fournis avec la fiche de la VM ; l'IP et le port SSH sont aussi stockés dans les secrets GitHub.

## 1. Informations du serveur

| Élément | Valeur |
|---|---|
| OS | Ubuntu 24.04 LTS |
| IP publique | `<IP_DU_VPS>` |
| Port SSH | `<PORT_SSH>` (routage par port : plusieurs VM partagent la même IP) |
| Utilisateur | `ubuntu` (droits `sudo`) |
| Nom de la machine | `vm-17` |

## 2. Prérequis (poste local)

- Un client SSH (`ssh -V` pour vérifier, inclus sur macOS / Linux / Windows 10+)
- Le mot de passe initial de l'utilisateur `ubuntu`, transmis hors de ce document

## 3. Première connexion

Depuis le poste local :

```bash
ssh -p <PORT_SSH> ubuntu@<IP_DU_VPS>
```

- À la première connexion, SSH demande de valider l'empreinte du serveur : répondre `yes`. Elle est enregistrée dans `~/.ssh/known_hosts`.
- Le mot de passe ne s'affiche pas à la saisie.
- Si la connexion est coupée juste après la demande de mot de passe (`Connection closed`), le délai de saisie a été dépassé : relancer.

Mettre le système à jour (sur le VPS) :

```bash
sudo apt update && sudo apt upgrade -y
```

## 4. Authentification par clé SSH

### 4.1 Générer la paire de clés (poste local)

```bash
ssh-keygen -t ed25519 -C "email@exemple.com" -f ~/.ssh/id_ed25519_wns
```

- Toujours définir une passphrase.
- Un nom dédié (`id_ed25519_wns`) évite d'écraser une clé existante (GitHub, etc.).
- Résultat : `~/.ssh/id_ed25519_wns` (clé privée, ne quitte jamais le poste) et `~/.ssh/id_ed25519_wns.pub` (clé publique).

### 4.2 Déposer la clé publique sur le VPS (poste local)

```bash
ssh-copy-id -i ~/.ssh/id_ed25519_wns.pub -p <PORT_SSH> ubuntu@<IP_DU_VPS>
```

La clé est ajoutée dans `~/.ssh/authorized_keys` côté serveur. Dernière utilisation du mot de passe.

Sans `ssh-copy-id` (Windows) : copier le contenu du `.pub`, puis sur le VPS :

```bash
mkdir -p ~/.ssh && chmod 700 ~/.ssh
nano ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
```

### 4.3 Tester

```bash
ssh -i ~/.ssh/id_ed25519_wns -p <PORT_SSH> ubuntu@<IP_DU_VPS>
```

Succès : SSH demande la passphrase de la clé, plus le mot de passe du serveur.

### 4.4 Raccourci de connexion (poste local)

Ajouter dans `~/.ssh/config` :

```
Host wns-server
    HostName <IP_DU_VPS>
    User ubuntu
    Port <PORT_SSH>
    IdentityFile ~/.ssh/id_ed25519_wns
```

Connexion :

```bash
ssh wns-server
```

## 5. Désactiver l'authentification par mot de passe

> Garder une session SSH ouverte pendant toute cette étape : c'est l'accès de secours en cas d'erreur.
> Ne pas modifier le port SSH (le routage de l'hébergeur en dépend).

Sur le VPS, dans `/etc/ssh/sshd_config` :

```
PasswordAuthentication no
```

Vérifier qu'aucun fichier de `/etc/ssh/sshd_config.d/` ne réactive l'option :

```bash
sudo sshd -T | grep -i passwordauthentication
```

Attendu : `passwordauthentication no`.

Valider la syntaxe puis redémarrer (une commande à la fois) :

```bash
sudo sshd -t
sudo systemctl restart ssh
```

Test, depuis un nouveau terminal local :

```bash
ssh -o PubkeyAuthentication=no -p <PORT_SSH> ubuntu@<IP_DU_VPS>
```

Attendu : `Permission denied (publickey)`.

## 6. fail2ban

Bannit temporairement les IP qui accumulent les échecs de connexion SSH (anti brute force). Couche complémentaire : la protection principale reste l'authentification par clé.

### 6.1 Vérification préalable

```bash
sudo tail -n 20 /var/log/auth.log
```

Les IP des clients doivent être visibles (et non une IP unique de l'hôte). Sinon, fail2ban risque de bannir l'hôte et de bloquer tous les accès : ne pas l'activer.

### 6.2 Installation et configuration

```bash
sudo apt install fail2ban
```

Créer `/etc/fail2ban/jail.local` :

```
[sshd]
enabled = true
maxretry = 5
findtime = 10m
bantime = 1h
```

5 échecs en 10 minutes entraînent un bannissement d'une heure.

```bash
sudo systemctl restart fail2ban
sudo fail2ban-client status sshd
```

Si `Failed to access socket path` : le service n'a pas fini de démarrer, relancer la commande quelques secondes plus tard. Sinon : `sudo systemctl status fail2ban`.

## 7. État final et vérifications

| Contrôle | Commande | Attendu |
|---|---|---|
| Connexion par clé | `ssh wns-server` | Demande de passphrase puis accès |
| Mot de passe refusé | `ssh -o PubkeyAuthentication=no -p <PORT_SSH> ubuntu@<IP_DU_VPS>` | `Permission denied (publickey)` |
| Config sshd | `sudo sshd -T \| grep -i passwordauthentication` | `passwordauthentication no` |
| fail2ban actif | `sudo fail2ban-client status sshd` | Jail `sshd` listée |

## 8. Dépannage

| Symptôme | Cause probable | Action |
|---|---|---|
| `Connection closed` après la demande de mot de passe | Délai de saisie dépassé | Relancer la connexion |
| `Permission denied (publickey)` avec la clé | Mauvaise clé ou `authorized_keys` mal renseigné | Vérifier `IdentityFile`, les droits (`700` / `600`) |
| Accès bloqué pendant 1 h | IP bannie par fail2ban | Attendre, ou depuis une autre IP : `sudo fail2ban-client set sshd unbanip <IP>` |
| `*** System restart required ***` | Mise à jour du noyau | `sudo reboot` (avec accord), puis reconnexion |
