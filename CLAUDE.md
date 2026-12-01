# Instructions pour Claude (CLI et VS Code)

Projet: monorepo `front` (Angular), `back` (Spring Boot, Gradle), `Dockerfile` (images `front` avec Caddy et `back`). Travail de
modernisation et de durcissement du dépôt (CI GitHub Actions, Sonar, versions, sécurité).

**Au début d'une session, lire `docs/SESSION.md` (état courant, prochaine étape) puis `docs/BACKLOG.md`.
À la fin d'un lot de travail, mettre à jour `docs/SESSION.md`** (l'utilisateur alterne entre plusieurs sessions
et outils, ce fichier est la seule mémoire commune).

**À la fin d'un lot, mettre aussi à jour le suivi de la mission** : `docs/suivi/etapes.json` (états et date), puis
`python3 docs/suivi/generer.py`, et commiter les quatre fichiers. C'est là que l'utilisateur regarde « où on en est » :
une étape n'y est « terminée » que si les résultats attendus par le sujet sont dans le dépôt.

## Règles de travail (consignes de l'utilisateur)

- Langue: français, avec l'utilisateur et dans la documentation.
- Toujours travailler sur une branche de dev (`front/…`, `back/…`, `ci/…`, `docs/…`), jamais sur `main`.
- Commits en conventional commits, petits et découpés par sujet. Justifier chaque choix technique (commentaire
  dans le fichier ou message de commit).
- **Demander avant de commiter ou pousser**, sauf si l'utilisateur l'a dit explicitement. Sa formule habituelle:
  « commit, push, PR et fusion en rebase ».
- Ouvrir la PR seulement quand la CI de la branche est verte. Fusion en **rebase** (`gh pr merge --rebase --delete-branch`).
  Exception: une branche qui ne touche que `**.md`, `docs/` ou `learning/` ne lance pas la CI (`paths-ignore`).
- Versions: LTS avec support au-delà de 05/2027. Images et actions épinglées par SHA/digest, version en commentaire.
- Ne pas écrire l'identifiant GitHub de l'utilisateur en dur dans les scripts.
- Pas de `git reset --hard` ni de push forcé: créer une nouvelle branche à la place.
- Avant de déclarer un correctif terminé: test qui échoue sans lui, build et tests verts.

## Commandes

`README.md` décrit les scripts. Toute la CI sur le poste : `scripts/ci_local.sh all` (hors Sonar et publication).
**Un job rejouable de `ci.yml` ou de `dev-scripts.yml` lance `scripts/ci/<nom du job>.sh`** : les contrôles s'écrivent dans ces scripts, pas
dans le YAML (`scripts/test_ci_scripts.py` vérifie les noms). Après avoir modifié `app.sh`, `run_*.sh`, `deps.sh` ou
les scripts Helm : `gh workflow run dev-scripts.yml --ref <branche>` (sinon, contrôle le lundi seulement).

```bash
# Back (http://localhost:8080) puis front (http://localhost:4200); arrêt: Ctrl+C
cd back && ./gradlew bootRun
cd front && npm ci --ignore-scripts && npm start

# Lint (job `lint` de la CI ; Checkstyle et SpotBugs : `./gradlew check`, job `test-back`)
cd front && npm run lint
scripts/ci_local.sh lint                  # ESLint et hadolint, image épinglée dans scripts/ci/lint.sh

# Tests
cd back && ./gradlew clean build
cd front && npx ng test --watch=false --coverage      # Vitest avec jsdom, sans navigateur
python3 -m unittest discover -s scripts && python3 scripts/coverage_gate.py --base origin/main   # après les tests
scripts/compose.sh dev up -d --build --wait && scripts/e2e.sh   # bout en bout ; arrêt : scripts/compose.sh dev down
scripts/trivy.sh repo                                           # sécurité (Docker requis)
cd front && npm run build -- --optimization     # budget de bundle: avertissement à 850 kB (actuel ~814 kB)
```

## Pièges connus

- Sonar refuse `[ … ]` dans les scripts Bash (utiliser `[[ … ]]`) et tout chemin de fichier venant de la ligne de
  commande en Python. Une PR avec une nouvelle issue ne se fusionne pas sans correction.
- Heredoc non protégé (`<<YAML`): un accent grave ou `$(…)` dans un commentaire y est **exécuté**.
- Chromium (snap) ne voit pas `/tmp`: pour `learning/build.sh` et le hook de commit, travailler sous le dossier
  personnel. `/tmp` est en mémoire vive (tmpfs).
- Vitest laisse les espions (`vi.spyOn`) en place d'un test à l'autre: `front/src/test-setup.ts` les restaure
  après chaque test. Ne pas le retirer. Vitest n'a pas de LTS: suivre la dernière mineure, comme pour Gradle.
- `~/.npmrc` de l'utilisateur contient `allow-scripts=…`: `ng update` échoue (EALLOWSCRIPTS). Le lancer avec
  `NPM_CONFIG_USERCONFIG=<fichier vide>`.
- Dépendances Gradle verrouillées (STRICT): après un changement dans `back/build.gradle`, lancer
  `./gradlew dependencies --write-locks` et commiter `back/gradle.lockfile`.
- Spring Data REST: `PUT` sur une association remplace la liste, `POST` (text/uri-list) ajoute. Le côté propriétaire
  de la relation est `Organization.persons`.
- Sonar: trois projets, `denoyela-4913_dev-project-06-orion_front`, `_back` et `_infra` (Dockerfile, workflows,
  scripts), un scan chacun (`sonar-front`, `sonar-back`, `sonar-infra`), seulement sur PR et `main`. Le projet
  historique `denoyela-4913_dev-project-06-orion` n'est plus analysé depuis le 26/11/2026 (référence des clichés
  `docs/quality/`). `scripts/sonar-export.sh -p front|back|infra` exporte l'état d'un projet (`docs/quality/`);
  `scripts/sonar-export-release.sh <tag>` exporte les trois d'un coup sous `docs/quality/<tag>/`, après avoir
  vérifié que la dernière analyse de `main` porte sur le commit du tag.
- Tuer un serveur par port (`kill $(lsof -ti :8080)`), jamais par `pkill -f`.
