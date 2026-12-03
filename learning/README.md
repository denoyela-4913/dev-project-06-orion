# learning — apprentissage et révisions autour d'Orion

Espace de révision construit à partir du projet : fiches de cours et flashcards. Il ne contient aucun
code de l'application et n'est lu par aucun build. Même organisation que les dossiers `learning/` des
projets DataShare (P3) et OlympicTracker (P4).

## Contenu

| Dossier | Rôle | Format |
|---|---|---|
| [`fiches/`](fiches/) | une fiche par sujet : le concept, un tableau comparatif, le lien avec le code du projet | Markdown (sources), ou HTML pour une page à schémas ; images dans [`fiches/img/`](fiches/img/) |
| [`flashcards/`](flashcards/) | une série de cartes par sujet, pour la mémorisation | Markdown, cartes `Q:` / `R:` séparées par `---` |
| [`build/fiches/`](build/fiches/) | PDF des fiches, **générés** : ne pas les modifier à la main | PDF |
| [`build/flashcards/`](build/flashcards/) | CSV d'import Anki, **générés** : idem | CSV |

## Sujets

| Sujet | Fiche | Flashcards |
|---|---|---|
| **Le processus CI/CD d'Orion** (à lire en premier) | [fiche](fiches/processus-ci-cd.md) · [PDF](build/fiches/processus-ci-cd.pdf) | [cartes](flashcards/processus-ci-cd.md) · [CSV Anki](build/flashcards/processus-ci-cd.csv) |
| **Soutenance 1** : l'essentiel, les choix techniques et les chiffres | [fiche](fiches/soutenance-essentiel.md) · [PDF](build/fiches/soutenance-essentiel.pdf) | [cartes](flashcards/soutenance-essentiel.md) · [CSV Anki](build/flashcards/soutenance-essentiel.csv) |
| **Soutenance 2** : questions probables et réponses | [fiche](fiches/soutenance-questions.md) · [PDF](build/fiches/soutenance-questions.pdf) | [cartes](flashcards/soutenance-questions.md) · [CSV Anki](build/flashcards/soutenance-questions.csv) |
| **Soutenance 3** : scénarios de démonstration et plans B | [fiche](fiches/soutenance-scenarios.md) · [PDF](build/fiches/soutenance-scenarios.pdf) | — |
| **Soutenance 4** : évolutions recommandées ([audit](../docs/soutenance/AUDIT.md)) | [fiche](fiches/soutenance-evolutions.md) · [PDF](build/fiches/soutenance-evolutions.pdf) | — |
| **Dev, staging, production** : rôles, chemin d'une version, choix d'hébergement (fiche à schéma) | [fiche](fiches/environnements-orion.html) · [PDF](build/fiches/environnements-orion.pdf) | — |
| Les conteneurs : images et Compose | [fiche](fiches/conteneurs-orion.md) · [PDF](build/fiches/conteneurs-orion.pdf) | [cartes](flashcards/conteneurs-orion.md) · [CSV Anki](build/flashcards/conteneurs-orion.csv) |
| Kubernetes, Helm et Terraform | [fiche](fiches/kubernetes-helm-terraform-orion.md) · [PDF](build/fiches/kubernetes-helm-terraform-orion.pdf) | [cartes](flashcards/kubernetes-helm-terraform-orion.md) · [CSV Anki](build/flashcards/kubernetes-helm-terraform-orion.csv) |
| Qualité et sécurité dans le pipeline | [fiche](fiches/securite-qualite-orion.md) · [PDF](build/fiches/securite-qualite-orion.pdf) | [cartes](flashcards/securite-qualite-orion.md) · [CSV Anki](build/flashcards/securite-qualite-orion.csv) |
| Les tests | [fiche](fiches/tests-orion.md) · [PDF](build/fiches/tests-orion.pdf) | [cartes](flashcards/tests-orion.md) · [CSV Anki](build/flashcards/tests-orion.csv) |
| Pense-bête DevOps : Terraform, Ansible, Docker, Compose, Kubernetes, Helm | [fiche](fiches/pense-bete-devops-outils.md) · [PDF](build/fiches/pense-bete-devops-outils.pdf) | [cartes](flashcards/pense-bete-devops-outils.md) · [CSV Anki](build/flashcards/pense-bete-devops-outils.csv) |
| Ajout et intégration d'une stack ELK (fiche A4 ; ELK pas encore installé) | [fiche](fiches/stack-elk-orion.html) · [PDF](build/fiches/stack-elk-orion.pdf) | — |
| **Opérateur dev** : lancer, arrêter et tester l'application | [fiche](fiches/operateur-dev.md) · [PDF](build/fiches/operateur-dev.pdf) | [cartes](flashcards/operateur-dev.md) · [CSV Anki](build/flashcards/operateur-dev.csv) |
| **Opérateur ops** : ELK, déploiement et secours | [fiche](fiches/operateur-ops.md) · [PDF](build/fiches/operateur-ops.pdf) | [cartes](flashcards/operateur-ops.md) · [CSV Anki](build/flashcards/operateur-ops.csv) |
| Ansible dans Orion (playbooks dans `deploy/ansible/`, application essayée sur AWS, ELK non) : installation avant et après, vocabulaire, playbooks, tests (deux fiches A4) | [avant et après](fiches/ansible-orion-avant-apres.html) · [PDF](build/fiches/ansible-orion-avant-apres.pdf) ; [playbooks](fiches/ansible-orion-playbooks.html) · [PDF](build/fiches/ansible-orion-playbooks.pdf) | [cartes](flashcards/ansible-orion.md) · [CSV Anki](build/flashcards/ansible-orion.csv) |
| **Les ports** : dev, staging, production, ELK, AWS (listes exhaustives et comparatif) | [fiche](fiches/ports-orion.md) · [PDF](build/fiches/ports-orion.pdf) | [cartes](flashcards/ports-orion.md) · [CSV Anki](build/flashcards/ports-orion.csv) |
| TD : Ansible dans Orion | [énoncé](fiches/td-ansible.md) · [PDF](build/fiches/td-ansible.pdf) ; [corrigé](fiches/td-ansible-corrige.md) · [PDF](build/fiches/td-ansible-corrige.pdf) | — |
| La base PostgreSQL séparée : avant/après, Flyway, secret, réseau (fiche A4) | [fiche](fiches/base-postgresql-orion.html) · [PDF](build/fiches/base-postgresql-orion.pdf) | [cartes](flashcards/base-postgresql-orion.md) · [CSV Anki](build/flashcards/base-postgresql-orion.csv) |
| TD : la base PostgreSQL (après la fiche ci-dessus) | [énoncé](fiches/td-base-postgresql.md) · [PDF](build/fiches/td-base-postgresql.pdf) ; [corrigé](fiches/td-base-postgresql-corrige.md) · [PDF](build/fiches/td-base-postgresql-corrige.pdf) | — |
| **PostgreSQL et plusieurs instances sur Kubernetes** : module `database`, 2 réplicas, pg_dump | [fiche](fiches/base-postgresql-kubernetes-orion.md) · [PDF](build/fiches/base-postgresql-kubernetes-orion.pdf) | [cartes](flashcards/base-postgresql-kubernetes-orion.md) · [CSV Anki](build/flashcards/base-postgresql-kubernetes-orion.csv) |
| TD : la base PostgreSQL sur Kubernetes | [énoncé](fiches/td-base-kubernetes.md) · [PDF](build/fiches/td-base-kubernetes.pdf) ; [corrigé](fiches/td-base-kubernetes-corrige.md) · [PDF](build/fiches/td-base-kubernetes-corrige.pdf) | — |
| TD : manipuler Orion (à faire après les deux fiches opérateur) | [énoncé](fiches/td-operateur.md) · [PDF](build/fiches/td-operateur.pdf) ; [corrigé](fiches/td-operateur-corrige.md) · [PDF](build/fiches/td-operateur-corrige.pdf) | — |

