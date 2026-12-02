# Ansible dans Orion

**État (02/12/2026)** : playbooks écrits dans `deploy/ansible/`, contrôlés par la CI (syntaxe et `ansible-lint`, job
`infra-check`). **Pas encore essayés sur une machine** : ni passage réel, ni test d'idempotence. Le serveur AWS existant
reste configuré par le script de démarrage Terraform (`user_data`) ; Ansible le remplacera au prochain déploiement.

## Contenu

| Fichier | Rôle |
|---|---|
| `site.yml` | machine de l'application : `docker`, `aws_cli`, `microcrm`, `sauvegarde`, `durcissement` |
| `elk.yml` | machine d'ELK : `docker`, `elk` |
| `group_vars/all.yml` | valeurs communes ; **aucun secret** (dépôt public) |
| `roles/*` | un rôle par sujet (tâches, gabarits, handlers) |
| `requirements.txt`, `requirements.yml` | versions des outils de contrôle (fixées) |

## Choix et justifications

- **`ansible-pull`, sans SSH** : le serveur AWS n'a aucun port entrant (`docs/AWS.md`). La machine récupère le dépôt à un
  commit fixé et se configure elle-même : `ansible-pull -U <dépôt> -C <commit> -i localhost, deploy/ansible/site.yml
  -e microcrm_front_digest=… -e microcrm_back_digest=… -e microcrm_bucket=…`.
- **Reprises bornées** (`download_retries`, `download_delay`) sur `apt` et `snap` : le magasin snap a échoué au premier
  déploiement. Une panne durable reste un échec.
- **Rôle `microcrm` passif sans empreintes** : sans `microcrm_front_digest` et `microcrm_back_digest`, l'application n'est
  pas démarrée (jamais d'étiquette mobile en production).
- **Secrets d'ELK** (question ouverte du 01/12, tranchée) : `scripts/elk.sh init` les crée **sur la machine**
  (`deploy/elk/.env`, droits 600, ignoré par Git). Ils ne passent ni par le dépôt ni par Ansible : rien à chiffrer avec
  `ansible-vault`. Limite : en cas de perte de la machine, les mots de passe sont perdus avec elle (ELK se reconstruit).
- **`changed_when` explicite** sur les deux commandes (`docker compose up`, `elk.sh start`), qui ne sont pas
  idempotentes d'elles-mêmes. Pour ELK, seul le premier passage est signalé « changé » (limite connue).
- **Collection `community.general`** (module `snap`) fixée à 14.1.0.

## Limites et à faire

- Essai d'idempotence : deux passages sur une machine jetable, le second doit finir par `changed=0`. À faire avec
  l'accord de l'utilisateur (démarrage d'une instance AWS) ou sur une VM locale.
- Playbooks `deploy.yml` et `restaurer.yml` proposés dans la fiche : non écrits (`microcrm deploy` et `restore` existent
  dans l'outil).
- Rôle `filebeat` (journaux de l'application vers ELK) : non écrit.
- Certificats pour un vrai nom de machine : non traités (certificats autosignés d'`elk.sh`).
- Le serveur existant ne se reconfigure pas sans recréation (`ignore_changes` sur `user_data`).
- Question au mentor : Ansible est-il exigé par la soutenance, et jusqu'où ?
