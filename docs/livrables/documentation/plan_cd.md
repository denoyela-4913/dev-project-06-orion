---
title: "MicroCRM (Orion) : plan de déploiement continu"
subtitle: "Version du 03/12/2026"
lang: fr
---

> Les détails de la chaîne CI/CD et les schémas sont dans la documentation d'infrastructure. Ce plan suit le modèle
> fourni ; il dit pour chaque point ce qui est **fait** et ce qui est **prévu**.

## 1. Architecture de l'infrastructure en code

### 1.1 Objectifs

Recréer chaque environnement à partir du dépôt, sans geste non écrit ; déployer exactement les images validées ;
pouvoir tout détruire sans reste.

### 1.2 Contexte

Une application à trois couches, un seul développeur, aucun hébergement permanent ni budget d'exploitation. Les choix
privilégient la simplicité et le coût nul au repos.

### 1.3 Composants

#### 1.3.1 Orchestration

**Kubernetes** (kind en CI, minikube sur le poste) avec **Helm** ; **Docker Compose** pour une machine seule (poste,
EC2) ; **GitHub Actions** pour enchaîner les étapes.

#### 1.3.2 Gestion de configuration

**Ansible** configure la machine (`ansible-pull`, sans SSH) : Docker, fichiers Compose, outil d'exploitation,
sauvegarde, mises à jour de sécurité. Les valeurs des environnements sont dans les fichiers Helm, Compose et Terraform.

#### 1.3.3 Approvisionnement

**Terraform** : espaces de noms, quotas, base et release sur Kubernetes ; réseau, instance, droits, S3, alarmes et
budget sur AWS.

#### 1.3.4 Interaction des composants

La CI construit et publie les images → Terraform prépare la cible → Helm (Kubernetes) ou Compose (EC2) exécute les
images désignées par empreinte → Ansible maintient la configuration de la machine → les scripts testent, sauvegardent
et reviennent en arrière.

### 1.4 Fiabilité

| Mesure | État |
|---|---|
| Deux instances du front et du back, mise à jour sans coupure, PodDisruptionBudget | fait (Kubernetes), essayé |
| Sondes de santé et redémarrage automatique | fait |
| Retour arrière après un déploiement raté | fait (Helm, `deploy.sh`) |
| Récupération et redémarrage de l'instance EC2 sur panne | configuré, **non déclenché** |
| Base redondante, seconde zone, répartiteur de charge | **non fait** : une base unique, point de panne |

### 1.5 Réseau

- **AWS** : VPC dédié, un sous-réseau public, **aucune règle entrante**, sortie limitée aux ports 80 et 443. Accès par
  tunnel Session Manager, sans SSH ni clé, sans VPN. L'application n'écoute que sur `127.0.0.1`.
- **Kubernetes** : NetworkPolicy, le back n'est joignable que par le front, la base que par le back.
- **Compose** : réseau interne `data` sans sortie pour la base.

### 1.6 Serveurs

Une instance EC2 `t3.small`, Ubuntu 24.04 LTS, disque chiffré, métadonnées protégées (IMDSv2, un seul saut).
Configurée au premier démarrage ou par Ansible, mises à jour de sécurité automatiques. Mise à niveau de l'application
par `microcrm deploy`, **jamais** par recréation de l'instance (les données sont sur son disque).

### 1.7 Stockage des données

PostgreSQL 18 sur un volume (Kubernetes : 5 Gi ; EC2 : disque de 20 Go chiffré). Sauvegardes `pg_dump` sur S3 chiffré,
versionné, 30 jours ; l'instance peut déposer et relire, pas supprimer. Prévu : conserver les données sur un volume
séparé si un hébergement devient durable (piste détaillée dans `docs/BACKLOG.md`).

## 2. Conteneurisation

### 2.1 Adéquation

**Pour** : même binaire du test à la production, utilisateur non root, lecture seule, démarrage rapide. **Contre** :
une chaîne d'images à maintenir (vulnérabilités des paquets de base : plusieurs corrections déjà faites) ; la base en
conteneur demande de soigner volume et sauvegarde.

### 2.2 Couches

| Couche | Contenu |
|---|---|
| Application | images `front` (Caddy, Angular) et `back` (JRE 21, JAR) ; base PostgreSQL officielle |
| Réseau | Caddy termine HTTPS et relaie `/api` ; Ingress et NetworkPolicy en Kubernetes |
| Stockage | volume de la base ; volumes des certificats de Caddy |

### 2.3 Plan de migration

#### 2.3.1 Étapes

