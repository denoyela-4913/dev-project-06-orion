# Étude : mise en place d'une pile ELK

Étude du 29/11/2026, complétée le 30/11 (adresses IP, contenu, chiffrement). **Lots 1 à 5 réalisés, lot 6 (chiffrement du disque) à faire** ;
la section « État actuel » décrit la situation à la date de l'étude.

## Mise en œuvre du lot 2 (01/12)

**La pile est en place** (`deploy/elk/`). Les lots 3 à 5 sont décrits plus bas ; reste le chiffrement du disque.
Les constats ci-dessous sont ceux du lot 2 et de ses correctifs ; les sections après la demande du sujet sont l'étude
d'origine.

```bash
scripts/compose.sh dev up -d --build --wait   # l'application
scripts/elk.sh start                          # ELK : https://localhost:5601, comptes dans deploy/elk/.env
python3 scripts/elk_check.py http://localhost:4280   # essais ; arrête puis relance Logstash
scripts/elk.sh stop                           # destroy : supprime aussi les données d'ELK
```

Une application déjà lancée doit être **recréée** (`up -d`) pour recevoir l'étiquette et la rotation des journaux.

| Compte | Droits |
|---|---|
| `elastic` | administration (mise en place seulement) |
| `microcrm_viewer` | lecture des journaux (avec les IP) et des mesures DORA |
| `microcrm_direction` | lecture des mesures DORA seulement, donc aucune IP |
| `microcrm_logstash` | écriture de nouveaux événements, sans lecture ni suppression |
| `microcrm_dora` | écriture des mesures DORA (collecte à venir) |
| `kibana_system` | compte technique de Kibana |

Autorité de certification : `deploy/elk/certs/ca/ca.crt` (à importer dans le navigateur, ou accepter l'avertissement).
Certificats valables 397 jours ; pour les recréer, supprimer `deploy/elk/certs` puis relancer `start`.

### Essais sur le poste (Docker Desktop 29.10.1, WSL 2)

`scripts/elk_check.py`, 15 essais. Première série complète : **14 réussis, 1 échec (T10)**.

| Essai | Constat |
|---|---|
| T01 à T05 : santé, TLS, certificat client, ports, droits | réussis ; HTTP refusé, ports sur `127.0.0.1`, 9 cas de droits conformes |
| T06 à T09 : témoin, back, adresses électroniques, filtre | réussis ; témoin visible en 14 à 56 s ; autre conteneur ignoré |
| **T10 : ligne de plus de 16 Ko** | **échec** (voir « Limites ») |
| T11, T12 : conservation, rotation | réussis |
| T13 : Logstash arrêté | 200 événements sur 200 après relance, sans doublon |
| T14 : charge | 2 000 sur 2 000 ; 1 427 req/s envoyées en 1,4 s ; ingestion finie 18 s après |
| T15 : mise en place relancée | réussi |

Temps de réponse de l'essai de charge (ms) : vus par le client, médiane 12,4 et 95e centile 26,0 ; mesurés par Caddy et
lus dans ELK, médiane 8,9, 95e centile 22,3 et 99e 31,6. Essai court sur le poste : ce n'est pas une mesure de
capacité. Mémoire après la charge : Elasticsearch 1,6 Gio, Logstash 759 Mio, Kibana 834 Mio, Filebeat 155 Mio.

**Défaut trouvé après la fusion du lot 2, et corrigé** : les événements du front étaient datés de 1970, donc absents de
toute recherche sur une période récente. Les essais ci-dessus ne contrôlaient pas la date ; de plus T08, limité aux
10 dernières minutes, **n'examinait pas les événements du front** : son résultat d'alors ne les couvrait pas. T06
contrôle désormais la date, et T08 exige des événements du front et du back : les deux échouaient avant le correctif et
réussissent après (T08 : 2 264 événements examinés, aucune adresse témoin). Les événements déjà mal datés restent dans
Elasticsearch ; `scripts/elk.sh destroy` les efface avec les autres données.

Série complète rejouée avec le correctif de date (01/12, 10 h) : **14 sur 15**, T10 en échec. Charge : 2 000 sur
2 000, ingestion finie 16 s après l'envoi ; temps lus dans ELK : médiane 5,4 ms, 95e centile 11,2, 99e 14,0. Panne de
Logstash : 200 sur 200. T08 : 2 275 événements examinés. Mémoire des quatre services : environ 3,4 Gio.

Série du 01/12 après les deux correctifs (adresse derrière un proxy, lignes longues) : **16 sur 16** (T16 ajouté).
Charge : 2 000 sur 2 000, ingestion finie 18 s après l'envoi ; temps lus dans ELK : médiane 7,6 ms, 95e centile 18,9,
99e 26,4.

### Adresse du visiteur

Mesure faite sur le poste (Docker Desktop, WSL 2) :

| Origine de la requête | Adresse vue par Caddy |
|---|---|
| conteneur sur le réseau de l'application | la sienne (retrouvée à l'identique dans ELK, essai T16) |
| Ubuntu, par le port publié | la passerelle du réseau (`172.23.0.1`) |
| conteneur d'un autre réseau, par le port publié | la passerelle |

