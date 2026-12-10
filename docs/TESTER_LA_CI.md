# Tester la CI à la main

Pour chaque élément visible dans l'onglet Actions de GitHub : ce qu'il fait, le script lancé et la commande à taper.
Toutes les commandes se lancent **depuis la racine du dépôt**.

**Règle** : un job rejouable porte le nom de son script. Le job `<nom>` lance `scripts/ci/<nom>.sh`, et
`scripts/ci_local.sh <nom>` lance le même.

## Schéma du workflow « CI » (`.github/workflows/ci.yml`)

En vert : rejouable sur un poste. En gris : seulement dans GitHub.

```mermaid
flowchart LR
  lint --> test-front & test-back & test-postgres
  test-front & test-back --> coverage
  test-front --> sonar-front
  test-back --> sonar-back
  test-front & test-back & test-postgres & coverage & sonar-front & sonar-back & sonar-infra --> images
  images --> compose-test & e2e & scan
  images & compose-test & e2e & scan & infra-check --> candidate
  candidate --> staging
  images & compose-test & e2e & scan & infra-check --> staging
  candidate & staging --> release
  candidate & staging & release --> notify

  classDef local fill:#d9f2d9,stroke:#2e7d32,color:#000
  classDef github fill:#e6e6e6,stroke:#666,color:#000
  class lint,test-front,test-back,test-postgres,coverage,infra-check,images,compose-test,e2e,scan,staging local
  class sonar-front,sonar-back,sonar-infra,candidate,release,notify github
```

## Avant de commencer

```bash
scripts/ci_local.sh all     # tous les jobs ci-dessous sauf `staging`, dans l'ordre, arrêt au premier échec
```

L'outil vérifie les logiciels nécessaires avant de commencer. Les durées indiquées sont celles de GitHub ; sur un poste,
le premier lancement est plus long (images à télécharger). Écarts avec la CI : les outils sont ceux du poste, et
minikube remplace kind.

## Jobs rejouables du workflow « CI »

| Job | Rôle | Script (`scripts/ci/`) | Commande | Il faut | Durée CI |
|---|---|---|---|---|---|
| `lint` | hadolint sur le Dockerfile, ESLint sur le front | `lint.sh` | `scripts/ci_local.sh lint` | Docker, npm | < 30 s |
| `test-front` | tests du front dans l'étape de compilation du Dockerfile | `test-front.sh` | `scripts/ci_local.sh test-front` | Docker | 1 min |
| `test-back` | tests du back, Checkstyle, SpotBugs | `test-back.sh` | `scripts/ci_local.sh test-back` | Docker | 2 min |
| `test-postgres` | application sur un PostgreSQL jetable | `test-postgres.sh` | `scripts/ci_local.sh test-postgres` | Docker, JDK 21 | 1 min |
| `coverage` | tests des scripts, seuils de couverture de 80 % | `coverage.sh` | `scripts/ci_local.sh test-front test-back coverage` | Python 3, Git, rapports des tests | < 30 s |
| `infra-check` | chart Helm, parité staging et production, ShellCheck, Ansible, Terraform | `infra-check.sh` | `scripts/ci_local.sh infra-check` | Docker, Helm, Terraform | 2 à 8 min |
| `images` | construction des images front et back | `images.sh` | `scripts/ci_local.sh images` | Docker | < 1 min |
| `compose-test` | déploiement Compose dans les 3 environnements, santé, API, journaux | `compose-test.sh` | `scripts/ci_local.sh images compose-test` | Docker, openssl ; ports 80, 443, 4280, 4443, 8080 libres | 2 min |
| `e2e` | parcours dans un vrai navigateur (Playwright) | `e2e.sh` | `scripts/ci_local.sh images e2e` | Docker | 1 min |
| `scan` | Trivy sur le dépôt et sur les images | `scan.sh` | `scripts/ci_local.sh images scan` | Docker | 1 min |
| `staging` | déploiement de dev puis staging (Terraform, Helm), épreuve des secours | `staging.sh` | `minikube start && scripts/ci_local.sh images staging` | Docker, Helm, Terraform, kubectl, minikube, Python 3 | 5 min |

## Jobs du workflow « CI » non rejouables

| Job | Rôle | Pourquoi | Ce qu'on peut faire à la main |
|---|---|---|---|
| `sonar-front`, `sonar-back`, `sonar-infra` | analyse SonarCloud | jeton réservé à la CI | lire le résultat sur SonarCloud ; `scripts/sonar-export.sh -p front` (ou `back`, `infra`) |
| `candidate` | calcule la prochaine version et publie les images candidates (sur `main`) | publie sur le registre | `python3 scripts/release.py` montre la version calculée (écrit `release-notes.md`) |
| `release` | publie la pré-version et le chart | publie sur GitHub | aucun |
| `notify` | notifie le résultat | service de GitHub | aucun |

## Workflow « Scripts développeur » (`dev-scripts.yml`, le lundi ou à la main)

| Job | Rôle | Commande | Il faut |
|---|---|---|---|
| `dev-deps` | essaie `scripts/deps.sh` | `scripts/ci_local.sh dev-deps` | Node, JDK 21, Git |
| `dev-app` | essaie `scripts/app.sh` en dev et staging | `scripts/ci_local.sh dev-app` | Docker, curl |
| `dev-run` | essaie `run_back.sh`, `run_front.sh`, `run_all.sh` | `scripts/ci_local.sh dev-run` | Docker, curl |
| `dev-helm` | essaie `helm-deploy.sh` sur minikube | `minikube start && scripts/ci_local.sh dev-helm` | Docker, Helm, kubectl, minikube, Python 3, curl |
| `dev-elk` | application et pile ELK, essais et collecte DORA | `scripts/ci_local.sh dev-elk` | Docker, openssl, Python 3, curl, `gh` connecté, environ 5 Gio |

Le lancer dans GitHub : `gh workflow run dev-scripts.yml --ref <branche>`.

## Autres workflows (leurs scripts ne sont pas dans `scripts/ci/`)

| Workflow | Rôle | À la main |
|---|---|---|
| Staging AWS (`staging-aws.yml`) | répète la mise à niveau de la production sur un staging AWS jetable | `aws login`, puis `scripts/aws/staging_aws.sh plan` (ne crée rien) ou `scripts/aws/staging_aws.sh all` (**facturé**, détruit à la fin). Utilise vos droits, pas ceux du rôle de la CI |
| Scan de sécurité (`security-scan.yml`) | rescanne `main` chaque lundi | `scripts/trivy.sh repo && scripts/build_images.sh && scripts/trivy.sh image microcrm-front:ci microcrm-back:ci` |
| Passage en production (`promote.yml`) | quand une pré-version devient « release » : installe ses images sur un cluster jetable | `KUBE_CONTEXT=minikube ENVIRONMENTS=production scripts/deploy_demo.sh <version> ghcr.io/<propriétaire>/<dépôt>/` |
| Livraison manuelle de secours (`manual-delivery.yml`) | publie et déploie une version à la main | voir `docs/DEPLOIEMENT.md`, « Livraison manuelle de secours » |

Après un essai de `staging` ou de `dev-helm` : `minikube stop`. Après `staging_aws.sh create` : `scripts/aws/staging_aws.sh destroy`.
