---
title: "MicroCRM (Orion), Option B : rapport de performance et de sécurité"
subtitle: "Version du 04/12/2026"
lang: fr
---

> Les mesures viennent de la chaîne CI/CD, de SonarQube Cloud et d'essais sur des environnements **jetables** (poste de
> développement, clusters de test, instances AWS détruites après essai). Il n'y a **ni utilisateurs réels ni production
> permanente** : ce rapport montre ce qui a été vérifié, pas la performance d'un service en exploitation.

## En bref

**Orion peut-elle livrer plus sûrement qu'avant ? Oui : chaque version est testée, analysée, essayée puis promue sans
être reconstruite, et l'on sait revenir en arrière.**

| Défauts Sonar | Couverture | Retour arrière | Charge sur AWS |
|:---:|:---:|:---:|:---:|
| **39 → 0** | **37 % → 96 % (front), 92 % (back)** | **26 s** à la main | **~380 req/s**, 0 % d'échec |

À lire selon votre question : **le bénéfice** (§7), **la vitesse et la stabilité de livraison** (§2), **la qualité**
(§3), **la supervision** (§4), **quoi faire ensuite** (§8), **ce qui n'est pas démontré** (§9).

## 1. Synthèse du projet

MicroCRM est un front Angular servi par Caddy, un back Java Spring Boot et une base PostgreSQL. Le projet apporte :

- une **chaîne CI/CD** sur GitHub Actions (acceptée par le mentor à la place de GitLab CI) : tests, couverture, SonarQube
  Cloud, analyse de sécurité, images, déploiement vérifié sur un cluster jetable, versions publiées ;
- une **infrastructure décrite en code** : Docker Compose, chart Helm, Terraform (Kubernetes et AWS), playbooks Ansible ;
- une **base PostgreSQL** sauvegardée et restaurée, et **deux instances** du back et du front, mises à jour sans coupure ;
- un **monitoring** : journaux structurés, pile ELK 9.5.7 avec TLS et droits par usage, tableaux de bord, métriques DORA ;
- des **tests de charge** rejouables (k6).

Avancement par étape : `docs/suivi/`.

## 2. Métriques DORA

Calculées à partir de l'historique réel de GitHub (collecte du 03/12 ; définitions : `docs/DORA.md`).

| Métrique | Production | Staging |
|---|---|---|
| Déploiements observés (réussis) | 7 (7) sur 5,74 jours | 31 (30) sur 5,86 jours |
| **Fréquence de déploiement** | 1,22 par jour | 5,12 par jour |
| **Délai de livraison** (médiane) | 48,66 h (139 commits) | 0,81 h (139 commits) |
| **Taux d'échec des changements** | 0 % (0 sur 7) | 3,2 % (1 sur 31) |
| **Temps de rétablissement** | non mesurable (aucun incident déclaré) | non mesurable (aucun incident déclaré) |

CI sur `main` : 89 exécutions terminées, 5 en échec, durée médiane 3,6 min (une exécution complète récente dure 12 à
13 min).

**Ces valeurs sont une démonstration, pas une évaluation de performance** : six des sept mises en production ont été
faites en moins d'une heure le 03/12, chacune sur un cluster jetable. Le délai de production est long parce que les
commits ont attendu une promotion depuis le 27/11. Aucun incident n'est déclaré.

### Montées de version et retours arrière

Sur une production conservée (minikube), distincte des mesures DORA ci-dessus :

| Étape (03/12, heure de Paris) | Résultat |
|---|---|
| installation de `0.9.0` (Terraform), donnée témoin écrite | réussie |
| montées en `0.10.0`, puis `0.11.0` (`deploy.sh`) | sauvegarde, mise à jour, test réussis |
| **retour arrière 1**, à la main (`rollback.sh`), vers `0.10.0` | réussi en 26 s, vérification comprise |
| montées en `0.11.0`, `0.12.0`, `0.12.1` | réussies |
| **retour arrière 2**, automatique : image du back inexistante | version refusée après 125 s (sauvegarde et attente comprises), `0.12.1` conservée |
| montée en `0.12.2` | réussie |

![Tableau de bord DORA (relevé du 01/12, avant la collecte ci-dessus)](captures/microcrm-dora.png){.capture .haute}

## 3. Résultats des tests et couverture

Dernière CI complète de `main` (03/12, run 47218730306, réussie).

| Tests | Nombre réussi |
|---|---|
| Front (Vitest) | 65 |
| Back (JUnit, `./gradlew test`) | 48 |
| Scripts (Python) | 98 |
| Bout en bout (Playwright) | 6 |

S'y ajoutent, en CI : tests sur PostgreSQL, test de la pile Compose, tests Terraform, déploiement sur Kubernetes (kind)
avec sauvegarde, restauration, retour arrière, perte d'un pod et mise à jour sans coupure.

