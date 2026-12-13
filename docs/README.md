# Documentation : où trouver quoi

| Vous voulez | Lire |
|---|---|
| lancer l'application, la tester, rejouer la CI | [`README.md`](../README.md) à la racine |
| **faire un geste d'exploitation** : livrer, rollback, backup + restore, ELK, charge | [`EXPLOITATION.md`](EXPLOITATION.md) |
| comprendre les images, Compose, Helm et le chemin d'une version | [`DEPLOIEMENT.md`](DEPLOIEMENT.md) |
| installer et comprendre l'infrastructure AWS | [`DEPLOIEMENT_AWS.md`](DEPLOIEMENT_AWS.md) |
| mettre en place ELK sur AWS, le dépanner | [`ELK_AWS.md`](ELK_AWS.md), [`deploy/elk/README.md`](../deploy/elk/README.md) |
| comprendre les jobs et les workflows | [`CI.md`](CI.md) |
| connaître la stratégie de test et les mesures de charge | [`TESTS.md`](TESTS.md) |
| connaître les contrôles et règles de sécurité | [`SECURITE.md`](SECURITE.md) |
| savoir ce qui a réellement été essayé, et quand | [`ESSAIS.md`](ESSAIS.md) |

## Écrire ces documents

- **Une commande à un seul endroit** : les gestes dans `EXPLOITATION.md`, les autres documents y renvoient.
- **Manuels au présent** ; ce qui a été essayé, daté, va dans `ESSAIS.md`.
- `scripts/tests/test_docs_links.py` vérifie les liens, les sections visées et les scripts cités.
