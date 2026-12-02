# Les ports d'Orion : dev, staging, production

Un **port** désigne un service sur une machine. Deux notions à ne pas mélanger : le port **dans le conteneur**
(fixe, écrit dans l'image ou le chart) et le port **publié sur l'hôte** (choisi par l'environnement, `HTTP_PORT`
et autres). En Compose, `127.0.0.1:4280:8080` se lit « port 4280 de la machine locale, vers 8080 du conteneur ».

Liste établie à partir du dépôt (Compose, scripts, chart Helm, Terraform, ELK). **La production n'existe pas encore**
comme hébergement permanent : sa colonne décrit ce que les fichiers prévoient (domaines d'exemple, `example.com`).

## Dans les conteneurs (identique partout)

| Port | Protocole | Service | Où c'est défini |
|---|---|---|---|
| 8080 | HTTP | back Spring Boot (API et `/actuator/health/*`) | `Dockerfile` (`EXPOSE 8080`), `application.properties` |
| 8080 | HTTP | front Caddy en mode sans privilège (Kubernetes, dev) | `SITE_ADDRESS=:8080`, chart Helm |
| 80 et 443 | HTTP, HTTPS | front Caddy en Compose renforcé (staging, production) | `Dockerfile` (`EXPOSE 80`, `443`) |
| 5432 | PostgreSQL | base séparée (branche `back/postgresql`, pas encore fusionnée) | `SPRING_DATASOURCE_URL` |

## Comparatif par environnement

| Usage | Dev | Staging | Production |
|---|---|---|---|
| **Compose : site (front)** | `http://localhost:4280` (hôte 4280 vers 8080) | `https://localhost:4443` (4443 vers 443) et `4281` vers 80 (redirection) | 443 et 80 sur l'hôte (`production.env`) |
| **Compose : API directe** | `127.0.0.1:8080` | non publiée (passe par le front, `/api`) | non publiée |
| **Adresse d'écoute** | `127.0.0.1` | `127.0.0.1` (`BIND_ADDRESS`) | `0.0.0.0` par défaut ; **`127.0.0.1` sur AWS** |
| **Sans Compose** | `ng serve` : 4200 ; `gradlew bootRun` : 8080 | — | — |
| **Scripts `run_*.sh`** | front 4280, back 8080 (modifiables : `--port`) | — | — |
| **Kubernetes (Helm)** | `port-forward` vers 8080 local (`LOCAL_PORT`) ; service 80, pods 8080 | ingress 80/443 sur `microcrm-staging.example.com` | ingress 80/443 sur `microcrm.example.com` |
| **Service Kubernetes** | front : 80 vers 8080 ; back : 8080 | idem | idem |
| **ELK** | Elasticsearch `127.0.0.1:9200`, Kibana `127.0.0.1:5601` | idem (même pile) | à définir (essai de production non fait) |
| **AWS** | — | — | **aucun port entrant** ; tunnel Session Manager : poste 4443 vers instance 443 (`tunnel_port`) |

## Ports internes d'ELK (jamais publiés sur l'hôte)

| Port | Service | Remarque |
|---|---|---|
| 9200 | Elasticsearch (HTTPS, authentifié) | publié sur `127.0.0.1` seulement, variable `ES_PORT` |
| 9300 | transport entre nœuds Elasticsearch (TLS) | un seul nœud : sans usage externe |
| 5601 | Kibana (HTTPS) | publié sur `127.0.0.1`, variable `KIBANA_PORT` |
| 5044 | Logstash, entrée Beats (Filebeat) | réseau Compose interne |
| 9600 | API de supervision de Logstash | à l'intérieur du conteneur, sonde de santé |

## Flux sortants (pare-feu AWS)

| Port | Pourquoi |
|---|---|
| 443 | AWS (Session Manager, S3), registre d'images, snap |
| 80 | dépôts de paquets Ubuntu (apt) |

## Ports de la CI et des essais (hors utilisation normale)

| Port | Script | Rôle |
|---|---|---|
| 4280, 8080, 4443 | `ci/compose-test.sh`, `dev-app.sh`, `e2e.sh` | essais bout en bout contre Compose |
| 14280, 14443, 15000, 15001, 18081 | `ci/dev-run.sh` | essais de `run_front.sh` et `run_back.sh` : **doivent être libres** |
| 18080 | `verify_deployment.sh`, `test_recovery.sh` | `port-forward` d'un test de déploiement ; 8099 : service de l'essai de reprise |
| 8081, 9090, 5000, 5001, 8443 | exemples de `run_*.sh` et tests | valeurs d'exemple |

## Pièges

- **Conflit de ports** : le dev (4280) et le staging (4443, 4281) coexistent exprès ; deux piles du même
  environnement, non. `lsof -ti :PORT` trouve l'occupant ; tuer par port, jamais `pkill -f`.
- **Origines CORS** : le port fait partie de l'origine. `app.cors.allowed-origins` liste `:4200`, `https://localhost`
  et `:4280` ; un nouveau port de front exige de l'ajouter (sinon les écritures échouent).
- **80 et 443 sur l'hôte** demandent des droits ou un port libre ; c'est pourquoi le staging utilise 4281 et 4443.
- **Ouvrir un port, c'est exposer l'API** (sans authentification, `docs/SECURITE.md`) : c'est la raison de
  `127.0.0.1` et de l'absence de port entrant sur AWS.

## Dans Orion

`deploy/compose/env/*.env`, `deploy/compose/compose*.yaml`, `Dockerfile`, `deploy/helm/microcrm/`,
`deploy/elk/compose.yaml`, `deploy/terraform/aws/network.tf`, `scripts/` (variables `*_PORT`).
