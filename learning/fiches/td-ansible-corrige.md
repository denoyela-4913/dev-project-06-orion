# Corrigé : TD Ansible dans Orion

1. `deploy/ansible/` ; `application.yml` (application) et `elk.yml` (pile ELK).
2. `docker`, `aws_cli`, `microcrm`, `sauvegarde`, `durcissement`.
3. Le serveur AWS n'a aucun port entrant : `ansible-pull` s'exécute sur la machine (`ansible_connection=local`).
4. Il retente (`retries`, `delay`) et réussit au quatrième essai ; après huit échecs, la tâche échoue : une panne durable reste visible.
5. Sans `microcrm_front_digest` et `microcrm_back_digest`, la tâche de démarrage est ignorée : pas d'étiquette mobile en production.
6. Sur la machine, `deploy/elk/.env` créé par `scripts/elk.sh init` (droits 600, hors Git). Le dépôt est public : `group_vars` y est versionné.
7. `cd deploy/ansible && ansible-playbook --syntax-check application.yml` (ou `scripts/ci_local.sh infra-check`, qui prépare ses outils).
8. Rejouer donne le même état sans rien modifier : `changed=0` au second passage.
9. `command` est toujours « changed » sinon ; `changed_when` le rattache à un signe réel de modification.
10. Pas d'essai sur machine (idempotence non démontrée) ; `deploy.yml`, `restaurer.yml` et `filebeat` non écrits ; secrets d'ELK perdus avec la machine.
