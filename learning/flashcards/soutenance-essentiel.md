# Flashcards — Soutenance : l'essentiel

Fiche associée : [soutenance-essentiel](../fiches/soutenance-essentiel.md)

Q: Présente le projet en trois phrases.
R: Une petite application de contacts livrée à la main. Une chaîne teste, analyse, construit une seule fois, essaie en staging puis publie une version. Infrastructure en code, supervisée, sauvegardée, essayée sur AWS ; restent l'hébergement durable et la sécurité de l'API.

---

Q: Quelle est la règle d'or de la livraison ?
R: Construire une seule fois : la même image, désignée par son empreinte, passe de la CI au staging puis en production.

---

Q: Les étapes du pipeline, dans l'ordre ?
R: contrôles rapides, tests, qualité, images (Compose, bout en bout, scan), staging, version, production par un geste humain.

---

Q: Quelle différence entre dev, staging et production ?
R: Le rôle : dev vérifie mon code, staging vérifie le déploiement, production sert les utilisateurs.

---

Q: Quels types de commits publient une version ?
R: `feat` (numéro mineur) ; `fix`, `perf`, `build` (correctif). Les autres ne publient rien.

---

Q: Que signifie SemVer ?
R: Semantic Versioning : majeur.mineur.correctif, selon la nature des changements.

---

Q: Pourquoi GitHub Actions et non GitLab CI ?
R: Dépôt déjà sur GitHub, environnement cohérent ; accord du mentor (01/12), bien que le sujet cite GitLab.

---

Q: Que signifie GHCR, et pourquoi lui ?
R: GitHub Container Registry : jeton du pipeline, rien à exploiter.

---

Q: Pourquoi pas Harbor, que les Ops pourraient vouloir ?
R: Les runners hébergés devraient l'atteindre : l'exposer ou héberger des runners, soit un service de plus. Le besoin réel (images scannées, tracées) est couvert.

---

Q: Pourquoi Vitest au lieu de Karma ?
R: Karma est déprécié.

---

Q: Pourquoi PostgreSQL et Flyway ?
R: Base séparée : le back ne garde plus d'état, plusieurs instances possibles ; Flyway crée et versionne le schéma.

---

Q: Terraform et Ansible : qui fait quoi ?
R: Terraform crée les ressources et garde un état ; Ansible configure la machine par des tâches.

---

Q: Que signifie IaC ?
R: Infrastructure as Code : l'infrastructure est décrite dans des fichiers versionnés.

---

Q: Pourquoi une machine EC2 avec Compose plutôt que Kubernetes managé ?
R: Beaucoup moins cher (environ 22 USD par mois, estimation) et suffisant pour la démonstration.

---

Q: Comment accède-t-on à l'instance AWS ?
R: Par Session Manager (SSM, Systems Manager) : tunnel, aucun port entrant, ni SSH ni clé.

---

Q: Que signifie ELK, et le rôle de chacun ?
R: Elasticsearch indexe, Logstash transforme, Kibana affiche ; Filebeat collecte.

---

Q: Que signifie DORA ?
R: DevOps Research and Assessment.

---

Q: Les quatre métriques DORA ?
R: Fréquence de déploiement, délai de livraison, taux d'échec des changements, temps de rétablissement.

---

Q: Nos valeurs DORA en production ?
R: 1,22 déploiement par jour (7), délai médian 48,66 h, échec 0 %, rétablissement non mesurable.

---

Q: Couverture au 03/12 ?
R: Front 96,3 %, back 91,9 % (SonarQube) ; seuil bloquant du projet : 80 %.

---

Q: Combien de tests ?
R: Front 65, back 48, scripts 98, bout en bout 6.

---

Q: Résultat de charge sur AWS ?
R: t3.small : saturation vers 380 à 390 requêtes par seconde, 0 % d'échec.

---

Q: Temps mesurés sur AWS ?
R: Premier démarrage 94 s, sauvegarde 3 s, restauration 19 s, retour arrière d'une image inexistante 5 s.

---

Q: Que signifie HPA, et pourquoi pas encore ?
R: Horizontal Pod Autoscaler. La requête CPU du back (250m) est trop basse : il doublerait les instances sans besoin.

---

Q: RPO et RTO ?
R: RPO : données qu'on accepte de perdre. RTO : durée d'interruption acceptée.

---

Q: Que signifie CI et CD ?
R: Intégration continue ; livraison ou déploiement continu.

---

Q: SAST, qu'est-ce ?
R: Static Application Security Testing : analyse du code sans l'exécuter (SonarQube).

---

Q: S3, SNS, EC2 ?
R: S3 : stockage d'objets ; SNS : Simple Notification Service ; EC2 : machines virtuelles.

---

Q: Format de la soutenance ?
R: 30 minutes : 15 de présentation des 3 livrables (10 à 20 acceptées), 10 de discussion, 5 de retour. L'évaluateur joue Maria.

---

Q: Les 3 livrables de l'option B ?
R: Le lien public du dépôt ; la documentation CI/CD complète ; le rapport de performance.

---

Q: Pourquoi AWS plutôt qu'Azure ?
R: Compte déjà ouvert ; t3.small (2 Gio) dans l'offre gratuite, contre 1 Gio pour les machines gratuites d'Azure. Azure non essayé.

---

Q: Que lance un développeur ?
R: Lancement direct avec rechargement à chaud ; Compose avant de pousser ; minikube si le chart change.
