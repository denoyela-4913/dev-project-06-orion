# Flashcards — La base PostgreSQL séparée dans Orion

Fiche associée : [base-postgresql-orion](../fiches/base-postgresql-orion.html)

Q: Pourquoi le back d'Orion ne pouvait-il avoir qu'une seule instance avant ?
R: Sa base HSQLDB vivait dans le processus du back (fichier `/data`) : deux copies auraient eu deux bases différentes.

---

Q: Qu'apporte une base séparée ?
R: Le back ne garde plus de données : on peut lancer plusieurs copies derrière le front, pour la charge et pour des mises à jour progressives.

---

Q: Quelle base a été choisie, et dans quelle version ?
R: PostgreSQL 18.7, soutenu jusqu'au 14/11/2030 (au-delà de 05/2027), image épinglée par empreinte.

---

Q: Qu'est-ce que Flyway ?
R: Un outil qui applique des fichiers SQL numérotés (`V1__…`) une seule fois, dans l'ordre, et enregistre les versions faites (table `flyway_schema_history`).

---

Q: Pourquoi ne faut-il jamais modifier une migration déjà appliquée ?
R: Flyway a enregistré son contenu : la changer ferait échouer le contrôle. On ajoute une nouvelle migration (`V2`…).

---

Q: Que fait `spring.jpa.hibernate.ddl-auto=validate` ?
R: Hibernate compare les entités au schéma et fait échouer le démarrage en cas d'écart, au lieu de modifier la base.

---

Q: Comment active-t-on PostgreSQL dans le back ?
R: Avec le profil Spring `postgres` (`SPRING_PROFILES_ACTIVE=postgres`) et `SPRING_DATASOURCE_URL`, `_USERNAME` et le mot de passe. Sans lui, HSQLDB reste le défaut.

---

Q: Pourquoi les données d'exemple sont-elles désactivées avec le profil `postgres` ?
R: La vérification « table vide » puis l'insertion pourrait s'exécuter deux fois en même temps avec deux instances : doublons.

---

Q: Que garantit une séquence « par blocs de 50 » ?
R: Chaque instance du back réserve un bloc de 50 identifiants : deux instances n'obtiennent jamais le même identifiant.

---

Q: Où se trouve le mot de passe de la base en staging et en production ?
R: Dans le secret Compose `deploy/compose/secrets/db_password`, créé par `scripts/compose.sh`, ignoré par Git. Il n'apparaît ni dans l'environnement du conteneur ni dans `docker inspect`.

---

Q: Pourquoi ne faut-il pas supprimer ce fichier tant que le volume `db-data` existe ?
R: La base a été initialisée avec ce mot de passe : un nouveau fichier ne serait plus reconnu et le back ne pourrait plus se connecter.

---

Q: Pourquoi le secret est-il en 644 dans un dossier en 700 ?
R: Compose le monte avec les droits du poste, et l'utilisateur du conteneur n'en est pas propriétaire : en 600, PostgreSQL n'a pas pu le lire (« Permission denied »). La protection vient du dossier.

---

Q: Qu'est-ce que le réseau `data` de Compose ?
R: Un réseau interne que seuls le back et la base partagent : le front ne joint pas la base, et la base n'a aucun accès sortant.

---

Q: Où se monte le volume de PostgreSQL 18 ?
R: Sur `/var/lib/postgresql` (et non plus `/var/lib/postgresql/data` comme avant la version 18).

---

Q: Pourquoi un job `test-postgres` séparé dans la CI ?
R: Les tests de `test-back` tournent dans un conteneur sans Docker ; Testcontainers a besoin de Docker, donc Gradle tourne directement sur le runner.

---

Q: À quoi sert Testcontainers ?
R: À lancer un vrai PostgreSQL jetable pendant les essais, pour tester le schéma et rejouer les scénarios de l'API sur la vraie base.

---

Q: Comment prouve-t-on que les essais PostgreSQL dépendent de la migration ?
R: En retirant `V1` : le démarrage échoue avec « Schema validation: missing table [organization] ».

---

Q: Qu'est-ce qui reste un point de panne unique ?
R: La base elle-même : une seule instance de PostgreSQL. La haute disponibilité de la base est hors du périmètre.
