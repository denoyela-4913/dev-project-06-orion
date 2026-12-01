# TD : corrigé

Énoncé : [`td-operateur.md`](td-operateur.md). Notation : 16 à 20, autonome ; 11 à 15, relire la fiche de la partie
manquée ; 10 ou moins, refaire le TD avec les fiches [dev](operateur-dev.md) et [ops](operateur-ops.md).

1. `scripts/app.sh start` : <http://localhost:4280>.
2. `scripts/app.sh status` : les deux sont « healthy ».
3. `scripts/smoke_test.sh http://localhost:4280`.
4. `scripts/app.sh logs`, puis Ctrl+C.
5. `scripts/app.sh stop`.
6. `scripts/run_all.sh --front-port 5000 --back-port 5001`, puis `scripts/run_all.sh --stop`.
7. L'image n'a pas été reconstruite : `scripts/run_back.sh --build`.
8. `scripts/app.sh start` puis `scripts/elk.sh start`. L'étiquette et le format `json-file` ne s'appliquent qu'à la
   **création** d'un conteneur.
9. `scripts/elk.sh status` : Elasticsearch, Logstash, Kibana et Filebeat, « healthy ».
10. <https://localhost:5601>, compte `microcrm_viewer`, `grep VIEWER_PASSWORD deploy/elk/.env`.
11. `curl -i http://localhost:4280/api/persons/999999`, puis en KQL
    `http.response.status_code : 404 and url.path : "/api/persons/999999"` (attendre environ une minute au plus).
12. Sur Docker Desktop, la passerelle Docker (adresse en `172.…`). Ce n'est pas votre adresse : toute analyse par
    origine serait fausse.
13. Non. Les paramètres sont retirés du chemin ; les adresses recopiées ailleurs sont masquées.
14. `microcrm_direction` : il ne lit pas les journaux, donc aucune adresse IP (droit minimal).
15. `scripts/elk.sh logs --tail 30 logstash`.
16. `scripts/elk.sh stop`. `scripts/elk.sh destroy` les aurait effacées.
17. `scripts/ci_local.sh infra-check` (Docker, Helm et Terraform requis).
18. La première garde les volumes ; la seconde les supprime, avec les données.
19. Non : Helm ne revient pas sur les données. Restaurer une sauvegarde avec `CONFIRM=oui scripts/restore.sh …`.
20. Les adresses IP sont des données personnelles, et le disque n'est pas chiffré ; la finalité et la durée restent à
    valider.
