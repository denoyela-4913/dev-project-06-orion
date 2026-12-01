# TD : la base PostgreSQL d'Orion, corrigé

Énoncé : [`td-base-postgresql.md`](td-base-postgresql.md). Notation : 10 à 12, autonome ; 7 à 9, relire la fiche ; 6 ou
moins, refaire le TD en suivant la fiche pas à pas.

1. `scripts/compose.sh staging up -d --build --wait` : `db` d'abord (healthy), puis `back` (attend la base), puis `front`
   (attend le back). Adresse : <https://localhost:4443>.
2. `deploy/compose/secrets/db_password`, créé par `scripts/compose.sh` à la première utilisation (`openssl rand`).
3. `docker exec microcrm-staging-db-1 psql -U microcrm -d microcrm -Atc "select version from flyway_schema_history; select count(*) from person;"`
   → version `1`, **0** personne : les données d'exemple sont désactivées avec le profil `postgres`.
4. `docker exec microcrm-staging-front-1 sh -c 'nc -zv -w 3 db 5432'` échoue (« bad address ») : le front n'est pas sur le
   réseau interne `data`.
5. Oui : `curl -sk -H 'Origin: https://localhost:4443' -H 'Content-Type: application/json' -d '{"firstName":"Essai"}'
   https://localhost:4443/api/persons`, puis `scripts/compose.sh staging restart db back` et relire `/api/persons` : les
   données sont dans le volume `db-data`.
6. Non. `docker inspect microcrm-staging-back-1 | grep -c "$(cat deploy/compose/secrets/db_password)"` renvoie 0 : le mot
   de passe est un secret monté sous `/run/secrets`, pas une variable d'environnement.
7. `cd back && ./gradlew testPostgres` (Docker requis). `check` tourne dans un conteneur sans Docker (job `test-back`) :
   les essais ont leur job `test-postgres`.
8. Le démarrage échoue : `Schema validation: missing column [nickname] in table [person]`. Hibernate valide le schéma
   contre les entités et refuse de démarrer.
9. `V2__person_nickname.sql` (`alter table person add column nickname varchar(255);`). `V1` est déjà appliquée et
   enregistrée par Flyway : la modifier ferait échouer le contrôle ; on ajoute toujours une nouvelle version.
10. La base garde l'ancien mot de passe : un nouveau fichier ne serait pas reconnu, le back ne se connecte plus. Remettre
    l'ancien mot de passe si on l'a sauvegardé ; sinon, avec des données d'essai, `scripts/compose.sh staging down -v`
    (efface le volume) puis relancer.
11. Avec plusieurs instances, la vérification « table vide » puis l'insertion pourrait se jouer deux fois en même temps :
    doublons.
12. Autant qu'on veut côté identifiants : les séquences sont par blocs de 50, chaque instance réserve un bloc. (Le Compose
    actuel ne lance qu'une instance ; les 2 réplicas viennent avec Kubernetes.)
