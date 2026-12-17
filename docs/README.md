# Rendu — Déploiement sécurisé et CI/CD

| Phase | Mission | Livrables |
|---|---|---|
| 1 | Prise en main et sécurisation du VPS | [RunBook](phase-1_runbook-vps.md) |
| 2 | Déploiement manuel de l'API | [RunBook](phase-2_runbook-deploiement.md) |
| 3 | Déploiement automatique | [`deploy.sh`](../deploy.sh), [`deploy.yml`](../.github/workflows/deploy.yml), [RunBook](phase-3_runbook-deploiement-auto.md) |
| 4 | Pentest automatisé avant déploiement | [`pentest.yml`](../.github/workflows/pentest.yml), [collection Postman](../postman/), [RunBook](phase-4_pentest.md) |

## Captures

| Capture | Preuve |
|---|---|
| [Dockerfile cassé](captures/phase-3_deploiement-echoue-dockerfile-casse.png) | Le déploiement échoue, l'ancienne version reste en ligne |
| [Premier test Postman](captures/phase-4_postman-premier-test.png) | `GET /categories` : 2 assertions vertes |
| [Pentest vert sur PR](captures/phase-4_pentest-vert-pr.png) | Code sain : workflow vert |
| [Pentest rouge](captures/phase-4_pentest-rouge-requireadmin-retire.png) | `requireAdmin` retiré : le test `User : DELETE /books/:id (403)` échoue |
| [Pentest puis déploiement](captures/phase-4_deploy-conditionne-au-pentest.png) | Sur `main`, `deploy` ne démarre qu'après un `pentest` vert |
