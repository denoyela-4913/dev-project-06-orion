# Déploiement de MicroCRM

Comment construire, lancer et déployer l'application.

## 1. Images Docker

Un seul `Dockerfile`, deux images :

| Cible | Contenu | Ports | Usage |
|---|---|---|---|
| `front` | Caddy et le front compilé ; relaie `/api` vers le back | 80, 443 | déploiement |
| `back` | JRE 21 et le JAR Spring Boot | 8080 | déploiement |

La compilation et l'assemblage des images sont séparés :

| Étape | Rôle |
|---|---|
| `front-build`, `back-build` | compilent (Node, Gradle). Les jobs `test-front` et `test-back` les construisent et y jouent les tests (`scripts/ci/test-front.sh`, `test-back.sh`, par `scripts/qualite/ci_test.sh`) |
| `front-dist`, `back-dist` | ne contiennent que le produit : front compilé, JAR |
| `front`, `back` | images finales, qui lisent le produit dans l'étape `-dist` |

- **À la main**, le produit vient de l'étape de compilation : `docker build --target back .` suffit.
- **En CI**, `test-front` et `test-back` publient ce produit en artefact (`dist-front`, `dist-back`). Le job
  `images` lance `scripts/ci/images.sh`, qui appelle `scripts/release/build_images.sh artifacts` : l'option
  `--build-context front-dist=…` remplace l'étape `-dist` par l'artefact, BuildKit saute la compilation, et le
  script échoue si elle a lieu quand même. L'image contient ainsi le produit sorti de l'étape où les tests ont
  tourné.

Le Dockerfile ne produit que le JAR (`./gradlew bootJar`) ; Checkstyle et SpotBugs sont exécutés par `test-back` (`./gradlew check`).
Pour lancer les conteneurs avec Docker seul : `scripts/dev/run_all.sh`, `run_back.sh`, `run_front.sh` (cf. README).

Toutes tournent sous l'utilisateur non root `10001`. Images de base épinglées par digest, paquets Alpine
épinglés à la mineure.

```bash
docker build --target front -t microcrm-front:local .
docker build --target back -t microcrm-back:local .
```

### Réglages à l'exécution (variables d'environnement)

| Variable | Image | Défaut | Rôle |
|---|---|---|---|
| `SITE_ADDRESS` | front | `*` (HTTPS, certificat interne) | adresse servie par Caddy ; `:8080` pour du HTTP seul derrière un proxy ou un ingress ; un nom de domaine pour un certificat automatique |
| `API_BASE_URL` | front | `http://localhost:8080` | adresse de l'API vue par le navigateur ; `/api` pour passer par le front |
| `API_UPSTREAM` | front | `localhost:8080` | où Caddy relaie `/api` |
| `APP_CORS_ALLOWED_ORIGINS` | back | `http://localhost:4200,https://localhost` | origines autorisées ; mettre l'origine publique du front |
| `SPRING_DATASOURCE_URL` | back | base en mémoire | `jdbc:hsqldb:file:/data/microcrm;shutdown=true;hsqldb.write_delay=false` pour conserver les données dans `/data` |

`API_BASE_URL` est lu au démarrage : la même image sert à tous les environnements, sans reconstruction.

### Journaux

Les deux images écrivent en JSON sur la sortie standard (`docker logs`, `kubectl logs`).

| Image | Contenu | Retiré ou masqué |
|---|---|---|
| front | accès (**adresse IP**, méthode, chemin, code, durée, sans `/healthz`) et erreurs de Caddy | paramètres des URL, port source, en-têtes de requête et de réponse ; segment de chemin contenant `@` |
| back | format ECS : démarrage, avertissements et erreurs avec leur trace (pas une ligne par requête) | adresses électroniques, dans toutes les valeurs texte |

- Les **adresses IP sont gardées** pour les analyses : ce sont des données personnelles, en clair dans les journaux
  des conteneurs, dont la rotation n'est pas réglée. Durée, accès et chiffrement : [`deploy/elk/README.md`](../deploy/elk/README.md).
