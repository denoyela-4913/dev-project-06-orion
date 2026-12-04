---
title: "MicroCRM (Orion), Option B : documentation de l'infrastructure et de la chaîne CI/CD"
subtitle: "Version du 04/12/2026"
lang: fr
---

> **Ce qui existe et ce qui n'existe pas.** La chaîne CI/CD et le code d'infrastructure sont en service et essayés. Il
> n'y a **pas de production hébergée** : la « production » de la chaîne est un cluster jetable, une production d'essai
> tourne sur le poste (minikube), et les ressources AWS sont créées pour un essai puis détruites. L'API n'a **pas d'authentification** : rien n'est exposé sur Internet.

**Code de l'infrastructure (sans identifiants)** : <https://github.com/denoyela-4913/dev-project-06-orion>
(dossiers `deploy/`, `.github/workflows/`, `scripts/`, fichier `Dockerfile`). Le sujet demandait GitLab ; GitHub et
GitHub Actions ont été acceptés par le mentor.

## Où trouver quoi

| Vous cherchez | Paragraphe |
|---|---|
| La **stratégie de tests automatisés** | 4 |
| Les **schémas d'architecture IaC et Cloud** | 5 |
| Le choix d'**AWS** et des **environnements** | 5.5 |
| Le **plan de sécurité** intégré à la chaîne | 6 |
| Les **releases**, le **retour arrière**, les **sauvegardes** | 7 |
| Le plan de CD et les **preuves d'exécution** | document joint à la suite : « plan de déploiement continu » |

## 1. Introduction

### 1.1 Présentation

MicroCRM est une petite application de gestion de contacts (personnes et organisations). Ce document décrit comment
elle est construite, vérifiée, livrée, déployée et surveillée.

### 1.2 Technologies principales

| Catégorie | Outil | Rôle |
|---|---|---|
| Application | Angular 22, Spring Boot 4.1 (Java 21), PostgreSQL 18 | front, API, données |
| CI/CD | GitHub Actions | tests, analyses, images, staging, versions |
| Qualité | SonarQube Cloud (trois projets), ESLint, Checkstyle, SpotBugs | analyse statique |
| Sécurité | Trivy, hadolint, Dependabot | vulnérabilités, secrets, configurations |
| Conteneurs | Docker, Docker Compose, Kubernetes, Helm, Caddy | images, exécution, HTTPS |
| Registre | GitHub Container Registry (GHCR) | images désignées par empreinte |
| Cloud | AWS : EC2, S3, CloudWatch, SNS, Budgets, Systems Manager | hébergement d'essai et sauvegardes |
| IaC | Terraform 1.17, Ansible | création des ressources, configuration de la machine |
| Mesure | pile ELK 9.5, métriques DORA, k6 | journaux, livraison, charge |

## 2. Contexte et objectifs

### 2.1 Contexte

Orion partait d'une chaîne réduite à quatre jobs (tests et builds), avec des images en `latest`, sans analyse de
sécurité, sans infrastructure décrite en code et avec une base embarquée. L'audit des sondages Dev et Ops et la veille
sont dans `docs/livrables/01_veille_audit_recommandations.md`.

### 2.2 Objectifs mesurables

| Objectif | Cible | Au 03/12 |
|---|---|---|
| Qualité | couverture d'au moins 80 % (front et back) | front 98,2 %, back 91,8 % (contrôle du projet) |
| Sécurité | aucune vulnérabilité critique ou haute corrigeable livrée | contrôle `scan` bloquant |
| Reproductibilité | on déploie les binaires testés, désignés par empreinte | en place |
| Disponibilité | mise à jour et perte d'un pod sans requête échouée | vérifié en Kubernetes |
| Reprise | sauvegarde et restauration essayées | `pg_dump`/`pg_restore`, sur Kubernetes et AWS |

## 3. Workflow de branches

### 3.1 Modèle choisi

**GitHub Flow** (une branche principale, des branches courtes) : un seul développeur, des livraisons fréquentes, pas de
versions maintenues en parallèle. Git Flow ajouterait des branches sans usage ici.

### 3.2 Structure et fusion

```text
main ──●────────●────────●──────▶   toujours livrable ; une version peut en sortir
        \      /  \      /
         ●────●    ●────●           ci/…, front/…, back/…, docs/…  (courtes, une PR)
```

