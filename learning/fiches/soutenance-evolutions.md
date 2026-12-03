# Soutenance : les évolutions que je recommande

Message : **« avant d'ajouter des fonctions à la chaîne, je rendrais le service exposable, puis observable, puis
élastique ».** Les efforts sont des estimations, non mesurées.

## La feuille de route

| Vague | Objectif | Contenu | Effort |
|---|---|---|---|
| 1 | **Pouvoir exposer** l'application | authentification, HTTPS public, branche protégée, contrôle qualité bloquant | 1 à 2 semaines |
| 2 | **Ne rien perdre**, être prévenu | état Terraform distant, chiffrement, sauvegardes vérifiées, alertes | 1 à 2 semaines |
| 3 | **Livrer en continu** sur un vrai environnement | hébergement, mise à niveau par la chaîne, DORA automatique | 2 semaines |
| 4 | **Monter en charge** | HPA, base gérée, injecteur séparé | selon le besoin réel |

## Vague 1 : exposer sans danger

| Évolution | Pourquoi | Comment | Effort |
|---|---|---|---|
| **Sécuriser l'API** | quiconque atteint le back lit et supprime des données personnelles | Spring Security avec session : désactivé par défaut, sessions partagées en base, écran de connexion, secrets, scripts adaptés, HTTPS (`docs/BACKLOG.md`) | 2 à 4 jours |
| Limiter les débits et les tentatives | forcer un mot de passe devient coûteux | au proxy | 1 jour |
| Nom de domaine et certificat public | plus d'avertissement ; condition du cookie sécurisé | Caddy le fait avec un domaine | 1 jour |
| Protéger `main`, rendre le Quality Gate bloquant | aujourd'hui une PR en échec reste fusionnable | réglages du dépôt et de Sonar | 1 h |
| Répondre 400 ou 404, et non 500 | une erreur du client est comptée comme une panne | gestion d'erreur dans le back | 0,5 jour |

## Vague 2 : ne rien perdre, être prévenu

| Évolution | Pourquoi | Effort |
|---|---|---|
| État Terraform distant, chiffré, verrouillé | il contient un secret et n'existe que sur un poste | 1 jour |
| Chiffrement du disque d'ELK et des sauvegardes | adresses IP et données personnelles | 1 à 2 jours |
| **Restauration testée régulièrement**, objectifs RPO et RTO écrits | une sauvegarde non restaurée ne vaut rien | 1 jour |
| Alertes sur erreurs 5xx, disque, ingestion arrêtée ; sonde externe | aujourd'hui, seules la machine et le processeur sont surveillés, et la réception n'est pas vérifiée | 2 jours |
| Signature des images et inventaire logiciel (SBOM) | prouver l'origine et le contenu de ce qui est déployé | 1 à 2 jours |
| Journal d'accès au compartiment des sauvegardes | exigible avec des données réelles | 0,5 jour |

## Vague 3 : livrer en continu pour de bon

| Évolution | Pourquoi | Effort |
|---|---|---|
| Choisir un hébergement permanent | sans lui, ni production ni métriques crédibles | décision |
| Mise en production qui **met à niveau** (sauvegarde, test, retour arrière) | `promote.yml` ne sait qu'installer | 2 à 3 jours |
| Environnement de prévisualisation par PR | essayer avant de fusionner | 3 jours |
| Collecte DORA programmée, incidents déclarés | sans incidents, pas de temps de rétablissement | 1 jour |
| Métriques techniques (Metricbeat, ou Prometheus et Grafana) | processeur et mémoire ne viennent pas des journaux | 2 jours |
| Migrations de schéma compatibles dans les deux sens | un retour arrière après changement de schéma n'a pas été essayé | à chaque évolution |

## Vague 4 : monter en charge

| Évolution | Condition préalable |
|---|---|
| HPA | relever la requête CPU du back (500m proposé) et mesurer |
| Base gérée et répliquée (RDS par exemple) | hébergement choisi ; coût accepté |
| Deux zones et un répartiteur de charge | exigence de disponibilité exprimée |
| Tracing (OpenTelemetry) | plusieurs services à suivre |
| GitOps (Argo CD, Flux) | un cluster permanent |

## Ce que je ne ferais pas

| Idée | Pourquoi pas maintenant |
|---|---|
| Découper en microservices | une petite application, une seule équipe |
| Maillage de services | aucun besoin ne le justifie |
| Plusieurs clouds | coût et complexité sans bénéfice |
| Kubernetes managé pour ce seul volume | plus cher que le besoin |

## Si le jury demande « la première chose ? »

> L'authentification de l'API : tout le reste suppose qu'on puisse exposer l'application. Ensuite l'état Terraform
> distant et les alertes, parce qu'ils protègent ce qui existe déjà et coûtent peu.

## Dans Orion

`docs/BACKLOG.md`, `docs/SECURITE.md`, `docs/livrables/rapport_performance/` (paragraphe 8).
