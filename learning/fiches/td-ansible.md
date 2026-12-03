# TD : Ansible dans Orion

Durée conseillée : 30 minutes. Corrigé dans [`td-ansible-corrige.md`](td-ansible-corrige.md). Prérequis : racine du
dépôt, Python 3. **Ne rien lancer contre une machine réelle sans accord.** Barème : 1 point par question, 10 au total.

1. Où se trouvent les playbooks, et quels sont les deux points d'entrée ?
2. Quels rôles joue `application.yml`, dans quel ordre ?
3. Pourquoi n'y a-t-il aucun inventaire distant ni SSH ?
4. Que fait le rôle `docker` quand `apt` échoue trois fois puis réussit ? Et après huit échecs ?
5. Pourquoi `microcrm` ne démarre-t-il pas l'application avec les valeurs par défaut ?
6. Où sont les mots de passe d'ELK, et pourquoi pas dans `group_vars` ?
7. Lancez le contrôle de syntaxe de `application.yml` (indiquez la commande).
8. Qu'est-ce que l'idempotence, et quel résultat attendez-vous au second passage ?
9. Pourquoi les tâches `command` portent-elles `changed_when` ?
10. Citez deux limites actuelles de ces playbooks.
