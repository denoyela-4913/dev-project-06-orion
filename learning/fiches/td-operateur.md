# TD : manipuler Orion

Durée conseillée : 40 minutes. Travailler sans le corrigé, puis comparer avec
[`td-operateur-corrige.md`](td-operateur-corrige.md). Prérequis : Docker démarré, racine du dépôt.
Barème : 1 point par question, 20 au total. **Ne faire les manipulations que sur le poste, avec des données d'essai.**

## Partie A : l'application (7 points)

1. Démarrez l'application en dev. Quelle adresse ouvrez-vous ?
2. Affichez l'état de ses conteneurs. Comment savez-vous qu'ils sont prêts ?
3. Vérifiez par un script, sans navigateur, qu'elle fonctionne.
4. Suivez ses journaux, puis quittez sans l'arrêter.
5. Arrêtez-la.
6. Lancez front et back sur les ports 5000 et 5001, puis arrêtez-les.
7. Vous avez modifié le code Java, mais `run_back.sh` montre l'ancien comportement. Que faites-vous ?

## Partie B : ELK (9 points)

8. Démarrez l'application puis ELK. Pourquoi recréer une application lancée avant l'arrivée d'ELK ?
9. Quels services ELK tournent, et dans quel état ?
10. Connectez-vous à Kibana. Avec quel compte, et où est son mot de passe ?
11. Provoquez une erreur 404 sur l'API, puis retrouvez-la dans Discover. Quelle requête écrivez-vous ?
12. Dans cet événement, que vaut `source.ip` ? Est-ce votre adresse ? Pourquoi est-ce important ?
13. Appelez `http://localhost:4280/api/persons/search/findByEmail?email=eleve@example.net`. Retrouvez-vous
    l'adresse électronique dans Kibana ?
14. Un responsable ne doit voir que les métriques DORA. Quel compte lui donnez-vous, et pourquoi ?
15. Regardez les 30 dernières lignes du journal de Logstash.
16. Arrêtez ELK **sans perdre** les données. Quelle commande les aurait effacées ?

## Partie C : raisonner (4 points)

17. La CI échoue au job `infra-check`. Comment le rejouer sur votre poste ?
18. Quelle différence entre `scripts/app.sh stop staging` et `scripts/compose.sh staging down -v` ?
19. Après une mise à niveau ratée, `rollback.sh` suffit-il à retrouver les données d'avant ?
20. Pourquoi ne faut-il pas encore mettre de vraies données de visiteurs dans cette pile ELK ?
