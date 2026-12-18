<p align="center">
   <img src="./front/src/favicon.png" width="192px" />
</p>

# MicroCRM : projet Orion, Option B (mettre en œuvre une démarche DevOps)

MicroCRM est une application de démonstration, socle de la mission d'intégration et de déploiement continus.

L'application MicroCRM est une implémentation simplifiée d'un ["CRM" (Customer Relationship Management)](https://fr.wikipedia.org/wiki/Gestion_de_la_relation_client). Les fonctionnalités sont limitées à la création, édition et la visualisations des individus liés à des organisations.

![Page d'accueil](./misc/screenshots/screenshot_1.png)
![Édition de la fiche d'un individu](./misc/screenshots/screenshot_2.png)

> L'API n'a **pas d'authentification** : ne pas l'exposer sur Internet (cf. [`docs/SECURITE.md`](./docs/SECURITE.md)).

## Code source

### Organisation

Ce [monorepo](https://en.wikipedia.org/wiki/Monorepo) contient :

| Dossier | Contenu |
|---|---|
| `back/` | serveur : Java 21, Spring Boot 4.1, Spring Data REST, Gradle |
| `front/` | client : Angular 22, tests Vitest |
| `e2e/` | tests de bout en bout (Playwright) |
| `Dockerfile`, `misc/docker/` | images `front` et `back` |
| `deploy/` | Docker Compose, chart Helm, Terraform |
| `scripts/` | développement, déploiement, livraison, qualité, ELK, AWS, essais et leurs tests |
| `.github/workflows/` | pipeline CI/CD (GitHub Actions) |
| `docs/` | manuels : [par où commencer](docs/README.md), [gestes de l'opérateur](docs/EXPLOITATION.md) |

Les scripts sont dans `scripts/`. Ils s'arrêtent à la première erreur et sortent en code 2 quand les arguments
sont faux. L'en-tête de chaque fichier détaille son fonctionnement, ses options et ses variables.

### Prérequis

| Pour | Outils du poste |
|---|---|
| lancer l'application et les tests | Docker (avec Compose et BuildKit), `curl` |
| développer avec rechargement à chaud | [JDK 21](https://openjdk.org/), [Node.js 24](https://nodejs.org/) |
| Kubernetes sur le poste | [kind](https://kind.sigs.k8s.io/) 0.33 (ou minikube), `kubectl`, Helm (la CI utilise la 4), Terraform 1.17, Python 3 ; environ 5 Gio de mémoire libre |
| rejouer toute la CI | les mêmes, plus Git |

## Utiliser l'application

**Complète, avec Docker seul** (le plus simple) :

```shell
scripts/dev/app.sh start                 # construit et démarre : http://localhost:4280 (API sur le port 8080)
scripts/dev/app.sh logs
scripts/dev/app.sh stop
scripts/dev/app.sh start staging         # comme la production : https://localhost:4443, données conservées
```

**Avec des réglages** (ports, un seul des deux services, HTTPS, données) :

```shell
scripts/dev/run_all.sh --front-port 5000 --back-port 5001 --build      # arrêt : scripts/dev/run_all.sh --stop
scripts/dev/run_back.sh --port 9090                                    # back seul
scripts/dev/run_front.sh --api-url http://localhost:9090               # front seul : http://localhost:4280
```

| Script | Options principales |
|---|---|
| `run_all.sh` | `--front-port` (4280), `--back-port` (8080), `--https`, `--data VOLUME`, `--bind`, `--name`, `--build`, `--stop` |
| `run_back.sh` | `--port` (8080), `--cors`, `--data VOLUME`, `--env`, `--bind`, `--name`, `--image`, `--build`, `--stop` |
| `run_front.sh` | `--port` (4280), `--https`, `--api-url` ou `--upstream`, `--env`, `--bind`, `--name`, `--image`, `--build`, `--stop` |

Une image absente est construite ; `--build` la reconstruit après un changement de code. Les ports n'écoutent que sur
le poste (`127.0.0.1`) sauf `--bind` : l'API n'a pas d'authentification. `run_back.sh` et `run_front.sh` passent à
`docker run` ce qui suit `--` (ex. `-- --memory 1g`). Avec un front lancé seul sur un autre port que 4280, déclarer
son origine au back (`run_back.sh --cors http://localhost:<port>`).

**Pour développer, avec rechargement à chaud** :

```shell
scripts/dev/deps.sh install              # dépendances verrouillées du front et du back
cd back && ./gradlew bootRun          # http://localhost:8080 (Windows : gradlew.bat bootRun)
cd front && npm start                 # http://localhost:4200, dans un autre terminal
```

## Utiliser l'infrastructure

**Docker Compose**, pour les trois environnements : `scripts/compose.sh <dev|staging|production> <commande compose>`
(la production prend les ports 80 et 443).

**Kubernetes sur le poste**, avec le même cluster, le même Terraform et le même chart que la CI :

```shell
scripts/local/cluster.sh up                       # kind : Kubernetes 1.36, deux nœuds (deploy/local/kind.yaml)
scripts/local/deploy.sh staging                   # construit les images, installe ou met à niveau, puis teste
scripts/local/deploy.sh staging open              # http://localhost:8080, Ctrl+C pour arrêter
scripts/deploy/rollback.sh microcrm-staging       # revient à la version précédente et vérifie
scripts/local/deploy.sh staging destroy           # supprime l'environnement et ses données (sauvegarde avant)
scripts/local/cluster.sh down
```

`dev` à la place de `staging` : une instance, sans base séparée. Le staging est identique à la production, hors ce qui
est propre à AWS (cluster, volumes, état). Avant une mise à niveau, ses données sont sauvegardées dans `backups/` ; sans
sauvegarde écrite, rien n'est modifié. Backup et restore à la main : `scripts/deploy/backup.sh microcrm-staging`,
`CONFIRM=oui scripts/deploy/restore.sh <sauvegarde> microcrm-staging`.

Si Helm, kind ou Terraform n'a pas la version écrite dans `ci.yml`, les scripts le signalent sans s'arrêter : on peut
ainsi essayer une nouvelle version sur le poste avant de la passer dans la CI.

**minikube** reste possible, avec la même version de Kubernetes et un profil à part (`orion`) :
`scripts/local/cluster.sh up minikube`, puis `LOCAL_CLUSTER=minikube scripts/local/deploy.sh staging`. Il n'a qu'un
nœud ; cette variante est essayée chaque semaine, kind à chaque PR.

**Comme la CI** (dev puis staging créés, vérifiés et détruits, essais de staging compris), sur un cluster sans ces espaces de noms :
`scripts/ci_local.sh test-front test-back images staging` (ou `images staging` : le Dockerfile compile). Détails :
[`docs/DEPLOIEMENT.md`](./docs/DEPLOIEMENT.md).

## Exploiter la production ou le staging

Livrer, rollback, backup + restore, ELK, test de charge : [`docs/EXPLOITATION.md`](./docs/EXPLOITATION.md), une section
par geste.

## Quel outil pour quel environnement

| Environnement | À utiliser | Commande |
|---|---|---|
| dev, au quotidien | lancement direct (rechargement à chaud) | `./gradlew bootRun`, `npm start` |
| dev, avant de pousser | Compose | `scripts/dev/app.sh start` |
| staging | CI (cluster kind jetable) ; sur le poste : kind, ou Compose | `scripts/local/deploy.sh staging` |
| production | AWS EKS, le temps d'une session (8 h par défaut) | passage en « release » ; [`docs/DEPLOIEMENT_AWS.md`](./docs/DEPLOIEMENT_AWS.md) |

Le cluster du poste sert quand le chart ou le Terraform change, et pour répéter une mise à niveau ou un rollback.

## Référence des scripts

Un dossier par famille ; à la racine de `scripts/` restent les deux points d'entrée tapés à la main.

| Dossier | Contenu |
|---|---|
| `ci_local.sh`, `compose.sh` | points d'entrée : rejouer la CI, piloter les environnements Compose |
| `ci/` | un script par job de la CI |
| `dev/` | lancement local, dépendances, bout en bout |
| `deploy/` | déploiement, rollback, sauvegarde, contrôles d'après déploiement |
| `release/` | images, version, scan de sécurité, clichés qualité |
| `qualite/` | ShellCheck, seuils de couverture, lancement des tests |
| `aws/` | staging, production et ELK sur AWS |
| `elk/` | pile ELK et métriques DORA |
| `essais/` | essais lourds (cluster, charge), hors des tests rejoués |
| `tests/` | tests des scripts : `python3 -m unittest discover -s scripts/tests` |
| `lib/` | fonctions partagées entre plusieurs dossiers |

Un fichier `lib_*.sh` s'inclut avec `.` et ne se lance pas. Il reste à côté des scripts qui l'incluent s'ils sont dans un
seul dossier, et va dans `lib/` s'il est partagé.

| Script | But | Paramètres |
|---|---|---|
| `dev/app.sh` | application complète (Compose) | `start\|stop\|status\|logs [dev\|staging]` |
| `dev/run_all.sh`, `dev/run_back.sh`, `dev/run_front.sh` | conteneurs avec réglages (`lib_run.sh`) | voir ci-dessus |
| `aws/env_credentials.sh` | identifiants AWS temporaires dans le terminal | **à sourcer** ; `login` |
| `aws/diag_env.sh` | diagnostic de l'accès AWS avant Terraform | aucun ; `AWS_TF_DIR`, `AWS_REGION` |
| `aws/list_instances.sh` | instances EC2 d'une région | `running\|stopped\|all` ; `AWS_REGION` |
| `aws/get_ubuntu_ami.sh`, `aws/list_free_tier_types.sh`, `aws/show_region.sh` | image Ubuntu, types gratuits, région en service | aucun ; `AWS_REGION` |
| `aws/staging_eks.sh` | répéter la mise en production sur un cluster EKS jetable et poser le statut `staging-aws` (**facturé**, une trentaine de minutes) | `all [version]\|plan\|destroy` ; `TO_VERSION`, `KEEP=1` |
| `aws/ec2_staging.sh` | staging AWS sur une instance EC2, à la main (essais d'ELK ; **facturé**) | `plan\|create\|test\|upgrade\|destroy\|all` ; `FROM_VERSION`, `TO_VERSION`, `ALERT_EMAIL`, `KEEP=1` |
| `aws/elk_aws.sh` | machine ELK sur AWS : créer, vérifier, sauvegarder les données, détruire (**facturé**) | `plan\|create\|verify\|report\|export\|import\|destroy <staging\|production>` |
| `aws/eks_aws.sh` | session de la production (ou du staging) sur EKS : ouvrir, arrêter, prolonger (**facturé**, `lib_aws.sh`) | `plan\|start [version]\|stop\|expire\|abandon\|extend <h>\|status` ; `EKS_ENV=staging`, `PRODUCTION_DUREE_HEURES`, `SKIP_STAGING_CHECK=1` |
| `aws/ec2_production.sh` | session de la production AWS sur une instance EC2 (ancienne cible) : ouvrir, arrêter, prolonger (**facturé**, `lib_aws.sh`) | `plan\|start [version]\|stop\|expire\|abandon\|extend <h>\|status` ; `PRODUCTION_DUREE_HEURES`, `SKIP_STAGING_CHECK=1` |
| `essais/essai_sauvegarde.sh` | sauvegarde et restauration de session sans AWS, avec la vraie application | `[version]` ; `HTTPS_PORT`, `HTTP_PORT` |
| `aws/configure_app.sh` | installer l'application sur l'instance AWS avec Ansible | `<empreinte front> <empreinte back> [options]` ; `TF_STATE`, `IMAGE_PREFIX` |
| `aws/install_ansible.sh` | Ansible et ses collections aux versions du dépôt, à part du système | aucun ; `ANSIBLE_VENV` |
| `compose.sh` | Compose par environnement | `<env> <commande compose>` |
| `local/cluster.sh` | cluster du poste et de la CI (`lib_cluster.sh`) | `up\|down\|status [kind\|minikube]` ; `LOCAL_CLUSTER` |
| `local/deploy.sh` | installer ou mettre à niveau sur ce cluster (`lib_tf_local.sh`) | `<dev\|staging> [open\|destroy]` ; `SKIP_BUILD`, `LOCAL_PORT`, `BACKUP_DIR` |
| `ci_local.sh` | rejouer la CI et le contrôle des scripts développeur | `all` ou noms de jobs |
| `ci/<job>.sh` | ce que fait le job de même nom (`lib_ci.sh`, `lib_dev.sh`) | aucun ; variables en tête de fichier |
| `qualite/ci_test.sh` | tests dans l'étape de compilation, produit extrait | `<front\|back>` |
| `release/build_images.sh` | images front et back | `[dossier des artefacts]` ; `IMAGE_TAG` |
| `dev/deps.sh` | dépendances : installation verrouillée, verrous, retards | `install\|lock\|outdated [front\|back\|all]` |
| `qualite/lint_scripts.sh` | ShellCheck (image épinglée) | aucun |
| `deploy/check_parity.sh` | staging identique à la production | aucun |
| `deploy/deploy.sh` | déployer une version : sauvegarde, Helm, test, rollback | `<env> <version> [options helm]` |
| `deploy/deploy_demo.sh` | démonstration CD avec Terraform | `<version> [préfixe]` ; `KUBE_CONTEXT` |
| `elk/elk.sh` | pile ELK : démarrer, arrêter, état, journaux ([`deploy/elk/README.md`](./deploy/elk/README.md)) | `start\|stop\|destroy\|status\|logs\|init\|sign-agent\|dora [--index]` |
| `elk/elk_check.py` | essais et mesures de la pile ELK en marche, dev ou staging ; arrête puis relance Logstash | `<URL du front>` ; `APP_PROJECT` |
| `elk/dora_collect.py` | métriques DORA depuis l'historique GitHub | `[--index]` ; `elk.sh dora` |
| `elk/elk_sizing.py` | débit soutenu : pertes, retard, mémoire, disque | `<URL>` ; `SIZING_STEPS` |
| `elk/elk_traffic.py` | trafic d'essai de quatre clients, pour les tableaux de bord | `TRAFFIC_SECONDS` |
| `elk/elk_captures.sh` | tableaux de bord : données affichées et captures | `ELK_PROJECT`, `CAPTURE_SINCE` |
| `elk/elk_setup.py` | comptes, conservation, index et tableaux de bord ; lancé par `elk.sh start` | `elasticsearch\|kibana` |
| `elk/elk_rapport.py` | état de la pile ELK ; lancé par les rôles Ansible | `[json\|markdown]` |
| `elk/elk_app.py`, `elk/elk_client.py`, `elk/elk_dashboards.py` | modules des scripts ELK (accès à l'application, appels HTTPS, tableaux de bord), non lancés seuls | `APP_PROJECT`, `ES_PORT`, `KIBANA_PORT` |
| `essais/essai_charge.sh` | charge par paliers sur un cluster, avec k6 | `<espace> [paliers]` ; `DUREE`, `BASE`, `SORTIE` |
| `essais/mesurer_chauffe.sh` | CPU et latence du back après un redémarrage (environnement jetable) | `<espace>` ; `BASE`, `VUS`, `DUREE`, `SORTIE` |
| `essais/charge/lecture.js`, `essais/charge/remplir.sql` | scénario de lecture k6 et jeu de données fictives des deux précédents | variables en tête de `lecture.js` |
| `essais/essai_replicas.sh` | plusieurs instances : même base, perte d'un pod, mise à jour (environnement de test) | `<espace> [release]` |
| `essais/check_entetes.sh` | en-têtes HTTP ajoutés par le front (pages et API relayée) | `<URL du front>` ; `SMOKE_INSECURE` |
| `essais/check_logs.sh` | journaux d'une application Compose : JSON, visites et erreurs avec adresse IP, aucune adresse électronique | `<URL> <commande compose…>` |
| `essais/check_proxy.sh` | derrière un proxy de confiance, le journal donne l'adresse vue par ce proxy | `<URL> <commande compose…>` |
| `deploy/verify_deployment.sh`, `deploy/smoke_test.sh` | test de déploiement | `<espace de noms>` ; `<URL>` |
| `deploy/rollback.sh` | rollback puis vérification | `<espace> [release] [révision]` |
| `deploy/backup.sh`, `deploy/restore.sh` | sauvegarde, restauration (`lib_volume.sh`) | `<espace>` ; `<archive> <espace>`, `CONFIRM=oui` |
| `essais/essai_reprise.sh` | essayer backup + restore et rollback (environnement de test) | `<env> <version> [options helm]` |
| `release/trivy.sh` | scan de sécurité | `repo` ou `image <nom>…` |
| `dev/e2e.sh` | tests de bout en bout (Playwright) | `[URL]` |
| `release/candidate_images.sh`, `release/publish_images.sh` | livraison sur GHCR | voir l'en-tête |
| `release/release.py`, `qualite/coverage_gate.py` | version et notes ; seuils de couverture | `--base <ref>`, `--blocking` |
| `deploy/notify.sh` | notification | `<success\|failure> <message>` |
| `release/sonar-export.sh`, `release/sonar-export-release.sh` | clichés qualité (JSON de Sonar) | `-p front\|back\|infra` ; `-o <dossier> <tag>` |

## Pipeline CI/CD

La documentation complète (infrastructure, CI/CD, plan de déploiement continu, rapport de performance et schéma du pipeline) est dans l'archive livrée avec ce dépôt.

À chaque push qui touche autre chose que la documentation (`**.md`, `docs/`) : lint, tests, couverture, analyses, construction et test des images, scan de sécurité. Sur les PR et
`main`, dev et staging sont déployés sur un cluster jetable. Sur `main`, quand les commits le justifient et que le
staging est validé, une **pré-version** est publiée (images sur GHCR, release GitHub). La passer au statut de
release ouvre une session de la production AWS avec les mêmes images, désignées par leur empreinte : la production (EKS,
ou EC2 selon `PRODUCTION_CIBLE`) est créée, la dernière sauvegarde restaurée, puis tout est sauvegardé et détruit à
l'échéance (`PRODUCTION_DUREE_HEURES`). Détail : [`docs/DEPLOIEMENT.md`](./docs/DEPLOIEMENT.md).

Quand `deploy/` ou `scripts/aws/` change, le workflow *staging-aws* répète à part la mise en production sur un cluster EKS
jetable (installation, sauvegarde et reprise). Enchaînement des jobs et autres workflows : [`docs/CI.md`](./docs/CI.md).

## Tester la CI à la main

**Un job rejouable porte le nom de son script** : le job `compose-test` de la CI lance `scripts/ci/compose-test.sh`,
et `scripts/ci_local.sh compose-test` lance le même.

| Job et script de `scripts/ci/` | Contrôle | Après | Il faut |
|---|---|---|---|
| `lint` | hadolint, ESLint | – | Docker, npm |
| `test-front`, `test-back` | tests dans l'étape de compilation (back : avec Checkstyle et SpotBugs) | – | Docker |
| `test-postgres` | l'application sur un vrai PostgreSQL jetable (Testcontainers : schéma Flyway validé, scénarios de l'API rejoués) | – | Docker, JDK 21 |
| `coverage` | tests des scripts, seuils de couverture | les deux tests | Python 3, Git |
| `infra-check` | Helm, parité, ShellCheck, Ansible, Terraform | – | Docker, Helm, Terraform |
| `images` | images front et back | – | Docker |
| `compose-test` | déploiement et journaux (sans adresse électronique) des trois environnements | `images` | Docker, openssl |
| `e2e` | parcours dans un navigateur | `images` | Docker |
| `scan` | Trivy sur le dépôt et les images | `images` | Docker |
| `staging` | dev et staging avec Terraform, essais de staging compris | `images` ; `local/cluster.sh up` | Docker, Helm, Terraform, kubectl, kind, Python 3 |

`sonar-*`, `candidate`, `release` et `notify` dépendent de GitHub et ne se rejouent pas. Les contrôles s'écrivent
dans les scripts, pas dans `ci.yml`, qui ne décrit que les déclencheurs, les outils, les artefacts et les droits.

**Sur le poste**, avant de pousser :

```shell
scripts/ci_local.sh all                               # tous les jobs rejouables sauf staging
scripts/ci_local.sh test-front test-back coverage     # ou seulement certains jobs
scripts/ci_local.sh images e2e
scripts/local/cluster.sh up && scripts/ci_local.sh images staging   # sur le même cluster que la CI
```

Les étapes d'un job, leur résultat et leur durée se lisent dans son journal : [`docs/CI.md`](./docs/CI.md#lire-le-journal-dun-job).
Les outils manquants sont signalés avant de commencer. `images` reprend les produits des tests si `test-front` et
`test-back` font partie de la même commande ; sinon le Dockerfile compile, pour ne jamais tester un ancien produit. Les ports de Compose
doivent être libres. Ni Sonar ni la publication ne sont rejoués.

**Sur GitHub**, sur la branche choisie, sans PR et sans rien publier (le staging est joué, pas les analyses Sonar) :

```shell
gh workflow run ci.yml --ref <branche>     # ou onglet Actions, « Run workflow »
gh run watch
```

**Scripts développeur** : la CI n'a pas besoin d'eux ; le workflow *Scripts développeur* (`dev-scripts.yml`) les
exécute réellement chaque lundi à 04 h 30 UTC, sans rien publier. Même règle de noms.

| Job et script de `scripts/ci/` | Scripts exécutés | Sur le poste |
|---|---|---|
| `dev-deps` | `deps.sh` : les verrous ne doivent pas changer | Node, JDK 21 |
| `dev-app` | `app.sh` en dev et staging, données de staging conservées | Docker ; ports 4280, 4281, 4443, 8080 libres |
| `dev-run` | `run_back.sh`, `run_front.sh`, `run_all.sh` | Docker ; ports 4280, 8080, 14280, 14443, 15000, 15001, 18081 libres |
| `dev-elk` | `elk.sh` : relance, 17 essais, collecte DORA, tableaux de bord dans un navigateur | Docker, `gh` ; ports 4281, 4443, 5601, 9200 libres (staging) ; environ 5 Gio de mémoire |
| `dev-cluster` | `local/cluster.sh` et `local/deploy.sh` sur minikube, rollback compris | minikube, Terraform ; pas de cluster `orion` |

```shell
scripts/ci_local.sh dev-deps dev-app dev-run     # hors de `all` ; ajouter dev-cluster avec minikube
gh workflow run dev-scripts.yml --ref <branche>  # après avoir modifié un de ces scripts : rien ne le lance sur une PR
```

`dev-app` et `dev-run` utilisent des noms, volumes et images réservés. `dev-cluster`, comme `local/deploy.sh`,
reconstruit les images `microcrm-*:local`, et ne supprime que le cluster qu'il a créé.

Chaque script de `scripts/ci/` se lance aussi seul. `ci_test.sh <front|back>` et `build_images.sh [artifacts]` sont
les outils qu'ils appellent. Autres commandes de test : [`docs/TESTS.md`](./docs/TESTS.md).

## Images Docker

`docker build --target front -t microcrm-front:local .` (de même avec `back`). À la main, le Dockerfile compile
lui-même ; en CI, les images reprennent les produits des jobs de tests.

### Choix de conteneurisation

| Choix | Raison |
|---|---|
| Un `Dockerfile`, **une image par rôle** (`front`, `back`) | déployer, corriger et multiplier chaque service séparément |
| **Plusieurs étapes** (compilation, produit, exécution) | l'image finale n'a ni Node, ni Gradle, ni sources |
| **Alpine 3.24** à l'exécution | petite, peu de paquets à corriger |
| Images de base **épinglées par version et empreinte** | construction reproductible ; une étiquette peut être déplacée |
| **Utilisateur 10001**, numérique | limite une intrusion ; Kubernetes peut vérifier qu'il n'est pas root |
| `npm ci --ignore-scripts` | aucun script d'une dépendance exécuté à l'installation |
| **Caddy** pour le front | HTTPS automatique, un seul fichier de réglages, journaux JSON |
| En CI, l'image reprend **le produit testé** | ce qui est livré est ce qui a été vérifié |
| Journaux JSON, adresses électroniques masquées, réglés **dans l'image** | vrai partout : Compose, Helm, `docker run` |

Détail : commentaires du [`Dockerfile`](./Dockerfile).
