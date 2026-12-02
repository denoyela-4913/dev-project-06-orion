# Flashcards — Les ports d'Orion

Fiche associée : [ports-orion](../fiches/ports-orion.md)

Q: Sur quelle adresse ouvre-t-on l'application en dev avec Compose ?
R: `http://localhost:4280` (hôte 4280 vers le port 8080 du conteneur front). L'API est aussi sur `127.0.0.1:8080`.

---

Q: Sur quelle adresse ouvre-t-on le staging local ?
R: `https://localhost:4443` ; le port 4281 redirige (HTTP). Écoute sur `127.0.0.1` seulement.

---

Q: Pourquoi le staging n'utilise-t-il pas 80 et 443 ?
R: Ces ports demandent des droits ou sont souvent pris ; 4281 et 4443 évitent le conflit et laissent coexister dev et staging.

---

Q: Quel est le port du back dans son conteneur ?
R: 8080 (HTTP). Les sondes `/actuator/health/liveness` et `/readiness` y répondent.

---

Q: Quelle différence entre le port du conteneur et le port publié ?
R: Le premier est fixe (image, chart) ; le second est choisi par l'environnement (`HTTP_PORT`...). `4280:8080` = hôte vers conteneur.

---

Q: Quels ports servent `ng serve` et `gradlew bootRun` ?
R: 4200 pour le front, 8080 pour le back.

---

Q: Quels ports Elasticsearch et Kibana publient-ils ?
R: 9200 et 5601, sur `127.0.0.1` seulement (`ES_PORT`, `KIBANA_PORT`).

---

Q: À quoi servent 5044 et 9600 dans ELK ?
R: 5044 : entrée Beats de Logstash (Filebeat y envoie) ; 9600 : API de supervision de Logstash. Aucun n'est publié.

---

Q: Combien de ports entrants sur l'instance AWS ?
R: Aucun. On passe par un tunnel Session Manager (poste 4443 vers instance 443). Sortie : 80 et 443.

---

Q: Pourquoi un nouveau port de front exige-t-il de toucher à la configuration du back ?
R: Le port fait partie de l'origine CORS ; `app.cors.allowed-origins` doit la lister, sinon les écritures échouent.

---

Q: Comment trouver et arrêter ce qui occupe un port ?
R: `lsof -ti :PORT` puis `kill` de ce PID ; jamais `pkill -f`, qui peut tuer un autre processus.

---

Q: Quel port expose PostgreSQL, et à qui ?
R: 5432, à l'intérieur du réseau Compose seulement (accessible par le back, jamais publié sur l'hôte).