| Étape | Description | Livrables | État |
|---|---|---|---|
| 1. Images | un Dockerfile, deux images non root | `Dockerfile` | fait |
| 2. Compose | dev, staging, production | `deploy/compose/` | fait |
| 3. Orchestration | chart Helm, Terraform | `deploy/helm/`, `deploy/terraform/` | fait |
| 4. Base séparée | PostgreSQL, Flyway, sauvegarde | module `database`, migrations | fait |
| 5. Cloud | AWS, sauvegardes S3, alarmes | `deploy/terraform/aws/`, `deploy/ansible/` | essayé, non permanent |
| 6. Hébergement durable | domaine, certificat public, authentification, état distant | – | **prévu** |

Responsable de toutes les étapes : l'ingénieur DevOps du projet (seul).

#### 2.3.2 Outils

Docker et BuildKit, Docker Compose, hadolint, Trivy, Helm, kind, minikube, Terraform, Ansible.

#### 2.3.3 Ressources

Un ingénieur ; runners GitHub (gratuits pour un dépôt public) ; un poste de 8 cœurs et 7 Gio ; un compte AWS, environ
22 USD par mois si l'instance reste allumée (estimation), moins d'1 USD pour un essai de quelques heures (estimation).

## 3. Orchestration des conteneurs

### 3.1 Configuration des clusters

Clusters **jetables** : kind (CI), minikube (poste). Espace de noms au niveau de sécurité `restricted`, quota et
limites par défaut posés par le module `platform`. Aucun cluster permanent ni managé.

### 3.2 Déploiement

`terraform apply` (ou `scripts/deploy.sh`), stratégie *rolling update*, annulation automatique par Helm, test de
déploiement. Voir la documentation d'infrastructure, § 7.

### 3.3 Scalabilité

Deux instances fixes du front et du back. Le chart refuse une configuration dont les connexions dépasseraient la limite
de la base. **Pas d'autoscaling (HPA)** : la requête CPU du back (250m) est trop basse ; la relever (500m proposé),
puis essayer un HPA sous charge. Mesures : une instance AWS t3.small sature vers 380 requêtes par seconde ; jusqu'à
1 454 sans échec sur minikube, sans saturation
atteinte.

### 3.4 Mises à jour

Applications : nouvelle empreinte, remplacement progressif sans coupure. Composants : Dependabot (actions, correctifs
d'images), montées de version majeures planifiées une à une, versions maintenues au-delà de 05/2027.

### 3.5 Sécurité

Non root, aucune capacité Linux, système de fichiers en lecture seule, mémoire limitée, secrets montés en fichiers,
NetworkPolicy, images scannées et épinglées. Prévu : authentification de l'API, rotation des secrets.

## 4. Déploiement de l'infrastructure

### 4.1 Environnements éphémères

La CI crée un cluster kind, déploie dev puis staging, teste, puis **détruit** tout (`scripts/deploy_demo.sh`). Les
essais AWS suivent la même règle : `terraform apply`, essais, `terraform destroy`, vérification qu'il ne reste rien.

### 4.2 Configurations

Un socle commun et un fichier par environnement ; staging et production partagent le même fichier de réglages, et la
CI vérifie leur parité.

### 4.3 Gestion de l'infrastructure

Toute évolution passe par une branche, une PR et `infra-check` (formats, validation, tests Terraform à fournisseur
simulé, `ansible-lint`, `helm lint`). L'état Terraform est **local** : à rendre distant, chiffré et verrouillé avant
tout hébergement partagé. Détection des écarts par `terraform plan`, à la main.

### 4.4 Surveillance

ELK (journaux, latence, erreurs, sécurité), sondes de santé, alarmes CloudWatch et budget sur AWS. Prévu : alertes sur
les erreurs 5xx, le disque et l'arrêt de l'ingestion ; sonde de disponibilité extérieure ; métriques processeur et
mémoire.

### 4.5 Évaluation des performances

Tests de charge k6 rejouables (`scripts/test_charge.sh`, `scripts/mesurer_chauffe.sh`), temps de réponse lus dans ELK,
métriques DORA. Résultats : rapport de performance. Prévu : point de rupture avec un injecteur séparé, charge en
écriture.

## 5. Preuves d'exécution de la chaîne de CD

Captures du dépôt public, prises le 03/12/2026. À lire dans l'ordre : la chaîne s'exécute, publie une version, puis
une personne la passe en production.

![**1. La chaîne complète sur `main`** : 17 jobs réussis, du contrôle du code au staging puis à la version.](../../soutenance/captures/ci-main.png){.schema}

![**2. Les versions publiées** : une pré-version attend, la précédente est en production (« Latest »).](../../soutenance/captures/releases.png){.schema}

![**3. Le passage en production** de la `v0.12.2`, déclenché par une personne, sans reconstruire les images.](../../soutenance/captures/mise-en-production.png){.schema}
