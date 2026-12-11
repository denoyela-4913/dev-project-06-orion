# ELK sur AWS : recevoir et récupérer les journaux

Mode d'emploi pour lancer ELK à côté de l'application sur AWS, ici le **staging**, en tirer les résultats et les
ranger. Pour la production, voir « Sur la production » plus bas. Détail des ressources créées :
[`deploy/ansible/README.md`](../deploy/ansible/README.md), « ELK sur AWS » ; contenu de la pile :
[`deploy/elk/README.md`](../deploy/elk/README.md).

```text
 instance de l'application                    instance ELK (8 Gio), même réseau
 conteneurs front, back ── fichiers ─▶ Filebeat ── 5044, TLS mutuel ─▶ Logstash ─▶ Elasticsearch ─▶ Kibana
                                                                                                      │
 votre poste ◀── rapports (report) et tunnel (kibana), par Session Manager ───────────────────────────┘
```

Aucun port n'est ouvert sur Internet. Le port 5044 n'accepte que la machine de l'application. La clé privée de Filebeat
est créée sur cette machine et n'en sort pas.

## Avant de commencer

- Les outils de [`DEPLOIEMENT_AWS.md`](DEPLOIEMENT_AWS.md), « Avant de commencer », puis `aws login`.
- L'application de l'environnement **doit déjà tourner** sur AWS.
- Les deux machines sont **facturées** tant qu'elles existent. Compter environ une demi-heure pour tout créer.
- Tant que votre staging existe, le workflow `staging-aws` de la CI ne peut pas créer le sien : ne pas le laisser en
  place pendant qu'une demande de fusion attend.

## Lancer, sur le staging

Depuis la racine du dépôt :

```bash
scripts/aws/staging_aws.sh create                          # l'application (adresse d'alerte : ALERT_EMAIL ou terraform.tfvars)
scripts/aws/elk_aws.sh create staging --application        # la machine ELK, dans le réseau du staging
scripts/aws/elk_aws.sh connect staging                     # Filebeat sur la machine de l'application
scripts/aws/staging_aws.sh test                            # un peu de trafic, à rejouer à volonté
```

`connect` se termine par un essai de la liaison : s'il réussit, les journaux arrivent. Les trois commandes `elk_aws.sh`
sont rejouables.

Application sur EKS : mêmes commandes `elk_aws.sh` ([`DEPLOIEMENT_AWS.md`](DEPLOIEMENT_AWS.md), « Journaux vers ELK »).

## Sur la production

L'application est déjà en place ([`DEPLOIEMENT_AWS.md`](DEPLOIEMENT_AWS.md)) : `staging_aws.sh` n'intervient pas.

```bash
scripts/aws/elk_aws.sh create production --application
scripts/aws/elk_aws.sh connect production                  # rien n'est redémarré dans l'application
scripts/aws/elk_aws.sh report production                   # rapports-elk/production/
scripts/aws/elk_aws.sh kibana production
scripts/aws/elk_aws.sh destroy production                  # l'ELK seul ; l'application reste en place
```

- Les journaux déjà écrits et encore présents sur la machine sont repris, pas seulement les nouveaux.
- L'état Terraform de cet ELK est écrit dans le dossier d'où la commande est lancée
  (`deploy/terraform/elk/production.tfstate`) : lancer toutes les commandes depuis le même.
- Pour supprimer l'application de production, détruire cet ELK d'abord.

## Récupérer les résultats

**Rapports, sur le poste.**

```bash
scripts/aws/elk_aws.sh report staging
```

| Fichier dans `rapports-elk/staging/` | Contenu |
|---|---|
| `journaux-<date>.md` et `.json` | événements reçus et période ; réponses HTTP par classe ; durée des requêtes (p50, p95, p99) ; chemins et adresses les plus fréquents ; erreurs du back |
| `elk-<date>.md` et `.json` | état de la pile : services, mémoire, disque, index |

**Kibana, pour chercher et filtrer.**

```bash
scripts/aws/elk_aws.sh kibana staging      # laisser ouvert ; Ctrl+C pour fermer
```

Ouvrir <https://localhost:5601> (le navigateur signale le certificat, créé sur la machine), compte `microcrm_viewer`.
Le script affiche la commande qui donne le mot de passe. Les tableaux de bord de MicroCRM y sont déjà.

L'application n'étant accessible que par un tunnel, l'adresse des clients lue dans les journaux est celle du réseau
interne de Docker (`172.…`) : elle ne distingue pas les personnes.

## Où les garder

- `rapports-elk/` est **ignoré par git** et le reste : les rapports contiennent des adresses IP. Ne pas les commiter, les
  joindre à une demande de fusion ni les publier.
- Pour garder un résultat, copier le dossier daté dans un espace privé, hors du dépôt. Pour le montrer, retirer d'abord
  les adresses.
- Les données d'ELK ne sont sauvegardées nulle part : **lancer `report` avant `destroy`**.

## Arrêter

**ELK d'abord, l'application ensuite** : le groupe de sécurité de l'application ne peut pas être supprimé tant qu'une
règle d'ELK le désigne.

```bash
scripts/aws/elk_aws.sh report staging
scripts/aws/elk_aws.sh destroy staging
scripts/aws/staging_aws.sh destroy
```

Chacune des deux destructions contrôle ce qui reste et échoue en le listant. En production, voir ci-dessus.

## En cas de problème

| Constat | Cause probable et geste |
|---|---|
| `connect` : « Il faut une instance … et un ELK créé dans son réseau » | application arrêtée, ou ELK créé sans `--application` |
| `connect` : « Filebeat joint Logstash » échoue | ELK arrêté ou pas fini : `elk_aws.sh verify staging`, puis relancer `connect` |
| rapport : « Aucun journal reçu » | aucun trafic depuis la liaison, ou liaison non faite : `staging_aws.sh test`, puis `report` |
| application ou ELK recréé | relancer `connect` : le certificat est redemandé si l'autorité a changé |
| passer un ELK isolé à `--application` | sa machine est remplacée : ses données sont perdues |

Si la pile de l'application porte un autre nom que `microcrm-staging` ou `microcrm`, le donner par `APP_STACK=<nom>`.
