# Ansible : configurer une machine MicroCRM

Les playbooks configurent une machine Ubuntu (Docker, application, sauvegarde quotidienne, mises à jour de sécurité).
La CI les contrôle (syntaxe et `ansible-lint`, job `infra-check`).

## Contenu

| Fichier | Rôle |
|---|---|
| `application.yml` | machine de l'application : `docker`, `aws_cli`, `microcrm`, `sauvegarde`, `durcissement` |
| `elk.yml` | machine d'ELK : `docker`, `elk` (8 Gio de mémoire au minimum) |
| `elk_creer.yml`, `elk_verifier.yml`, `elk_rapport.yml`, `elk_detruire.yml` | ELK sur AWS : créer, vérifier, récupérer un rapport, détruire (voir « ELK sur AWS ») |
| `vars/elk_aws.yml` | réglages de ces quatre playbooks (région, type d'instance, disque) |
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
- Les secrets d'ELK ne passent pas par Ansible : `scripts/elk.sh init` les crée sur la machine (`deploy/elk/.env`).

## Limites

- Les playbooks `deploy.yml` et `restaurer.yml` n'existent pas : voir `microcrm deploy` et `microcrm restore`
  (`DEPLOIEMENT_AWS.md`).
- Pour ELK, seul le premier passage du rôle `elk` est signalé « changé ».
- Pas de rôle `filebeat` (journaux de l'application vers ELK) : sur AWS, ELK ne reçoit que ses propres journaux.
- Terraform ne configure rien sur la machine : après l'avoir créée, lancer `configure_app.sh` (le script de staging le
  fait lui-même).

## ELK sur AWS

Quatre playbooks, lancés depuis le poste (pas depuis la machine) : ils créent leurs ressources AWS avec les modules `amazon.aws` et
configurent l'instance par Session Manager (`community.aws.aws_ssm`) : aucun port entrant, aucune clé SSH.

```bash
python3 -m venv ~/.cache/orion-ansible && . ~/.cache/orion-ansible/bin/activate
pip install -r deploy/ansible/requirements.txt
export ANSIBLE_COLLECTIONS_PATH=~/.cache/orion-ansible-collections
ansible-galaxy collection install -r deploy/ansible/requirements.yml -p "$ANSIBLE_COLLECTIONS_PATH"
aws login                         # identifiants valides ; effacer AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, AWS_SESSION_TOKEN s'ils sont définis : ils l'emportent
cd deploy/ansible
ansible-playbook elk_creer.yml      # ressources AWS, puis ELK (environ 8 min)
ansible-playbook elk_verifier.yml   # échoue au premier contrôle en écart ; ne modifie rien
ansible-playbook elk_rapport.yml    # rapports-elk/elk-<date>.md et .json sur le poste (ignorés par git)
ansible-playbook elk_detruire.yml   # supprime tout, puis contrôle qu'il ne reste rien de facturé
```

| Ressource | Créée par `elk_creer`, supprimée par `elk_detruire` |
|---|---|
| instance EC2 `m7i-flex.large` (8 Gio) et son disque gp3 de 40 Gio, chiffré | oui (facturés tant qu'elle existe) |
| groupe de sécurité sans règle entrante, rôle IAM + profil d'instance (Session Manager seulement) | oui (gratuits) |
| seau S3 d'échange du plugin `aws_ssm` (chiffré, jamais public) | oui |
| VPC et sous-réseau | non : ceux par défaut du compte |

Tout porte l'étiquette `Projet=microcrm-elk` ; aucun fichier d'état n'est gardé. `elk_detruire` interroge AWS ressource par
ressource après la suppression et échoue en listant ce qui reste. **Les données d'ELK (index, mots de passe, certificats) sont perdues.**

- Les fichiers d'ELK sont ceux du poste (`deploy/elk`, `scripts/elk*`), déposés dans `/opt/orion-elk` : ce qui n'est pas commité est essayé
  aussi. Les mots de passe et certificats sont créés sur l'instance, jamais envoyés.
- Type d'instance : `m7i-flex.large`, le seul à 8 Gio accepté par l'offre gratuite d'AWS (`t3.large` est refusé). À changer
  dans `vars/elk_aws.yml` sur un compte sans cette limite.
- Essayé le 07/12/2026 : création, vérification (8 contrôles), rapport, rejeu de la création (`changed=0` sur l'instance), destruction.
  Pas essayé : une panne en cours de création (relancer `elk_creer.yml`, ou `elk_detruire.yml`), une instance arrêtée, plusieurs comptes.
- ELK n'est pas exposé : pour ouvrir Kibana, un tunnel Session Manager (`aws ssm start-session --document-name
  AWS-StartPortForwardingSession`) vers le port 5601 de l'instance ; non automatisé.
