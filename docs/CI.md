# CI/CD : enchaînement des jobs et autres workflows

Ce qui s'enchaîne sur GitHub, ce qui ne se rejoue pas sur un poste, et les workflows à part. Les jobs rejouables, leur
commande et les logiciels requis sont dans le README, [« Tester la CI à la main »](../README.md#tester-la-ci-à-la-main).

## Workflow « CI » (`.github/workflows/ci.yml`)

En vert : rejouable sur un poste. En gris : seulement dans GitHub. En orange : workflow à part.

```mermaid
flowchart LR
  lint --> test-front & test-back & test-postgres
  test-front & test-back --> coverage
  test-front --> sonar-front
  test-back --> sonar-back
  test-front & test-back & test-postgres & coverage & sonar-front & sonar-back & sonar-infra --> images
  images --> compose-test & e2e & scan
  images & compose-test & e2e & scan & infra-check --> candidate
  candidate --> staging
  images & compose-test & e2e & scan & infra-check --> staging
  candidate & staging --> release
  candidate & staging & release --> notify
  release -.->|"passage en release, à la main"| production["Passage en production, sur AWS"]
  production -.->|"à l'échéance ou à la main"| arret["Arrêt de la production AWS"]
  deploy["PR ou fusion sur main qui change deploy/ ou scripts/aws/"] -.-> aws["Staging AWS"]

  classDef local fill:#d9f2d9,stroke:#2e7d32,color:#000
  classDef github fill:#e6e6e6,stroke:#666,color:#000
  classDef apart fill:#ffe6cc,stroke:#d79b00,color:#000
  class lint,test-front,test-back,test-postgres,coverage,infra-check,images,compose-test,e2e,scan,staging local
  class sonar-front,sonar-back,sonar-infra,candidate,release,notify github
  class production,arret,deploy,aws apart
```

La CI ne se déclenche pas quand seule la documentation change (`**.md`, `docs/`).

## Lire le journal d'un job

GitHub ne montre un ✓ ou un ✗ que par étape du workflow, et un job n'en a qu'une : le script `scripts/ci/<job>.sh`.
Le script marque donc lui-même ses étapes (`scripts/lib/lib_log.sh`).

- Chaque étape est un **groupe repliable**, au nom de la liste « Scénario » écrite en tête du script. Après chaque groupe,
  une ligne `✓ étape (12 s)` ou `✗ étape (12 s)` : la dernière étape sans ✓ est celle qui tourne.
- Un **échec** ajoute une annotation sur la page du run (« Annotations ») qui nomme l'étape : déplier ce groupe, GitHub
  les laisse repliés. Dessous, `!!! Diagnostic : …` donne l'état utile (journaux Compose, état du cluster).
- À la fin, un **récapitulatif** des étapes et de leurs durées, repris en tableau dans le résumé du job.
- Sur un poste : les mêmes titres (`--- étape`) et les mêmes lignes ✓/✗, sans groupes.

Ajouter une étape : `title "sujet : action"` dans le script, et la même ligne dans son « Scénario »
(`scripts/tests/test_job_headers.py` vérifie la concordance). Un script qui pose son propre `trap … EXIT` y appelle
`log_finish`. Les scripts sans « Scénario » (`images`, `test-postgres`) n'ont qu'une commande.

## Jobs non rejouables

| Job | Rôle | Pourquoi | Ce qu'on peut faire à la main |
|---|---|---|---|
| `sonar-front`, `sonar-back`, `sonar-infra` | analyse SonarCloud (PR et `main`) | jeton réservé à la CI | lire le résultat sur SonarCloud ; `scripts/release/sonar-export.sh -p front` (ou `back`, `infra`) |
| `candidate` | calcule la prochaine version et publie les images candidates (`main`) | publie sur le registre | `python3 scripts/release/release.py` montre la version calculée (écrit `release-notes.md`) |
| `release` | publie la pré-version et le chart (`main`) | publie sur GitHub | aucun |
| `notify` | notifie le résultat | service de GitHub | aucun |

## Autres workflows

| Workflow | Déclenchement | Rôle | À la main |
|---|---|---|---|
| Staging AWS (`staging-aws.yml`) | quand `deploy/` ou `scripts/aws/` change : fusion sur `main` (cycle complet, après approbation) ; ou à la main (`-f to_version=vX.Y.Z`) | crée un cluster EKS jetable, y installe la version, essaie la sauvegarde et la reprise d'une donnée, détruit tout, puis pose le statut `staging-aws` que `promote` exige | `aws login`, puis `scripts/aws/staging_eks.sh plan` (ne crée rien) ou `all` (**facturé**, détruit à la fin). Utilise vos droits, pas ceux du rôle de la CI. [Détail](DEPLOIEMENT_AWS.md) |
| Scripts développeur (`dev-scripts.yml`) | le lundi, ou à la main | exécute réellement les scripts développeur, sans rien publier | README, « Tester la CI à la main » |
| Scan de sécurité (`security-scan.yml`) | le lundi, ou à la main | rescanne `main` | `scripts/release/trivy.sh repo && scripts/release/build_images.sh && scripts/release/trivy.sh image microcrm-front:ci microcrm-back:ci` |
| Passage en production (`promote.yml`) | une pré-version devient « release » | ouvre une session de la production AWS éphémère avec ses images | `scripts/aws/production_aws.sh start <version>` (**facturé**). [Détail](DEPLOIEMENT_AWS.md) |
| Arrêt de la production AWS (`production-aws-stop.yml`) | toutes les heures (si l'échéance est passée), ou à la main | sauvegarde la base, puis détruit la machine | `scripts/aws/production_aws.sh stop` |
| Fallback : livraison manuelle (`manual-delivery.yml`) | à la main | publie et déploie une version | [`DEPLOIEMENT.md`](DEPLOIEMENT.md), « Fallback : livraison manuelle » |