- `client_ip` est l'adresse vue par Caddy : derrière un proxy, un ingress ou la redirection de port de Docker, ce peut
  ne pas être celle du visiteur. Derrière un proxy ou un ingress, déclarer ses plages CIDR (`TRUSTED_PROXIES` avec
  Compose, `front.trustedProxies` avec Helm) : `client_ip` vaut alors l'adresse qu'il a vue, `remote_ip` la sienne. Par
  défaut, aucun proxy n'est cru. Ne jamais déclarer une plage que des clients peuvent occuper (`private_ranges` ne sert
  qu'aux essais). Avec Docker Desktop, un port publié perd l'adresse du visiteur : ce réglage n'y change rien.
- Le masquage des adresses électroniques a lieu **à l'écriture** : elles ne sont pas gardées sur le disque.
- Il est nécessaire côté back : Spring et Tomcat recopient les valeurs reçues dans leurs messages d'erreur.
- Limites : les noms et numéros de téléphone ne sont pas reconnus. En texte simple (poste de développement, ou
  `LOGGING_STRUCTURED_FORMAT_CONSOLE` vidée), **le back ne masque rien**.
- Un journal qui précède cette version peut contenir des adresses.
- Contrôle : `scripts/essais/check_logs.sh`, lancé par `compose-test` dans les trois environnements.

### Santé

| Chemin | Image | Sens |
|---|---|---|
| `/healthz` | front | Caddy répond |
| `/actuator/health/liveness` | back | le processus répond |
| `/actuator/health/readiness` | back | prêt à recevoir du trafic |

Seul `health` est exposé par Actuator, sans détail (`HealthTests`).

## 2. Docker Compose

Fichiers dans `deploy/compose/` : un socle (`compose.yaml`), un fichier pour dev, un fichier **commun à staging et
production** (`compose.hardened.yaml`), et les variables dans `env/`. Staging et production utilisent les mêmes
fichiers : seules les valeurs d'une installation (domaine, origine publique, ports) diffèrent. Le script `scripts/compose.sh` choisit
les bons fichiers et isole chaque environnement (nom de projet `microcrm-<env>`).

```bash
scripts/compose.sh dev up -d --build --wait      # http://localhost:4280 (API aussi sur :8080)
scripts/deploy/smoke_test.sh http://localhost:4280      # test de déploiement
scripts/compose.sh dev down                      # arrêt ; ajouter -v pour effacer les volumes
```

| | dev | staging | production |
|---|---|---|---|
| Accès | HTTP local 4280 | HTTPS local 4443 (certificat interne) | HTTPS 443 (80 redirige) |
| Back publié | oui (8080) | non | non |
| Données | en mémoire (HSQLDB) | **PostgreSQL séparé**, volume `db-data` | **PostgreSQL séparé**, volume `db-data` |
| Protections (lecture seule, droits retirés, mémoire limitée, redémarrage) | non | oui | oui |

En production, remplacer `localhost` par le domaine dans `deploy/compose/env/production.env`. Ces fichiers sont
versionnés et ne doivent recevoir aucun secret.

**Base de données (staging et production).** Le service `db` (PostgreSQL 18.7, image par empreinte) tourne sans droits
root, sans port publié, sur un réseau interne `data` que seuls le back et la base partagent : le front ne la joint pas
et elle n'a aucun accès sortant. Son mot de passe est le secret Compose `deploy/compose/secrets/db_password`, créé par
`scripts/compose.sh` à la première utilisation (`openssl` requis), ignoré par Git et lu par le back sous
`/run/secrets` : il ne figure ni dans l'environnement du conteneur ni dans `docker inspect`. **Ne pas le supprimer tant
que le volume `db-data` existe.** Le back refuse de démarrer sur HSQLDB (`APP_REQUIRE_EXTERNAL_DATABASE`, réglé à part
du profil `postgres`, aussi dans le chart Helm de staging et de production) : un profil oublié ne laisse pas tourner
l'application sur une base en mémoire. Flyway crée le schéma au démarrage du back (profil `postgres`) ; aucune donnée
d'exemple n'est chargée.

