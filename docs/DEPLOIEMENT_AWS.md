# Déployer sur AWS

Procédure pour déployer, exploiter et supprimer MicroCRM sur AWS avec Terraform (code : [`deploy/terraform/aws/`](../deploy/terraform/aws)). Une instance EC2 sans accès depuis Internet : l'API n'a pas d'authentification, on passe par un tunnel Session Manager. L'instance garde les données sur son disque.

## Architecture

```text
 Votre poste                                   AWS, région eu-north-1 (Stockholm)
 navigateur ── https://localhost:4443 ──┐      ┌─ VPC dédié, un sous-réseau public ───────────────┐
 aws ssm start-session (tunnel) ────────┼─────▶│ EC2 t3.small, Ubuntu 24.04, disque chiffré       │
                                        │ SSM  │   Docker Compose « production » du dépôt         │
                                        │      │   Caddy (127.0.0.1:443) ─▶ back + PostgreSQL       │
                                        │      │ AUCUNE règle entrante ; sortie web (80, 443)     │
                                        │      └──────┬───────────────────────────────────────────┘
 GHCR (images par empreinte) ◀──────────┘             │ sauvegarde quotidienne
 CloudWatch (alarmes) ─▶ SNS ─▶ courriel       S3 : chiffré, versionné, privé, 30 jours
 AWS Budgets ─▶ courriel
```

## Avant de commencer

1. Compte protégé : MFA sur le compte racine, et **ne pas travailler avec lui**. Utiliser un accès IAM Identity Center
   (ou un utilisateur IAM avec MFA) autorisé sur EC2, VPC, IAM, S3, SNS, CloudWatch, Budgets et Systems Manager.
2. Outils : AWS CLI 2, greffon Session Manager, Terraform 1.17.
3. Se connecter (`aws sso login`, ou le profil configuré), puis `export AWS_PROFILE=<profil>` et vérifier le compte :
   `aws sts get-caller-identity`. **Aucune clé dans le dépôt, dans un fichier du projet ou dans une conversation.**
   Aides : `source scripts/aws/env_credentials.sh` (ajouter `login` si la session a expiré) et `scripts/aws/diag_env.sh`.
   Les données personnelles restent hors de Git : session et compte dans `~/.aws/`, adresse d'alerte dans
   `terraform.tfvars`, identifiants des ressources dans `terraform.tfstate` (les deux sont ignorés).
4. `cp deploy/terraform/aws/terraform.tfvars.example deploy/terraform/aws/terraform.tfvars`, puis le compléter
   (fichier ignoré par Git). Empreintes : `gh release download vX.Y.Z --pattern images-digests.env -O -`.
   La dernière version **stable** est ancienne (v0.2.4, sans les journaux structurés) ; les pré-versions ont passé le
   staging de la CI mais n'ont pas été promues. Le choix est à faire explicitement.

## Déployer

```bash
cd deploy/terraform/aws
terraform init -lockfile=readonly
terraform plan -out=tfplan          # relire : 25 ressources à la création, aucune règle entrante
terraform apply tfplan              # crée les ressources : la consommation (crédits ou facture) commence
```

Puis :

1. **Confirmer l'abonnement** dans le courriel d'AWS Notifications : sans cela, aucune alarme n'arrive.
2. Attendre quelques minutes, ouvrir un terminal (`terraform output -raw shell_command`), puis vérifier :
   `cloud-init status --wait` et `sudo microcrm status` (deux services « healthy »). En cas d'échec :
   `/var/log/cloud-init-output.log`.
3. Ouvrir le tunnel (`terraform output -raw tunnel_command`) et, dans un autre terminal, depuis la racine du dépôt :
   `SMOKE_INSECURE=1 scripts/smoke_test.sh https://localhost:4443`.
4. Dans le navigateur : <https://localhost:4443>. Le certificat vient de l'autorité interne de Caddy : avertissement
   attendu.