| Couverture | Contrôle du projet (seuil 80 %) | SonarQube Cloud |
|---|---|---|
| Front | 98,2 % (284/289) | 96,3 % |
| Back | 91,8 % (102/111) | 91,9 % |

**SonarQube Cloud au 03/12.** Front, back et infrastructure : 0 bug, 0 vulnérabilité, **contrôle qualité réussi** sur
les trois projets.

Le contrôle de l'infrastructure était en échec le matin même (11 vulnérabilités sur le code ajouté le 02/12) :

| Signalement | Nombre | Décision |
|---|---|---|
| Fichiers de l'application lisibles par tous les comptes de la machine | 5 | **corrigé** : réservés à root (750 et 640), avec un test |
| Unités systemd et réglage d'APT lisibles par tous | 3 | accepté : droits usuels du système, aucun secret |
| Adresse publique de l'instance AWS | 1 | accepté : sorties seulement, aucune règle entrante |
| Pas de journal d'accès au compartiment des sauvegardes | 1 | accepté pour des données d'essai ; à activer avant toute donnée réelle |
| Sujet SNS des alertes non chiffré | 1 | accepté : noms d'alarme et mesures seulement ; clé KMS payante |

Les six acceptations sont des exceptions écrites dans le code (`# NOSONAR` expliqué) et reprises dans
`docs/SECURITE.md`. Le 04/12, Ansible a installé l'application avec ces droits sur une machine neuve : démarrage,
sauvegarde et restauration réussis.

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

## 5. Performance sous charge

Injecteur k6, staging Kubernetes (`minikube`, poste 8 cœurs et 7 Gio) : 2 instances du back (requête CPU 250m, sans
limite), 2 du front, PostgreSQL avec **1 000 organisations et 10 000 personnes**. Lecture seule, requêtes variées.

| Utilisateurs simultanés | Durée | Débit | Échecs | p95 | p99 | CPU max par instance du back |
|---|---|---|---|---|---|---|
| 60 | 5 min | 579 req/s | 0 % | 7 ms | 13 ms | 646 à 867m (chauffe) |
| 75 | 5 min | 722 req/s | 0 % | 7 ms | 10 ms | environ 300m |
| 90 | 5 min | 868 req/s | 0 % | 7 ms | 10 ms | environ 370m |
| 110 | interrompu | 1 063 req/s | 0 % | 6 ms | 9 ms | environ 430m |
| 150 | interrompu | 1 454 req/s | 0 % | 5 ms | 8 ms | environ 600m |

**L'application n'a pas saturé.** Les deux derniers paliers ont été arrêtés par un garde-fou protégeant le poste, qui
portait à la fois l'injecteur et le cluster. La capacité maximale reste donc inconnue.

![Résumé k6 du palier à 90 utilisateurs](captures/k6-90.png){.capture .k6-resume}

### Démarrage à froid

