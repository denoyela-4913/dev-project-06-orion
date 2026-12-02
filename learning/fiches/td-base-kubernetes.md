# TD : la base PostgreSQL sur Kubernetes

Durée conseillée : 30 minutes. Corrigé dans [`td-base-kubernetes-corrige.md`](td-base-kubernetes-corrige.md).
Prérequis : fiche [base-postgresql-kubernetes-orion](base-postgresql-kubernetes-orion.md), minikube démarré, racine du
dépôt. Barème : 1 point par question, 10 au total. **Ne travailler que sur le cluster de test.**

1. Quel module Terraform crée la base, et pourquoi pas le chart Helm ?
2. Quelles ressources Kubernetes ce module crée-t-il ?
3. Où est le mot de passe, et dans quel fichier de l'état Terraform le retrouve-t-on ?
4. Quelle commande déploie staging sur minikube avec les secours (indiquez les variables) ?
5. Comment vérifier qu'un seul pod peut joindre le port 5432 ?
6. Le chart refuse `back.replicas=2` sans base séparée : quel est le message, et pourquoi ?
7. Calculez le nombre maximal de connexions pour 3 instances et un pool de 10.
8. Comment sauvegarde-t-on la base sans arrêter le back ?
9. Que fait `scripts/test_replicas.sh` pour prouver une mise à jour sans coupure ?
10. Citez deux limites de cette installation.
