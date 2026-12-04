# Ansible dans Orion

**État (04/12/2026)** : playbooks écrits dans `deploy/ansible/`, contrôlés par la CI (syntaxe et `ansible-lint`, job
`infra-check`) et **essayés sur une instance AWS** (dernier essai le 04/12, depuis le renommage). Le serveur AWS d'origine, créé par le
script de démarrage Terraform, a été détruit après l'essai.

Le playbook de l'application, `site.yml` pendant les essais ci-dessous, s'appelle `application.yml` depuis le 03/12 :
`site.yml` désigne par convention un playbook qui importe tous les autres, ce qu'il ne fait pas (ELK est à part).

## Essai d'idempotence (02/12/2026, AWS eu-north-1, instance t3.small Ubuntu 24.04)

Installation d'Ansible par `apt install ansible` (ansible-core 2.16.3, collection `community.general` incluse), puis, deux
fois de suite, `ansible-pull -U <dépôt> -C <commit> -i deploy/ansible/inventory.ini -e @extra.json deploy/ansible/site.yml`
(`extra.json` : empreintes des images v0.9.0, seau S3, préfixe d'images).

| Passage | Résultat | Remarque |
|---|---|---|
| 1 | `ok=18 changed=6 failed=0` | création du secret de la base, des fichiers Compose, de l'outil `microcrm`, démarrage de la pile front, back et base |
| 2 | `ok=17 changed=0 failed=0` | **idempotent** |

Ensuite, sur la même instance : `microcrm backup` (pg_dump vers S3), `list`, `restore` : réussis, application saine (200 sur
`/healthz`). `terraform destroy` : 25 ressources détruites (le seau versionné a été vidé avant, il n'a pas `force_destroy`).
Non essayé lors de ce premier essai : machine vierge, playbook `elk.yml`.

## Essai sur machine vierge (02/12/2026, AWS eu-north-1, instance t3.small Ubuntu 24.04, images v0.12.0)

Instance créée par le module Terraform avec un **script de démarrage vide** (fichier `*_override.tf` temporaire, supprimé
ensuite): ni Docker, ni AWS CLI, ni outil `microcrm` au départ. `apt install ansible git` (ansible-core 2.16.3), puis deux
`ansible-pull` au commit `1118ef7` de `main`.

| Passage | Résultat | Remarque |
|---|---|---|
| 1 | `ok=19 changed=13 failed=0` | installation de Docker et du compose, AWS CLI (snap), secret de la base, fichiers, outil, minuteur de sauvegarde, durcissement, démarrage de la pile |
| 2 | `ok=17 changed=0 failed=0` | **idempotent** |

Après 70 s : front, back et base `healthy`, `/healthz` répond 200. `terraform destroy` : 25 ressources détruites (seau déjà
vide). Reste non essayé: `elk.yml` (machine de 8 Gio) et le pare-feu.

## Essai du 03/12 par-dessus le premier démarrage

Instance AWS démarrée par le script de Terraform, puis `ansible-pull` : sans `microcrm_image_prefix`, `images.env` était
réécrit sans registre et la recréation du back échouait (application restée en service). Corrigé (#119) : arrêt avant
toute écriture, vérifié sur l'instance. Avec le préfixe : second passage `changed=0`.

## Essai du 04/12 : machine vierge, depuis le renommage (images v0.12.3)

Même méthode que le 02/12 (instance `t3.small` Ubuntu 24.04, script de démarrage vide, ansible-core 2.16.3), au commit
`42d079d` de `main`, avec `deploy/ansible/application.yml`.

| Étape | Résultat |
|---|---|
| au départ | ni Docker, ni Ansible, ni AWS CLI, ni outil `microcrm` |
| passage 1 | `ok=20 changed=13 failed=0`, 88 s |
| passage 2 | `ok=18 changed=0 failed=0`, 21 s : **idempotent** |
| application | front, back et base `healthy` ; `/healthz` et `/api/organizations` : 200 ; création : 201 |
| sauvegarde puis restauration | archive déposée sur S3, restaurée, organisation témoin retrouvée, `/healthz` 200 |
| minuterie de sauvegarde | présente |
| nettoyage | compartiment vidé, `terraform destroy` : 25 ressources détruites ; plus d'instance, de volume, d'adresse ni de compartiment |

Avertissements d'`ansible-pull` sans effet : nom de la machine absent de l'inventaire, profondeur de clonage ignorée.

## Contenu

| Fichier | Rôle |
|---|---|
| `application.yml` | machine de l'application : `docker`, `aws_cli`, `microcrm`, `sauvegarde`, `durcissement` |
| `elk.yml` | machine d'ELK : `docker`, `elk` |
| `inventory.ini` | une seule machine : celle qui exécute le playbook |
| `group_vars/all.yml` | valeurs communes ; **aucun secret** (dépôt public) |
| `roles/*` | un rôle par sujet (tâches, gabarits, handlers) |
| `requirements.txt`, `requirements.yml` | versions des outils de contrôle (fixées) |

## Choix et justifications

- **`ansible-pull`, sans SSH** : le serveur AWS n'a aucun port entrant (`docs/AWS.md`). La machine récupère le dépôt à un
  commit fixé et se configure elle-même : `ansible-pull -U <dépôt> -C <commit> -i deploy/ansible/inventory.ini deploy/ansible/application.yml
  -e microcrm_front_digest=… -e microcrm_back_digest=… -e microcrm_bucket=… -e microcrm_image_prefix=ghcr.io/<propriétaire>/<dépôt>/`.
  Avec des empreintes, le préfixe est obligatoire : le rôle s'arrête sans lui, avant d'écrire quoi que ce soit.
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

- Essai du playbook `elk.yml` (8 Gio minimum) : à faire. Machine vierge: fait le 02/12.
- Playbooks `deploy.yml` et `restaurer.yml` proposés dans la fiche : non écrits (`microcrm deploy` et `restore` existent
  dans l'outil).
- Rôle `filebeat` (journaux de l'application vers ELK) : non écrit.
- Certificats pour un vrai nom de machine : non traités (certificats autosignés d'`elk.sh`).
- Terraform ne rejoue pas `user_data` sur un serveur existant (`ignore_changes`) : pour le reconfigurer, y lancer
  `ansible-pull` à la main (essai du 03/12).
- `vm.max_map_count` n'est pas réglé par le rôle `elk` (`docs/ELK.md`) : à faire avant une machine ELK.
- Question au mentor : Ansible est-il exigé par la soutenance, et jusqu'où ?
