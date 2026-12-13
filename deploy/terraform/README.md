# Terraform

Deux sortes de dossiers pour Kubernetes : des **modules**, jamais appliqués seuls, et les **dossiers qu'on applique**
(`stacks/`), qui ne font qu'assembler des modules. Un environnement n'est pas un dossier recopié : c'est un fichier de
valeurs. Son nom finit par `.public.tfvars` : il est publié avec le dépôt, aucune donnée privée n'y a sa place.

```
deploy/terraform/
├── modules/kubernetes/       communs au poste, à la CI et à EKS
│   ├── application/          platform + database + release : une installation de MicroCRM
│   ├── platform/             namespace.tf, quota.tf, limit_range.tf
│   ├── database/             password.tf, service.tf, statefulset.tf, network_policy.tf
│   └── release/              helm_release.tf (le chart deploy/helm/microcrm)
└── stacks/
    ├── local/application/    kind ou minikube ; envs/{dev,staging}.public.tfvars
    └── aws/eks-application/  EKS ; storage_class.tf ; envs/{staging,production}.public.tfvars
```

Chaque dossier suit la même découpe : `versions.tf`, `backend.tf`, `providers.tf`, `variables.tf`, `outputs.tf`, puis un
fichier par sujet. Un `main.tf` n'appelle que des modules (`scripts/tests/test_terraform_structure.py`). Le cluster EKS
([`aws-eks/`](aws-eks)) et le reste d'AWS gardent pour l'instant leurs dossiers.

**`staging` est identique à `production`** : leurs fichiers de valeurs ne contiennent que le nom de l'environnement
(`scripts/deploy/check_parity.sh`, vérifié en CI). `dev` n'a ni base séparée ni le même quota.

## Utilisation

Sur le poste, par les scripts, qui associent toujours un environnement à son fichier d'état :

```bash
scripts/local/cluster.sh up
scripts/local/deploy.sh staging
```

Si les pods de la nouvelle version ne deviennent pas prêts, Helm revient à la révision précédente
(`atomic = true`) et `apply` échoue. Après un rollback fait à la main (`scripts/deploy/rollback.sh`), l'état
Terraform décrit encore l'ancienne demande : le prochain `apply` réappliquera la version configurée.

## Vérifications

```bash
scripts/ci/infra-check.sh     # mise en forme, validation et tests de tous les dossiers (fournisseurs simulés)
```

La CI les lance dans le job `infra-check`. Les versions des fournisseurs sont figées par les fichiers
`.terraform.lock.hcl` (plateformes `linux_amd64` et `darwin_arm64`). Terraform n'a pas de LTS : suivre la dernière
mineure (1.17).

## État

Sur le poste et en CI, l'état est **local**, un fichier par cluster et par environnement : il disparaît avec le
cluster (`scripts/local/cluster.sh down`). EKS garde le sien dans S3. Pour un
vrai environnement partagé, il faut un état distant, chiffré et verrouillé : décision liée à l'hébergement
(backlog). L'état peut contenir des valeurs sensibles : il est ignoré par git.

## AWS

| Dossier | Contenu |
|---|---|
| [`aws-eks/`](aws-eks) et `stacks/aws/eks-application/` | **la production** : cluster EKS, puis l'application ; créés à la demande, puis détruits |
| [`aws-production-base/`](aws-production-base) | ce qui reste d'une session à l'autre : sauvegardes, état, alertes, budget |
| [`aws-ci/`](aws-ci) | rôles que la CI prend par OIDC |
| [`elk/`](elk) | la machine ELK |
| [`aws/`](aws) et [`aws-production/`](aws-production) | ancien chemin, instance EC2 |

Procédure, coûts et limites : [`docs/DEPLOIEMENT_AWS.md`](../../docs/DEPLOIEMENT_AWS.md). Gestes courants :
[`docs/EXPLOITATION.md`](../../docs/EXPLOITATION.md).