Pour lancer des images déjà construites : `FRONT_IMAGE=… BACK_IMAGE=… scripts/compose.sh staging up -d --no-build`.

## 3. Test de déploiement

`scripts/deploy/smoke_test.sh <URL du front>` vérifie à travers le front : santé du back et du front, page et routes de
l'application, réglage `/api`, lecture de l'API, puis création et suppression d'une personne avec l'en-tête
`Origin` d'un navigateur (détecte un réglage CORS faux). `SMOKE_INSECURE=1` accepte le certificat interne.

## 4. Kubernetes avec Helm

Chart : `deploy/helm/microcrm/`. Une valeur commune (`values.yaml`), un fichier partagé par staging et production
(`values-prodlike.yaml`), et un fichier par environnement. **Le staging est identique à la production** :
`values-staging.yaml` et `values-production.yaml` ne portent que l'origine publique, le domaine et le Secret TLS.
`scripts/deploy/check_parity.sh` le vérifie en CI pour Helm, Terraform et Compose. Un réglage de ces deux environnements
s'écrit donc dans le fichier partagé.

| | dev | staging | production |
|---|---|---|---|
| Instances front / back | 1 / 1 | 2 / 2 | 2 / 2 |
| Données | en mémoire (HSQLDB) | **PostgreSQL séparé** (module Terraform `database`, volume 5 Gi) | **PostgreSQL séparé** (idem) |
| Ingress et TLS (coupé sur le cluster de démonstration) | non | oui (domaine à fixer) | oui (domaine à fixer) |
| NetworkPolicy (back joignable du front seul) | non | oui | oui |

Tous les pods tournent sans root, système de fichiers en lecture seule, sans aucune capacité Linux, avec un
stockage temporaire borné. Le chart est compatible avec le niveau `restricted` des normes de sécurité des pods.

Les images viennent d'un registre donné par `images.repositoryPrefix` (jamais écrit en dur dans le dépôt).

### Déployer, vérifier, revenir en arrière

Prérequis : `kubectl` et `helm` (3 ou 4), le contexte `kubectl` pointant sur le cluster.

```bash
scripts/deploy/deploy.sh staging 0.1.0 --set images.repositoryPrefix=ghcr.io/<propriétaire>/<dépôt>/
```

`deploy.sh` enchaîne : sauvegarde des données (si une version tourne avec un volume), `helm upgrade --install`
(annulé par Helm si les pods ne deviennent pas prêts), test de déploiement par port-forward, et `helm rollback`
si ce test échoue. Il ne dépend pas de la CI : c'est la **livraison manuelle (fallback)**.

| Script | Rôle |
|---|---|
| `scripts/deploy/verify_deployment.sh <espace>` | test de déploiement d'une release installée |
| `scripts/deploy/rollback.sh <espace> [release] [révision]` | rollback puis vérification |
| `scripts/deploy/backup.sh <espace> [release]` | PostgreSQL : `pg_dump` (fichier `.dump` dans `backups/`, **sans coupure**) ; volume HSQLDB (installation sans base séparée) : copie à froid, coupure d'environ une minute |
| `CONFIRM=oui scripts/deploy/restore.sh <sauvegarde> <espace>` | **remplace** les données (`pg_restore --clean`, back arrêté le temps de la restauration) |

Un rollback ne touche pas aux données : si une version a modifié le schéma, restaurer la sauvegarde. Les
sauvegardes contiennent des données personnelles : elles sont créées lisibles par leur seul propriétaire,
ignorées par git, et restent sur la machine qui les lance (stockage distant et planification : backlog).

### Essais faits en local (minikube, 27/11/2026)

Installation puis mise à jour avec sauvegarde ; restauration (les données reviennent à l'état sauvegardé) ; version
dont l'image n'existe pas (annulée par Helm, service et données intacts) ; version qui démarre mais échoue au test
(rollback automatique puis vérification). Ces essais utilisaient Helm 3.22 ; la CI utilise Helm 4.

### Rollback de la production entre deux versions publiées (27/11/2026)

Essai sur un cluster kind jetable d'un runner GitHub (Helm 4.3.2, run `46061833182`, workflow temporaire non
fusionné), avec les valeurs de production :

