# Déployer sur AWS

Procédure pour déployer, exploiter et supprimer MicroCRM sur AWS. **La cible de production est un cluster EKS, créé à la
demande** puis détruit : les données passent d'une session à l'autre par une sauvegarde sur S3. L'ancienne cible, une
instance EC2 avec Docker Compose, reste dans le dépôt (dernière partie). Dans les deux cas, aucune règle entrante :
l'API n'a pas d'authentification.

## Avant de commencer

1. Compte protégé : MFA sur le compte racine, et **ne pas travailler avec lui**. Utiliser un accès IAM Identity Center
   (ou un utilisateur IAM avec MFA) autorisé sur EKS, EC2, VPC, IAM, S3, SNS, CloudWatch, Budgets et Systems Manager.
2. Outils : AWS CLI 2, greffon Session Manager, Terraform 1.17, et Ansible aux versions du dépôt
   (`scripts/aws/install_ansible.sh`, dans `~/.cache/orion-ansible`).
3. Se connecter (`aws sso login`, ou le profil configuré), puis `export AWS_PROFILE=<profil>` et vérifier le compte :
   `aws sts get-caller-identity`. **Aucune clé dans le dépôt, dans un fichier du projet ou dans une conversation.**
   Aides : `source scripts/aws/env_credentials.sh` (ajouter `login` si la session a expiré) et `scripts/aws/diag_env.sh`.
   Les données personnelles restent hors de Git : session et compte dans `~/.aws/`, adresse d'alerte dans
   `terraform.tfvars`, identifiants des ressources dans `terraform.tfstate` (les deux sont ignorés).

## Production éphémère (`promote.yml`)

