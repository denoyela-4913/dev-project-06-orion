# Audit du projet en vue de la soutenance

Établi dans la nuit du 03/12 au 04/12/2026, avant le point avec le mentor.

## Verdict

**Le projet est défendable.** La chaîne CI/CD, l'infrastructure en code, la base, la supervision et les mesures
existent et ont été essayées. 10 étapes sur 13 sont terminées ([suivi](../suivi/README.md)).

**Les risques sont surtout dans la présentation** : quelques pièces attendues manquent, des chiffres ne sont plus
alignés d'un document à l'autre, et aucune démonstration n'a été répétée depuis les derniers changements.

## Limite de cet audit

Le descriptif présent dans le dépôt s'arrête à l'étape M2-6. **Les pages « Livrables et soutenance » n'y sont pas** :
la durée, le format, la grille d'évaluation et la liste officielle des pièces à déposer sont inconnus.
**À vérifier sur la plateforme avant tout le reste.** L'audit se fonde sur les « résultats attendus » de chaque étape.

## État mesuré

| Élément | Valeur au 03/12 | Source |
|---|---|---|
| SonarQube Cloud, 3 projets | contrôle réussi, 0 bug, 0 vulnérabilité | API publique |
| Couverture (Sonar) | front 96,3 %, back 91,9 % | API publique |
| Tests | front 65, back 48, scripts 98, bout en bout 6 | exécutions du 03/12 |
| CI complète sur `main` | 12 à 13 min, 17 jobs | [capture](captures/ci-main.png) |
| Versions | `v0.12.2` en production (« latest »), `v0.12.3` en pré-version | [capture](captures/releases.png) |
| Mise en production | workflow `promote.yml` réussi, 2 min | [capture](captures/mise-en-production.png) |
| AWS | **aucune ressource en service** (détruites après essai) | `docs/AWS.md` |

## Résultats attendus, étape par étape

| Étape | Attendu principal | État | Point faible à anticiper |
|---|---|---|---|
| M1-1 audit | SWOT, recommandations, début du plan de sécurité | fait | — |
| M1-2 veille | document de veille | fait | — |
| M1-3 structure | plan normalisé, schéma | fait | le calendrier prévisionnel allait jusqu'au 25/12 : expliquer l'avance prise |
| M1-4 pipeline | pipeline sur **GitLab CI** | fait sur GitHub Actions | accord du mentor (01/12) : **en obtenir une trace écrite** |
| M1-5 scripts | scripts documentés (but, fonctionnement, paramètres) | fait | — |
| M1-6 tests, Sonar | tests, plan de sécurité | fait | Quality Gate **non bloquant**, `main` non protégée |
| M2-0 choix | justifier local ou cloud | **partiel** | aucun document de décision |
| M2-1 Docker | Dockerfile ; **choix justifiés dans le README** | fait en partie | les justifications sont dans le `Dockerfile` et `DEPLOIEMENT.md`, **pas dans le README** |
| M2-2 Kubernetes | orchestration, README | fait | pas d'autoscaling, une seule base |
| M2-3 IaC | Terraform, Ansible, tests de déploiement, **captures de la chaîne de CD** | **partiel** | `elk.yml` jamais essayé ; Ansible **non réessayé depuis son renommage** ; captures prises cette nuit, à insérer dans le plan de CD |
| M2-4 supervision | ELK opérationnelle, DORA | fait | « GlossaLearn » non expliqué ; volume de journaux supposé |
| M2-5 cloud | infrastructure « stable, performante, disponibilité continue » | **partiel** | **une seule machine** : la disponibilité continue n'est pas atteinte |
| M2-6 rapports | rapport PDF, documentation PDF, schémas cloud | fait | à relire ; chiffres figés avant le dernier correctif |

## À traiter, par priorité

### Aujourd'hui, avec le mentor (10 h 30)

1. Format, durée et grille de la soutenance ; liste des pièces à déposer.
2. GitHub à la place de GitLab : confirmation écrite.
3. Que désigne « GlossaLearn » dans l'étape M2-4 ?
4. Quel volume de journaux retenir pour le dimensionnement ?
5. Ansible est-il exigé, et jusqu'où ?
6. AWS détruit : une capture ou une démonstration enregistrée suffit-elle ?
7. Le **journal de l'IA** annoncé dans le sujet (note du 27/05/2026) est-il attendu ?

### Avant la soutenance

| Priorité | Action | Effort (estimation) |
|---|---|---|
| 1 | **Répéter les démonstrations** choisies, de bout en bout, chronométrées | 2 à 3 h |
| 1 | **Journal de l'IA** : aucune trace dans le dépôt. Il doit refléter votre usage réel : le rédiger vous-même | 1 à 2 h |
| 1 | Document des choix techniques (M2-0), à partir de la fiche [`soutenance-essentiel`](../../learning/fiches/soutenance-essentiel.md) | 30 min |
| 1 | Section « Choix de conteneurisation » dans le README | 30 min |
| 2 | Rejouer Ansible sur une machine neuve depuis le renommage (`application.yml`) | 1 h, coût AWS faible |
| 2 | Insérer les captures de la chaîne de CD dans le plan de CD | 20 min |
| 2 | Aligner les chiffres : rapport (front 59, bout en bout 5) ; `docs/DORA.md` (1 mise en production) contre le rapport (7) | 30 min |
| 2 | Relire les deux PDF et les livrables de la partie 1 | 1 à 2 h |
| 3 | `docs/BACKLOG.md`, section ELK : elle dit encore « Rien n'est mis en place » | 5 min |
| 3 | Titre du README : « P5 », alors que les modèles du sujet disent « P6 » (vérifier le bon numéro) | 5 min |
| 3 | Écrire la justification de Caddy face à nginx (demandée le 27/11) | 30 min |
| 3 | Dépôt public : vérifier que le sujet et les modèles de `docs/inputs/` peuvent y rester | 10 min |

## Questions qui peuvent mettre en difficulté

Réponses préparées dans la fiche [`soutenance-questions`](../../learning/fiches/soutenance-questions.md).

- L'API n'a aucune authentification.
- Trois « productions », aucune hébergée en permanence.
- Les métriques DORA reposent sur des déploiements groupés dans la même heure, vers des clusters jetables.
- La charge est en lecture seule et l'injecteur partageait la machine.
- La réception des alertes n'a jamais été vérifiée.
- L'outillage est lourd pour une application de cette taille.
- Le travail a été fait avec une assistance par IA : être capable d'expliquer chaque choix sans le dépôt sous les yeux.

## Points forts à mettre en avant

- Image **construite une fois**, désignée par empreinte, promue sans reconstruction.
- Retour arrière **essayé** (à la main en 26 s, automatique en 125 s sur la production d'essai).
- Sauvegarde **et restauration** essayées, sur Kubernetes et sur AWS.
- Aucun port entrant sur AWS ; aucun secret dans le dépôt.
- Défauts réels trouvés par les essais puis corrigés (adresses électroniques dans les journaux, événements datés de
  1970, requête perdue pendant une mise à jour).
- Limites écrites honnêtement dans les documents.