| Scénario | Résultat |
|---|---|
| installation de `0.2.2`, puis mise à niveau vers les empreintes de `0.2.4` par `deploy.sh` | sauvegarde faite, données conservées |
| `rollback.sh` vers la version précédente | images `0.2.2` rétablies, test de déploiement réussi, données écrites avant et après la montée présentes |
| `essai_reprise.sh production` : restauration, version qui ne démarre pas, version qui échoue au test | réussis, `0.2.4` en place à la fin |
| `deploy_demo.sh` (la méthode de `promote.yml`) sur cette production installée | **échec** : `namespaces "microcrm-production" already exists` |

Aucune des deux versions ne modifie le schéma de la base : un rollback après un changement de schéma n'a pas
été essayé. Le rollback du **staging** est éprouvé à chaque run avec staging (`essai_reprise.sh`).

## 5. Terraform

Terraform prépare l'environnement (espace de noms au niveau `restricted`, quota, base) puis y installe le chart. Un même
module sert sur le poste, en CI et sur EKS ; les environnements ne diffèrent que par leur fichier de valeurs : voir
[`deploy/terraform/README.md`](../deploy/terraform/README.md).

### Le même cluster sur le poste et en CI

[`deploy/local/kind.yaml`](../deploy/local/kind.yaml) décrit le cluster (Kubernetes 1.36, deux nœuds de travail comme
sur EKS). `scripts/local/cluster.sh up` le crée, sur le poste comme dans les workflows.

| Ce que le cluster du poste permet d'éprouver | Ce qu'il ne montre pas (staging EKS) |
|---|---|
| chart, modules Terraform, quota, sécurité des pods | droits IAM |
| mise à niveau, rollback, sauvegarde et restauration | volumes EBS |
| NetworkPolicy de la base | réseau d'AWS (autre CNI) |
| plusieurs instances, perte d'un pod | reprise depuis S3, ELK dans le réseau AWS |

## 6. De la candidate à la production

Les images sont construites **une seule fois**. À partir du staging, elles sont désignées par leur **empreinte**
(`sha256:…`) : les pods de staging et de production exécutent les mêmes binaires.

| Étape | Job ou workflow | Ce qui se passe |
|---|---|---|
| 1. candidate (`main`) | `candidate` | si les commits justifient une version : envoi sur GHCR des images testées et scannées, sous l'étiquette `candidate-<commit>`, et relevé de leurs empreintes |
| 2. validation | `staging` | dev puis staging déployés ; avec une candidate, le cluster tire les images depuis GHCR **par leur empreinte** |
| 3. pré-version (`main`) | `release` | **seulement si le staging a réussi** : étiquette `X.Y.Z` ajoutée aux mêmes empreintes, puis **pré-version** GitHub (tag `vX.Y.Z`, notes, chart Helm, `images-digests.env`) |
| 4. production | `promote.yml` | déclenché quand **une personne** change le statut de la pré-version en release ; déploie les empreintes de `images-digests.env`, sans rien reconstruire |

Version (`scripts/release/release.py`, tests dans `scripts/tests/test_release.py`) :

| Commits depuis le dernier tag | Version |
|---|---|
| `type!:` ou `BREAKING CHANGE:` | majeure (la mineure avant 1.0.0) |
| `feat` | mineure |
| `fix`, `perf`, `build` | correctif |
| seulement `docs`, `ci`, `test`, `chore`, `style`, `refactor` | pas de release |

### Passer une version en production

Sur la page de la release, décocher *Set as a pre-release* et cocher *Set as the latest release*, ou :

```bash
gh release edit vX.Y.Z --prerelease=false --latest
```

- Promouvoir la version **la plus récente** validée : rien n'empêche de promouvoir une pré-version plus ancienne,
  qui serait alors déployée.
