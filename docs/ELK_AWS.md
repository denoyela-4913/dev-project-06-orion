# ELK sur AWS : recevoir et récupérer les journaux

Mettre ELK à côté de l'application sur AWS, en tirer les résultats, les garder, le détruire. Les commandes seules sont
dans [`EXPLOITATION.md`](EXPLOITATION.md#8-journaux-dans-elk). Détail des ressources créées :
[`deploy/ansible/README.md`](../deploy/ansible/README.md), « ELK sur AWS » ; contenu de la pile :
[`deploy/elk/README.md`](../deploy/elk/README.md).

```text
 nœuds de l'application                       instance ELK (8 Gio), même réseau
 conteneurs front, back ── fichiers ─▶ Filebeat ── 5044, TLS mutuel ─▶ Logstash ─▶ Elasticsearch ─▶ Kibana
                                                                                                      │
 votre poste ◀── rapports (report) et tunnel (kibana), par Session Manager ───────────────────────────┘
```

Aucun port n'est ouvert sur Internet. Le port 5044 n'accepte que la machine de l'application. La clé privée de Filebeat
est créée sur cette machine et n'en sort pas.

## Avant de commencer

- Les outils de [`DEPLOIEMENT_AWS.md`](DEPLOIEMENT_AWS.md), « Avant de commencer », puis `aws login`.
- L'application de l'environnement **doit déjà tourner** sur AWS.
- L'application et la machine ELK sont **facturées** tant qu'elles existent. Compter environ une demi-heure pour ELK.
- Un ELK de **staging** se détruit à la main : aucun arrêt automatique.

## Lancer

L'application tourne sur EKS (production, ou [staging à part](DEPLOIEMENT_AWS.md#staging-eks-à-part)). Depuis la racine
du dépôt, `production` ou `staging` :

```bash
scripts/aws/elk_aws.sh create production --application     # la machine ELK, dans le réseau du cluster
scripts/aws/elk_aws.sh connect production                  # Filebeat sur les nœuds ; rien n'est redémarré
scripts/aws/elk_aws.sh report production                   # rapports-elk/production/
scripts/aws/elk_aws.sh kibana production
```

`connect` se termine par un essai de la liaison : s'il réussit, les journaux arrivent. Les commandes sont rejouables.

- Les journaux déjà écrits et encore présents sur les nœuds sont repris, pas seulement les nouveaux.
- L'état Terraform de cet ELK est écrit dans le dossier d'où la commande est lancée
  (`deploy/terraform/elk/<environnement>.tfstate`) : lancer toutes les commandes depuis le même clone.

**Ancien chemin EC2** ([`DEPLOIEMENT_AWS.md`](DEPLOIEMENT_AWS.md#ancien-chemin--instance-ec2)) : créer d'abord
l'application avec `scripts/aws/staging_aws.sh create`, puis les mêmes commandes `elk_aws.sh ... staging` ;
`scripts/aws/staging_aws.sh test` produit un peu de trafic.

## Récupérer les résultats

**Rapports, sur le poste.**

```bash
scripts/aws/elk_aws.sh report production
```

| Fichier dans `rapports-elk/production/` | Contenu |
|---|---|
| `journaux-<date>.md` et `.json` | événements reçus et période ; réponses HTTP par classe ; durée des requêtes (p50, p95, p99) ; chemins et adresses les plus fréquents ; erreurs du back |
| `elk-<date>.md` et `.json` | état de la pile : services, mémoire, disque, index |

**Kibana, pour chercher et filtrer.**

```bash
scripts/aws/elk_aws.sh kibana production   # laisser ouvert ; Ctrl+C pour fermer
```

Ouvrir <https://localhost:5601> (le navigateur signale le certificat, créé sur la machine), compte `microcrm_viewer`.
Le script affiche la commande qui donne le mot de passe. Les tableaux de bord de MicroCRM y sont déjà.

L'application n'étant accessible que par un tunnel ou un port-forward, l'adresse des clients lue dans les journaux est
une adresse interne : elle ne distingue pas les personnes.

## Où les garder

- `rapports-elk/` est **ignoré par git** et le reste : les rapports contiennent des adresses IP. Ne pas les commiter, les
  joindre à une demande de fusion ni les publier.
- Pour garder un résultat, copier le dossier daté dans un espace privé, hors du dépôt. Pour le montrer, retirer d'abord
  les adresses.
- **Rien n'est sauvegardé automatiquement** : avant `destroy`, exporter (ci-dessous).

## Garder les journaux et les remettre

```bash
scripts/aws/elk_aws.sh export production                            # ../elk-archives/production/<date>/
scripts/aws/elk_aws.sh import production ../elk-archives/production/<date>   # dans un ELK neuf
```

L'archive contient tous les journaux, les mesures DORA et les tableaux de bord ; `report` n'en donne qu'un résumé.
Détail, et import dans un ELK du poste : [`EXPLOITATION.md`](EXPLOITATION.md#9-backup-et-restore-delk).

## Arrêter

**ELK d'abord, l'application ensuite** : le réseau de l'application ne peut pas être supprimé tant qu'ELK y est.

```bash
scripts/aws/elk_aws.sh export production
scripts/aws/elk_aws.sh destroy production     # l'ELK seul ; l'application reste en place
```

La destruction contrôle ce qui reste et échoue en le listant. La session de l'application se ferme ensuite
([`EXPLOITATION.md`](EXPLOITATION.md#2-session-aws--ouvrir-prolonger-fermer)).

## En cas de problème

| Constat | Cause probable et geste |
|---|---|
| `connect` : « ELK n'est pas dans le réseau de l'application » | ELK créé sans `--application` |
| `connect` : « Il faut une instance … et un ELK créé dans son réseau » | chemin EC2 : application arrêtée |
| `connect` : « Filebeat joint Logstash » échoue | ELK arrêté ou pas fini : `elk_aws.sh verify staging`, puis relancer `connect` |
| rapport : « Aucun journal reçu » | aucun trafic depuis la liaison, ou liaison non faite : utiliser l'application, puis `report` |
| application ou ELK recréé | relancer `connect` : le certificat est redemandé si l'autorité a changé |
| passer un ELK isolé à `--application` | sa machine est remplacée : ses données sont perdues |

Le nom de la pile de l'application est reconnu seul (`microcrm` ou `microcrm-eks-staging` sur EKS). Sinon :
`APP_STACK=<nom>`.
