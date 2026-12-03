# Soutenance : scénarios de démonstration

La durée de la soutenance n'est pas connue : **les durées ci-dessous sont des estimations à chronométrer.**

## Quel parcours ?

| Temps de démonstration | Enchaînement conseillé |
|---|---|
| 5 à 8 min | S1 |
| 15 min | S1, S2, puis captures d'AWS et d'ELK |
| 25 min | S1, S2, S3 (ELK), S4 (AWS préparé avant) |

| | Scénario | Réseau | Coût | Risque | Dernier essai réel |
|---|---|---|---|---|---|
| S1 | Un changement jusqu'à la production | oui | aucun | faible | 03/12 |
| S2 | Mise à jour et retour arrière (minikube) | oui, pour les images | aucun | moyen | 03/12 |
| S3 | ELK et ses résultats | non, une fois les images présentes | aucun | **élevé : mémoire** | essais du 01/12 |
| S4 | Déploiement sur AWS | oui | faible | moyen | 03/12, avant les derniers changements d'Ansible |
| S5 | Qualité et sécurité | oui | aucun | faible | — |

**Règles.** Ne jamais lancer ELK et minikube ensemble (7,8 Gio). Ouvrir les onglets avant. Avoir les captures sous la
main : le réseau a coupé plusieurs fois le 03/12.

## S1 : d'un changement à la production (le fil conducteur)

**Message :** « on construit une fois, on vérifie, on promeut ».

1. Montrer l'application (`scripts/app.sh start`, <http://localhost:4280>).
2. Sur GitHub, la PR #123 (correctif du formulaire) : le correctif et ses tests, les contrôles, la fusion.
3. L'exécution de la CI sur `main` : le graphe des jobs ; ouvrir `staging`.
4. La page des versions : `v0.12.3`, notes générées, empreintes des images jointes.
5. Le workflow « Passage en production » de `v0.12.2`.

Ne pas promouvoir en direct, sauf répétition faite : environ 2 minutes, sur un cluster jetable.

**Plan B :** `docs/soutenance/captures/` (`ci-main.png`, `releases.png`, `mise-en-production.png`, `actions.png`).

## S2 : mise à jour et retour arrière

**Message :** « un déploiement raté ne coupe pas le service et ne perd pas de données ».

Avant : `minikube start`, puis `kubectl get pods -n microcrm-production` (tout « Running »).

```bash
kubectl config current-context                 # doit afficher minikube
helm history microcrm -n microcrm-production   # les révisions
scripts/rollback.sh microcrm-production        # retour à la précédente, avec vérification
```

Relancer `rollback.sh` ramène la version d'avant le retour. Retour arrière **automatique**, avec une image qui
n'existe pas (environ 2 minutes, la version en place reste) :

```bash
gh release download v0.12.2 --pattern images-digests.env \
  -O /tmp/digests.env && . /tmp/digests.env
bad="sha256:$(printf '0%.0s' {1..64})"
prefix="ghcr.io/<propriétaire>/<dépôt>/"
DEPLOY_TIMEOUT=2m scripts/deploy.sh production 0.12.2 \
  --set images.repositoryPrefix="$prefix" \
  --set ingress.enabled=false \
  --set images.digests.back="$bad" \
  --set images.digests.front="$front"
```

La commande **doit échouer** : c'est le résultat attendu.

**À préparer :** une personne témoin saisie avant, à retrouver après.
**Attention :** ne pas lancer `terraform apply` dans l'environnement `production` : son état local est resté à `0.9.0`.
**Plan B :** le tableau « Montées de version et retours arrière » du rapport de performance.

## S3 : la pile ELK et ses résultats

**Message :** « je vois ce que fait l'application, qui fait quoi, et si je livre bien ».

Avant (**à faire 15 minutes à l'avance**, minikube arrêté) :

```bash
minikube stop
scripts/app.sh start && scripts/elk.sh start
python3 scripts/elk_traffic.py              # 150 s de trafic d'essai pour remplir les tableaux
```

Dans Kibana (<https://localhost:5601>, comptes dans `deploy/elk/.env`, **ne pas montrer ce fichier**) :

1. Tableau **performance** : volume, codes, temps de réponse (p95, p99).
2. Tableau **sécurité** : adresses, 403 et 404.
3. Tableau **DORA** (`scripts/elk.sh dora --index` pour le remplir).
4. Droits : le compte `microcrm_direction` voit les mesures DORA, aucune adresse IP.

À dire : TLS, comptes séparés, adresses électroniques absentes des index, 200 événements sur 200 retrouvés après une
panne de Logstash, 72 000 sur 72 000 pendant 30 minutes de charge.

**Arrêt :** `scripts/elk.sh stop` (`destroy` effacerait les données), puis `scripts/app.sh stop`.
**Plan B :** `docs/livrables/rapport_performance/captures/microcrm-*.png`.

## S4 : le déploiement sur AWS

**Message :** « la même image, sur le cloud, sans aucun port ouvert, détruite proprement ».

Le sujet admet de supprimer les ressources payantes **une fois montrées**. **Créer l'instance avant la soutenance**,
jamais en direct sans répétition.

Avant (30 minutes) :

```bash
source scripts/aws/env_credentials.sh login
scripts/aws/diag_env.sh
cd deploy/terraform/aws
terraform init -lockfile=readonly
terraform plan -out=tfplan        # vérifier terraform.tfvars : empreintes de la version voulue
terraform apply tfplan            # la consommation commence
```

Confirmer l'abonnement aux alertes dans le courriel d'AWS : ce serait la première réception vérifiée.

En direct (depuis `deploy/terraform/aws`) :

1. Le schéma d'architecture (`docs/livrables/documentation/architecture_cloud.svg`).
2. La console : instance, aucune règle entrante, compartiment S3, alarmes, budget.
3. `terraform output -raw tunnel_command`, l'exécuter, puis <https://localhost:4443>.
4. Sur l'instance (`terraform output -raw shell_command`) : `sudo microcrm status`, `sudo microcrm backup`.
5. Montrer les courbes de charge (`docs/charge/2026-12-03-aws/captures/`).

Après : vider le compartiment S3 (toutes les versions), `terraform destroy`, vérifier la facturation.

**Ne pas montrer** à l'écran : numéro de compte, adresse électronique, `terraform.tfvars`, l'état Terraform.
**Plan B :** les tableaux « Essai complet du 03/12 » de `docs/AWS.md` et les captures de charge.

## S5 : qualité et sécurité

**Message :** « les contrôles arrêtent vraiment quelque chose ».

1. SonarQube Cloud : les trois projets.
2. L'histoire des 11 signalements d'infrastructure : 5 corrigés avec un test, 6 acceptés et justifiés.
3. `scripts/trivy.sh repo` (environ une à deux minutes).
4. `docs/SECURITE.md`, « risques connus » : montrer ce qui n'est **pas** traité.

## Liste de contrôle, la veille

- [ ] Chaque scénario choisi répété et chronométré.
- [ ] Images Docker présentes ; batterie, réseau de secours.
- [ ] Onglets ouverts ; notifications coupées ; zoom du terminal agrandi.
- [ ] Aucune donnée personnelle ni secret visible.
- [ ] Captures de secours dans un dossier ouvert.
- [ ] Ressources AWS : prévoir qui les détruit, et quand.