- La promotion ouvre une session de la **production AWS éphémère** : [`DEPLOIEMENT_AWS.md`](DEPLOIEMENT_AWS.md),
  « Production éphémère ». La version doit avoir réussi le staging AWS.
- Si le déploiement échoue, la release **garde son statut** : l'échec est signalé par la notification. Relancer le
  workflow une fois la cause corrigée.
- Une release sans `images-digests.env` (antérieure à ce fonctionnement, ou créée à la main) n'est pas déployée.

**Première promotion : `v0.2.4`, le 27/11/2026** (run `46061528997`, réussi). La production a exécuté les deux
empreintes de `images-digests.env`, le test de déploiement a réussi.

Jusqu'au 10/12/2026, la promotion installait sur un cluster jetable (`deploy_demo.sh`), sans mise à niveau ni sauvegarde.

`scripts/release/candidate_images.sh` envoie les candidates puis ajoute l'étiquette de version ; il vérifie que l'empreinte
n'a pas changé et refuse de réattribuer une version à d'autres images. Pas d'étiquette `latest` sur les images.
Les étiquettes `candidate-*` restent sur GHCR, publiques comme les versions : leur nettoyage n'est pas automatisé.
Pour connaître la prochaine version sans rien publier : `python3 scripts/release/release.py` (écrit `release-notes.md`,
ignoré par git).

### Montées de version et rollbacks sur une production conservée (03/12/2026)

Production installée sur **minikube** (`microcrm-production` : 2 back, 2 front, PostgreSQL), images désignées par leur
empreinte. À chaque étape : empreintes en service et donnée témoin vérifiées.

| Étape (03/12, heure de Paris) | Résultat |
|---|---|
| installation de `0.9.0` (Terraform), donnée témoin écrite | réussie |
| montées en `0.10.0`, puis `0.11.0` (`deploy.sh`) | sauvegarde, mise à jour, test réussis |
| **rollback 1**, à la main (`rollback.sh`), vers `0.10.0` | réussi en 26 s, vérification comprise |
| montées en `0.11.0`, `0.12.0`, `0.12.1` | réussies |
| **rollback 2**, automatique : image du back inexistante | version refusée après 125 s (sauvegarde et attente comprises), `0.12.1` conservée |
| montée en `0.12.2` | réussie |

Les deux versions échangées ont le même schéma de base : un rollback après un changement de schéma reste non
essayé. La disponibilité pendant les mises à jour n'a pas été mesurée dans cet essai. L'état Terraform de cette
installation décrit toujours `0.9.0` : un `terraform apply` sans nouvelles valeurs reviendrait à cette version.

Le même jour, `v0.9.0` à `v0.12.2` (six versions) ont été passées en release : six `promote.yml` réussis, chacun sur un
cluster neuf.

### Montées de version et rollbacks sur la production EKS (12/12/2026)

Production ouverte depuis un poste (`scripts/aws/eks_aws.sh`), 2 back, 2 front, PostgreSQL, ELK relié. Après chaque
étape, `verify_deployment.sh` (7 contrôles) et les empreintes en service.

| Étape | Résultat |
|---|---|
| `0.19.0` installée, données reprises de la session précédente | réussie |
| montées en `0.20.0`, puis `0.21.0` (sauvegarde, mise à jour, test) | réussies, 62 s chacune |
| **rollbacks** à la main (`rollback.sh`) vers `0.20.0`, puis `0.19.0` | réussis en 29 s et 31 s |
| retour en `0.21.0` | réussi en 53 s |

Les trois versions ont le même schéma de base. La disponibilité pendant ces mises à jour n'a pas été mesurée.

## 7. Déploiement de démonstration

Le job `staging` (dev puis staging) crée ce cluster **kind** dans le runner
et lance `scripts/deploy/deploy_demo.sh` (par `scripts/ci/staging.sh`) : pour chaque
environnement, `terraform apply`, contrôle que les pods désignent les empreintes attendues quand elles sont fournies,
test de déploiement par port-forward, puis `terraform destroy`.
Sur staging, `scripts/essais/essai_reprise.sh` éprouve en plus la sauvegarde et la restauration, l'annulation d'une version
qui ne démarre pas, le rollback d'une version qui échoue au test et `rollback.sh` lancé à la main ;
`essai_reseau.sh` vérifie que le front ne joint pas la base. Sur une PR, les images du run sont
chargées dans le cluster : **le déploiement par empreinte ne s'exécute que sur `main`**.

