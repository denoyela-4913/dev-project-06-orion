---
title: "MicroCRM (Orion) : rapport de performance et de sécurité"
subtitle: "Version préliminaire du 01/12/2026"
lang: fr
---

> **Début de rapport**, rédigé à la fin de l'étape « monitoring ». Il sera complété à la finalisation. Les graphiques
> d'application reposent sur un **trafic d'essai** et des essais automatisés : il n'y a pas d'utilisateurs réels.

## 1. Synthèse du projet

MicroCRM (front Angular servi par Caddy, back Java Spring Boot) dispose d'une chaîne CI/CD sur GitHub Actions
(acceptée par le mentor à la place de GitLab CI) : tests, couverture, SonarQube Cloud, analyse de sécurité, images,
déploiement vérifié sur un cluster Kubernetes jetable, versions publiées. Le monitoring ajouté : journaux structurés,
pile ELK 9.5.7 (Elasticsearch, Logstash, Kibana, Filebeat) avec TLS et droits par usage, trois tableaux de bord et la
collecte des métriques DORA. Avancement par étape : `docs/suivi/`.

## 2. Métriques DORA

Calculées à partir de l'historique réel de GitHub (collecte du 01/12 ; définitions : `docs/DORA.md`).

| Métrique | Production | Staging |
|---|---|---|
| Déploiements observés (tous réussis) | 1 | 14 |
| **Fréquence de déploiement** | non mesurable (un seul) | 3,77 par jour sur 3,71 jours |
| **Délai de livraison** (médiane) | 1,27 h (6 commits) | 0,52 h (62 commits) |
| **Taux d'échec des changements** | 0 % (0 sur 1) | 0 % (0 sur 14) |
| **Temps de rétablissement** | non mesurable | non mesurable |

**Ces valeurs sont une démonstration, pas une évaluation de performance.** Un seul déploiement en production, sur un
cluster jetable ; son délai part de la version précédente, qui n'était pas en production, et il est probablement
sous-estimé. La période de staging est courte et intense. Aucun incident n'est déclaré : 0 % d'échec ne prouve pas
l'absence de défauts, et plusieurs défauts d'ELK ont été trouvés et corrigés le jour même hors de ces chiffres.

![Tableau de bord DORA](captures/microcrm-dora.png){.capture .haute}

## 3. Résultats des tests et couverture

Relevés sur la CI de `main` (run 46623522377, 01/12).

| Tests | Nombre réussi |
|---|---|
| Front (Vitest) | 59 |
| Back (JUnit) | 47 |
| Scripts (Python ; relevé sur ce run) | 73 |
| Bout en bout (Playwright) | 5 |

| Couverture | Contrôle du projet (seuil 80 %) | SonarQube Cloud |
|---|---|---|
| Front | 97,7 % (261/267) | 95,6 % |
| Back | 91,8 % (102/111) | 91,9 % |

Les deux outils ne calculent pas exactement sur le même périmètre. SonarQube Cloud, sur les trois projets (front, back,
infrastructure) : 0 bug, 0 vulnérabilité, 0 défaut de code signalé, contrôles qualité réussis.

### Essais de la pile ELK

`scripts/elk_check.py` : **17 essais sur 17 réussis**, sur le poste (Docker Desktop, WSL 2) et sur un runner GitHub
(Linux natif, job `dev-elk`, run 46635116830). Ils portent sur le TLS, le certificat client, les ports, les droits des
comptes, la collecte, l'absence d'adresses électroniques témoins, les lignes de plus de 16 Ko, la conservation, la
rotation, une panne de Logstash, la charge et la durée des réponses interrompues.

| Mesure (essai de 2 000 requêtes, 20 simultanées) | Poste | Runner GitHub |
|---|---|---|
| Événements reçus | 2 000 | 2 000 |
| Débit d'envoi | 1 727 req/s | 778 req/s |
| Fin de l'ingestion après l'envoi | 16 s | 10 s |
| Temps de réponse lu dans ELK, médiane / p95 / p99 (ms) | 6,3 / 17,1 / 23,7 | 17,7 / 41,4 / 54,1 |
| Panne de Logstash : événements retrouvés | 200 sur 200 | 200 sur 200 |
| Mémoire des quatre services après la charge | environ 3,6 Gio | environ 3,5 Gio |

Ces essais durent quelques secondes : ils vérifient l'absence de perte, **pas une capacité**.

### Staging et dimensionnement

La pile a été essayée avec l'application en **staging** (mêmes fichiers que la production, HTTPS), sur le poste et sur un
runner GitHub : 17 essais sur 17, collecte DORA et tableaux de bord. Essai prolongé sur le poste :

