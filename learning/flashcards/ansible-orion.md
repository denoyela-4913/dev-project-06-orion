# Flashcards — Ansible dans Orion (proposition du 01/12/2026)

Fiches associées : [avant et après](../fiches/ansible-orion-avant-apres.html), [vocabulaire et tests](../fiches/ansible-orion-playbooks.html)

Q: Qui fait quoi entre Terraform et Ansible ?
R: Terraform construit l'infrastructure (réseau, serveur, droits). Ansible configure l'intérieur de la machine (paquets, fichiers, services).

---

Q: Où en est Ansible dans Orion au 01/12/2026 ?
R: Rien n'existe encore : aucun playbook. Le serveur AWS est configuré par un script de démarrage Terraform (`user_data.sh.tftpl`). Ansible est une proposition.

---

Q: Qu'est-ce que l'idempotence ?
R: Rejouer la configuration donne le même état et ne change rien de plus. Un second passage d'Ansible sur une machine conforme affiche `changed=0`.

---

Q: Qu'est-ce qu'un playbook ?
R: Un fichier YAML qui décrit sur quelles machines appliquer quels rôles ou tâches.

---

Q: Que signifie YAML ?
R: YAML Ain't Markup Language : un format de fichier de données, basé sur l'indentation, utilisé par Ansible, Compose, Kubernetes et Helm.

---

Q: Qu'est-ce qu'une tâche, et qu'est-ce qu'un module ?
R: La tâche est une action demandée. Le module (`apt`, `copy`, `template`, `systemd`…) la réalise : il compare l'état réel à l'état voulu et ne modifie que s'il y a un écart.

---

Q: Qu'est-ce qu'un rôle ?
R: Un dossier réutilisable qui regroupe tâches, gabarits, gestionnaires et valeurs par défaut (par exemple `roles/microcrm/`).

---

Q: Qu'est-ce qu'un handler ?
R: Une action déclenchée seulement si une tâche a modifié quelque chose (par exemple recharger systemd). Elle s'exécute à la fin du play.

---

Q: À quoi sert un inventaire ?
R: À lister les machines visées. Avec `ansible-pull`, il se limite à la machine elle-même (`localhost`).

---

Q: Que fait un gabarit (template) Jinja2 ?
R: Il produit un fichier en y injectant des variables, par exemple les empreintes des images dans `images.env`.

---

Q: Quel défaut du déploiement AWS du 01/12 Ansible aiderait-il à régler ?
R: Le téléchargement de l'outil AWS (snap) a échoué une fois sur deux et le script de démarrage s'est arrêté sans reprise. Une tâche Ansible peut être retentée (`retries`, `until`).

---

Q: Pourquoi proposer `ansible-pull` plutôt qu'Ansible lancé depuis le poste ?
R: Le serveur n'a aucun port entrant, donc pas de SSH. Avec `ansible-pull`, il récupère le dépôt (HTTPS sortant) et se configure lui-même.

---

Q: Que garde Terraform dans ce montage ?
R: Réseau, serveur, droits, S3, alarmes et budget. Il ne fait plus qu'une amorce courte qui installe Ansible et le lance.

---

Q: Pourquoi faut-il fixer le commit lu par `ansible-pull` ?
R: Il exécute en administrateur ce que contient le dépôt. Comme pour les images (par empreinte), un commit précis évite d'appliquer un changement non relu.

---

Q: Pourquoi lancer Ansible à la main sur le serveur déjà créé ?
R: Terraform ignore le script de démarrage (`ignore_changes`) pour ne pas recréer l'instance, qui porte les données. Le nouveau mécanisme ne s'applique donc qu'à une instance neuve.

---

Q: Comment vérifier qu'un playbook est idempotent ?
R: Le jouer deux fois sur une machine jetable : le second passage doit finir par `changed=0`.

---

Q: Que montre `ansible-playbook --check --diff` ?
R: Ce qui serait modifié, avec les différences de contenu, sans rien appliquer.

---

Q: Quels outils contrôlent un playbook sans le jouer ?
R: `ansible-playbook --syntax-check` (syntaxe) et `ansible-lint` (bonnes pratiques).

---

Q: Pourquoi `command` et `shell` sont-ils un piège ?
R: Ils ne sont pas idempotents : ils s'exécutent à chaque passage. Préférer un module, ou ajouter `creates:` ou `changed_when:`.

---

Q: Peut-on mettre un secret dans les playbooks d'Orion ?
R: Non : le dépôt est public. Si un secret devient nécessaire, `ansible-vault` ou un service dédié, à décider.

---

Q: Quels rôles propose-t-on ?
R: `docker`, `aws_cli`, `microcrm`, `sauvegarde` et `durcissement`, plus les playbooks `deploy.yml` et `restaurer.yml`.

---

Q: Que remplacerait `deploy.yml` ?
R: La commande `microcrm deploy` : sauvegarde, changement des images, retour arrière si la nouvelle version échoue (`block` / `rescue`).

---

Q: Quelle question reste ouverte pour le mentor ?
R: Ansible est-il exigé par la mission, et jusqu'où ? Le suivi marque l'étape M2-3 « en cours » faute de playbook.

---

Q: Où est déployé ELK aujourd'hui, et pourquoi Ansible y serait-il utile ?
R: ELK (`deploy/elk/`) est une pile Docker Compose lancée sur le poste par `scripts/elk.sh`, pas sur AWS. Sur une machine cloud, Ansible installerait Docker, le réglage noyau, le disque de données, les fichiers d'ELK et Filebeat.

---

Q: Quel réglage du noyau demande Elasticsearch ?
R: `vm.max_map_count` à au moins 262144 (la documentation Docker actuelle cite 1048576). Un rôle Ansible peut le fixer avec le module `sysctl`.

---

Q: Pourquoi ELK demande-t-il une machine plus grosse que celle de l'application ?
R: La pile utilise environ 3,6 à 3,9 Gio de mémoire (plafonds de 5,25 Gio), contre 2 Gio pour la `t3.small` de l'application : il faut au moins 8 Gio.

---

Q: Quel rôle Ansible installerait Filebeat, et où ?
R: Le rôle `filebeat`, sur la machine de l'application : il envoie les journaux du front (Caddy) et du back vers Logstash sur la machine ELK.

---

Q: Où mettre les mots de passe et certificats d'ELK avec Ansible ?
R: Nulle part dans Ansible : `scripts/elk.sh init` les crée sur la machine (`deploy/elk/.env`, droits 600, hors de Git). Le dépôt est public ; rien à chiffrer, mais ils sont perdus avec la machine.

---

Q: Pourquoi `ansible-pull` plutôt que `ansible-playbook` depuis un poste ?
R: Le serveur AWS n'a aucun port entrant (pas de SSH). Avec `ansible-pull`, la machine récupère le dépôt à un commit fixé et se configure elle-même.

---

Q: Pourquoi le rôle `microcrm` ne démarre-t-il rien sans empreintes d'images ?
R: Pour ne jamais lancer une étiquette mobile en production : il faut `microcrm_front_digest` et `microcrm_back_digest`.

---

Q: Pourquoi `changed_when` sur `docker compose up` ?
R: Un module `command` est toujours « changed » sinon. `up -d` n'écrit « Started » ou « Created » que s'il a agi : on s'en sert pour garder l'idempotence lisible.

---

Q: Comment la CI contrôle-t-elle les playbooks ?
R: Le job `infra-check` installe `ansible-core` et `ansible-lint` aux versions fixées dans un environnement jetable, puis lance `--syntax-check` sur `application.yml` et `elk.yml`, et `ansible-lint`.