**Ce que cela prouve, et ses limites** : le chart, le code Terraform, les images et les procédures de backup, restore
et rollback fonctionnent sur un vrai cluster Kubernetes. Mais ce cluster est **jetable**. La production, elle, est une session
éphémère sur AWS (instance EC2, ou cluster EKS à la demande) : [`DEPLOIEMENT_AWS.md`](DEPLOIEMENT_AWS.md). Il n'y a ni
domaine ni certificat public.

Rejouer en local sur un cluster de test (sans empreintes, les images doivent y être chargées) :

```bash
KUBE_CONTEXT=<contexte de test> scripts/deploy/deploy_demo.sh <version> [préfixe de registre]
```

Variables facultatives : `ENVIRONMENTS="dev staging"`, `BACK_DIGEST` et `FRONT_DIGEST` (ensemble).

### Notification

Le job `notify` écrit le résultat dans le résumé du run. Sur `main`, il ajoute un commentaire au commit (GitHub
prévient les personnes abonnées) et appelle le webhook du secret `NOTIFY_WEBHOOK_URL` s'il existe (format
`{"text": …}`). Un workflow en échec déclenche en plus la notification habituelle de GitHub.

### Fallback : livraison manuelle

**Limite** : avec *publish*, ce fallback reconstruit les images et les publie **avant** tout déploiement, sans release
ni `images-digests.env`. Il ne respecte pas la règle « staging d'abord » et ne passe pas par `promote.yml`.

| Situation | Que faire |
|---|---|
| L'automatisation n'a pas livré, GitHub Actions fonctionne | onglet *Actions*, workflow **Fallback : livraison manuelle** : version `X.Y.Z`, cocher *publish* pour construire, scanner et publier |
| GitHub Actions est indisponible | depuis un poste : `scripts/release/build_images.sh`, `scripts/release/trivy.sh image …`, `docker login ghcr.io`, `scripts/release/publish_images.sh ghcr.io/<propriétaire>/<dépôt>/ X.Y.Z`, puis `scripts/deploy/deploy.sh <env> X.Y.Z --set images.repositoryPrefix=…` |

## 8. Dans la CI

Enchaînement des jobs et workflows : [`CI.md`](CI.md). Rejouer un job sur un poste : README, « Tester la CI à la main ».

## 9. Limites connues

- Compose et Kubernetes (staging et production) utilisent PostgreSQL, séparé du back (étapes 1 à 3 du plan, 02/12). Le
  dev garde HSQLDB. Sur Kubernetes, la base est créée par le module Terraform `database` (StatefulSet à une instance,
  sans root, mot de passe généré par Terraform et monté en fichier, NetworkPolicy: seul le back de la release la
  joint), **hors de la release Helm**: un `helm rollback` ou `uninstall` ne la touche pas. **Le mot de passe est dans
  l'état Terraform** : distant et chiffré (S3) pour la production AWS, local ailleurs.
  Une seule instance de
  PostgreSQL reste un point de panne unique. **Deux instances du back** (et du front) en staging et production: mise à jour
  `RollingUpdate` sans coupure (`maxUnavailable: 0`), PodDisruptionBudget, arrêt en douceur, garde-fou du chart sur les
  connexions ((instances + 1) × pool ≤ `max_connections`). Pas d'autoscaling (HPA) : sur EKS, la charge sature d'abord le
  processeur d'un nœud (voir [`TESTS.md`](TESTS.md), « Charge ») ; des pods de plus n'auraient pas de processeur à prendre. Essayé sur minikube le 02/12 (sauvegarde, restauration, annulation, rollback).
- L'API n'a pas d'authentification (backlog) : ne pas l'exposer sur Internet en l'état.
