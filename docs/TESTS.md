# Stratégie de test

## Niveaux

| Niveau | Outil | Contenu | Où | Job de CI |
|---|---|---|---|---|
| Unitaires front | Vitest, jsdom | composants, services, messages d'erreur, états d'affichage, accessibilité de base | `front/src/**/*.spec.ts` | `test-front` |
| Unitaires et intégration back | JUnit, `@DataJpaTest`, MockMvc | entités, dépôts, validation, CORS, sondes de santé | `back/src/test/java` | `test-back` |
| Base PostgreSQL | Testcontainers, profil `postgres` | schéma créé par Flyway et validé contre les entités, séquences, données d'exemple absentes, scénarios de l'API rejoués | `PostgresSchemaTests`, `PostgresApiScenarioTests` | `test-postgres` (`./gradlew testPostgres`, Docker requis) |
| Fonctionnels back | `@SpringBootTest` sur un port réel, client HTTP | scénarios de l'API avec les appels du front : cycle de vie, liens, suppression, refus | `ApiScenarioTests` | `test-back` |
| Bout en bout | Playwright, Chromium | l'application assemblée (front, proxy, back) pilotée dans un navigateur | `e2e/tests` | `e2e` |
| Déploiement | `scripts/deploy/smoke_test.sh` | santé, routes, API, écriture, refus d'une origine étrangère | – | `compose-test`, `staging`, production |
| Journaux | `StructuredLogMaskingTests`, `scripts/essais/check_logs.sh` | masquage des adresses dans les messages et les traces ; sur l'application déployée : JSON, visites et erreurs présentes avec l'adresse IP, aucune adresse électronique, adresse IP inventée par le client écartée | `back/src/test/java`, `scripts/essais/check_logs.sh` | `test-back`, `compose-test` |
| Backup + restore, rollback | `scripts/essais/essai_reprise.sh` | restore, annulation par Helm, rollback | – | `staging` (production : essai ponctuel du 27/11, cf. [`ESSAIS.md`](ESSAIS.md)) |
| Scripts | `unittest` | couverture (`coverage_gate.py`), version et notes (`release.py`), lancement des conteneurs et construction des images, garde-fous des scripts de lancement et de CI locale, correspondance entre jobs et scripts | `scripts/tests/**` | `coverage` |
| Terraform | `terraform test` (fournisseur simulé) | garde-fous du module `platform` | `modules/platform/tests` | `infra-check` |

Dans la CI, les tests du front et du back tournent dans l'étape de compilation du `Dockerfile`
(`scripts/ci/test-front.sh` et `test-back.sh`, lançables sur un poste avec Docker seul). Pour le back, `./gradlew check` lance
aussi Checkstyle et SpotBugs ; leurs rapports sur le code principal sont importés dans Sonar, y compris après un
échec. Les écarts sur le code de test, que Sonar n'analyse pas, ne se lisent que dans les journaux et les rapports
de `test-back`.

## Lancer les tests

Toute la CI sur le poste : `scripts/ci_local.sh all` ; sur GitHub, à la main : `gh workflow run ci.yml --ref
<branche>` (cf. README, « Tester la CI à la main » ; enchaînement des jobs : [`CI.md`](CI.md)).

```bash
cd back && ./gradlew clean build                     # unitaires, fonctionnels, Checkstyle, SpotBugs
cd front && npx ng test --watch=false --coverage
python3 -m unittest discover -s scripts/tests
scripts/compose.sh dev up -d --build --wait && scripts/dev/e2e.sh && scripts/compose.sh dev down
```

Les tests de bout en bout n'ont besoin que de Docker : le navigateur est dans l'image de Playwright. En cas
d'échec, la CI publie le rapport et les traces (artefact `e2e-report`).

Les scripts développeur (`deps.sh`, `app.sh`, `run_*.sh`, cluster du poste sur minikube) sont exécutés réellement chaque
lundi par le workflow *Scripts développeur* (`dev-deps`, `dev-app`, `dev-run`, `dev-cluster`), lançable à la main
(cf. README, « Tester la CI à la main »).

## Couverture

Seuils **bloquants** : 80 % pour le front et pour le back, sur tout le code et sur le code nouveau (job `coverage`,
`scripts/qualite/coverage_gate.py`). La couverture vient des tests unitaires et fonctionnels ; les tests de bout en bout
n'y comptent pas. Sonar ignore les templates HTML.

Ce que la couverture ne mesure pas : la justesse des assertions. Règle du projet : tout correctif a un test qui
échoue sans lui.

## Principes

- Un test de bout en bout par parcours utilisateur, pas par cas : les cas se vérifient plus bas, plus vite.
- Pas de nouvel essai automatique : un test instable est un défaut à corriger.
- Les tests de bout en bout créent leurs données avec un suffixe propre à l'exécution.

## Charge (à la main, hors CI)

`scripts/essais/essai_charge.sh` et `scripts/essais/charge/` (k6, lecture seule). Aucun seuil en CI. Commandes :
[`EXPLOITATION.md`](EXPLOITATION.md#10-test-de-charge).

Sur la production EKS le 13/12/2026 (2 nœuds `c7i-flex.large`, 2 back, 2 front, 10 000 personnes, injecteur sur un
nœud à part, 3 min par palier) :

| Utilisateurs virtuels | Requêtes/s | p95 | Échecs |
|---|---|---|---|
| 90 | 854 | 10 ms | 0 % |
| 150 | 1 327 | 42 ms | 0 % |
| 250 | 1 633 | 174 ms | 0 % |
| 350 | 1 651 | 346 ms | 0 % |

Le débit plafonne vers 1 650 requêtes par seconde : le processeur du nœud qui porte la base, un back et un front est à
100 %. Le seuil de défaillance n'a pas été atteint. Le scénario est à « modèle fermé » (chaque utilisateur attend sa
réponse) : au-delà du plafond, les centiles sont optimistes.

## Non couvert

Endurance et écritures sous charge, accessibilité complète (au-delà des règles ESLint sur les templates et des
libellés), compatibilité d'autres navigateurs que Chromium.
