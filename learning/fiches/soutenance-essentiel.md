# Soutenance : l'essentiel à savoir par cœur

## Le projet en trois phrases

> Orion livre une petite application de gestion de contacts (MicroCRM) avec une chaîne presque entièrement manuelle.
> J'ai mis en place une chaîne qui teste, analyse, construit **une seule fois**, déploie sur un environnement d'essai
> puis publie une version.
> L'infrastructure est décrite en code, supervisée, sauvegardée, et essayée jusque sur AWS ; il reste à l'héberger
> durablement et à protéger l'API.

## Avant et après

| Sujet | Au départ | Aujourd'hui |
|---|---|---|
| Pipeline | 4 jobs, images `latest` | 17 jobs, images désignées par empreinte, versions publiées |
| Défauts SonarQube (bugs, vulnérabilités, code) | 24 / 6 / 9 | 0 / 0 / 0 sur trois projets (6 exceptions justifiées) |
| Couverture (Sonar) | 37,1 % | front 96,3 %, back 91,9 % |
| Base | embarquée (HSQLDB), une instance | PostgreSQL sauvegardé ; 2 instances du back sur Kubernetes |
| Infrastructure | rien en code | Compose, Helm, Terraform, Ansible |
| Supervision | rien | ELK, trois tableaux de bord, DORA, tests de charge |

La CI est **plus longue** qu'au départ (environ 108 s, puis 12 à 13 min) : elle vérifie et déploie bien plus.

## L'architecture

```text
Navigateur ──> Caddy (front Angular) ──/api──> Spring Boot (back) ──> PostgreSQL
GitHub ──> Actions ──> images sur GHCR ──> staging (cluster kind) ──> version ──> promotion
Journaux ──> Filebeat ──> Logstash ──> Elasticsearch ──> Kibana
```

**Versions** : Angular 22, Spring Boot 4.1, Java 21, Node 24, Gradle 9.9, PostgreSQL 18, ELK 9.5, Alpine 3.24.

## Le pipeline, dans l'ordre

1. **Contrôles rapides** : ESLint, hadolint, vérification de l'infrastructure.
2. **Tests** : front (Vitest), back (JUnit, Checkstyle, SpotBugs), back sur un vrai PostgreSQL.
3. **Qualité** : seuils de couverture à 80 % (bloquants), SonarQube Cloud (Quality Gates bloquants) sur les PR et `main`.
4. **Images**, puis test de la pile Compose, bout en bout (Playwright) et scan (Trivy).
5. **Staging** sur un cluster jetable : installation, sauvegarde, restauration, retour arrière, panne d'un pod.
6. **Version** : numéro calculé d'après les messages de commit, publiée en pré-version.
7. **Production** : un geste humain ; rien n'est reconstruit.

**Règle des versions** : `feat` augmente le numéro mineur ; `fix`, `perf`, `build` le correctif ; le reste ne publie
rien.

## Les choix techniques et leur justification

| Choix | Pourquoi | Écarté, et pourquoi |
|---|---|---|
| **Option locale** (Docker, minikube, kind), complétée par AWS | gratuit, reproductible, sans risque de facture ; le cloud pour l'étape qui l'exige | tout sur le cloud : coût permanent sans utilisateurs |
| **GitHub Actions** (accord du mentor) | dépôt déjà sur GitHub, environnement cohérent | GitLab CI, demandé par le sujet |
| **GHCR** (registre d'images) | jeton du pipeline, rien à exploiter | Harbor, Nexus : injoignables par des runners hébergés, un service de plus à maintenir |
| **GitHub Flow**, fusion en rebase, commits conventionnels | historique linéaire, version calculée | GitFlow : branches inutiles pour un seul développeur |
| **SonarQube Cloud** | imposé (SonarQube), gratuit pour du code public | serveur à héberger |
| **Trivy** par son image, épinglée par empreinte | sa chaîne de publication a été compromise en mars 2026 (`docs/SECURITE.md`) | l'action GitHub de Trivy |
| **Vitest** au lieu de Karma | Karma est déprécié | rester sur Karma |
| **Caddy** devant le front | HTTPS automatique, un seul fichier, journaux JSON | nginx (comparaison écrite à compléter) |
| **PostgreSQL** et Flyway | base séparée, donc plusieurs instances du back | HSQLDB dans le processus |
| **Kubernetes et Helm**, et Compose | mise à jour sans coupure, retour arrière ; Compose pour une machine seule | Compose seul |
| **Terraform** puis **Ansible** | Terraform crée les ressources, Ansible configure la machine | scripts manuels |
| **AWS** | compte existant ; `t3.small` (2 Gio) dans l'offre gratuite | Azure : machines gratuites de 1 Gio ; non essayé |
| **EC2 avec Compose** sur AWS | environ 22 USD par mois (estimation) | Kubernetes managé : bien plus cher |
| **Session Manager**, aucun port entrant | pas de SSH ni de clé ; l'API n'est pas protégée | exposer l'application |
| **ELK** | demandé ; journaux et tableaux de bord au même endroit | Grafana et Prometheus |

## La conteneurisation, justifiée

| Élément | Pourquoi |
|---|---|
| Construction en plusieurs étapes | l'image finale ne contient pas les outils de construction |
| Alpine | image petite, moins de paquets vulnérables |
| Utilisateur non root, identifiant fixe | limite les dégâts d'une intrusion |
| Images de base épinglées par empreinte | construction reproductible, pas de remplacement silencieux |
| `npm ci --ignore-scripts` | aucun script d'une dépendance exécuté à l'installation |
| Une image par rôle (front, back) | cycles et montées en charge indépendants |

## Les chiffres

| Mesure | Valeur |
|---|---|
| Fréquence de mise en production | 1,22 par jour (7 déploiements) |
| Délai de livraison en production (médiane) | 48,66 h ; en staging 0,81 h |
| Taux d'échec des changements | 0 % en production, 3,2 % en staging |
| Temps de rétablissement | non mesurable : aucun incident déclaré |
| Charge sur AWS (`t3.small`) | sature vers 380 à 390 requêtes/s, sans échec |
| Charge sur minikube | 1 454 requêtes/s sans saturation atteinte |
| AWS : premier démarrage / sauvegarde / restauration | 94 s / 3 s / 19 s |
| Retour arrière sur la production d'essai | 26 s à la main ; version refusée en 125 s en automatique |

**Toujours dire** que ces mesures viennent d'environnements d'essai, sans utilisateurs réels.

## Les sigles

**CI** intégration continue · **CD** livraison ou déploiement continu · **IaC** infrastructure en code ·
**DORA** DevOps Research and Assessment · **ELK** Elasticsearch, Logstash, Kibana · **SAST** analyse statique de
sécurité · **GHCR** GitHub Container Registry · **HPA** Horizontal Pod Autoscaler · **EC2** machine virtuelle d'AWS ·
**S3** stockage d'objets d'AWS · **SSM** Systems Manager · **SNS** service de notification · **RTO** durée maximale
d'interruption acceptée · **RPO** quantité maximale de données qu'on accepte de perdre.

## Dans Orion

`README.md`, `docs/suivi/`, `.github/workflows/`, `deploy/`, `docs/livrables/`.
