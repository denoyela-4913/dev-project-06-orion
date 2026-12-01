# Fiche opérateur « dev » : lancer, arrêter et tester Orion

Toutes les commandes partent de la **racine du dépôt**. Détail de chaque script : son en-tête et le `README.md`.

## Quel script pour quel besoin ?

| Je veux… | Commande |
|---|---|
| voir l'application, le plus simplement | `scripts/app.sh start` : <http://localhost:4280> (API sur 8080) |
| la même, proche de la production | `scripts/app.sh start staging` : <https://localhost:4443> |
| choisir les ports | `scripts/run_all.sh --front-port 5000 --back-port 5001` |
| le back seul, ou le front seul | `scripts/run_back.sh --port 9090` ; `scripts/run_front.sh` |
| coder avec rechargement à chaud | `cd back && ./gradlew bootRun` ; `cd front && npm start` (port 4200) |
| installer les dépendances verrouillées | `scripts/deps.sh install` |
| rejouer la CI avant de pousser | `scripts/ci_local.sh all` |

## Cycle de vie de l'application (Compose)

| Action | Commande |
|---|---|
| démarrer (construit les images) | `scripts/app.sh start [dev\|staging]` |
| état | `scripts/app.sh status [dev\|staging]` |
| journaux en continu (Ctrl+C pour sortir) | `scripts/app.sh logs [dev\|staging]` |
| arrêter | `scripts/app.sh stop [dev\|staging]` |

- Sans environnement précisé : **dev**. En dev, les données sont en mémoire : elles reviennent à zéro.
- En staging, `stop` **garde** les données (volumes).
- Toute autre commande Compose : `scripts/compose.sh <env> <commande>`, par exemple `scripts/compose.sh dev ps`.
- **Danger :** `scripts/compose.sh staging down -v` **efface** les données.

## Lancer avec des réglages (sans Compose)

- Arrêt : le même script avec `--stop` (le volume de `--data` est conservé).
- `--build` reconstruit l'image après un changement de code.
- `--data MON_VOLUME` conserve les données ; `--https` sert le front en HTTPS.
- Les ports n'écoutent que sur `127.0.0.1` : **l'API n'a pas d'authentification**.
- `app.sh` et `run_all.sh` prennent par défaut les mêmes ports : ne pas les lancer ensemble.

## Tester

| Contrôle | Commande |
|---|---|
| application déployée (test rapide) | `scripts/smoke_test.sh http://localhost:4280` |
| navigateur, de bout en bout | `scripts/e2e.sh http://localhost:4280` |
| back | `cd back && ./gradlew clean build` |
| front | `cd front && npx ng test --watch=false --coverage` |
| un job de la CI | `scripts/ci_local.sh <job>` (ex. `lint`, `infra-check`) |
| sécurité | `scripts/trivy.sh repo` |

**Règle à retenir :** le job `<nom>` de la CI lance `scripts/ci/<nom>.sh`.

## Dépannage

| Symptôme | À faire |
|---|---|
| « port already allocated » | `docker ps` : arrêter ce qui occupe le port, avec le script qui l'a lancé |
| le code modifié n'apparaît pas | relancer `app.sh start`, ou `--build` avec les scripts `run_*` |
| un conteneur n'est pas « healthy » | `scripts/app.sh logs` |
| code de sortie 2 | les arguments sont faux : lire la ligne « Usage » |