- Fusion par **rebase** (historique linéaire), branche supprimée ensuite ; ni push forcé ni réécriture.
- La PR s'ouvre quand la CI de la branche est verte. Une branche qui ne touche que la documentation ne lance pas la CI.
- **Limites** : aucune approbation n'est exigée (un seul développeur) et **`main` n'est pas protégée** : ces règles sont
  suivies, pas imposées par GitHub.

### 3.3 Nommage

Branches : `<domaine>/<sujet>` (`front/`, `back/`, `ci/`, `docs/`, `build/`). Commits : *conventional commits*
(`feat`, `fix`, `build`, `ci`, `docs`, `test`…), car la version est calculée à partir d'eux (§ 7.3).

## 4. Stratégie de tests automatisés

### 4.1 Types de tests

| Type | Outil | Job et déclenchement | Cible |
|---|---|---|---|
| Unitaires | Vitest (front), JUnit (back) | `test-front`, `test-back` : chaque push de code | couverture ≥ 80 % |
| Intégration et API | MockMvc, `@SpringBootTest` | `test-back` | scénarios du front |
| Base de données | Testcontainers, Flyway | `test-postgres` | schéma validé sur un vrai PostgreSQL |
| Bout en bout | Playwright | `e2e`, sur les images | un test par parcours |
| Déploiement | `smoke_test.sh`, `check_logs.sh` | `compose-test`, `staging` | santé, écriture, journaux |
| Secours | `test_recovery.sh`, `test_replicas.sh` | `staging` (PR et `main`) | restauration, retour arrière, perte d'un pod |
| Infrastructure | `terraform test`, `helm lint`, `ansible-lint`, ShellCheck | `infra-check` | garde-fous |
| Sécurité | Trivy, SonarQube Cloud | `scan`, `sonar-*` | voir § 6 |
| Performance | k6 | **à la main** (`scripts/test_charge.sh`) | pas de seuil en CI |

### 4.2 Intégration dans le pipeline

