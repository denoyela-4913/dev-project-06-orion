# Tests de charge

## Campagne du 02/12/2026 : trois paliers de 2 minutes (minikube)

**Conditions.** Staging déployé par Terraform sur `minikube` (poste 8 cœurs, 7 Gio), images **v0.12.0** : 2 instances du
back (requête CPU **250m**), 2 du front, PostgreSQL. k6 2.3.0 sur le même poste, à travers un `kubectl port-forward`.
Lecture seule, 0,1 s de pause par utilisateur : 60 % liste des organisations, 25 % liste des personnes, 15 % page
d'accueil. Staging détruit après la campagne (`terraform destroy`, 9 ressources).

Rejouer : `scripts/test_charge.sh microcrm-staging` (voir l'en-tête du script).

| Utilisateurs | Requêtes | Débit | Échecs | p95 | Max | CPU maximal par instance du back |
|---|---|---|---|---|---|---|
| 10 | 11 431 | 95 /s | 0 % | 6 ms | 284 ms | 946m et 802m (**démarrage à froid**), puis environ 200m et 160m |
| 30 | 34 560 | 288 /s | 0 % | 6 ms | 52 ms | 133m et 156m |
| 60 | 69 240 | 577 /s | 0 % | 7 ms | 50 ms | 146m et 145m (58 % de la requête) |

## Lecture

- Les seuils (moins de 1 % d'échecs, p95 sous 1 s) sont tenus à tous les paliers. **La saturation n'est pas atteinte.**
- Le pic du premier palier vient très probablement de la mise en chauffe de la JVM (compilation à la volée) : il a lieu
  avec la charge la plus faible et retombe ensuite. C'est une interprétation, non mesurée séparément.
- La charge est bien répartie entre les deux instances du back.

## Limites (à lire avant de conclure)

- **Base vide** : les deux listes renvoient zéro élément (environ 350 octets). Le coût réel des requêtes SQL et de la
  sérialisation n'est pas mesuré.
- Un `port-forward` sur un service vise **un seul pod** : une instance du front a pris toute la charge (144m contre 1m).
- Injecteur et application partagent le même poste. `kubectl top` ne se rafraîchit qu'environ une fois par minute.
- Le pas fixe de 0,1 s borne le débit : on mesure un comportement à charge donnée, pas un maximum.

## Conséquences pour l'HPA (non mis en place)

- Un HPA sur le CPU à 70 % de 250m (175m) ne se déclencherait pas à 577 requêtes par seconde, mais **se déclencherait au
  démarrage** : il faudrait une fenêtre de stabilisation (`behavior`) ou une phase de chauffe.
- Campagne suivante proposée : base remplie (quelques milliers de lignes), injecteur dans le cluster, paliers plus hauts
  jusqu'à dégradation, avec écritures. Le plafond d'instances reste borné par `(instances + 1) × pool ≤ max_connections`.

## Captures

Graphiques : rapport HTML du tableau de bord de k6, photographié par Chromium. Résumés : sortie texte de k6, mise en
image. Sources dans [`2026-12-02/`](2026-12-02/) (JSON, texte, relevés `kubectl top`).

### 10 utilisateurs
![Résumé k6, 10 utilisateurs](2026-12-02/resume-10.png)
![Graphiques k6, 10 utilisateurs](2026-12-02/rapport-10.png)

### 30 utilisateurs
![Résumé k6, 30 utilisateurs](2026-12-02/resume-30.png)
![Graphiques k6, 30 utilisateurs](2026-12-02/rapport-30.png)

### 60 utilisateurs
![Résumé k6, 60 utilisateurs](2026-12-02/resume-60.png)
![Graphiques k6, 60 utilisateurs](2026-12-02/rapport-60.png)
