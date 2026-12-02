# Flashcards — PostgreSQL et plusieurs instances sur Kubernetes

Fiche associée : [base-postgresql-kubernetes-orion](../fiches/base-postgresql-kubernetes-orion.md)

Q: Pourquoi la base est-elle créée par Terraform et non par le chart Helm ?
R: Pour que son cycle de vie soit séparé : un `helm rollback` ou `helm uninstall` ne touche ni aux données ni au mot de passe.

---

Q: Pourquoi plusieurs instances du back sont-elles possibles avec PostgreSQL et pas avec HSQLDB ?
R: HSQLDB est dans le processus : chaque instance aurait sa propre base. PostgreSQL est un service commun : toutes les instances lisent et écrivent les mêmes données.

---

Q: Quel objet Kubernetes porte la base, et pourquoi ?
R: Un StatefulSet à une instance : identité et volume stables. Une seule instance reste un point de panne unique.

---

Q: Comment le mot de passe de la base arrive-t-il au back ?
R: Terraform le génère et le range dans un Secret ; il est monté en fichier et lu par `configtree` (un fichier par propriété Spring). Il ne passe pas par l'environnement du conteneur.

---

Q: Où se trouve le mot de passe de la base, et quelle est la limite ?
R: Dans l'état Terraform (local aujourd'hui). Il faut un état distant chiffré avant un vrai hébergement.

---

Q: Quelle règle limite les connexions à la base ?
R: (instances + 1 pod de marge de mise à jour) × taille du pool ≤ `max_connections` (100). Le chart refuse sinon. Ex. (2+1)×10 = 30.

---

Q: Que signifient `maxUnavailable: 0` et `maxSurge: 1` ?
R: Pendant une mise à jour, un pod de plus est créé avant d'en retirer un ; jamais moins de pods prêts que voulu : pas de coupure.

---

Q: À quoi servent `preStop: sleep 5` et l'arrêt gracieux de Spring ?
R: Le service a le temps de retirer le pod avant son arrêt, puis Spring termine les requêtes en cours : aucune requête perdue pendant une mise à jour.

---

Q: Que garantit un PodDisruptionBudget `minAvailable: 1` ?
R: Pendant une maintenance du cluster (vidage d'un nœud), une instance au moins reste disponible.

---

Q: Pourquoi les données d'exemple sont-elles désactivées avec PostgreSQL ?
R: Le test « table vide » puis l'insertion pourrait s'exécuter deux fois si deux instances démarrent ensemble : doublons.

---

Q: Comment sauvegarde-t-on la base sur Kubernetes ?
R: `scripts/backup.sh` lance `pg_dump` (format personnalisé) dans le pod `microcrm-db-0` : copie cohérente, sans arrêter le back. Fichier `.dump`.

---

Q: Comment restaure-t-on, et pourquoi arrêter le back ?
R: `CONFIRM=oui scripts/restore.sh <sauvegarde.dump> <espace>` : `pg_restore --clean`. Le back est arrêté pour couper les connexions pendant que les tables sont remplacées.
