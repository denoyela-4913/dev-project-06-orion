# Ce qui a été essayé, et quand

Relevés datés des essais réels. Ils disent ce qui est vérifié et ce qui ne l'est pas ; les procédures à jour sont dans
[`EXPLOITATION.md`](EXPLOITATION.md). Un relevé ne se réécrit pas : on en ajoute un. Les mesures de charge sont dans
[`TESTS.md`](TESTS.md#charge-à-la-main-hors-ci).

## Production sur AWS EKS

**Essayé sur AWS** : le 11/12/2026,
cluster, application, reprise des données et collecte des journaux dans ELK ; le 12/12 sur la production, deux montées
de version (62 s chacune), deux rollbacks à la main (29 et 31 s) et tests de charge, sans redémarrage ni donnée perdue. La formule gratuite du compte
autorise EKS. Le Terraform reste aussi testé avec un fournisseur simulé, et l'application sur le cluster du poste (kind).

## Montées de version et rollbacks sur une production conservée (03/12/2026)

Production installée sur **minikube** (`microcrm-production` : 2 back, 2 front, PostgreSQL), images désignées par leur
empreinte. À chaque étape : empreintes en service et donnée témoin vérifiées.

| Étape (03/12, heure de Paris) | Résultat |
|---|---|
| installation de `0.9.0` (Terraform), donnée témoin écrite | réussie |
| montées en `0.10.0`, puis `0.11.0` (`deploy.sh`) | sauvegarde, mise à jour, test réussis |
| **rollback 1**, à la main (`rollback.sh`), vers `0.10.0` | réussi en 26 s, vérification comprise |
| montées en `0.11.0`, `0.12.0`, `0.12.1` | réussies |
| **rollback 2**, automatique : image du back inexistante | version refusée après 125 s (sauvegarde et attente comprises), `0.12.1` conservée |
| montée en `0.12.2` | réussie |

Les deux versions échangées ont le même schéma de base : un rollback après un changement de schéma reste non
essayé. La disponibilité pendant les mises à jour n'a pas été mesurée dans cet essai. L'état Terraform de cette
installation décrit toujours `0.9.0` : un `terraform apply` sans nouvelles valeurs reviendrait à cette version.

Le même jour, `v0.9.0` à `v0.12.2` (six versions) ont été passées en release : six `promote.yml` réussis, chacun sur un
cluster neuf.

## Montées de version et rollbacks sur la production EKS (12/12/2026)

Production ouverte depuis un poste (`scripts/aws/eks_aws.sh`), 2 back, 2 front, PostgreSQL, ELK relié. Après chaque
étape, `verify_deployment.sh` (7 contrôles) et les empreintes en service.

| Étape | Résultat |
|---|---|
| `0.19.0` installée, données reprises de la session précédente | réussie |
| montées en `0.20.0`, puis `0.21.0` (sauvegarde, mise à jour, test) | réussies, 62 s chacune |
| **rollbacks** à la main (`rollback.sh`) vers `0.20.0`, puis `0.19.0` | réussis en 29 s et 31 s |
| retour en `0.21.0` | réussi en 53 s |

Les trois versions ont le même schéma de base. La disponibilité pendant ces mises à jour n'a pas été mesurée.

## Essais faits en local (minikube, 27/11/2026)

Installation puis mise à jour avec sauvegarde ; restauration (les données reviennent à l'état sauvegardé) ; version
dont l'image n'existe pas (annulée par Helm, service et données intacts) ; version qui démarre mais échoue au test
(rollback automatique puis vérification). Ces essais utilisaient Helm 3.22 ; la CI utilise Helm 4.

## Rollback de la production entre deux versions publiées (27/11/2026)

Essai sur un cluster kind jetable d'un runner GitHub (Helm 4.3.2, run `46061833182`, workflow temporaire non
fusionné), avec les valeurs de production :

| Scénario | Résultat |
|---|---|
| installation de `0.2.2`, puis mise à niveau vers les empreintes de `0.2.4` par `deploy.sh` | sauvegarde faite, données conservées |
| `rollback.sh` vers la version précédente | images `0.2.2` rétablies, test de déploiement réussi, données écrites avant et après la montée présentes |
| `essai_reprise.sh production` : restauration, version qui ne démarre pas, version qui échoue au test | réussis, `0.2.4` en place à la fin |
| `deploy_demo.sh` (la méthode de `promote.yml`) sur cette production installée | **échec** : `namespaces "microcrm-production" already exists` |

Aucune des deux versions ne modifie le schéma de la base : un rollback après un changement de schéma n'a pas
été essayé. Le rollback du **staging** est éprouvé à chaque run avec staging (`essai_reprise.sh`).

## Première promotion

**Première promotion : `v0.2.4`, le 27/11/2026** (run `46061528997`, réussi). La production a exécuté les deux
empreintes de `images-digests.env`, le test de déploiement a réussi.

Jusqu'au 10/12/2026, la promotion installait sur un cluster jetable (`deploy_demo.sh`), sans mise à niveau ni sauvegarde.
