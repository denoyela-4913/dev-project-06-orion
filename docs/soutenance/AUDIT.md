# Audit du projet en vue de la soutenance

Établi dans la nuit du 03/12 au 04/12/2026, avant le point avec le mentor.

## Verdict

**Le projet est défendable.** La chaîne CI/CD, l'infrastructure en code, la base, la supervision et les mesures
existent et ont été essayées. 11 étapes sur 13 sont terminées ([suivi](../suivi/README.md)).

**Le risque principal est la présentation elle-même** : 15 minutes à préparer et à répéter.

## Mise à jour du 04/12 au matin : ce qui était faux ou manquant

La liste des livrables de l'option B, absente du dépôt cette nuit, a été ajoutée
([`PROJET_6-Livrables-Option B.pdf`](../inputs/PROJET_6-Livrables-Option%20B.pdf)).

| Ce qui n'allait pas | Correction |
|---|---|
| Format de la soutenance « inconnu » | 30 min : 15 de présentation des 3 livrables, 10 de discussion, 5 de retour ; l'évaluateur joue Maria |
| Scénarios jusqu'à 25 min de démonstration | déroulé de 15 min ; une démonstration courte, facultative |
| « Option B » absent des titres des livrables 2 et 3 et du README | ajouté |
| Aucune préparation sur les « difficultés rencontrées » | tableau dans la fiche des questions |
| Aucune pièce nommée comme demandé pour le dépôt | `docs/livrables/preparer_depot.py` |
| Documentation en deux PDF, alors qu'un livrable est attendu | réunis dans l'archive |
| Aucun document de choix (M2-0), AWS non justifié face à Azure | [`CHOIX_TECHNIQUES.md`](../CHOIX_TECHNIQUES.md) et § 5.5 de la documentation |
| Conteneurisation non justifiée dans le README | section ajoutée |
| Pas de captures de la chaîne de CD dans les documents | § 5 du plan de CD |
| Ansible non réessayé depuis son renommage | réussi le 04/12 sur une instance neuve, puis détruite |
| Chiffres des tests périmés dans le rapport | alignés sur la CI du 03/12 |
| Lecteur non guidé (conseils sur l'attention) | encadré « En bref » au rapport, « Où trouver quoi » à la documentation |

## État mesuré

| Élément | Valeur au 03/12 | Source |
|---|---|---|
| SonarQube Cloud, 3 projets | contrôle réussi, 0 bug, 0 vulnérabilité | API publique |
| Couverture (Sonar) | front 96,3 %, back 91,9 % | API publique |
| Tests | front 65, back 48, scripts 98, bout en bout 6 | exécutions du 03/12 |
| CI complète sur `main` | 12 à 13 min, 17 jobs | [capture](captures/ci-main.png) |
| Versions | `v0.12.2` en production (« latest »), `v0.12.3` en pré-version | [capture](captures/releases.png) |
| Mise en production | workflow `promote.yml` réussi, 2 min | [capture](captures/mise-en-production.png) |
| AWS | **aucune ressource en service** (dernier essai le 04/12, détruit) | `docs/ANSIBLE.md` |

## Les livrables demandés (option B)

| Livrable | Contenu demandé | État |
|---|---|---|
| 1. Lien public du dépôt (« GitLab ») | Dockerfile, images au registre, IaC sans identifiants, pipeline, scripts, README avec déploiement | complet ; images lisibles sans identifiant (vérifié) ; GitHub, acté avec le mentor |
| 2. Documentation CI/CD complète | stratégie de tests, schémas IaC et Cloud, plan de sécurité dans la CI, releases et retour arrière et sauvegarde | complet (§ 4, 5, 6, 7) |
| 3. Rapport de performance | synthèse, DORA « si disponible », tests et couverture, captures de supervision, gains et recommandations | complet ; temps de rétablissement non mesurable |

**Nommage** : « Option B » doit figurer **dans le titre du projet**. Archive `Titre_nom_prenom`, fichiers
`Nom_Prenom_numéro_option B_nom_mmaaaa`. Le texte n'exige pas la mention à l'intérieur des documents : elle y a été
ajoutée par prudence.

## Ce qui reste

| Priorité | Action | Qui |
|---|---|---|
| 1 | Confirmer la **date de démarrage** (`mmaaaa`) et générer l'archive | vous |
| 1 | **Relire les deux PDF** | vous |
| 1 | Préparer le support de présentation (15 min) et **le répéter** | vous |
| 2 | Captures de la console AWS (aucune dans le dépôt) | au prochain essai |
| 2 | Journal de l'IA, si le mentor le confirme | vous |
| 3 | `elk.yml` jamais essayé ; réception des alertes jamais vérifiée | facultatif |
| 3 | Justification de Caddy face à nginx plus développée | facultatif |

## Questions pour le mentor

1. Quelle date de démarrage porter dans le nom des fichiers ?
2. Les documents de la partie 1 (audit, plan de CI) sont-ils à joindre, ou intégrés par la documentation ?
3. Que désigne « GlossaLearn » (M2-4) ; quel volume de journaux ?
4. Une capture d'AWS suffit-elle, les ressources étant détruites ?
5. Le journal de l'IA est-il attendu ?
6. Un support de présentation particulier est-il attendu ?

GitHub à la place de GitLab est déjà acté avec le mentor.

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
