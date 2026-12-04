# Flashcards — Soutenance : questions difficiles

Fiche associée : [soutenance-questions](../fiches/soutenance-questions.md)

Q: « Votre API est ouverte à tous. »
R: Oui, risque écrit dans SECURITE.md ; rien n'est exposé (aucun port entrant). Solution planifiée : Spring Security avec session, non développée.

---

Q: « Où est votre production ? »
R: Pas d'hébergement permanent. Démontrée par un cluster neuf à chaque promotion, une production d'essai sur minikube et AWS.

---

Q: « Vos métriques DORA ont-elles un sens ? »
R: Elles démontrent la mesure : historique réel, mais déploiements groupés sur des clusters jetables et aucun incident déclaré.

---

Q: « Pourquoi autant d'outils ? »
R: Le sujet les demande. Seul, je garderais CI, Compose, base gérée et alertes.

---

Q: « Un test échoue : que se passe-t-il ?»
R: Les jobs suivants ne partent pas, rien n'est publié. Limite : main n'est pas protégée.

---

Q: « Comment revenez-vous en arrière ? »
R: Helm annule si les pods ne sont pas prêts ; deploy.sh revient si le test échoue ; rollback.sh à la main. Les données ne sont pas restaurées d'office.

---

Q: « Et après un changement de schéma ? »
R: Il faut restaurer la sauvegarde ; ce cas n'a pas été essayé.

---

Q: « La CI tombe en panne ? »
R: deploy.sh ne dépend que de kubectl et helm : livraison de secours.

---

Q: « Où sont vos secrets ? »
R: Secrets GitHub ; mot de passe de base généré, monté en fichier ; session AWS dans ~/.aws. Limite : mot de passe dans l'état Terraform local.

---

Q: « Pourquoi des NOSONAR ? »
R: 6 signalements acceptés et expliqués ; 5 autres corrigés avec un test.

---

Q: « Pourquoi pas l'action GitHub de Trivy ? »
R: Sa chaîne de publication a été compromise en mars 2026 ; image officielle épinglée par empreinte.

---

Q: « Mise à jour sans coupure : comment ? »
R: maxUnavailable 0, maxSurge 1, sondes, arrêt en douceur (preStop sleep 5).

---

Q: Sonde de disponibilité ou sonde de vie ?
R: Disponibilité : retire le pod du trafic. Vie : le redémarre.

---

Q: « Une seule base, c'est risqué. »
R: Oui : point de panne assumé ; sauvegarde et restauration essayées ; base gérée et répliquée en évolution.

---

Q: « Votre machine AWS tombe ? »
R: Récupération automatique configurée mais non déclenchée en essai ; sauvegarde quotidienne sur S3.

---

Q: « Recevez-vous vos alertes ? »
R: Non vérifié : l'action SNS s'est exécutée, l'abonnement n'était pas confirmé.

---

Q: « Pourquoi pas ELK sur AWS ? »
R: Environ 3,6 Gio nécessaires ; essayé avec Compose en staging, 17 contrôles sur 17.

---

Q: « Votre dimensionnement ELK ? »
R: Hypothèse de 10 événements/s et 1 Ko : 10 Go pour 8 jours ; volume à confirmer.

---

Q: Qu'est-ce que le p95 ?
R: 95 % des requêtes répondent plus vite que cette valeur.

---

Q: Que veut dire idempotent ?
R: Rejouer ne change rien : Ansible donne changed=0 au second passage.

---

Q: « Que feriez-vous autrement ? »
R: Choisir l'hébergement tôt, protéger l'API avant la supervision, protéger main.

---

Q: « Première évolution ? »
R: Authentification de l'API, puis état Terraform distant et alertes.

---

Q: « Avez-vous utilisé une IA ? »
R: Répondre avec la vérité : demandes, résultats, vérifications, décisions personnelles ; deux exemples vécus, dont une erreur.

---

Q: Citez trois difficultés rencontrées et leur solution.
R: Adresses électroniques dans les erreurs : masquage. Requête perdue à la mise à jour : arrêt en douceur. Premier déploiement AWS en échec (snap) : reprises bornées.

---

Q: Comment était le pipeline au départ ?
R: 4 jobs, images latest, couverture 37 %, 39 défauts Sonar, déploiement manuel, rien ne vérifiait le déploiement.

---

Q: « Staging sur Kubernetes, production sur Compose ? »
R: Écart assumé : mêmes images par empreinte, Compose vérifié par compose-test ; à terme un seul chemin.
