# Métriques DORA

Calculées par [`scripts/dora_collect.py`](../scripts/dora_collect.py) à partir de l'historique **réel** de GitHub et
du dépôt. Rien n'est estimé : sans donnée, la mesure est « non mesurable », jamais zéro.

```bash
scripts/elk.sh dora            # rapport (gh connecté ; `git fetch --tags` avant) ; environ 2 minutes
scripts/elk.sh dora --index    # et envoi dans l'index dora-microcrm (pile démarrée)
```

Dans Kibana : tableau de bord « MicroCRM : métriques DORA », ou **Discover**, vue « Mesures DORA » (comptes
`microcrm_direction` ou `microcrm_viewer`). Le tableau ne tient pas compte des incidents déclarés ; ce rapport, si.

## Définitions

| Mesure | Définition retenue |
|---|---|
| Déploiement en production | lancement de `promote.yml` réussi ou en échec |
| Déploiement en staging | tentative du job `staging` de `ci.yml` sur `main`, réussie ou en échec (relances comprises) |
| Fréquence | déploiements réussis divisés par les jours entre le premier et le dernier observés ; non mesurable sous un jour |
| Délai de livraison | médiane, par commit, entre sa date **d'auteur** et le premier déploiement réussi qui le contient (la fusion en rebase réécrit la date de commit) ; commits de fusion exclus |
| Taux d'échec des changements | déploiements en échec, ou mis en cause par un incident déclaré, sur tous les déploiements |
| Temps de rétablissement | médiane entre le début et la fin des incidents déclarés |
| Reprise du pipeline | du premier `staging` en échec au suivant réussi : **indicateur voisin**, pas la mesure DORA |

## Incidents

Les issues du dépôt sont désactivées : les incidents se déclarent dans
[`deploy/elk/dora/incidents.json`](../deploy/elk/dora/incidents.json), versionné, donc relu en PR. Il est **vide**.
Ne rien y inventer : les essais de panne et de retour arrière ne sont pas des incidents.

## Mesures

> Collecte ancienne, gardée comme exemple. **La plus récente (03/12) est dans le
> [rapport de performance](livrables/rapport_performance/rapport_performance.pdf).**

Collecte du 2026-12-01T11:21:41+01:00.

| Mesure | Production | Staging |
|---|---|---|
| Déploiements observés (réussis) | 1 (1) | 14 (14) |
| Période observée | non mesurable | 3.71 j |
| **Fréquence** de déploiements réussis | non mesurable | 3.77 par jour |
| **Délai de livraison** (médiane) | 1.27 h sur 6 commits | 0.52 h sur 62 commits |
| **Taux d'échec** des changements | 0.0 % (0 sur 1) | 0.0 % (0 sur 14) |
| **Temps de rétablissement** après incident | non mesurable (0 incident déclaré) | non mesurable (0 incident déclaré) |
| Reprise du pipeline après échec (indicateur voisin) | non mesurable (0 reprise) | non mesurable (0 reprise) |

CI sur `main` : 70 exécutions terminées, 2 en échec ; durée médiane 3.02 min.

## Comment les lire : ces valeurs sont une démonstration

- **Production : un seul déploiement** (v0.2.4, 27/11), sur un cluster kind jetable. Aucune tendance, aucune
  fréquence ; « 0 % d'échec » sur un déploiement ne dit rien.
- Son délai de livraison ne porte que sur les commits depuis la version précédente (v0.2.3), qui n'était pas en
  production : faute de déploiement antérieur, c'est un choix, qui **raccourcit** probablement le délai réel.
- **Staging** : environnement jetable de la CI. Peu de jours d'observation, pendant une période de travail intense.
  Un même commit déployé deux fois (deux cas) compte deux fois.
- **0 % d'échec et aucun rétablissement ne prouvent pas l'absence de défauts** : seuls comptent les déploiements en
  échec et les incidents déclarés. Exemple : le défaut de date des événements dans ELK (corrigé par la #75) n'est
  déclaré nulle part ; il touchait la configuration d'ELK, que le pipeline ne déploie pas.
- Un retour arrière lancé à la main (`rollback.sh`) n'est enregistré nulle part.
- Un commit commencé longtemps avant d'être écrit n'est pas vu : le délai part de la date d'auteur.
- La durée et les échecs de la CI sont des mesures du pipeline, pas des métriques DORA. Les exécutions relancées ne
  comptent que par leur dernier résultat.
- La collecte est lancée à la main ; rien ne la programme. L'historique des exécutions de GitHub a une durée de
  conservation limitée : au-delà, les anciens déploiements disparaîtraient du calcul (les documents déjà envoyés
  restent dans l'index).
