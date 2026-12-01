# TD : la base PostgreSQL d'Orion

Durée conseillée : 35 minutes. Travailler sans le corrigé, puis comparer avec
[`td-base-postgresql-corrige.md`](td-base-postgresql-corrige.md). Prérequis : Docker démarré, racine du dépôt, fiche
[`base-postgresql-orion`](base-postgresql-orion.html) lue. Barème : 1 point par question, 12 au total.
**Ne faire les manipulations que sur le poste, avec des données d'essai.**

## Partie A : lancer et observer (6 points)

1. Lancez le staging (HTTPS local). Quels services démarrent, et dans quel ordre logique ?
2. Où se trouve le mot de passe de la base, et qui l'a créé ?
3. Dans la base, quelle migration Flyway est appliquée ? Combien de personnes sont enregistrées au départ, et pourquoi ?
4. Prouvez que le front ne peut pas joindre la base.
5. Créez une personne par l'API, redémarrez la base et le back : la personne est-elle toujours là ?
6. Le mot de passe de la base apparaît-il dans `docker inspect` du back ? Comment le vérifiez-vous sans l'afficher ?

## Partie B : le schéma et les essais (6 points)

7. Quelle commande lance les essais sur PostgreSQL, et pourquoi ne sont-ils pas dans `./gradlew check` ?
8. Ajoutez un champ `nickname` à `Person` **sans** migration. Que se passe-t-il au démarrage du back avec le profil `postgres` ?
9. Écrivez la migration qui corrige l'écart. Comment s'appelle-t-elle, et pourquoi ne modifiez-vous pas `V1` ?
10. Vous supprimez par erreur `deploy/compose/secrets/db_password` alors que le volume existe. Que se passe-t-il, et que faites-vous ?
11. Pourquoi les données d'exemple sont-elles désactivées avec le profil `postgres` ?
12. Combien d'instances du back Compose peut-il lancer aujourd'hui sans risque d'identifiants en double, et pourquoi ?
