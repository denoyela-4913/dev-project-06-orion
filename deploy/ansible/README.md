# Ansible : configurer une machine MicroCRM

Les playbooks configurent une machine Ubuntu (Docker, application, sauvegarde quotidienne, mises à jour de sécurité).
La CI les contrôle (syntaxe et `ansible-lint`, job `infra-check`).

## Contenu

| Fichier | Rôle |
|---|---|
| `application.yml` | machine de l'application : `docker`, `aws_cli`, `microcrm`, `sauvegarde`, `durcissement` |
| `elk.yml` | machine d'ELK : `docker`, `elk` (8 Gio de mémoire au minimum) |
| `inventory.ini` | une seule machine : celle qui exécute le playbook |
| `group_vars/all.yml` | valeurs communes ; **aucun secret** (dépôt public) |
| `roles/*` | un rôle par sujet (tâches, gabarits, handlers) |
| `requirements.txt`, `requirements.yml` | versions des outils de contrôle (fixées) |

## Lancer

Sur la machine à configurer, sans SSH : elle récupère le dépôt à un commit fixé et se configure elle-même.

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
- Le playbook `elk.yml` n'a pas été essayé sur une machine ; pour ELK, seul le premier passage est signalé « changé ».
- Pas de rôle `filebeat` (journaux de l'application vers ELK) ; `vm.max_map_count` n'est pas réglé par le rôle `elk`.
- Terraform ne rejoue pas `user_data` sur un serveur existant : pour le reconfigurer, y lancer `ansible-pull` à la main.
