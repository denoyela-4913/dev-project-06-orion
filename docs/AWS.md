# Déploiement sur AWS

État au 03/12/2026 : **essayé les 01/12 et 02/12, puis entièrement détruit** (`terraform destroy`) : aucune ressource AWS
ne tourne. Code : [`deploy/terraform/aws/`](../deploy/terraform/aws). Les essais du 02/12 (PostgreSQL, sauvegarde et
restauration `pg_dump`, Ansible sur machine vierge) sont dans [`ANSIBLE.md`](ANSIBLE.md).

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

| Choix | Raison |
|---|---|
| **Aucun accès depuis Internet** | l'API n'a pas d'authentification ([`SECURITE.md`](SECURITE.md)) ; on passe par un tunnel Session Manager, sans SSH ni clé |
| Une instance EC2 et Docker Compose | les fichiers sont ceux que le staging essaie ; la base est un PostgreSQL séparé (Compose), une seule instance de la base ; Kubernetes managé coûterait bien plus (plan de contrôle facturé en plus des machines) |
| Images par **empreinte** | on déploie exactement les images validées par le staging |
| Sous-réseau public sans règle entrante | l'instance doit sortir (images, paquets, services AWS) ; une passerelle NAT coûterait plus que l'instance |
| `t3.small` (x86) | les images n'existent qu'en `amd64` ; les limites des conteneurs (1 Gio et 128 Mio) tiennent dans ses 2 Gio. **Non mesuré sur AWS** |
| Ubuntu 24.04 LTS | agent Session Manager préinstallé selon [AWS](https://docs.aws.amazon.com/systems-manager/latest/userguide/ami-preinstalled-agent.html), dont la liste ne cite pas 26.04 |

## Coûts estimés (instance allumée en permanence, mois de 730 h)

| Poste | Estimation (USD) | Source |
|---|---|---|
| EC2 `t3.small` à 0,0216 /h (Stockholm) | 15,8 | [agrégateur tiers](https://www.doit.com/compute/compute/aws/eu-north-1/t3.small), pas la grille officielle |
| Adresse IPv4 publique à 0,005 /h | 3,7 | [sources tierces concordantes](https://akalcloud.ai/blog/aws-public-ipv4-cost/) |
| Disque de 20 Go à 0,0836 par Go | 1,7 | [une seule source tierce](https://aws-pricing.com/eu-north-1.html), ancienne |
| S3, alarmes, courriels | moins de 1 attendu à ce volume | **non vérifié** |
| **Total** | **environ 22 par mois**, hors taxes | à vérifier avec le [calculateur AWS](https://calculator.aws/) |

- **Arrêter** l'instance (`aws ec2 stop-instances`) interrompt la facturation du calcul et de l'adresse ; le disque et
  les sauvegardes restent facturés.
- **Offre gratuite** : les comptes ouverts depuis le 15/07/2025 reçoivent des crédits et choisissent une formule ; les
  comptes plus anciens relèvent d'autres règles ([présentation](https://builder.aws.com/content/3Iv9tJEEumjb9aFubl1zmd53SlP/the-aws-free-tier-changed-what-every-new-account-gets-in-2026-and-the-five-things-to-set-up-on-day-one),
  à confirmer dans la console de facturation). Le texte du sujet (12 mois gratuits) est antérieur à ce changement.
- Le **budget** (30 USD par défaut, tout le compte) **prévient, il n'arrête rien**. Il compte la dépense **avant
  crédits et remboursements** : sinon, avec des crédits, le coût net resterait nul et aucune alerte ne partirait. Avec
  la formule gratuite, relever le solde des crédits et la date de fin : `aws freetier get-account-plan-state --region
  us-east-1`.
- Le sujet demande que les ressources restent montrables au jury ; il admet de supprimer les ressources payantes une
  fois montrées dans la soutenance enregistrée.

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

## Vérifié, et non vérifié

| Vérifié le 01/12, **sans AWS** | Comment |
|---|---|
| configuration valide ; aucune règle entrante, disque chiffré, IMDSv2, S3 privé et versionné, pas de droit de suppression, budget avant crédits | `terraform test`, fournisseur simulé (5 essais) |
| script de démarrage : analyse ShellCheck, fichiers Compose et outil reconstitués à l'identique | script rendu par Terraform |
| démarrage avec les images publiées (v0.6.1) lues sans identifiant, écoute sur `127.0.0.1`, test de déploiement | répétition sur le poste, fichiers du script rendu |
| sauvegarde et restauration (donnée supprimée retrouvée, donnée postérieure effacée), refus sans `CONFIRM`, back relancé si l'envoi échoue | répétition, **S3 remplacé par un dossier** |
| mise à jour vers des images inexistantes : retour arrière ; mise à jour vers v0.6.0 : données conservées | répétition |

La répétition a trouvé un défaut, corrigé : la sauvegarde rendait la main avant que le back soit prêt (erreur 502).

**Plan sur le compte réel (01/12, lecture seule, rien de créé)** : 25 ressources à créer à Stockholm ; `t3.small`
disponible dans les trois zones et éligible à l'offre gratuite ; image Ubuntu 24.04 trouvée ; aucune ressource du même
nom.

## Premier déploiement réel (01/12)

| Essai sur AWS | Résultat |
|---|---|
| `terraform apply` du plan relu | 25 ressources créées en environ une minute ; ensuite, `terraform plan` : aucun écart |
| premier démarrage de l'instance | **échec** après environ 7 minutes : téléchargement de l'AWS CLI (snap) coupé par le serveur distant |
| cause | depuis l'instance, `api.snapcraft.io` répondait à 3 essais sur 6 ; le registre d'images et le site d'AWS ont répondu à l'essai fait pour chacun |
| reprise | AWS CLI installée à la main au 3ᵉ essai, puis script de démarrage relancé en entier : réussite |
| services | back et front « healthy », écoute sur `127.0.0.1` seulement, sauvegarde quotidienne programmée |
| test de déploiement par le tunnel Session Manager | les 7 contrôles réussis |
| sauvegarde vers S3 puis restauration (données fictives) | donnée supprimée retrouvée, donnée postérieure effacée, refus sans `CONFIRM` |
| mémoire de la `t3.small`, application au repos | environ 830 Mio utilisés sur 1 905 ; disque : 17 % |
| arrêt de l'instance | « stopped », sans adresse publique ; disque et sauvegarde conservés |

**Correctif après l'essai** : le script de démarrage retente désormais les téléchargements (8 essais). Essayé sur le
poste (`scripts/test_aws_boot.py`) et analysé avec ShellCheck, **pas sur une instance neuve** : Terraform ignore les
changements du script pour l'instance existante.

**Non vérifié** : un premier démarrage complet sans intervention, le redémarrage après arrêt, la réception des alertes
(abonnement par courriel encore à confirmer au moment de l'essai), le déclenchement des alarmes et du budget, la
sauvegarde par la minuterie, `microcrm deploy` sur AWS, l'interdiction faite aux conteneurs de lire les droits de
l'instance (réglage en place, non essayé), la charge, et le retour arrière quand une image se télécharge mais ne démarre
pas.

## Essai complet du 03/12

| Essai sur AWS (03/12, v0.12.2) | Résultat |
|---|---|
| premier démarrage d'une instance neuve | **réussi sans intervention** en 94 s, aucun téléchargement à reprendre |
| droits des fichiers (750 et 640, root) | conformes |
| Ansible par-dessus ce démarrage | `changed=0` au second passage ; **défaut trouvé** (préfixe du registre oublié), corrigé (#119) et vérifié |
| `microcrm backup` | 3 s |
| passage en `0.12.1`, puis retour à la main en `0.12.2` | 31 s et 28 s, donnée témoin conservée |
| image inexistante | retour arrière automatique en 5 s |
| restauration d'une donnée supprimée | réussie en 19 s |
| sauvegarde par le service de la minuterie | réussie (déclenchement manuel du service) |
| arrêt puis redémarrage de l'instance | API disponible 29 s après le démarrage du système, données intactes |
| alarme `processeur` forcée à `ALARM` | action SNS exécutée ; **réception du courriel non vérifiée** (abonnement non confirmé) |
| `terraform destroy` | 25 ressources détruites, plus rien dans le compte |

Charge : [`charge/README.md`](charge/README.md). Toujours non essayé : le déclenchement naturel des alarmes et du budget,
la récupération de l'instance sur panne matérielle, la minuterie à son heure.

## Par rapport à l'étape « Cloud » du sujet

| Demande | État |
|---|---|
| choisir AWS ou Azure | AWS (compte de l'utilisateur) |
| services tels qu'EC2, S3 ou Lambda | EC2 et S3 déployés ; pas de Lambda : l'application est un service permanent avec sa base |
| sauvegarde et récupération | essayé sur AWS le 01/12 avec des données fictives |
| résilience | récupération et redémarrage automatiques de l'instance ; **un seul serveur** : coupure en cas de panne ou de mise à jour |
| scalabilité | **non assurée sur AWS** : une seule instance EC2, base comprise. En Kubernetes, deux instances du back |
| tests de charge | faits sur minikube et sur AWS ([`charge/`](charge/README.md)) : saturation vers 380 req/s |
| coûts | estimation ci-dessus, budget avec alerte |
| infrastructure en code | Terraform |

À confirmer avec le mentor : une instance unique avec sauvegardes suffit-elle, compte tenu de la limite de la base ?

Non compris : ELK sur AWS (il demanderait une machine d'au moins 8 Gio, nettement plus chère), nom de domaine et
certificat public, accès par plusieurs personnes, agent CloudWatch (mémoire et disque non surveillés).

## Exceptions du scan de sécurité (Trivy)

Le contrôle `scan` du dépôt signale cinq alertes de configuration sur ce module. Elles sont acceptées par l'utilisateur
(02/12/2026) et listées avec leur justification dans [`.trivyignore.yaml`](../.trivyignore.yaml) : sortie ouverte limitée
aux ports 80 et 443 (AWS-0104), adresse publique sans règle entrante (AWS-0164), S3 chiffré par la clé gérée par S3
(AWS-0132), rubrique SNS non chiffrée car CloudWatch ne publie pas avec la clé gérée par AWS (AWS-0095), journaux de flux
du VPC absents (AWS-0178). À revoir avant de vraies données.
