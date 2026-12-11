# Ansible : configurer une machine MicroCRM

Les playbooks configurent une machine Ubuntu (Docker, application, sauvegarde quotidienne, mises à jour de sécurité).
La CI les contrôle (syntaxe et `ansible-lint`, job `infra-check`).

## Contenu

| Fichier | Rôle |
|---|---|
| `application.yml` | machine de l'application : `docker`, `aws_cli`, `microcrm`, `sauvegarde`, `durcissement` |
| `elk.yml` | machine d'ELK : `docker`, `elk` (8 Gio de mémoire au minimum) |
| `elk_installer.yml`, `elk_verifier.yml`, `elk_rapport.yml` | ELK sur AWS : installer, vérifier, récupérer un rapport (voir « ELK sur AWS ») |
| `vars/elk_aws.yml` | réglages de ces trois playbooks (région, nom, dossiers) |
| `inventory.ini` | une seule machine : celle qui exécute le playbook |
| `group_vars/all.yml` | valeurs communes ; **aucun secret** (dépôt public) |
| `roles/*` | un rôle par sujet (tâches, gabarits, handlers) |
| `requirements.txt`, `requirements.yml` | versions des outils de contrôle (fixées) |

## Lancer

La machine de l'application, créée par Terraform, se configure depuis le poste ou la CI, par Session Manager :

```bash
scripts/aws/install_ansible.sh                                      # une fois
scripts/aws/configure_app.sh <empreinte front> <empreinte back>     # après `terraform apply` et `aws login`
```

Les fichiers copiés sont ceux du poste, y compris ce qui n'est pas commité. Sur une autre machine Ubuntu, sans SSH, elle
peut aussi récupérer le dépôt à un commit fixé et se configurer elle-même :

```bash
ansible-pull -U <dépôt> -C <commit> -i deploy/ansible/inventory.ini deploy/ansible/application.yml \
  -e microcrm_front_digest=… -e microcrm_back_digest=… -e microcrm_bucket=… -e microcrm_image_prefix=ghcr.io/<propriétaire>/<dépôt>/
```

- **Empreintes des images** (`microcrm_front_digest`, `microcrm_back_digest`) : sans elles, le rôle `microcrm` n'écrit
  rien et l'application n'est pas démarrée (jamais d'étiquette mobile en production).
- **Préfixe du registre** (`microcrm_image_prefix`) : obligatoire avec des empreintes ; le rôle s'arrête sans lui, avant
  toute écriture.
- **Seau S3** (`microcrm_bucket`) : pour la sauvegarde ; sans lui, le rôle `aws_cli` n'installe rien.
- Rejouable : un second passage doit afficher `changed=0`.
- Les secrets d'ELK ne passent pas par Ansible : `scripts/elk/elk.sh init` les crée sur la machine (`deploy/elk/.env`).

## Limites

- Les playbooks `deploy.yml` et `restaurer.yml` n'existent pas : voir `microcrm deploy` et `microcrm restore`
  (`DEPLOIEMENT_AWS.md`).
- Pour ELK, seul le premier passage du rôle `elk` est signalé « changé ».
- Le Filebeat de l'application ([`journaux.yml`](journaux.yml)) n'est pas installé avec elle : il se branche à la
  demande sur l'ELK de l'environnement ([`ELK_AWS.md`](../../docs/ELK_AWS.md)).
  Sur EKS, [`journaux_eks.yml`](journaux_eks.yml) le déploie sur les nœuds du cluster.
- Terraform ne configure rien sur la machine : après l'avoir créée, lancer `configure_app.sh` (le script de staging le
  fait lui-même).

## ELK sur AWS

Terraform ([`deploy/terraform/elk/`](../terraform/elk)) crée les ressources, Ansible installe ELK par Session Manager :
aucun port entrant, aucune clé SSH. La procédure pas à pas, journaux de l'application compris, est dans
[`docs/ELK_AWS.md`](../../docs/ELK_AWS.md). Un script enchaîne les deux, depuis la racine du dépôt, pour **un ELK par
environnement** (`staging` ou `production`) : un changement d'ELK s'essaie ailleurs que sur celui qui surveille la
production.

```bash
scripts/aws/install_ansible.sh      # une fois
aws login
scripts/aws/elk_aws.sh plan staging         # ce qui serait créé ; ne crée rien
scripts/aws/elk_aws.sh create staging       # machine, puis ELK
scripts/aws/elk_aws.sh verify staging       # échoue au premier contrôle en écart ; ne modifie rien
scripts/aws/elk_aws.sh report staging       # rapports-elk/staging/{elk,journaux}-<date>.md et .json (ignorés par git)
scripts/aws/elk_aws.sh destroy staging      # détruit tout, puis contrôle qu'il ne reste rien de facturé
```

| Ressource | Créée par `create`, supprimée par `destroy` |
|---|---|
| instance EC2 `m7i-flex.large` (8 Gio) et son disque gp3 de 40 Gio, chiffré | oui (facturés tant qu'elle existe) |
| groupe de sécurité sans règle entrante, rôle IAM + profil d'instance (Session Manager seulement) | oui (gratuits) |
| seau S3 d'échange du plugin `aws_ssm` (jamais public) et sa clé de chiffrement | oui (la clé reste 7 jours en attente de suppression, non facturée) |
| VPC et sous-réseau | non : ceux par défaut du compte |

L'état Terraform est local, un par environnement (`deploy/terraform/elk/<environnement>.tfstate`, ignoré par git) : **à conserver tant qu'ELK
existe**. Tout porte l'étiquette `Projet=microcrm-elk-<environnement>` ; `destroy` interroge AWS après la suppression et échoue en
listant ce qui reste. **Les données d'ELK (index, mots de passe, certificats) sont perdues.**

- Les fichiers d'ELK sont ceux du poste (`deploy/elk`, `scripts/elk/`), déposés dans `/opt/orion-elk` : ce qui n'est pas
  commité est essayé aussi. Les mots de passe et certificats sont créés sur la machine, jamais envoyés.
- Type d'instance : `m7i-flex.large`, le seul à 8 Gio accepté par l'offre gratuite d'AWS (`t3.large` est refusé). Variable
  `instance_type` sur un compte sans cette limite.
- Seul, ELK est dans le réseau par défaut : sortie limitée aux ports 80 et 443, aucune entrée. Avec `--application`, il
  est dans le réseau de l'application et accepte le seul port 5044, depuis elle seule.
- ELK n'est pas exposé : `scripts/aws/elk_aws.sh kibana <environnement>` ouvre un tunnel Session Manager vers Kibana.