Le fichier est `.github/workflows/ci.yml` (le `.gitlab-ci.yml` d'origine est conservé pour mémoire). Il se déclenche
à chaque push hors documentation, sur les PR et à la main. Chaque job rejouable lance le script de même nom dans
`scripts/ci/`, ce qui permet de le rejouer sur un poste (`scripts/ci_local.sh <job>`). Les jobs Sonar tournent sur les
PR et `main` ; `staging` sur les PR et `main` ; `candidate` et `release` sur `main` seulement.

### 4.3 Quality Gate SonarQube Cloud

Un projet par partie (front, back, infrastructure). Conditions, sur le **code nouveau** :

| Critère | Seuil |
|---|---|
| Notes de fiabilité, de sécurité, de maintenabilité | A |
| Couverture (front et back) | ≥ 80 % |
| Duplication | ≤ 3 % |
| Points sensibles de sécurité relus | 100 % |

**En cas d'échec** : le Quality Gate est **bloquant** dans la CI (depuis le 04/12/2026). Chaque scan attend son
résultat et échoue avec lui : les images ne sont pas construites et rien n'est publié. `main` n'étant pas protégée,
une PR en échec reste fusionnable : la règle suivie est de ne pas la fusionner, ni une PR qui ajoute un signalement.
Les seuils de couverture du job `coverage` sont bloquants eux aussi.

## 5. Architecture IaC et Cloud

### 5.1 Vue d'ensemble

Application en trois couches (front, API, base), chacune dans son conteneur. Deux cibles décrites en code :

- **Kubernetes** (n'importe quel cluster existant) : Helm pour l'application, Terraform pour l'espace de noms, le
  quota et la base ; deux instances du front et du back en staging et production.
- **AWS** : une instance EC2 qui exécute les fichiers Docker Compose de production, des sauvegardes sur S3, des alarmes
  et un budget. Pas de répartiteur de charge, pas de seconde zone, base sur l'instance : **un point de panne unique**,
  choisi pour le coût.

### 5.2 Schémas

#### 5.2.1 Infrastructure cloud et intégration DevOps

![Infrastructure AWS (région de Stockholm) et son lien avec la chaîne CI/CD](architecture_cloud.svg){.schema}

La CI **ne déploie pas** sur AWS : elle publie les images et leurs empreintes. L'opérateur les reporte dans les
variables Terraform, puis crée les ressources depuis son poste ; aucun identifiant AWS n'est confié à GitHub. La
configuration de la machine est faite par le script de premier démarrage, ou par Ansible (`ansible-pull`, qui tire le
dépôt depuis l'instance).

#### 5.2.2 Pipeline CI/CD

![Étapes du pipeline, du push à la production](../schema_pipeline_ci_cd.png){.schema}

### 5.3 Environnements

| Environnement | Origine | Type de déploiement | Accès | Particularités |
|---|---|---|---|---|
| Développement | toute branche | Compose ou Helm, sur le poste ; kind en CI | `http://localhost:4280` | une instance, base en mémoire |
| Staging | PR et `main` | Terraform et Helm (kind, jetable) ; Compose ou minikube sur le poste | `https://localhost:4443` en Compose | identique à la production, PostgreSQL |
| Production (chaîne) | release GitHub | `promote.yml` : Terraform et Helm sur kind **jetable** | aucun accès permanent | mêmes empreintes que le staging ; installe, ne met pas à niveau |
| Production d'essai (poste) | version choisie | Terraform, puis `deploy.sh` sur minikube | port-forward | conservée ; montées de version et retours arrière essayés le 03/12 |
| Production (AWS, essai) | pré-version choisie | Terraform, puis Compose sur EC2 | tunnel Session Manager, `https://localhost:4443` | créée puis détruite |

`scripts/check_parity.sh` fait échouer la CI si le staging et la production divergent (Helm, Terraform, Compose).

### 5.4 Structure du code IaC

```text
Dockerfile                  images front (Caddy) et back (JRE 21)
deploy/compose/             socle, variante dev, variante durcie (staging et production), env/
deploy/helm/microcrm/       chart ; values.yaml, values-prodlike.yaml, un fichier par environnement
deploy/terraform/modules/   platform (espace de noms, quota), database (PostgreSQL), microcrm (release Helm)
deploy/terraform/environments/{dev,staging,production}/    un dossier et un état par environnement
deploy/terraform/aws/       réseau, instance, S3, alarmes, budget ; tests/ (fournisseur simulé)
deploy/ansible/             application.yml (docker, aws_cli, microcrm, sauvegarde, durcissement), elk.yml
deploy/elk/                 Elasticsearch, Logstash, Kibana, Filebeat
```

### 5.5 Choix du fournisseur et des environnements

**AWS plutôt qu'Azure.** Le compte existait déjà, en formule gratuite. Surtout, l'application demande environ 2 Gio
(back plafonné à 1 Gio, front à 128 Mio, plus PostgreSQL) : l'offre gratuite d'AWS inclut la `t3.small` (2 Gio), alors
que les machines gratuites d'Azure (`B1s`, `B2ats v2`, `B2pts v2`) ont 1 Gio, la dernière en Arm quand les images sont
`amd64`. Azure n'a pas été essayé et conviendrait avec une machine payante. Détail et sources :
`docs/CHOIX_TECHNIQUES.md`.

| Environnement | Outil | Ce qu'il vérifie |
|---|---|---|
| dev | lancement direct, puis Compose avant de pousser ; minikube si le chart change | le code, puis les images |
| staging | cluster kind jetable de la CI ; Compose sur le poste | le déploiement et les secours |
| production | AWS (EC2, Compose) pour un essai ; minikube pour les montées de version | le service hors du poste, le retour arrière |

La production AWS utilise Compose, le staging de la CI surtout Kubernetes : les images sont les mêmes (empreintes) et
le job `compose-test` vérifie aussi les trois environnements Compose, mais deux chemins de déploiement restent à
maintenir.

## 6. Sécurité et qualité du code

### 6.1 Approche DevSecOps

Les contrôles sont dans le dépôt et tournent avant la fusion : analyse statique, dépendances, images, secrets et
configurations. Les versions sont figées (verrous, images et actions épinglées par empreinte).

### 6.2 Outils

| Outil | Analyse | Vérifie | Bloquant |
|---|---|---|---|
| SonarQube Cloud, SpotBugs | SAST | bugs, vulnérabilités, points sensibles | Sonar non, SpotBugs oui |
| ESLint, Checkstyle, hadolint, ShellCheck | lint | TypeScript, Java, Dockerfile, scripts | oui |
| Trivy `repo` | SCA | verrous npm et Gradle, configurations | oui : critique ou haute corrigeable |
| Trivy `image` | images | paquets et JAR des images | idem |
| Trivy `repo` | secrets | secrets écrits dans le dépôt | oui |
| Rescan du lundi (`security-scan.yml`) | SCA et images | vulnérabilités publiées depuis | échec notifié |
| Dependabot | mises à jour | actions GitHub, correctifs d'images | PR à relire |

Exceptions acceptées, chacune justifiée : `.trivyignore.yaml` (module AWS), `# NOSONAR` commentés, et
`docs/SECURITE.md`.

### 6.3 Gestion des secrets

| Secret | Où | Rotation |
|---|---|---|
| `SONAR_TOKEN`, `NOTIFY_WEBHOOK_URL` | secrets GitHub Actions | à la main |
| Jeton de publication des images | jeton temporaire du workflow, droits par job | à chaque exécution |
| Mot de passe de la base (Compose, AWS) | fichier créé sur la machine, monté comme secret Compose | aucune |
| Mot de passe de la base (Kubernetes) | généré par Terraform, Secret monté en fichier ; **présent dans l'état Terraform** | aucune |
| Mots de passe et certificats ELK | créés sur la machine (`scripts/elk.sh init`), hors Git | certificats : 397 jours |
| Identifiants AWS | session temporaire sur le poste (`aws login`) | expire d'elle-même |

**Aucune politique de rotation n'est en place** pour la base : à définir avant de vraies données, avec un coffre (AWS
Secrets Manager) et un état Terraform distant et chiffré. Les images GHCR sont publiques et ne contiennent aucun
secret ; les jobs Sonar d'une PR Dependabot n'ont pas de jeton et échouent.

### 6.4 Traitement des vulnérabilités

Détection (CI, rescan hebdomadaire, Sonar) → évaluation (gravité, correctif disponible, exposition) → branche et
correctif avec un test → CI → fusion → nouvelle pré-version (`fix`, `build`) → promotion à la main.

| Gravité | Délai **proposé** (non mesuré, non contractuel) |
|---|---|
| Critique | 24 h |
| Haute | 3 jours ouvrés ; la CI bloque déjà toute livraison |
| Moyenne | 30 jours |
| Basse | à la mise à jour suivante |

## 7. Releases et retour arrière

### 7.1 Stratégie de déploiement

**Rolling update** sans indisponibilité (`maxUnavailable: 0`, PodDisruptionBudget, arrêt en douceur) en Kubernetes :
deux instances suffisent, sans doubler les ressources comme le ferait un blue-green, ni exiger le routage progressif
d'un canary. Sur AWS (Compose, une instance), la mise à jour entraîne une courte coupure.

### 7.2 Pipeline de release

1. `candidate` : si les commits le justifient, les images testées et scannées partent sur GHCR, leurs empreintes sont
   relevées.
2. `staging` : le cluster tire ces empreintes ; tests de déploiement et de secours.
3. `release` : **seulement si le staging réussit**, étiquette de version et pré-version GitHub (notes, chart,
   `images-digests.env`).
4. `notify` : résumé du run, commentaire du commit, webhook s'il est configuré.
5. Une personne passe la pré-version en release : `promote.yml` déploie les mêmes empreintes.

### 7.3 Versioning

Semantic Versioning, calculé par `scripts/release.py` : `type!` ou `BREAKING CHANGE` → majeure (mineure avant 1.0.0) ;
`feat` → mineure ; `fix`, `perf`, `build` → correctif ; autres types seuls → pas de version.

### 7.4 Retour arrière

| Cible | Déclencheur | Moyen | Vérification |
|---|---|---|---|
| Kubernetes, pods jamais prêts | automatique | Helm `atomic` | état précédent conservé |
| Kubernetes, test de santé en échec | automatique avec `deploy.sh` | `helm rollback` | test de déploiement |
| Kubernetes, à la main | décision | `scripts/rollback.sh <espace>` | test de déploiement |
| AWS | automatique si les images ne démarrent pas | `microcrm deploy` | conteneurs « healthy » ; essayé le 03/12 (5 s) |
| Données | décision | `scripts/restore.sh` ou `microcrm restore` | lecture des données |

Essayé le 03/12 sur la production d'essai : retour à la main en 26 s ; version à image inexistante annulée
automatiquement après 125 s, donnée témoin conservée (`docs/DEPLOIEMENT.md`).

Un retour arrière ne touche pas aux données : si la version a changé le schéma, il faut restaurer la sauvegarde (cas
**non essayé**). `promote.yml` ne fait ni sauvegarde ni retour arrière après un test en échec.

### 7.5 Scripts d'automatisation

| Script (dans `scripts/` sauf mention) | Langage | Objectif |
|---|---|---|
| `deploy.sh` | Bash | sauvegarde, Helm, test, retour arrière |
| `rollback.sh`, `backup.sh`, `restore.sh` | Bash | secours en Kubernetes |
| `deploy/terraform/aws/files/microcrm.sh` | Bash | sauvegarde, restauration, déploiement sur AWS |
| `release.py` | Python | version et notes |
| `candidate_images.sh`, `publish_images.sh` | Bash | livraison sur GHCR |
| `notify.sh` | Bash | notification |
| `ci_local.sh`, `ci/<job>.sh` | Bash | rejouer la CI |
| `test_charge.sh`, `mesurer_chauffe.sh` | Bash, k6 | mesures de performance |
| `dora_collect.py` | Python | métriques DORA |

Paramètres de chacun : `README.md`, « Référence des scripts », et l'en-tête du fichier.

### 7.6 Sauvegardes

| Élément | Fréquence | Rétention | Emplacement |
|---|---|---|---|
| Base sur AWS | chaque jour à 02 h UTC, et avant chaque déploiement | 30 jours, versions comprises | S3 chiffré et versionné |
| Base en Kubernetes | avant chaque `deploy.sh` en staging et production | non gérée | machine qui lance la commande |
| Configuration et infrastructure | à chaque commit | illimitée | dépôt Git |
| État Terraform | non sauvegardé | – | poste (**à déporter**) |

| Objectif | Valeur | Statut |
|---|---|---|
| RPO (perte de données admise) | 24 h sur AWS | découle de la fréquence quotidienne ; la minuterie n'a pas été observée en service |
| RTO (délai de reprise) | 1 h **proposé** | mesuré par étapes le 03/12 : redémarrage moins d'une minute, restauration 19 s ; reconstruction complète non chronométrée |

### 7.7 Surveillance et alertes

| Moyen | Suit | Alerte |
|---|---|---|
| Sondes `/healthz`, `/actuator/health/*` | santé de chaque conteneur | redémarrage par Docker ou Kubernetes |
| Pile ELK (staging) | journaux, latence, erreurs, sécurité, DORA | **aucune** ; seuils proposés dans `docs/ELK_DIMENSIONNEMENT.md` |
| CloudWatch (AWS) | état du système et de l'instance (2 ou 3 min), processeur > 80 % pendant 15 min | courriel par SNS ; récupération ou redémarrage |
| AWS Budgets | dépense avant crédits : 50 % atteints, ou prévision à 100 % | courriel |
| GitHub | échec d'un workflow | notification, webhook facultatif |

**Non vérifié** : la réception des courriels (le 03/12, l'action SNS d'une alarme forcée a été exécutée, abonnement non
confirmé), le déclenchement naturel des alarmes et du budget. La mémoire et le disque de l'instance ne sont pas
surveillés (agent CloudWatch absent). ELK n'est pas déployé sur le cloud.

## 8. Annexes

| Sujet | Document du dépôt |
|---|---|
| Installation et commandes | `README.md` |
| Déploiement, Kubernetes, versions | `docs/DEPLOIEMENT.md`, `deploy/terraform/README.md` |
| AWS : procédure et coûts (environ 22 USD par mois allumé, estimation) | `docs/AWS.md` |
| Ansible | `docs/ANSIBLE.md` |
| Tests, sécurité | `docs/TESTS.md`, `docs/SECURITE.md` |
| ELK, DORA, charge | `docs/ELK.md`, `docs/DORA.md`, `docs/charge/README.md` |
| Plan de déploiement continu | `docs/livrables/documentation/plan_cd.pdf` |
| Rapport de performance et de sécurité | `docs/livrables/rapport_performance/rapport_performance.pdf` |
