# Flashcards — Opérateur ops

Fiche associée : [operateur-ops](../fiches/operateur-ops.md)

Q: Quelles commandes démarrent l'application puis ELK ?
R: `scripts/app.sh start` puis `scripts/elk.sh start`.

---

Q: Différence entre `elk.sh stop` et `elk.sh destroy` ?
R: `stop` garde les données ; `destroy` supprime aussi les volumes. Les deux gardent mots de passe et certificats.

---

Q: Où se trouvent les mots de passe d'ELK ?
R: Dans `deploy/elk/.env`, créé au premier démarrage, lisible par son propriétaire et ignoré par Git.

---

Q: Quel compte ne voit aucune adresse IP ?
R: `microcrm_direction` : il ne lit que les mesures DORA.

---

Q: Quel est le rôle de Filebeat, Logstash, Elasticsearch et Kibana ?
R: Filebeat ramasse, Logstash met en forme, Elasticsearch range et cherche, Kibana affiche.

---

Q: Comment Filebeat reconnaît-il les journaux de MicroCRM sans le socket Docker ?
R: Par l'étiquette `microcrm_logs`, que le format `json-file` recopie dans chaque ligne.

---

Q: Comment Logstash s'assure-t-il que seul Filebeat lui envoie des données ?
R: Il exige un certificat client signé par l'autorité de l'installation (TLS mutuel).

---

Q: Combien de temps les journaux restent-ils dans Elasticsearch ?
R: Un index par jour, supprimé 7 jours après sa clôture (ILM).

---

Q: Quelle rotation pour les journaux Docker de l'application ?
R: 5 fichiers de 10 Mo par conteneur.

---

Q: Pourquoi ne pas lancer `elk_check.py` sur une pile en service ?
R: Il arrête puis relance Logstash et envoie des requêtes de charge.

---

Q: Pourquoi ne peut-on pas encore analyser les visiteurs par adresse IP sur le poste ?
R: Elasticsearch reçoit la passerelle Docker, pas l'adresse du visiteur.

---

Q: Le disque d'ELK est-il chiffré ?
R: Non, c'est le second temps : données d'essai seulement.

---

Q: Un retour arrière Helm restaure-t-il les données ?
R: Non : il faut `scripts/restore.sh`, avec `CONFIRM=oui`.