Trois essais (75 utilisateurs sur des instances juste redémarrées) : environ **2 cœurs par instance pendant 10 s**, puis
un palier de 300 à 330m atteint après environ une minute. Seules les premières secondes sont lentes (maximum près
d'une seconde, p95 sous 10 ms ensuite).

![Graphiques k6 d'un essai de démarrage à froid](captures/k6-chauffe.png){.capture .k6-graphes}

### Sur AWS (t3.small, une instance)

| Injecteur | Utilisateurs | Durée | Débit | Échecs | p95 | p99 |
|---|---|---|---|---|---|---|
| sur l'instance | 10 | 5 min | 93 req/s | 0 % | 16 ms | 43 ms |
| sur l'instance | 30 | 5 min | 272 req/s | 0 % | 25 ms | 45 ms |
| sur l'instance | 60 | 5 min | 387 req/s | 0 % | 129 ms | 190 ms |
| sur l'instance | 90 | 2 min | 378 req/s | 0 % | 346 ms | 468 ms |
| poste, par le tunnel | 10 | 2 min | 33 req/s | 0 % | 480 ms | 680 ms |
| poste, par le tunnel | 30 | 2 min | 37 req/s | 0 % | 1,8 s | 2,4 s |
| poste, par le tunnel | 60 | 2 min | 38 req/s | 0 % | 3,6 s | 4,4 s |

La machine sature vers **380 à 390 requêtes par seconde** (injecteur compris sur la machine), sans aucun échec. Par le
tunnel d'administration, c'est le tunnel qui limite (38 req/s).

![Graphiques k6 sur AWS, 90 utilisateurs](captures/k6-aws-90.png){.capture .k6-graphes}

Détail, conditions et toutes les captures : `docs/charge/README.md`.

## 6. Cloud, sauvegarde et reprise

| Élément | État vérifié |
|---|---|
| AWS (Terraform) | EC2, S3 versionné et chiffré, alarmes, budget ; aucun port entrant, accès par Session Manager |
| Sauvegarde et restauration | sauvegarde en 3 s, restauration en 19 s sur AWS (données d'essai) |
| Configuration (Ansible) | sur machine AWS vierge le 02/12 : 13 changements puis **0** ; le 03/12 par-dessus le premier démarrage : **0** |
| Premier démarrage et redémarrage | instance neuve prête sans intervention (94 s) ; après arrêt, API 29 s après le démarrage |
| Version et retour arrière sur AWS | changement de version en 30 s ; image inexistante annulée en 5 s |
| Disponibilité en Kubernetes | perte d'un pod et mise à jour sans requête échouée |
| Retour arrière en Kubernetes | à la main et automatique, essayés sur une production conservée (03/12) |
| Nettoyage | ressources détruites par `terraform destroy` après chaque essai |

**Non vérifié :** réception des courriels d'alerte (action SNS exécutée, abonnement non confirmé), déclenchement naturel
des alarmes et du budget, ELK sur le cloud.

## 7. Gains obtenus

Par rapport à l'état initial conservé dans le dépôt.

| Sujet | Au départ | Aujourd'hui |
|---|---|---|
| Bugs / vulnérabilités / défauts de code (Sonar) | 24 / 6 / 9 (un seul projet) | 0 / 0 / 0 sur les trois projets (six exceptions justifiées en infrastructure) |
| Couverture (Sonar) | 37,1 % | front 96,3 %, back 91,9 % |
| Chaîne | 4 jobs (tests, builds), images en `latest` | analyses, images épinglées, déploiement vérifié, versions |
| Données et disponibilité | base embarquée, une instance | PostgreSQL sauvegardé, deux instances, mise à jour sans coupure |
| Infrastructure | aucune décrite en code | Compose, Helm, Terraform, Ansible |
| Mesure et journaux | aucune | journaux centralisés, tableaux de bord, DORA, tests de charge |

La CI est **plus longue** qu'au départ (environ 108 s au premier relevé) parce qu'elle vérifie et déploie bien
davantage : ce n'est pas un gain de vitesse.

Défauts trouvés grâce aux essais puis corrigés : adresses électroniques recopiées dans les erreurs du back ; événements
du front datés de 1970 ; lignes de plus de 16 Ko sans leurs champs ; Kibana redémarrant en boucle ; durées nulles faussant
les centiles ; une requête perdue pendant la mise à jour progressive (arrêt en douceur ajouté).

## 8. Recommandations d'amélioration continue

| Priorité | Recommandation | Pourquoi |
|---|---|---|
| Haute | Confirmer l'abonnement aux alertes et vérifier la réception | aucune alerte n'a encore été reçue |
| Haute | Choisir un hébergement permanent | les métriques de production n'ont pas de sens sur un cluster jetable |
| Haute | Déclarer les incidents réels et les retours arrière | sans eux, ni temps de rétablissement ni taux d'échec crédible |
| Haute | Avant toute donnée réelle : chiffrer disque, sauvegardes et état Terraform ; fixer les durées de conservation | données personnelles ; le mot de passe de la base est dans l'état |
| Haute | Alertes sur les erreurs 5xx, le disque, l'ingestion arrêtée, et sonde de disponibilité | AWS ne surveille que l'état de la machine et le processeur |
| Moyenne | Relever la requête CPU du back (500m proposé) **avant** d'ajouter un HPA, puis l'essayer sous charge | à 250m, un HPA à 70 % doublerait les instances dès 75 utilisateurs sans besoin |
| Moyenne | Chercher le point de rupture avec un injecteur séparé, puis mesurer les écritures | sur AWS, l'injecteur partageait la machine |
| Moyenne | Répondre 400 ou 404, et non 500, à un identifiant non numérique | une erreur du client est comptée comme une panne |
| Moyenne | Mesurer processeur et mémoire dans ELK (Metricbeat) | non couverts par les journaux |
| Basse | Programmer la collecte DORA | elle est lancée à la main |

## 9. Limites

- Aucun utilisateur réel ; environnements jetables ; une seule instance de base (point de panne unique).
- Les tests de charge sont en lecture seule ; l'injecteur partageait le poste (minikube) ou l'instance (AWS).
- ELK n'a été essayé qu'avec Docker Compose : ni Kubernetes, ni installation permanente.
- Par un port publié de Docker Desktop, l'adresse du visiteur est perdue avant l'application ; le réglage derrière un
  proxy n'a été essayé qu'avec un proxy simulé.
- Les erreurs du navigateur ne sont pas collectées.
- Le tableau de bord DORA ne tient pas compte des incidents déclarés ; le rapport de `scripts/elk.sh dora`, si.