- **Sur ce poste, par un port publié, l'adresse du visiteur est perdue avant Caddy** : aucun réglage de l'application
  ne peut la retrouver. Les analyses par adresse y exigent des clients branchés sur le réseau de l'application, ou un
  proxy placé devant le front qui voit les vraies adresses. Une discussion de forum suggère que Docker Desktop ne
  conserve pas l'adresse, même en réseau « host » ; non vérifié dans sa documentation.
- **Derrière un proxy ou un ingress** : déclarer ses adresses dans `TRUSTED_PROXIES` (Compose) ou
  `front.trustedProxies` (Helm). Par défaut, personne n'est cru. Contrôle : `scripts/check_proxy.sh`, dans
  `compose-test`. Essayé avec un proxy **simulé** ; aucun ingress réel essayé.
- Linux natif avec un port publié : non essayé.

### Constats et limites

- **Adresse IP : ce qui est réglé et ce qui ne peut pas l'être** (voir « Adresse du visiteur »).
- **Ligne de plus de 16 Ko : corrigé.** Docker la découpe ; Filebeat la recolle (T10 réussi). Limite théorique : un
  morceau de la sortie d'erreur intercalé entre deux morceaux de la sortie standard d'un même conteneur serait
  recollé avec eux. Non observé.
- **Docker Desktop** écrit par défaut au format `local` : `json-file` est imposé aux conteneurs de MicroCRM.
- **WSL** : un montage direct de `/var/lib/docker/containers` désigne le dossier vide d'Ubuntu ; un volume est
  utilisé. Linux natif : non essayé.
- Filebeat lit les journaux de tous les conteneurs (root, une seule capacité, sans socket) et n'envoie que MicroCRM.
- Kubernetes : non couvert. Disque non chiffré : **données d'essai seulement**.

## Tableaux de bord, contrôle automatique et rapport (lots 3 à 5, 01/12)

- **Trois tableaux de bord** importés à la mise en place (`scripts/elk_dashboards.py`) : performance, sécurité (par
  adresse IP) et DORA. Kibana, menu **Dashboards**.
- **Job `dev-elk`** (chaque lundi, ou `scripts/ci_local.sh dev-elk`) : installation, relance, trafic d'essai
  (`scripts/elk_traffic.py`), 17 essais, collecte DORA, puis ouverture de chaque tableau dans un navigateur
  (`scripts/elk_captures.sh`) : un panneau vide fait échouer. Rapports et captures : artefact `elk-rapport` (7 jours).
- **Rapport** : [`livrables/rapport_performance/`](livrables/rapport_performance/rapport_performance.md) (version
  préliminaire, [PDF](livrables/rapport_performance/rapport_performance.pdf)).

