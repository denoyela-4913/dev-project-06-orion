# Sécurité : contrôles et règles

Ce que la CI contrôle et ce que l'équipe doit respecter. L'audit daté et la liste des risques connus sont tenus à part.

## Contrôles en place

| Contrôle | Où | Bloquant |
|---|---|---|
| Dépendances (verrous npm et Gradle), secrets, configurations | job `scan` (`scripts/release/trivy.sh repo`) | oui : critique ou haute avec correctif |
| Images `front`, `back` | job `scan` (`scripts/release/trivy.sh image …`) | oui : critique ou haute avec correctif |
| Rescan hebdomadaire (lundi) et à la demande | workflow `Scan de sécurité` | échec notifié par GitHub |
| Analyse statique (bugs, vulnérabilités, hotspots) | SonarQube Cloud, trois projets | oui : Quality Gate en échec |
| Bugs et style du Java | SpotBugs et Checkstyle (`./gradlew check`, job `test-back`), résultats importés dans Sonar | oui |
| TypeScript, templates, Dockerfile | job `lint` (ESLint, hadolint) | oui |
| Versions figées | verrous, images et actions épinglées par SHA ou digest, Dependabot | – |
| Droits de la CI | écriture réservée aux jobs `candidate` (registre), `release` (dépôt, registre), `notify` et au passage en production (commentaire), et à la livraison manuelle (registre) | – |
| Conteneurs | utilisateur non root, aucune capacité Linux, lecture seule en staging, production et Kubernetes ; niveau « restricted » imposé par Terraform | – |

En local : `scripts/release/trivy.sh repo` et `scripts/release/trivy.sh image <image>…` (Docker suffit).

## Pourquoi l'image de Trivy et pas son action GitHub

En mars 2026, la chaîne de publication de Trivy a été compromise : un binaire et des tags de ses actions GitHub ont
été remplacés par du code qui volait les secrets des pipelines
([avis de l'éditeur](https://github.com/aquasecurity/trivy/security/advisories/GHSA-69fq-xp46-6x23),
[analyse de Microsoft](https://www.microsoft.com/en-us/security/blog/2026/03/24/detecting-investigating-defending-against-trivy-supply-chain-compromise/)).
La CI n'utilise donc que l'image officielle **0.76.2** (05/11/2026, release immuable), épinglée par **digest** dans
`scripts/release/trivy.sh`. Un digest ne peut pas être déplacé. Le scan des images donne à Trivy l'accès au Docker du
runner : le job qui le lance n'a aucun secret ni droit d'écriture.

## À savoir avant d'exposer l'application

L'API n'a **pas d'authentification** : ne l'exposer ni sur Internet ni sur un réseau partagé. Les déploiements AWS passent par un tunnel Session Manager pour cette raison. Les journaux contiennent des données personnelles : voir « Journaux » dans `DEPLOIEMENT.md`.