## Conventions

- **Un sujet, un nom commun** : la fiche et les flashcards d'un même sujet portent le même nom
  (par exemple `pense-bete-devops-outils`).
- **Ancrage dans le projet** : chaque fiche a une section « Dans Orion » qui renvoie vers les fichiers
  réels (`Dockerfile`, `ci.yml`, docs du plan…), pour que le cours reste lié au code.
- **Markdown d'abord** : il se lit sur GitHub et se compare bien dans git. Les fiches `.md` sont les
  sources ; les fichiers de `build/` en dérivent. Exception : une page unique à schémas peut avoir une source
  `.html` ; GitHub en montre alors le code, la lecture se fait sur le PDF.
- **Acronymes** : développés à la première occurrence dans la fiche, et une carte dédiée par sigle
  dans les flashcards.

## Génération des PDF et des CSV Anki

`learning/build.sh [source...]` produit les fichiers dans `build/fiches/` (PDF) et `build/flashcards/`
(CSV) ; sans argument, toutes les sources sont traitées :

- une fiche `.html` est imprimée telle quelle en PDF ;
- une fiche `.md` passe par `pandoc` et [`style.css`](style.css), puis Chrome, Chromium ou Edge en mode
  headless imprime le HTML en PDF (les images de `fiches/img/` sont intégrées) ;
- un fichier de flashcards devient un CSV par [`anki_csv.py`](anki_csv.py) (`python3`), deck
  `Orion::<sujet>`.

Prérequis : `pandoc`, `python3` et un navigateur Chrome, Chromium ou Edge.

## Régénération automatique au commit

Le hook [`.githooks/pre-commit`](../.githooks/pre-commit) régénère `build/` quand une source change dans
le commit (fiche, flashcards, image de `fiches/img/`, ou `build.sh`, `anki_csv.py`, `style.css`) et
ajoute les fichiers générés au commit. Activation, une fois par clone :

```bash
git config core.hooksPath .githooks
```