**Essais du 01/12** : 17 sur 17 sur le poste (Docker Desktop, WSL 2) et sur un runner GitHub (**Linux natif**, run
46635116830). Le contrôle des tableaux de bord a échoué comme attendu sur les 12 panneaux de données avec une période
vide. Les séries précédentes ci-dessus gardent leur valeur historique ; leurs centiles incluaient des durées nulles.

**Défauts trouvés et corrigés** :

- **Kibana redémarrait en boucle** (mémoire) en relançant une pile installée : tas porté à 1280 Mo, plafond 2 Go.
- **Durées nulles** : Caddy écrit 0 quand une réponse relayée est interrompue (68 durées nulles pour 68 interruptions
  sur le poste). Elles ne comptent plus ; l'événement porte `microcrm_duree_inconnue` (T17). Les anciens événements
  restent tels quels.

**Mémoire** : environ 3,6 Gio mesurés pour les quatre services après la charge ; le poste de 7,8 Gio est juste.

### Chiffrement du disque (lot 6, à faire : procédure non exécutée)

Décision : second temps pour la démonstration, **obligatoire avant toute donnée réelle**. Il touche la machine, pas le
dépôt, et n'a pas été fait.

1. Poste Windows avec WSL et Docker Desktop : les données sont dans des disques virtuels sur un disque de l'hôte.
   Piste : chiffrer ce disque avec BitLocker (ou le chiffrement d'appareil, selon l'édition de Windows). **Sauvegarder
   la clé de récupération avant**, puis vérifier l'état (`manage-bde -status`, en administrateur).
2. Serveur Linux : volume chiffré (`dm-crypt`, LUKS) portant les volumes Docker et les journaux des conteneurs,
   préparé avant l'installation.
3. Dans les deux cas : chiffrer à part toute sauvegarde qui quitte le disque, puis tester une restauration.

La piste Windows n'a **pas été vérifiée** sur ce poste.

## Essai en staging et dimensionnement (01/12)

Points de vigilance du sujet : essayer en staging avant toute production, et ne pas sous-estimer le dimensionnement.

- **Staging** (mêmes fichiers Compose que la production, HTTPS) : `dev-elk` le déploie désormais par défaut
  (`ELK_APP_ENV=dev` pour l'environnement de développement). Réussi sur le poste et sur un runner GitHub (relance du
  run 46646075595 ; le premier lancement avait échoué avant ELK, Maven Central répondant « 429 ») : relance de la pile,
  17 essais sur 17, collecte DORA, trois tableaux de bord. Le certificat interne du front est **vérifié** avec son
  autorité ; les essais exigent des événements du projet Compose essayé.
- **Dimensionnement** : [`ELK_DIMENSIONNEMENT.md`](ELK_DIMENSIONNEMENT.md) (essai de 30 minutes en staging,
  72 000 requêtes sans perte ; disque à prévoir ; seuils d'alerte proposés, aucune alerte en place).

ELK n'est **pas** déployé en production, et réussir en staging n'y suffirait pas : un seul nœud, disque non chiffré,
pas d'alerte, rien d'essayé sur plusieurs jours.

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

### Contenu des journaux

Repères tirés du guide de journalisation de l'OWASP :

| Sujet | Préconisation | Dans MicroCRM |
|---|---|---|
| Chaque événement | quand, où, qui, quoi, type et gravité ; adresse source et identifiant d'interaction recommandés | date, chemin, code, durée, adresse IP ; **pas d'identifiant commun** au front et au back ; pas d'utilisateur (pas d'authentification) |
| Événements à garder | authentifications, refus d'accès, échecs de validation, actions d'administration, démarrages et arrêts | requêtes et refus HTTP (front), démarrage, avertissements et erreurs (back) ; le reste à ajouter avec les fonctions concernées |
| À exclure | mots de passe, jetons, clés, données de carte | en-têtes et paramètres d'URL retirés du journal du front |
| Données personnelles | supprimer ou pseudonymiser ce qui n'est pas utile | adresses électroniques masquées ; noms et téléphones non reconnus |
| Injection | format structuré, valeurs reçues nettoyées et limitées en taille | JSON ; **taille des valeurs non limitée** par le projet |

