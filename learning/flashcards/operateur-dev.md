# Flashcards — Opérateur dev

Fiche associée : [operateur-dev](../fiches/operateur-dev.md)

Q: Quelle commande démarre l'application complète en dev, et à quelle adresse répond-elle ?
R: `scripts/app.sh start` : http://localhost:4280 (API sur le port 8080).

---

Q: Comment arrêter le staging Compose sans perdre ses données ?
R: `scripts/app.sh stop staging` : les volumes sont conservés.

---

Q: Quelle commande Compose efface les données du staging ?
R: `scripts/compose.sh staging down -v` : `-v` supprime les volumes.

---

Q: Comment suivre les journaux de l'application ?
R: `scripts/app.sh logs` (Ctrl+C pour sortir, l'application continue).

---

Q: Quel script lance le front et le back avec d'autres ports ?
R: `scripts/run_all.sh --front-port 5000 --back-port 5001`.

---

Q: Comment arrêter ce que `run_all.sh` a lancé ?
R: `scripts/run_all.sh --stop` ; le volume de `--data` est conservé.

---

Q: À quoi sert `--build` avec les scripts `run_*.sh` ?
R: À reconstruire l'image après un changement de code.

---

Q: Pourquoi les ports n'écoutent-ils que sur 127.0.0.1 par défaut ?
R: L'API n'a pas d'authentification.

---

Q: Comment rejouer le job `infra-check` de la CI sur le poste ?
R: `scripts/ci_local.sh infra-check`, qui lance `scripts/ci/infra-check.sh`.

---

Q: Comment vérifier rapidement qu'une application déployée fonctionne ?
R: `scripts/smoke_test.sh <URL du front>`.

---

Q: Que signifie en général le code de sortie 2 des scripts du dépôt ?
R: Les arguments sont faux : lire la ligne « Usage ».

---

Q: Comment installer les dépendances aux versions verrouillées ?
R: `scripts/deps.sh install`.