`terraform.tfstate`, créé sur le poste, décrit les ressources et contient l'adresse d'alerte : ignoré par Git, **à
conserver** (sans lui, Terraform ne sait plus ce qu'il a créé). Un état distant chiffré est à prévoir ensuite.

## Exploiter (sur l'instance)

| Action | Commande |
|---|---|
| état | `sudo microcrm status` |
| sauvegarder maintenant (courte coupure) | `sudo microcrm backup` ; chaque jour à 02 h UTC |
| lister | `sudo microcrm list` |
| restaurer, **efface les données actuelles** | `sudo CONFIRM=oui microcrm restore <nom>` |
| nouvelle version | `sudo microcrm deploy <empreinte front> <empreinte back>` : sauvegarde, mise à jour, retour arrière en cas d'échec (les données ne sont pas rétablies d'office) |

**Ne jamais recréer l'instance pour mettre à jour** : les données sont sur son disque. Terraform ignore donc les
changements de l'image Ubuntu et du script de démarrage ; une évolution des fichiers Compose ou de l'outil `microcrm`
doit être copiée sur l'instance à la main (pas encore automatisé).

## Répéter la mise en production (staging jetable)

`scripts/staging_aws.sh` rejoue sur AWS le passage d'une version à la suivante, puis détruit tout :

```bash
aws login
scripts/staging_aws.sh plan                # ce qui serait créé ; ne crée rien
scripts/staging_aws.sh all                 # tout le cycle (KEEP=1 pour garder le staging)
```

Étape par étape : `create`, `test`, `upgrade`, puis **`destroy`** (l'instance est facturée jusque-là).

1. installation neuve avec la version « Latest » (`FROM_VERSION`) ;
2. test de santé à travers un tunnel Session Manager (<https://localhost:4444>) ;
3. écriture d'une donnée témoin, `microcrm deploy` de la release la plus récente (`TO_VERSION`), contrôle que le front
   et le back tournent avec les empreintes de cette release, nouveau test, puis contrôle que la donnée est toujours là ;
4. destruction, compartiment des sauvegardes compris, et contrôle qu'il ne reste rien.

Ressources nommées `microcrm-staging`, état Terraform à part (`staging.tfstate`, à conserver tant que le staging
existe) : la production n'est pas touchée. Traces à l'écran et dans `logs/staging-aws/` : un journal par lancement
(`.log`, numéro de compte masqué) et la sortie de Terraform à part (`.terraform.log`). L'adresse des alertes vient de
`terraform.tfvars` ou de `ALERT_EMAIL` ; AWS envoie à chaque création un courriel de confirmation, à ignorer.

Avant de créer quoi que ce soit, le script vérifie que les identifiants fonctionnent et que le dernier `aws login` est
assez récent pour un cycle complet (une session dure au plus 12 h). L'heure des connexions est notée dans
`logs/aws-login.log` (ignoré par git) par `source scripts/aws/env_credentials.sh login` ; après un `aws login` fait à la
main : `source scripts/aws/env_credentials.sh noter`.

Limites : les fichiers Compose et l'outil `microcrm` sont ceux du dépôt courant, y compris pour la version de départ ; pas
de test de bout en bout (Playwright) ; lancé depuis un poste, pas encore par la CI.

## Arrêter et redémarrer

Depuis `deploy/terraform/aws/`, avec le profil AWS actif :

```bash
aws ec2 stop-instances --region eu-north-1 --instance-ids "$(terraform output -raw instance_id)"
aws ec2 start-instances --region eu-north-1 --instance-ids "$(terraform output -raw instance_id)"
```

L'instance arrêtée garde son disque (donc la base). Docker doit relancer les conteneurs au démarrage
(`restart: unless-stopped`) : **ce redémarrage n'a pas encore été essayé.** Le vérifier avec `sudo microcrm status`.
La sauvegarde quotidienne n'a pas lieu tant que l'instance est arrêtée.

## Supprimer

Sauvegarder ce qui doit l'être, puis vider le compartiment S3 (**toutes les versions**, depuis la console : « Empty »),
puis `terraform destroy`. Le compartiment non vide bloque la suppression : c'est voulu. Vérifier ensuite dans la
console de facturation qu'il ne reste rien.