Noms de champs : **ECS**. Le back l'écrit déjà ; les journaux de Caddy ont leur propre JSON, à convertir dans
Logstash (date, adresse IP, méthode, chemin, code, durée).

### Adresses IP

**Décision (30/11, utilisateur) : les adresses IP sont gardées, les analyses en ont besoin.** Le lot 1 écrit
`remote_ip` et `client_ip` dans les journaux d'accès et d'erreur de Caddy. Le port source et les en-têtes sont retirés.

Une adresse IP est à traiter comme une **donnée personnelle**. Conséquences :

| Sujet | À faire |
|---|---|
| Finalité | écrire les analyses prévues (sécurité, origine du trafic…) et s'y tenir ; information des visiteurs et base légale à valider avec la personne chargée de la protection des données si les données sont réelles |
| Durée | la fixer pour **chaque copie** : journaux Docker, files de Logstash, Elasticsearch, sauvegardes. Repère de la CNIL : 6 mois à 1 an, énoncé pour la journalisation des utilisateurs habilités, pas pour des visiteurs anonymes |
| Accès | comptes nommés ou par usage, droits minimaux ; qui n'a pas besoin des adresses n'a pas accès à l'index qui les contient. Cacher un champ dans Kibana semble relever des offres payantes |
| Transport et stockage | chiffrés (voir « Chiffrement ») |
| Partage | captures et exports du rapport : données d'essai, ou adresses masquées |

**Exactitude, à vérifier avant d'analyser** : `client_ip` vaut aujourd'hui `remote_ip`, l'adresse que voit Caddy.

- Avec Docker (Docker Desktop, WSL, redirection de port), Caddy peut voir une passerelle au lieu du visiteur :
  **non vérifié** sur ce projet.
- Derrière un ingress ou un répartiteur, Caddy voit celui-ci : déclarer `TRUSTED_PROXIES`, limité aux adresses de ce
  proxy, pour que `client_ip` reprenne l'adresse qu'il transmet. Sans cela, un `X-Forwarded-For` envoyé par un client
  est ignoré (contrôlé par `check_logs.sh`).

**Dans Elasticsearch** : champ de type `ip` (recherche par plage), par exemple `source.ip` en ECS. La géolocalisation
(processeur `geoip`) est possible ; ses positions sont estimées.

