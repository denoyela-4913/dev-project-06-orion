# Fiche opérateur « ops » : ELK, déploiement et secours

Commandes à la racine du dépôt. ELK (Elasticsearch, Logstash, Kibana, plus Filebeat) est un projet Compose
**séparé** : l'application fonctionne sans lui.

## Démarrer et arrêter ELK

| Action | Commande |
|---|---|
| 1. application (crée ou recrée les conteneurs) | `scripts/app.sh start` |
| 2. ELK (plusieurs minutes la première fois) | `scripts/elk.sh start` |
| état | `scripts/elk.sh status` |
| journaux d'un service | `scripts/elk.sh logs --tail 50 logstash` |
| arrêter, **données gardées** | `scripts/elk.sh stop` |
| arrêter et **effacer les données** | `scripts/elk.sh destroy` |

- Mémoire : environ 3,4 Gio mesurés après un essai de charge. Fermer ce qui est inutile (minikube).
- `start` est relançable : il garde les mots de passe et les certificats.

## Se connecter à Kibana

1. Ouvrir <https://localhost:5601>. Le certificat vient d'une autorité locale
   (`deploy/elk/certs/ca/ca.crt`) : le navigateur avertit.
2. Compte `microcrm_viewer` ; mot de passe : `grep VIEWER_PASSWORD deploy/elk/.env`.
3. Menu **Discover**, vue « Journaux MicroCRM ».

Ne jamais commiter ni copier ailleurs `deploy/elk/.env` et `deploy/elk/certs/` (ignorés par Git).

| Compte | Sert à | Voit les adresses IP |
|---|---|---|
| `microcrm_viewer` | exploiter, analyser | oui |
| `microcrm_direction` | mesures DORA (`docs/DORA.md`) | non |
| `elastic` | administrer | oui |

## Avec le staging, et pour dimensionner

`scripts/app.sh start staging`, puis `APP_PROJECT=microcrm-staging python3 scripts/elk_check.py https://localhost:4443`
(le certificat du front est vérifié, lu dans son conteneur). Tout en une fois, sur des volumes jetables :
`scripts/ci_local.sh dev-elk` (arrêter d'abord les piles en marche : mêmes ports). Débit soutenu :
`scripts/elk_sizing.py`, environ 32 minutes ; chiffres et seuils : `docs/ELK_DIMENSIONNEMENT.md`.

## Tableaux de bord

Menu **Dashboards** : « MicroCRM : performance », « sécurité » et « métriques DORA ». S'ils sont vides : élargir la
période, ou produire un trafic d'essai avec `python3 scripts/elk_traffic.py` (environ 3 minutes ; il crée des
personnes fictives). `scripts/elk_captures.sh` vérifie que chaque panneau a des données et en fait des captures.

## Chercher dans les journaux (syntaxe KQL)

| Question | Requête |
|---|---|
| visites du front | `event.dataset : "microcrm.front.access"` |
| erreurs HTTP | `http.response.status_code >= 400` |
| requêtes lentes (plus de 200 ms) | `microcrm.duration_ms > 200` |
| avertissements et erreurs du back | `event.dataset : "microcrm.back" and log.level : ("warn" or "error")` |

Ces requêtes n'ont pas été essayées dans l'interface de Kibana : les champs, eux, sont vérifiés par les essais.

## Métriques DORA

`git fetch --tags`, puis `scripts/elk.sh dora` (rapport, environ 2 minutes ; `gh` connecté) ou
`scripts/elk.sh dora --index` (et envoi dans Kibana, vue « Mesures DORA »). Relançable sans doublon. Valeurs de
démonstration : un seul déploiement en production.

## Vérifier la pile

`python3 scripts/elk_check.py http://localhost:4280` : 17 essais (TLS, droits, collecte, adresses électroniques,
charge…). **Il arrête puis relance Logstash** : à ne pas lancer sur une pile en service. Les 17 essais passaient sur le poste le 01/12.
Résultats : sortie standard et `artifacts/elk/report.json`. Quelques essais seulement : `ELK_ONLY="T01 T05"`.

## Dépannage ELK

| Symptôme | À vérifier |
|---|---|
| aucun journal dans Kibana | application **recréée** depuis la rotation ? `docker inspect -f '{{.HostConfig.LogConfig.Type}}' microcrm-dev-front-1` doit donner `json-file` |
| | période choisie en haut à droite de Discover |
| back visible, mais **pas le front** | version d'avant le correctif de date (événements datés de 1970) : mettre à jour le dépôt, puis `scripts/elk.sh stop` et `start` ; `destroy` efface les anciens événements |
| | `scripts/elk.sh logs --tail 50 filebeat`, puis `logstash` ; après une relance, attendre une minute |
| un service reste « unhealthy » | `scripts/elk.sh logs <service>` ; mémoire disponible (`free -h`) |
| port 9200 ou 5601 pris | `ES_PORT=19200 KIBANA_PORT=15601 scripts/elk.sh start` |

**Limites actuelles :** par un port publié de Docker Desktop, `source.ip` est la passerelle, pas le visiteur
(derrière un proxy ou un ingress, le déclarer dans `TRUSTED_PROXIES`) ; disque non chiffré, donc **données d'essai
seulement** ; pas d'alerte.

## Déployer et secourir (Kubernetes, minikube)

| Action | Commande |
|---|---|
| installer | `minikube start`, puis `scripts/install-dev.sh` ou `install-staging.sh` |
| état, accès | `scripts/helm-deploy.sh status dev` ; `scripts/helm-deploy.sh open dev` |
| mettre à niveau | `scripts/upgrade-dev.sh` ou `upgrade-staging.sh` |
| déployer une version | `scripts/deploy.sh <env> <version>` (sauvegarde en staging, test, retour arrière si échec) |
| revenir en arrière | `scripts/rollback.sh microcrm-staging` (les données ne changent pas) |
| sauvegarder | `scripts/backup.sh microcrm-staging` (coupure de service) |
| restaurer, **efface les données actuelles** | `CONFIRM=oui scripts/restore.sh <archive> microcrm-staging` |
