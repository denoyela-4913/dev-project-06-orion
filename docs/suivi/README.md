# Suivi de la mission : où en est-on ?

<!-- Fichier généré par generer.py à partir de etapes.json : ne pas le modifier à la main. -->

**État au 03/12/2026 : 10 étapes terminées sur 13**, 3 en cours, 0 à faire.

![Avancement des étapes](avancement.svg)

## Les étapes

Liste du [descriptif de la mission](<../inputs/PROJET_6-DESCRIPTIF-COMPLET-MISSION-13-étapes.pdf>) : 13 étapes (6 en partie 1, 7 en partie 2 avec l'étape préalable).

| Étape | Intitulé | État | Ce qui est fait | Ce qui reste | Preuves |
|---|---|---|---|---|---|
| M1-1 | Analyser la CI existante | ✅ Terminée | Audit et SWOT ; état initial du pipeline | — | [Veille et audit (§3)](../livrables/01_veille_audit_recommandations.md) · [Normalisation (§1.3)](../livrables/02_normalisation_plan_ci.md) |
| M1-2 | Effectuer une veille technologique | ✅ Terminée | Veille, comparatifs et recommandations | — | [Veille (§2 et §4)](../livrables/01_veille_audit_recommandations.md) |
| M1-3 | Définir la structure de la CI | ✅ Terminée | Normes, plan de mise en œuvre et schéma | — | [Normalisation](../livrables/02_normalisation_plan_ci.md) · [Schéma CI/CD](../livrables/schema_pipeline_ci_cd.png) |
| M1-4 | Mettre en œuvre le pipeline de CI | ✅ Terminée | Pipeline fonctionnel sur GitHub Actions, accepté par le mentor à la place de GitLab CI (confirmé le 01/12) | — | [ci.yml](../../.github/workflows/ci.yml) · [Risque R2](../livrables/02_normalisation_plan_ci.md) |
| M1-5 | Développer des scripts d'automatisation | ✅ Terminée | Scripts Bash et Python : CI, tests, déploiement, sauvegarde, notification ; ShellCheck | — | [Référence des scripts](../../README.md) |
| M1-6 | Tests automatisés et sécurité avec SonarQube | ✅ Terminée | Tests (front 65, back 48, scripts 98, bout en bout 6), seuils de couverture, SonarQube Cloud (3 projets au vert le 03/12 : front 96,3 %, back 91,9 %), analyse de sécurité | Amélioration possible : Quality Gates bloquants (à décider) | [Tests](../TESTS.md) · [Sécurité](../SECURITE.md) |
| M2-0 | Étape préalable : choix techniques | 🟧 En cours | En pratique : option locale (Docker, minikube, kind) | Écrire et justifier le choix (je n'ai pas trouvé de document de décision) | [Déploiement](../DEPLOIEMENT.md) |
| M2-1 | Conteneurisation avec Docker | ✅ Terminée | Dockerfile, images testées, Compose, documentation | — | [Dockerfile](../../Dockerfile) · [Déploiement](../DEPLOIEMENT.md) |
| M2-2 | Orchestration avec Kubernetes | ✅ Terminée | Chart Helm, déploiement vérifié par la CI sur un cluster jetable | Limites à justifier : deux instances fixes (pas de HPA), une seule base, point de rupture non atteint sur minikube | [Chart Helm](../../deploy/helm/microcrm) · [Déploiement](../DEPLOIEMENT.md) |
| M2-3 | IaC avec Terraform et Ansible | 🟧 En cours | Terraform pour trois environnements, testé ; **playbooks Ansible** (application et ELK, sans SSH, `ansible-pull`), contrôlés par la CI ; playbook de l'application **essayé sur AWS** (second passage `changed=0`), puis commenté, renommé `application.yml` et allégé (#124, #125) | Essai du playbook ELK (et réglage `vm.max_map_count`) ; **nouvel essai sur une machine depuis le renommage et le ménage** ; playbooks `deploy` et `restaurer`, rôle `filebeat` | [Terraform](../../deploy/terraform/README.md) · [Audit du 27/11](../AUDIT-2026-11-27.md) · [Ansible](../ANSIBLE.md) |
| M2-4 | Monitoring et mesure de performance | ✅ Terminée | Pile ELK, trois tableaux de bord (dont DORA), essais automatiques **en staging**, note de dimensionnement, captures et rapport de performance (données d'essai) | À confirmer avec le mentor : le volume cible (hypothèse de 10 événements/s) et « GlossaLearn ». Avant toute production : chiffrement du disque, alertes et sonde de disponibilité, essai sur plusieurs jours | [ELK](../ELK.md) · [Dimensionnement](../ELK_DIMENSIONNEMENT.md) · [DORA](../DORA.md) · [Rapport de performance](../livrables/rapport_performance/rapport_performance.pdf) |
| M2-5 | Optimiser les processus Cloud | 🟧 En cours | **Déployé sur AWS** par Terraform (EC2, S3, alarmes, budget), essayé les 01/12, 02/12 et 03/12 (test de déploiement, sauvegarde et restauration `pg_dump`, Ansible, retour arrière, charge) puis **tout détruit par `terraform destroy`** ; Kubernetes : base PostgreSQL séparée et **2 instances du back** essayées sur minikube et sur kind (CI) | Essais AWS du 03/12 faits (démarrage, versions, retour arrière, restauration, redémarrage, charge : saturation vers 380 req/s). Restent : réception des alertes, HPA, une seule instance sur AWS (pas de disponibilité continue), état Terraform distant et chiffré | [Déploiement AWS](../AWS.md) · [Terraform AWS](../../deploy/terraform/aws) |
| M2-6 | Rapport de performance et documentation finale | ✅ Terminée | **Rapport de performance et de sécurité** et **documentation d'infrastructure** avec schéma cloud (PDF, 03/12), plan de CD | Relecture par l'utilisateur ; chiffres des tests figés au 03/12, avant le correctif du formulaire (#123) | [Rapport de performance](../livrables/rapport_performance/rapport_performance.pdf) · [Documentation d'infrastructure](../livrables/documentation/documentation_infrastructure.pdf) · [Plan de CD](../livrables/documentation/plan_cd.pdf) |

## Les livrables

| Livrable | État | Remarque |
|---|---|---|
| [Veille, audit et recommandations](../livrables/01_veille_audit_recommandations.md) | ✅ Terminée | Markdown et Word |
| [Normalisation et plan de mise en œuvre de la CI](../livrables/02_normalisation_plan_ci.md) | ✅ Terminée | Markdown et Word |
| [Documentation CI/CD complète (modèle fourni)](../livrables/documentation/documentation_infrastructure.pdf) | ✅ Terminée | Réunie avec la documentation d'infrastructure ; à relire |
| [Plan de CD complet (modèle fourni)](../livrables/documentation/plan_cd.pdf) | ✅ Terminée | Au plan du modèle ; à relire |
| [Rapport de performance et de sécurité (PDF)](../livrables/rapport_performance/rapport_performance.pdf) | ✅ Terminée | Version du 03/12 ; charge mesurée sur minikube et sur AWS ; à relire |
| [Documentation de l'infrastructure (PDF, schémas cloud, lien du dépôt)](../livrables/documentation/documentation_infrastructure.pdf) | ✅ Terminée | Schéma cloud et lien du dépôt ; à relire |

## Comment lire ce suivi

- **Terminée** : les résultats attendus par le sujet sont dans le dépôt. C'est une évaluation faite à partir du dépôt, **pas une validation du mentor**.
- Une étape dont un élément demandé manque reste **en cours**, même si une autre solution fonctionne.
- La soutenance et la validation par le mentor ne sont pas suivies ici.
- Détail technique : [dernier lot](../SESSION.md) et [tâches](../BACKLOG.md).

## Mettre à jour

Modifier [`etapes.json`](etapes.json) (états : `fait`, `partiel`, `a_faire`), puis lancer `python3 docs/suivi/generer.py` et commiter les quatre fichiers.