**Autres techniques, non retenues** : suppression (aucune analyse par origine), troncature (réseau seulement),
empreinte avec clé (corrélation sans l'adresse, avec Logstash). Elles restent utiles pour un index ou un export
destiné à un public plus large.

### Adresses électroniques

`/persons/search/findByEmail?email=…` (exposé par Spring Data REST) met une adresse électronique dans l'URL. Au lot 1,
à l'écriture des journaux : paramètres et en-têtes retirés, adresses électroniques masquées, y compris dans les
erreurs du back. Détail et limites : [`DEPLOIEMENT.md`](DEPLOIEMENT.md), « Journaux ».

### Chiffrement

**Décision (30/11, utilisateur) : chiffrement prévu en transit et au stockage.** Pour la démonstration, la pile est
d'abord mise en place **sans chiffrement du disque**, ajouté dans un second temps. Proposition : activer le TLS dès la
première mise en place.

**En transit**

| Liaison | Protection | Remarque |
|---|---|---|
| journaux Docker → Filebeat | aucune liaison réseau | lecture locale de fichiers, à protéger par les droits |
| Filebeat → Logstash | TLS | à configurer à la main ; certificat de Logstash vérifié par Filebeat |
| Logstash → Elasticsearch | HTTPS | autorité d'Elasticsearch déclarée dans Logstash ; compte limité à l'écriture |
| Kibana → Elasticsearch | HTTPS | couvert par l'enrôlement de la configuration automatique, sous ses conditions ; à vérifier avec Compose |
| navigateur → Kibana | HTTPS | **non activé** par la configuration automatique |
| script DORA → ELK | HTTPS | compte dédié |
| entre nœuds Elasticsearch | TLS de transport | requis en production à plusieurs nœuds |

La vérification des certificats n'est pas désactivée. Clés privées et mots de passe ne sont pas commités ;
les réglages qui l'acceptent vont dans le keystore. Hors ELK, la liaison Caddy → back reste en HTTP sur le réseau
interne : elle ne transporte pas les journaux.

**Au stockage**

Elasticsearch auto-hébergé ne chiffre pas ses données par défaut : Elastic recommande de chiffrer le **disque**
(par exemple `dm-crypt`). Le chiffrement doit couvrir toutes les copies : volume d'Elasticsearch, journaux des
conteneurs, files de Logstash, sauvegardes (chiffrées à part si elles quittent le disque).

Sur le poste WSL, les données sont dans un disque virtuel : chiffrer le disque de la machine hôte (BitLocker, par
exemple) est la piste à étudier, **non vérifiée**. Le chiffrement du disque protège contre le vol du disque ou de la
machine éteinte, **pas** contre un compte autorisé ou compromis sur le système en marche.

**En deux temps**

| Temps | Contenu | Données |
|---|---|---|
| Démonstration, mise en place | authentification, droits, TLS, ports limités à `127.0.0.1`, durées de conservation ; disque non chiffré | **d'essai uniquement** |
| Démonstration, second temps | chiffrement du disque et des sauvegardes, puis vérification | d'essai |
| Données réelles | tout ce qui précède **avant** la première donnée | réelles |

Tant que le disque n'est pas chiffré, les adresses IP sont en clair sur le disque.

### Sécurité, conservation et intégrité

- Authentification d'Elasticsearch active, ports limités à `127.0.0.1`, mots de passe dans un fichier `.env` non
  suivi par Git.
- Un compte par usage (collecte, consultation, administration), avec les droits minimaux.
- Elasticsearch : flux de données et cycle de vie (ILM) pour le renouvellement et la suppression.
- **Journaux Docker : le projet ne règle pas leur rotation.** À limiter en taille et en nombre, puisqu'ils contiennent
  les adresses IP ; une limite de taille ne garantit pas une durée.
- Intégrité : aucun compte de consultation ne peut modifier ni supprimer ; copie protégée selon le risque. Le
  chiffrement n'y suffit pas.
- Le journal d'audit d'Elasticsearch (qui a consulté quoi) est classé dans les offres payantes.

### Tableaux de bord

Trafic, erreurs HTTP, temps de réponse (dont le 95e centile), erreurs du back, écritures et refus d'accès. Les
mesures HTTP viennent de Caddy. Les journaux ne couvrent ni les erreurs du navigateur, ni le processeur et la
mémoire (Metricbeat, hors périmètre initial). La disponibilité demanderait une sonde, par exemple Heartbeat.

### Alertes

L'offre gratuite Basic semble limiter les alertes de Kibana aux connecteurs « index » et « journal du
serveur » ; courriel et Slack seraient payants. Source ancienne, matrice officielle non confirmée : **à
vérifier**.

## Métriques DORA

**Collecte en place** depuis le 01/12 : [`DORA.md`](DORA.md) (définitions, mesures, limites ; incidents déclarés dans un
fichier versionné, les issues étant désactivées). La suite de cette section est l'étude d'origine.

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
- **Mémoire** (estimation de l'étude, remplacée par les mesures de [`ELK_DIMENSIONNEMENT.md`](ELK_DIMENSIONNEMENT.md)) :

| Composant | Plafond | Tas Java |
|---|---|---|
| Elasticsearch | 2 Go | 1 Go |
| Logstash | 1 Go | 512 Mo |
| Kibana | 1 Go | — |
| Filebeat | 256 Mo | — |

  Soit environ 4 Go. Le poste WSL a 7,8 Gio, dont 3,6 disponibles à la mesure : **trop juste** sans augmenter la
  mémoire de WSL ou arrêter d'autres services (minikube, autres piles).
- **Machine** : `vm.max_map_count` vaut 262144 ; la documentation Docker actuelle demande 1048576.
- **Conservation** : 7 jours en staging pour commencer (politique ILM), puis ajustement selon le volume mesuré et la
  finalité. C'est un choix de départ, pas une norme.

## Caddy

Caddy produit des journaux d'accès JSON dès qu'ils sont activés. nginx peut aussi produire du JSON
(`log_format escape=json`, module nginx de Filebeat) : l'argument pour garder Caddy est qu'il y a **moins de
configuration à changer**, pas qu'il serait le seul à convenir.

## Lots proposés

| Lot | Contenu | Remarque |
|---|---|---|
| 1 | **fait** : journaux JSON du front et du back, masquage, test de l'adresse témoin | un commit `feat` publie une pré-version à la fusion |
| 2 | **fait** : `deploy/elk/` : installer et vérifier chaque composant, puis les relier, avec authentification, droits, TLS, cycle de vie et rotation des journaux Docker | données d'essai ; disque non chiffré |
| 3 | **fait** : tableaux de bord performance et sécurité (dont analyses par adresse IP) | vérifier d'abord l'adresse réellement vue par Caddy |
| 4 | **fait** : collecte DORA, définitions et tests | |
| 5 | **fait** : `dev-elk`, documentation, captures, début du rapport de performance | alertes selon la licence |
| 6 | chiffrement du disque et des sauvegardes, puis vérification | second temps ; obligatoire avant toute donnée réelle |

## Décisions à prendre

1. Où tourne ELK : poste WSL (staging Compose, proposé) ou hébergement dédié.
2. Canal d'alerte et licence.
3. Source des incidents pour DORA (issues `incident` proposées).
4. Durée de conservation, pour chaque copie.
5. Analyses qui utilisent les adresses IP (finalité à écrire).

Déjà prises le 30/11 : adresses IP gardées ; chiffrement en transit et au stockage, disque dans un second temps pour la
démonstration.

## Sources

Consultées par recherche web ; à revérifier au moment de la mise en place.

- [Fins de maintenance Elastic](https://www.elastic.co/support/eol)
- [Guide de mise à niveau](https://www.elastic.co/docs/deploy-manage/upgrade/deployment-or-cluster/upgrade-717)
- [Versions de Beats](https://endoflife.date/beats)
- [Elasticsearch avec Docker](https://www.elastic.co/docs/deploy-manage/deploy/self-managed/install-elasticsearch-docker-prod)
- [Abonnements Elastic](https://www.elastic.co/subscriptions)
- [Discussion sur les alertes en Basic](https://discuss.elastic.co/t/what-can-i-do-with-kibana-alerts-with-basic-free-and-open-2-subscription/278785)

Ajoutées le 30/11 :

- [OWASP, journalisation](https://cheatsheetseries.owasp.org/cheatsheets/Logging_Cheat_Sheet.html)
- [CNIL, recommandation de 2021 sur la journalisation](https://www.cnil.fr/fr/la-cnil-publie-une-recommandation-relative-aux-mesures-de-journalisation)
  (un projet révisé a été mis en consultation ; adoption non vérifiée)
- [Sécurité Elastic](https://www.elastic.co/docs/deploy-manage/security) et
  [configuration initiale](https://www.elastic.co/docs/deploy-manage/security/self-setup)
- [Flux de données](https://www.elastic.co/docs/manage-data/data-store/data-streams) et
  [cycle de vie des index](https://www.elastic.co/docs/manage-data/lifecycle/index-lifecycle-management)
- [Offres auto-hébergées](https://www.elastic.co/pricing/self-managed) ; sauvegardes chiffrées et connecteurs d'alerte
  **non confirmés** pour l'offre gratuite
- [Journaux de Caddy](https://caddyserver.com/docs/caddyfile/directives/log),
  [processeur `geoip`](https://www.elastic.co/docs/reference/enrich-processor/geoip-processor)
