# PostgreSQL et plusieurs instances sur Kubernetes

Avec HSQLDB, la base vivait **dans** le processus du back : une seule instance possible, et une coupure à chaque
mise à jour. Avec **PostgreSQL séparé**, le back ne garde plus aucun état : on peut en lancer plusieurs, en perdre un,
le remplacer sans interrompre le service.

## Qui crée quoi

| Élément | Créé par | Pourquoi là |
|---|---|---|
| Espace de noms, quotas | module Terraform `platform` | socle de l'environnement |
| **Base PostgreSQL** (StatefulSet, volume, Secret, NetworkPolicy) | module Terraform **`database`** | cycle de vie propre : un `helm rollback` ou `uninstall` ne touche pas aux données |
| Back et front | chart Helm (module `microcrm`) | ce qui change à chaque version |

L'ordre est imposé par `depends_on` : la base est prête **avant** l'installation du chart.

## La base

| Choix | Raison |
|---|---|
| **StatefulSet** à une instance, volume 5 Gi | identité et disque stables ; haute disponibilité hors périmètre (point de panne unique) |
| image épinglée par **empreinte** (PostgreSQL 18.7) | même image que le Compose |
| sans root (999), système de fichiers en lecture seule, aucune capacité | niveau « restricted » imposé par l'espace de noms |
| mot de passe **généré par Terraform**, monté en **fichier** (`POSTGRES_PASSWORD_FILE`) | pas dans Git, pas dans l'environnement du conteneur |
| **NetworkPolicy** : seul le back de la release joint le port 5432 | le front et les autres pods n'ont aucune raison d'y accéder |

**Limite** : le mot de passe est dans l'**état Terraform** (local aujourd'hui). Un état distant chiffré est nécessaire avant
un vrai hébergement.

## Le back et ses instances

- Le chart active le profil `postgres` (`database.enabled`) : Flyway crée le schéma, Hibernate le **valide**.
- Mot de passe lu via `configtree:/run/secrets/db/` (un fichier par propriété Spring).
- **2 instances** du back et du front en staging et production (`values-prodlike.yaml`), mise à jour **`RollingUpdate`**
  avec `maxUnavailable: 0` et `maxSurge: 1` : un pod de plus avant d'en retirer un.
- **PodDisruptionBudget** : une instance au moins reste disponible pendant une maintenance du cluster.
- **Arrêt en douceur** : `preStop: sleep 5` laisse le service retirer le pod, puis Spring finit les requêtes en cours.
- **Connexions** : `(instances + 1) × taille du pool ≤ max_connections` (100) ; le chart refuse sinon (`fail`).
  Exemple : (2 + 1) × 10 = 30.
- **Données d'exemple** désactivées (`app.initial-data.enabled=false`) : deux instances qui démarrent ensemble
  pourraient les insérer deux fois.

## Sauvegarde et restauration

| | Avant (volume HSQLDB) | Maintenant (PostgreSQL) |
|---|---|---|
| Sauvegarde | arrêt du back, copie du volume (~1 min de coupure) | `pg_dump` au format personnalisé, **sans coupure** |
| Restauration | arrêt du back, remplacement du volume | `pg_restore --clean`, back arrêté le temps de la restauration |
| Fichier | `.tar.gz` | `.dump` |

## Comment on l'a vérifié (02/12/2026)

Sur minikube, `scripts/deploy_demo.sh` puis `scripts/test_replicas.sh` : 2/2 instances prêtes ; une donnée écrite par une
instance lue 12 fois sur 12 ; perte d'un pod et mise à jour sans requête échouée ; sauvegarde, restauration, annulation
Helm et retour arrière.

## Dans Orion

`deploy/terraform/modules/database/`, `deploy/helm/microcrm/` (`values.yaml`, `back-deployment.yaml`, `back-pdb.yaml`),
`scripts/backup.sh`, `restore.sh`, `test_replicas.sh`, `docs/DEPLOIEMENT.md`.
