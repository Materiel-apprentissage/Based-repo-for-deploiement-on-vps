# Rendu : déploiement, CI/CD et tests de pénétration

## Pull request

- PR de rendu : https://github.com/Materiel-apprentissage/Based-repo-for-deploiement-on-vps/pull/7

## Livrables

| # | Livrable | Fichier(s) |
|---|---|---|
| 1 | Runbook de configuration du VPS | [docs/runbook-config-vps.md](docs/runbook-config-vps.md) |
| 2 | Runbook de déploiement | [docs/runbook-deploiement.md](docs/runbook-deploiement.md) |
| 3 | Scripts de déploiement (sh) | [deploy.sh](deploy.sh) |
| 3 | Scripts de déploiement (yml) | [.github/workflows/deploy.yml](.github/workflows/deploy.yml) |
| 4 | Scripts de pentest (yml) | [.github/workflows/pentest.yml](.github/workflows/pentest.yml) |
| 4 | Scripts de pentest (json) | [bruno/bruno.json](bruno/bruno.json) |
| 4 | Collection de pentest | [bruno/7-pentest-authentification/](bruno/7-pentest-authentification/), [bruno/8-pentest-jetons/](bruno/8-pentest-jetons/), [bruno/9-pentest-validation/](bruno/9-pentest-validation/) |
| 5 | Screenshot des actions GitHub | à ajouter : `docs/img/actions-success.png` |

## Réponses aux questions

- [REPONSES-ATELIER02_manual_deploy.md](REPONSES-ATELIER02_manual_deploy.md) : déploiement manuel
- [REPONSES-ATELIER03_automatic_deploy.md](REPONSES-ATELIER03_automatic_deploy.md) : déploiement automatique
- [REPONSES-ATELIER04_pentest.md](REPONSES-ATELIER04_pentest.md) : tests de pénétration

## Screenshot des actions GitHub

Le screenshot doit montrer le run `CI et déploiement` vert sur `main`, avec les jobs `test` et `deploy` en succès.

![Actions GitHub réussies](docs/img/actions-success.png)