La production ne tourne que le temps d'une session, pour limiter le coût : 8 h par défaut sur EKS, 24 h sur EC2,
réglable par `PRODUCTION_DUREE_HEURES` (jusqu'à 168). Ses données passent d'une session à la suivante par
`sessions/derniere.dump`, dans un seau S3 permanent. La variable de dépôt `PRODUCTION_CIBLE` choisit la cible : `eks`,
sinon EC2.

| Partie | Dossier | Durée de vie |
|---|---|---|
| permanente : sauvegardes, état Terraform, alertes, budget | `deploy/terraform/aws-production-base` | jamais détruite par la CI |
| jetable, sur EKS : réseau, cluster, application | `deploy/terraform/aws-eks`, `stacks/aws/eks-application` | une session |
| jetable, sur EC2 : réseau, machine | `deploy/terraform/aws-production` | une session |

| Événement | Effet |
|---|---|
| une pré-version devient « release » | `promote.yml` : crée le cluster (ou la machine), installe la version, restaure la dernière session, fixe l'échéance |
| autre release pendant la session | sauvegarde puis mise à niveau avec rollback (`deploy.sh`, ou `microcrm deploy` sur EC2), échéance repoussée |
| échéance passée (contrôle toutes les heures) | `production-aws-stop.yml` : sauvegarde, relit la copie, détruit |
| à la main | `gh workflow run production-aws-stop.yml` (`-f action=stop`, `extend -f hours=48`, `status`) |

**Garde-fous.** Sauvegarde en échec : rien n'est détruit, le workflow échoue à chaque passage. La machine alerte aussi par
courriel quand elle dépasse son échéance. Une version n'est acceptée que si elle a réussi le staging AWS
(`gh workflow run staging-aws.yml -f to_version=vX.Y.Z`). Aucune règle entrante : l'accès passe par un tunnel.

Depuis un poste (mêmes gestes, après `aws login`) : `scripts/aws/eks_aws.sh <start|status|stop>` sur EKS, et pour
l'instance EC2 :

```bash
scripts/aws/production_aws.sh start            # version « Latest » ; SKIP_STAGING_CHECK=1 pour une version non répétée
scripts/aws/production_aws.sh status
scripts/aws/production_aws.sh stop             # sauvegarde puis détruit
scripts/essais/essai_sauvegarde.sh                    # sauvegarde et restauration, sans AWS (Docker)
```

Avec un ELK dans le réseau de la production, le détruire avant `stop` (`elk_aws.sh report` puis `destroy production`).

### Installer, une fois (partie permanente et rôle de la production)

Avec les droits d'administration, depuis la racine du dépôt. Les deux états Terraform restent sur le poste qui applique,
ignorés par git : les conserver.

```bash
# 1. Partie permanente (adresse des alertes dans terraform.tfvars : alert_email = "…")
terraform -chdir=deploy/terraform/aws-production-base init -lockfile=readonly
terraform -chdir=deploy/terraform/aws-production-base apply

# 2. Rôle de la production et plafond du rôle de la machine (après celui du staging, qui crée le fournisseur OIDC).
#    production.tfvars, à côté de terraform.tfvars : name = "microcrm", production = true,
#    github_environment = "production-aws"
terraform -chdir=deploy/terraform/aws-ci init -lockfile=readonly
terraform -chdir=deploy/terraform/aws-ci apply -state=production.tfstate -var-file=production.tfvars
```

Confirmer le courriel d'abonnement d'AWS Notifications, sans quoi aucune alerte n'arrive. Puis dans GitHub :
environnement `production-aws` limité à `main` et aux tags `v*`, **sans relecteur** (il bloquerait l'arrêt automatique),
avec le secret `AWS_ROLE_ARN` (`terraform output -state=production.tfstate -raw role_arn`) ; variables de dépôt
`PRODUCTION_AWS=true` et, au besoin, `PRODUCTION_DUREE_HEURES`.

## Production sur EKS (à la demande)

**Essayé sur AWS** : le 11/12/2026,
cluster, application, reprise des données et collecte des journaux dans ELK ; le 12/12 sur la production, deux montées
de version (62 s chacune), deux rollbacks à la main (29 et 31 s) et tests de charge, sans redémarrage ni donnée perdue. La formule gratuite du compte
autorise EKS. Le Terraform reste aussi testé avec un fournisseur simulé, et l'application sur le cluster du poste (kind).

| Élément | Détail |
|---|---|
| Cible | variable de dépôt `PRODUCTION_CIBLE=eks`. À changer sans session ouverte |
| Cluster | `deploy/terraform/aws-eks` : 2 nœuds `c7i-flex.large`, aucune règle entrante sur les nœuds |
| Application | `deploy/terraform/stacks/aws/eks-application` : même module que le poste et la CI, volumes EBS chiffrés |
| Session | `scripts/aws/eks_aws.sh` (mêmes commandes que `production_aws.sh`), 8 h par défaut |
| Coût | plan de contrôle 0,10 USD/h, plus les deux nœuds, leurs disques et leurs adresses |
| Accès | `aws eks update-kubeconfig --name microcrm`, puis `kubectl port-forward` ; ni Ingress ni répartiteur |

Avant la première session : appliquer `deploy/terraform/aws-ci` (état de production), qui crée le plafond
`microcrm-limite-eks` et les droits de la CI ; facultatif, le secret `EKS_ADMIN_ARN` de l'environnement
`production-aws` pour administrer depuis un poste le cluster que la CI crée.

Cluster créé depuis un poste : Terraform y inscrit de lui-même le rôle de la CI (`<nom du cluster>-ci`), sans lequel
`promote` et l'arrêt programmé n'y accéderaient pas. Les variables de dépôt
`PRODUCTION_CIBLE=eks` (sans elle, `promote` crée une production sur EC2) et `PRODUCTION_DUREE_HEURES` (8 par défaut,
jusqu'à 168) se règlent sans session ouverte. La création dure une vingtaine de minutes ; les identifiants de
`aws login` sont renouvelés pendant ce temps par le script (ils durent 15 minutes). Si une création est tout de même
interrompue, Terraform écrit `errored.tfstate` : `terraform state push errored.tfstate` après `terraform force-unlock`.

### Rollback

Une mise à niveau qui échoue au test revient seule à la version précédente. À la main, session ouverte :

```bash
aws eks update-kubeconfig --region eu-north-1 --name microcrm
scripts/deploy/rollback.sh microcrm-production      # staging : --name microcrm-eks-staging et microcrm-staging
```

Les données ne reviennent pas en arrière : `scripts/deploy/restore.sh` pour reprendre une sauvegarde.

Un staging EKS à part s'ouvre depuis un poste : `EKS_ENV=staging scripts/aws/eks_aws.sh start` (facturé). **Aucun arrêt
programmé ne le détruit** : `elk_aws.sh destroy staging` puis `EKS_ENV=staging scripts/aws/eks_aws.sh stop`.

Il porte le nom `microcrm-eks-staging` (cluster, seaux, rôles IAM, rôle de la CI), distinct du staging EC2 dont la
répétition `staging-aws` crée et vide `microcrm-staging-sauvegardes-…`. Avant son premier démarrage, ses deux seaux S3
(état et sauvegardes), sans second budget ni seconde alerte :

```bash
terraform -chdir=deploy/terraform/aws-production-base apply -state=eks-staging.tfstate -var name=microcrm-eks-staging \
  -target=aws_s3_bucket_policy.this -target=aws_s3_bucket_server_side_encryption_configuration.this \
  -target=aws_s3_bucket_lifecycle_configuration.backups
```

### Journaux vers ELK

Filebeat tourne sur chaque nœud (`deploy/elk/kubernetes/filebeat.yaml`). Session EKS ouverte (`kubectl` requis) :

```bash
scripts/aws/elk_aws.sh create production --application   # ELK dans le réseau du cluster (reconnu à son nom)
scripts/aws/elk_aws.sh connect production                # certificat, secret et Filebeat sur les nœuds
scripts/aws/elk_aws.sh destroy production                # AVANT d'arrêter le cluster
```

Staging : `staging` à la place de `production`. La clé privée de Filebeat est créée sur le poste dans un dossier
temporaire, effacé ensuite ; elle reste dans un secret du cluster et disparaît avec lui. Essayé sur AWS le 11/12/2026 (staging et production).

### Reste à faire sur EKS

Ce que Terraform ne crée pas encore, et ce que cela empêche :

| Manque | Conséquence | En attendant |
|---|---|---|
| `metrics-server` | ni `kubectl top` ni `scripts/essais/essai_charge.sh` (il s'arrête), ni autoscaling des pods | l'ajouter à la main, session ouverte (commande ci-dessous) ; il disparaît avec le cluster |
| Sauvegarde périodique | un cluster perdu emporte les données de toute la session | la session sauvegarde seulement avant une mise à niveau et à la fermeture |
| Alarmes et métriques des nœuds et des pods | une panne ou une saturation ne prévient personne | lecture des journaux dans ELK |
| Autoscaling des nœuds | le groupe reste à 2 nœuds : des pods de plus n'auraient pas de processeur à prendre | agrandir le groupe dans `deploy/terraform/aws-eks/cluster.tf` |
| Journaux du plan de contrôle | aucune trace des appels à l'API du cluster | à activer avant toute donnée réelle |

```bash
aws eks create-addon --region eu-north-1 --cluster-name microcrm --addon-name metrics-server
```

## Répéter la mise en production sur EKS (`staging-aws`)

La production tourne sur EKS : la répétition qui conditionne `promote` s'y fait aussi. `scripts/aws/staging_eks.sh all` crée
le cluster jetable `microcrm-eks-staging`, y installe la version avec les empreintes de sa release (comme `promote`), écrit
une donnée témoin, la sauvegarde, l'efface, la reprend de la sauvegarde, puis détruit tout et contrôle qu'il ne reste ni
cluster ni volume. Réussie, elle pose le statut `staging-aws` sur le commit de la version : `eks_aws.sh` n'ouvre la
production qu'avec lui. Une trentaine de minutes, **facturée** ; en CI, `.github/workflows/staging-aws.yml` après
l'approbation de l'environnement `staging-aws`, ou à la main :

```bash
gh workflow run staging-aws.yml -f to_version=vX.Y.Z   # la release la plus récente si la version est omise
scripts/aws/staging_eks.sh plan                         # depuis un poste : ce que le cluster créerait
scripts/aws/staging_eks.sh all [vX.Y.Z]                 # depuis un poste : tout le cycle (KEEP=1 pour garder le cluster)
scripts/aws/staging_eks.sh destroy                      # détruit ce qui resterait
```

Ce qu'elle prouve, et que seul AWS montre : les droits du rôle de la CI, la création du cluster, des volumes EBS et du réseau
(`vpc-cni` et ses NetworkPolicy), les images tirées de GHCR par empreinte, la donnée qui survit sur un volume EBS, la
destruction sans reste. Elle ne refait pas ce que le job `staging` de la CI prouve sur kind : la montée de version et le
rollback (`rollback.sh` est un `helm rollback` suivi d'une vérification, identique sur kind et sur EKS).

**Mise en place, une fois** (administrateur, `aws login`). Tout porte le nom `microcrm-eks-staging` : cluster, rôles IAM, seaux,
états Terraform ; rien n'est partagé avec la production ni avec le staging EC2.
1. Les seaux, voir « Un staging EKS à part » plus haut.
2. Le rôle de la CI : le module `deploy/terraform/aws-ci` dans son mode « production », sous ce nom et avec son propre état :
   ```bash
   cd deploy/terraform/aws-ci
   sed -e 's/^name .*/name = "microcrm-eks-staging"/' -e 's/^github_environment .*/github_environment = "staging-aws"/' \
     production.tfvars > eks-staging.tfvars            # ignoré par git, comme production.tfvars
   terraform apply -state=eks-staging.tfstate -var-file=eks-staging.tfvars
   terraform output -state=eks-staging.tfstate          # role_arn : à mettre dans le secret AWS_ROLE_ARN de `staging-aws`
   ```
3. Le secret d'environnement `AWS_ROLE_ARN` de `staging-aws` reçoit cet `role_arn` (il remplace celui du rôle du staging EC2).

Le job échoue dès « configure-aws-credentials » si le rôle ou le secret est faux, avant toute création. Si le runner disparaît
en cours de route, l'état est dans S3 : `scripts/aws/staging_eks.sh destroy` depuis un poste détruit ce qui reste.

## Lancer la répétition depuis la CI (rôle OIDC)

`aws login` est fait pour une personne devant un navigateur : sa session dure **12 h au plus**, sans réglage possible, et
ses identifiants 15 minutes. Une CI n'en a pas besoin. Le workflow `Staging AWS (répétition de la production)`
(`.github/workflows/staging-aws.yml` ; déclenchement plus bas) prend à la place un **rôle IAM par OIDC** : GitHub signe un jeton
propre au job, AWS l'échange contre des identifiants temporaires. Aucune clé n'est stockée, et chaque lancement en obtient
de neufs : il n'y a rien à renouveler.

Mise en place, **une seule fois**, avec des droits d'administration (`aws login`) :

1. `deploy/terraform/aws-ci` : copier `terraform.tfvars.example` en `terraform.tfvars`, y mettre `<propriétaire>/<dépôt>`
   (casse exacte). **Si le dépôt utilise les sujets OIDC immuables** (réglage « Use immutable subject claim », actif sur ce dépôt),
   le `sub` du jeton ne contient pas le nom du dépôt mais les identifiants numériques du propriétaire et du dépôt : sans cela, AWS
   répond « Not authorized to perform sts:AssumeRoleWithWebIdentity ». Renseigner alors `github_subject_prefix` avec
   `gh api repos/<propriétaire>/<dépôt>/actions/oidc/customization/sub --jq .sub_claim_prefix`. Puis `terraform init && terraform apply`. Ce module crée le fournisseur d'identité GitHub et deux rôles
   (`microcrm-staging-ci` et `microcrm-staging-ci-plan`, voir « Droits »). Son état est local : **ne pas le détruire avec le staging**, la CI perdrait son accès.
2. Dans les réglages du dépôt, créer deux environnements :
   - **`staging-aws`** (cycle complet, facturé) : y exiger un relecteur. Le `sub` du jeton contient le nom de
     l'environnement, et la politique de confiance du rôle n'accepte que `<préfixe du dépôt>:environment:staging-aws`
     (égalité stricte, sans joker : pas d'autre dépôt, pas d'autre environnement ; le préfixe est `repo:<propriétaire>/<dépôt>`,
     ou `repo:<propriétaire>@<id>/<dépôt>@<id>` avec les sujets immuables, plus sûrs : un dépôt supprimé puis recréé sous le même nom n'a
     pas les mêmes identifiants) ;
   - **`staging-aws-plan`** (PR, lecture seule) : sans relecteur, il ne crée rien.
3. Avec `terraform output`, définir le **secret d'environnement** `AWS_ROLE_ARN` dans chacun des deux environnements (`role_arn` pour
   `staging-aws`, `plan_role_arn` pour `staging-aws-plan`), et la variable de dépôt `AWS_ROLE_SESSION_SECONDS`. L'ARN est un secret
   pour être masqué dans les journaux (il contient le numéro de compte, et le dépôt est public) ; un secret d'environnement n'est
   donné qu'aux jobs de cet environnement.
4. Lancer : `gh workflow run staging-aws.yml` (version facultative : `-f to_version=…`). Ces rôles `microcrm-staging-ci*` ne
   servent plus qu'au staging EC2 à la main ; la répétition EKS utilise `microcrm-eks-staging-ci` (plus haut).

**Ce qui garantit l'accès dans le temps.** Aucune expiration à surveiller : le jeton est neuf à chaque lancement et dure
2 h (`max_session_hours`), pour un cycle de quelques minutes. Ce qui peut casser est une modification du rôle, de sa
politique de confiance ou du fournisseur, ou un renommage du dépôt ou de l'environnement (le `sub` change). L'échec est
alors immédiat, à l'étape « configure-aws-credentials », avant toute création. Pour le voir avant un vrai besoin, relancer
le workflow de temps en temps. Pour le rétablir : `terraform apply` dans `deploy/terraform/aws-ci`.

**Si le job est interrompu** (annulation, délai dépassé), l'étape finale `scripts/aws/staging_eks.sh destroy` détruit ce qui
resterait, à partir de l'état Terraform gardé dans S3. Un cycle réussi se termine par « plus de cluster ni de volume ».

**Déclenchement.** Le workflow est à part du pipeline normal (`ci.yml`) : il ne le ralentit pas. Il part :
- **à la main** (bouton « Run workflow » de l'onglet Actions, ou `gh workflow run staging-aws.yml`) ;
- **à la fusion sur `main` d'un changement de `deploy/**` ou `scripts/aws/**`**, après l'approbation du relecteur de
  l'environnement `staging-aws` (ressources facturées pendant une trentaine de minutes). Sans version donnée, il valide la
  release la plus récente à ce moment-là, qui peut ne pas être celle du push : lancer alors à la main avec `to_version`.

Pas de PR : un `plan` EKS écrit un verrou dans le seau d'état, ce qu'un rôle en lecture seule ne peut pas faire. Rien ne part pour
un changement hors de ces deux dossiers.

**Droits des rôles du staging EC2** (à la main ; la répétition EKS a ceux de la production, limités à `microcrm-eks-staging`).
- `microcrm-staging-ci-plan` (PR) : lit les zones de disponibilité et l'image Ubuntu publique, rien d'autre. Aucune
  écriture, aucun accès au compartiment, aux instances ni à Session Manager. Session d'1 h.
- `microcrm-staging-ci` (cycle complet) : en IAM, seulement le rôle et le profil `microcrm-staging-instance`, dont les droits
  sont plafonnés par la politique `microcrm-staging-limite-instance` (Session Manager et sauvegardes du staging), que la CI
  ne peut ni retirer ni modifier. Limité au préfixe `microcrm-staging` pour S3, SNS, CloudWatch et le budget.
  Pour EC2, tout ce qui modifie ou détruit exige l'étiquette `Projet=microcrm-staging` (la production, étiquetée
  autrement, est hors de portée) ; une étiquette ne se pose qu'à la création ; seuls les types d'instance de
  `allowed_instance_types` (par défaut `t3.small`, `t3.medium`) peuvent être lancés. Seule la création de ressources réseau
  n'est bornée que par la région.
Le cycle complet, configuration par Ansible comprise, a réussi avec ces droits le 10/12/2026 (rôle d'essai, depuis un poste).
Après un changement, un `AccessDenied` indique l'action à ajouter (un type d'instance se change dans `allowed_instance_types`).

### Essayer avec les droits de la CI, depuis un poste

Un droit manquant ne se voit qu'à l'usage. Le rôle d'essai `microcrm-staging-essai` a exactement les droits du rôle de la
CI : le cycle lancé avec lui échoue sur le poste, avant tout push. Il n'essaie pas la confiance OIDC.

1. Dans `deploy/terraform/aws-ci/terraform.tfvars`, ajouter `create_test_role = true`, puis `terraform apply`. Seul le rôle IAM
   qui applique le module peut prendre ce rôle.
2. Créer le profil, une fois :

   ```bash
   aws configure set role_arn "$(terraform -chdir=deploy/terraform/aws-ci output -raw essai_role_arn)" --profile microcrm-essai
   aws configure set source_profile default --profile microcrm-essai
   aws configure set region eu-north-1 --profile microcrm-essai
   ```

3. Lancer : `AWS_PROFILE=microcrm-essai scripts/aws/staging_aws.sh all`. La session du rôle dure 1 h au plus.

## Journaux dans ELK

Pour rassembler les journaux de l'application dans ELK, sur AWS : [`ELK_AWS.md`](ELK_AWS.md).

## Ancien chemin : instance EC2

Une instance et Docker Compose, avec Terraform ([`deploy/terraform/aws/`](../deploy/terraform/aws)) et Ansible
([`deploy/ansible/`](../deploy/ansible)) : **Terraform crée les ressources AWS, Ansible configure la machine**.
L'instance garde les données sur son disque ; on y accède par un tunnel Session Manager.

### Architecture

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

### Déployer

Production conservée à la main, état local (la production du pipeline est la production éphémère, plus haut).

D'abord `cp deploy/terraform/aws/terraform.tfvars.example deploy/terraform/aws/terraform.tfvars`, puis le compléter
(fichier ignoré par Git). Empreintes de la version à installer : `gh release download vX.Y.Z --pattern images-digests.env -O -`.
« Latest » désigne la dernière version promue ; une pré-version a passé le staging de la CI sans être promue.

```bash
cd deploy/terraform/aws
terraform init -lockfile=readonly
terraform plan -out=tfplan          # relire avant d'appliquer : aucune règle entrante
terraform apply tfplan              # crée les ressources : la consommation (crédits ou facture) commence
```

Puis :

1. **Confirmer l'abonnement** dans le courriel d'AWS Notifications : sans cela, aucune alarme n'arrive.
2. Configurer la machine, créée nue, depuis la racine du dépôt, avec les empreintes de la version choisie :
   `scripts/aws/configure_app.sh <empreinte front> <empreinte back>`. Docker, l'application, la sauvegarde quotidienne et
   les mises à jour de sécurité sont installés par Session Manager ; les erreurs s'affichent directement. Rejouable.
   Vérifier ensuite dans un terminal (`terraform -chdir=deploy/terraform/aws output -raw shell_command`) :
   `sudo microcrm status` (deux services « healthy »).
3. Ouvrir le tunnel (`terraform output -raw tunnel_command`) et, dans un autre terminal, depuis la racine du dépôt :
   `SMOKE_INSECURE=1 scripts/deploy/smoke_test.sh https://localhost:4443`.
4. Dans le navigateur : <https://localhost:4443>. Le certificat vient de l'autorité interne de Caddy : avertissement
   attendu.

`terraform.tfstate`, créé sur le poste, décrit les ressources et contient l'adresse d'alerte : ignoré par Git, **à
conserver** (sans lui, Terraform ne sait plus ce qu'il a créé). Un état distant chiffré est à prévoir ensuite.

### Exploiter (sur l'instance)

| Action | Commande |
|---|---|
| état | `sudo microcrm status` |
| sauvegarder maintenant (courte coupure) | `sudo microcrm backup` ; chaque jour à 02 h UTC |
| lister | `sudo microcrm list` |
| restaurer, **efface les données actuelles** | `sudo CONFIRM=oui microcrm restore <nom>` |
| nouvelle version | `sudo microcrm deploy <empreinte front> <empreinte back>` : sauvegarde, mise à jour, rollback en cas d'échec (les données ne sont pas rétablies d'office) |

**Ne jamais recréer l'instance pour mettre à jour** : les données sont sur son disque. Terraform ignore donc les
changements de l'image Ubuntu ; une évolution des fichiers Compose ou de l'outil `microcrm` s'installe en rejouant
`scripts/aws/configure_app.sh` avec les empreintes en service (pas encore essayé sur une instance qui a des données).

**Chiffrement.** Le compartiment par lequel Ansible passe ses fichiers est chiffré par une clé propre à chaque
environnement (`alias/<nom>-ansible`), créée et détruite avec lui. Après `terraform destroy`, la clé reste 7 jours « en
attente de suppression », sans être facturée.

### Staging EC2 à la main (essais d'ELK)

`scripts/aws/staging_aws.sh` rejoue sur AWS, avec une instance EC2 et Docker Compose, le passage d'une version à la suivante,
puis détruit tout. **La CI ne le lance plus** (la répétition de la production est sur EKS, plus haut) ; il sert aux essais d'ELK
sur EC2 (`docs/ELK_AWS.md`) :

```bash
aws login
scripts/aws/install_ansible.sh                  # une fois
scripts/aws/staging_aws.sh plan                # ce qui serait créé ; ne crée rien
scripts/aws/staging_aws.sh all                 # tout le cycle (KEEP=1 pour garder le staging)
```

Étape par étape : `create`, `test`, `upgrade`, puis **`destroy`** (l'instance est facturée jusque-là).

1. machine nue créée par Terraform, puis version « Latest » (`FROM_VERSION`) installée par Ansible ;
2. test de santé à travers un tunnel Session Manager (<https://localhost:4444>) ;
3. écriture d'une donnée témoin, `microcrm deploy` de la release la plus récente (`TO_VERSION`), contrôle que le front
   et le back tournent avec les empreintes de cette release, nouveau test, puis contrôle que la donnée est toujours là ;
4. destruction, compartiment des sauvegardes compris, et contrôle qu'il ne reste rien.

**Un seul staging à la fois**, car le poste et la CI utilisent les mêmes noms : avant de créer, le script refuse si un
cycle `staging-aws` tourne en CI, ou si un staging existe déjà sans être dans son état Terraform. Reste une fenêtre de
quelques secondes si les deux démarrent ensemble.

Ressources nommées `microcrm-staging`, état Terraform à part (`staging.tfstate`, à conserver tant que le staging
existe) : la production n'est pas touchée. Traces à l'écran et dans `logs/staging-aws/` : un journal par lancement
(`.log`, numéro de compte masqué) et la sortie de Terraform à part (`.terraform.log`). L'adresse des alertes vient de
`terraform.tfvars` ou de `ALERT_EMAIL` ; AWS envoie à chaque création un courriel de confirmation, à ignorer.

Avant de créer quoi que ce soit, le script vérifie que les identifiants fonctionnent et que le dernier `aws login` est
assez récent pour un cycle complet (une session dure au plus 12 h). L'heure du login est lue dans le cache de
`aws login` (champ `iat` du jeton d'identité), donc sans rien noter à la main.

Limites : les fichiers Compose, les rôles Ansible et l'outil `microcrm` sont ceux du dépôt courant, y compris pour la
version de départ ; pas de test de bout en bout (Playwright) ; la CI peut aussi le lancer (« Lancer la répétition depuis la CI », plus haut).

### Arrêter et redémarrer

Depuis `deploy/terraform/aws/`, avec le profil AWS actif :

```bash
aws ec2 stop-instances --region eu-north-1 --instance-ids "$(terraform output -raw instance_id)"
aws ec2 start-instances --region eu-north-1 --instance-ids "$(terraform output -raw instance_id)"
```

L'instance arrêtée garde son disque (donc la base). Docker doit relancer les conteneurs au démarrage
(`restart: unless-stopped`) : **ce redémarrage n'a pas encore été essayé.** Le vérifier avec `sudo microcrm status`.
La sauvegarde quotidienne n'a pas lieu tant que l'instance est arrêtée.

### Supprimer

Sauvegarder ce qui doit l'être, puis vider le compartiment S3 (**toutes les versions**, depuis la console : « Empty »),
puis `terraform destroy`. Le compartiment non vide bloque la suppression : c'est voulu. Vérifier ensuite dans la
console de facturation qu'il ne reste rien.