| 10 requêtes/s pendant 20 min, puis 100/s pendant 10 min | Résultat |
|---|---|
| Requêtes / événements du front indexés | 72 000 / 72 000 |
| Âge maximal du dernier événement indexé, aux relevés | 13 s |
| Redémarrages, arrêts par manque de mémoire, rejets d'écriture | 0, 0, 0 |
| Mémoire maximale relevée, en part du plafond | Elasticsearch 85 %, Logstash 80 % |

**Disque à prévoir** : 10 Go pour un volume de 10 événements par seconde conservés jusqu'à 8 jours, avec un budget
prudent de 1 Ko par événement (non mesuré), plus environ 7 Go d'images. **Ce volume est une hypothèse** à confirmer.
La capacité maximale et le comportement sur plusieurs jours ne sont pas connus. Détail et seuils d'alerte :
`docs/ELK_DIMENSIONNEMENT.md`.

## 4. Captures du monitoring (ELK)

Prises par le job `dev-elk` après les essais, avec le compte en lecture seule. Le pic d'erreurs 500 vient de l'essai de
charge, qui appelle des identifiants non numériques (voir les recommandations). Heures en UTC.

![Performance](captures/microcrm-performance.png){.capture .basse}

![Sécurité : quatre clients d'essai à adresses distinctes (le « suspect », en .7, concentre les 403 et les 404). La ligne en .1 est la passerelle, par où passent les essais lancés depuis la machine ; 192.0.2.10 est une adresse fictive injectée par l'essai T17](captures/microcrm-securite.png){.capture .haute}

## 5. Gains obtenus

Par rapport à l'état initial conservé dans le dépôt.

| Sujet | Au départ | Aujourd'hui |
|---|---|---|
| Bugs / vulnérabilités / défauts de code (Sonar) | 24 / 6 / 9 | 0 / 0 / 0 |
| Couverture (Sonar) | 37,1 % (un seul projet) | front 95,6 %, back 91,9 % |
| Chaîne | 4 jobs (tests, builds), images en `latest` | analyses, images épinglées, déploiement vérifié, versions |
| Notification, mesure, journaux | aucune | résumé des exécutions, DORA, journaux centralisés et tableaux de bord |

La CI est **plus longue** qu'au départ (environ 108 s au premier relevé, une dizaine de minutes pour un run complet de
`main` aujourd'hui) parce qu'elle vérifie et déploie bien davantage : ce n'est pas un gain de vitesse.

Défauts trouvés grâce aux essais du monitoring, puis corrigés : adresses électroniques recopiées dans les erreurs du
back ; événements du front datés de 1970 ; lignes de plus de 16 Ko sans leurs champs ; Kibana redémarrant en boucle ;
durées nulles faussant les centiles.

## 6. Recommandations d'amélioration continue

| Priorité | Recommandation | Pourquoi |
|---|---|---|
| Haute | Répondre 400 ou 404, et non 500, à un identifiant non numérique | une erreur du client est comptée comme une panne du serveur |
| Haute | Avant toute donnée réelle : chiffrer le disque et les sauvegardes, fixer finalité et durées de conservation | adresses IP gardées, données personnelles |
| Haute | Déclarer les incidents réels et les retours arrière | sans eux, ni temps de rétablissement ni taux d'échec crédible |
| Haute | Choisir un hébergement permanent | les métriques de production n'ont pas de sens sur un cluster jetable |
| Moyenne | Alertes (erreurs 5xx, disque, ingestion arrêtée) et sonde de disponibilité | aujourd'hui, rien ne prévient ; les canaux d'alerte gratuits sont à vérifier |
| Moyenne | Mesurer le processeur et la mémoire (Metricbeat) | non couverts par les journaux |
| Moyenne | Renseigner `front.trustedProxies` avec l'ingress réel | sinon l'adresse journalisée n'est pas celle du visiteur |
| Basse | Programmer la collecte DORA | elle est lancée à la main |

## 7. Limites de cette version

- ELK n'a été essayé qu'avec Docker Compose (dev et staging éphémères) : ni Kubernetes, ni installation permanente,
  ni production.
- Par un port publié de Docker Desktop, l'adresse du visiteur est perdue avant l'application. Le réglage derrière un
  proxy n'a été essayé qu'avec un proxy simulé.
- Disque non chiffré : **données d'essai seulement**.
- Pas d'alerte ; les erreurs du navigateur ne sont pas collectées.
- Le tableau de bord DORA ne tient pas compte des incidents déclarés ; le rapport de `scripts/elk.sh dora`, si.
- Restent à ajouter à la finalisation : services cloud et leur schéma, mesures sous charge prolongée.
