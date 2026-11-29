# Étude : mise en place d'une pile ELK

Étude du 29/11/2026. **ELK n'est pas en place** : ce document propose où l'insérer et comment. Seul le lot 1
(journaux JSON sans adresse) est réalisé ; la section « État actuel » décrit la situation à la date de l'étude.

## Demande du sujet (étape 4)

- Mettre en place Elasticsearch, Logstash et Kibana pour centraliser les journaux et mesurer les performances.
- Proposer la mesure des métriques DORA (délai de livraison, fréquence de déploiement, temps de
  rétablissement, taux d'échec des changements) et les afficher dans Kibana.
- Livrer un ELK opérationnel et le début du rapport de performance (DORA, tests et couverture, captures).
- Conseils du sujet : installer chaque composant séparément d'abord, commencer par les journaux critiques,
  soigner le dimensionnement, essayer en staging avant la production.

Le sujet nomme « GlossaLearn » à cette étape alors que le projet est MicroCRM : probablement un reste de modèle,
à confirmer.

## État actuel

| Élément | Constat |
|---|---|
| Front (Caddy, `misc/docker/Caddyfile`) | aucune directive `log` : **pas de journaux d'accès** |
| Back | aucun appel de journalisation dans `back/src/main`, aucune configuration logback ; seul `health` est exposé par Actuator |
| Navigateur | seulement `console.error`, non collecté |
| Compose et Helm | aucun réglage de journalisation |
| Production | `promote.yml` déploie sur un cluster kind jetable : pas d'hébergement permanent |
| Retours arrière | `rollback.sh` lancé à la main n'est enregistré nulle part |

## Où l'insérer

```text
front Caddy (JSON) ─┐
                    ├─ Filebeat → Logstash → Elasticsearch ← Kibana
back Spring (ECS) ──┘              ↑
GitHub ← script de collecte DORA ──┘
```

Filebeat s'ajoute aux trois composants demandés pour lire les journaux des conteneurs.

| Emplacement | Ajout |
|---|---|
| `deploy/elk/` | projet Compose **séparé** : configurations, durée de conservation, tableaux de bord exportés |
| `scripts/elk.sh` | `start`, `stop`, `status`, `logs` |
| `misc/docker/Caddyfile` | journaux d'accès JSON, sans les appels `/healthz` (lot 1, fait) |
| `Dockerfile`, image du back | `LOGGING_STRUCTURED_FORMAT_CONSOLE=ecs` et masquage des adresses (lot 1, fait) |
| `scripts/dora_collect.py` | lecture de l'historique GitHub et envoi vers ELK |
| `infra-check` | validation des configurations |
| `dev-scripts.yml` | job `dev-elk` (script `scripts/ci/dev-elk.sh`) : démarrer la pile et retrouver un événement témoin |

Pourquoi un projet séparé : l'application ne dépend pas d'ELK, on ne le lance que lorsqu'on en a besoin, et il
reste actif quand l'application redémarre.

Ordre : **staging Compose** d'abord ; Kubernetes ensuite, avec Filebeat sur chaque nœud (DaemonSet).

## Comment

### Collecte

- Uniquement les conteneurs de MicroCRM.
- La découverte automatique de Filebeat passe par le socket Docker, qui donne un contrôle très large de la
  machine. Préférer la lecture seule des fichiers de journaux ; **à valider sous WSL**.
- `LOGGING_STRUCTURED_FORMAT_CONSOLE=ecs` est réglé dans l'image du back (lot 1) : il vaut pour tous les
  déploiements en conteneur. Sur le poste (`./gradlew bootRun`), les journaux restent en texte.

### Données personnelles

`/persons/search/findByEmail?email=…` (exposé par Spring Data REST) met une adresse électronique dans l'URL.
Fait au lot 1, à l'écriture des journaux : paramètres, en-têtes et **adresses IP retirés** (retirées plutôt que
tronquées, demande de l'utilisateur du 29/11), adresses électroniques masquées, y compris dans les erreurs du back.
Détail et limites : [`DEPLOIEMENT.md`](DEPLOIEMENT.md), « Journaux ». Conséquence pour les tableaux de bord de
sécurité : les refus et les erreurs se comptent, mais ne se rattachent pas à une origine.

### Sécurité

Authentification d'Elasticsearch active, ports limités à `127.0.0.1`, mots de passe dans un fichier `.env` non
suivi par Git.

### Tableaux de bord

Trafic, erreurs HTTP, temps de réponse (dont le 95e centile), erreurs du back, écritures et refus d'accès. Les
mesures HTTP viennent de Caddy. Les journaux ne couvrent ni les erreurs du navigateur, ni le processeur et la
mémoire (Metricbeat, hors périmètre initial). La disponibilité demanderait une sonde, par exemple Heartbeat.

### Alertes

L'offre gratuite Basic semble limiter les alertes de Kibana aux connecteurs « index » et « journal du
serveur » ; courriel et Slack seraient payants. Source ancienne, matrice officielle non confirmée : **à
vérifier**.

## Métriques DORA

Les journaux de l'application ne suffisent pas. Un script lancé près d'ELK **va chercher** les données sur
GitHub, car un runner GitHub ne peut pas joindre un ELK local.

| Métrique | Définition proposée |
|---|---|
| Fréquence de déploiement | mises en production réussies (`promote.yml`) par période |
| Délai de livraison | de la date **d'auteur** de chaque commit à sa mise en production (la fusion en rebase réécrit la date de commit) |
| Taux d'échec | part des déploiements suivis d'un échec, d'un retour arrière ou d'un correctif urgent |
| Temps de rétablissement | de l'ouverture au rétablissement d'un incident, suivi par une issue `incident` |

**Limites** : pas de production permanente et une seule promotion réussie connue (v0.2.4, 27/11) ; les valeurs
seront une **démonstration**, à présenter comme telle. Les retours arrière manuels doivent être enregistrés
(par le script ou par une issue). Les données d'essai sont étiquetées.

## Version, licence, dimensionnement

- **Version** : série 9.x (9.5.7 relevée par recherche, à confirmer avant d'épingler les images par digest),
  maintenue au moins jusqu'au 15/10/2027, donc conforme à la règle « au-delà de 05/2027 ». La 8.19 s'arrête le
  15/01/2027. La 7.14 d'anciens exercices n'est pas à reprendre.
- **Licence** : viser l'offre Basic (voir « Alertes »).
- **Mémoire** (estimation, non mesurée) :

| Composant | Plafond | Tas Java |
|---|---|---|
| Elasticsearch | 2 Go | 1 Go |
| Logstash | 1 Go | 512 Mo |
| Kibana | 1 Go | — |
| Filebeat | 256 Mo | — |

  Soit environ 4 Go. Le poste WSL a 7,8 Gio, dont 3,6 disponibles à la mesure : **trop juste** sans augmenter la
  mémoire de WSL ou arrêter d'autres services (minikube, autres piles).
- **Machine** : `vm.max_map_count` vaut 262144 ; la documentation Docker actuelle demande 1048576.
- **Conservation** : 7 jours en staging pour commencer (politique ILM), puis ajustement selon le volume mesuré.

## Caddy

Caddy produit des journaux d'accès JSON dès qu'ils sont activés. nginx peut aussi produire du JSON
(`log_format escape=json`, module nginx de Filebeat) : l'argument pour garder Caddy est qu'il y a **moins de
configuration à changer**, pas qu'il serait le seul à convenir.

## Lots proposés

| Lot | Contenu | Remarque |
|---|---|---|
| 1 | **fait** : journaux JSON du front et du back, masquage, test de l'adresse témoin | un commit `feat` publie une pré-version à la fusion |
| 2 | `deploy/elk/` : installer et vérifier chaque composant, puis les relier | |
| 3 | tableaux de bord performance et sécurité | |
| 4 | collecte DORA, définitions et tests | |
| 5 | `dev-elk`, documentation, captures, début du rapport de performance | alertes selon la licence |

## Décisions à prendre

1. Où tourne ELK : poste WSL (staging Compose, proposé) ou hébergement dédié.
2. Canal d'alerte et licence.
3. Source des incidents pour DORA (issues `incident` proposées).
4. Durée de conservation.

## Sources

Consultées par recherche web ; à revérifier au moment de la mise en place.

- [Fins de maintenance Elastic](https://www.elastic.co/support/eol)
- [Guide de mise à niveau](https://www.elastic.co/docs/deploy-manage/upgrade/deployment-or-cluster/upgrade-717)
- [Versions de Beats](https://endoflife.date/beats)
- [Elasticsearch avec Docker](https://www.elastic.co/docs/deploy-manage/deploy/self-managed/install-elasticsearch-docker-prod)
- [Abonnements Elastic](https://www.elastic.co/subscriptions)
- [Discussion sur les alertes en Basic](https://discuss.elastic.co/t/what-can-i-do-with-kibana-alerts-with-basic-free-and-open-2-subscription/278785)
