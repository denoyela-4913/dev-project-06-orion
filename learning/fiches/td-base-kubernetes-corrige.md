# Corrigé : TD la base PostgreSQL sur Kubernetes

1. `deploy/terraform/modules/database/` ; pour que `helm rollback` et `helm uninstall` ne touchent pas aux données.
2. Un Secret, un Service, un StatefulSet (volume 5 Gi) et une NetworkPolicy ; le mot de passe vient de `random_password`.
3. Dans le Secret `microcrm-db` (clé `password`), monté en fichier ; dans l'état Terraform (`terraform.tfstate`) : à protéger.
4. `ENVIRONMENTS=staging KUBE_CONTEXT=minikube BACK_DIGEST=… FRONT_DIGEST=… scripts/deploy_demo.sh <version> <préfixe>`.
5. Lire la NetworkPolicy `microcrm-db` : seuls les pods `component=back` de la release sont autorisés ; `kubectl -n microcrm-staging get networkpolicy microcrm-db -o yaml`.
6. « back.replicas doit rester à 1 sans base séparée… » : HSQLDB est interne au processus, deux instances auraient des données différentes.
7. (3 + 1) × 10 = 40 connexions, sous `max_connections` = 100.
8. `scripts/backup.sh <espace>` : `pg_dump` dans le pod de la base, fichier `.dump`, aucun arrêt du back.
9. Il interroge le back en boucle depuis un pod du front pendant un `rollout restart` et exige zéro échec.
10. Une seule instance de la base (point de panne unique) ; mot de passe dans l'état Terraform local.
