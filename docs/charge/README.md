# Tests de charge

## Campagne 2 du 02/12/2026 : base remplie, paliers de 5 minutes (minikube)

**Conditions.** Mêmes images (v0.12.0) et même staging que la campagne 1 (2 back à 250m de requête CPU, 2 front,
PostgreSQL), base remplie par `scripts/charge/remplir.sql` : **1 000 organisations, 10 000 personnes**. Requêtes variées
(`scripts/charge/lecture.js`) : pages de listes, fiche d'une personne, associations, recherche par adresse, accueil ;
0,1 s de pause par utilisateur. Accès par un **NodePort** temporaire, relayé par un Caddy sur le réseau Docker de minikube
(le front est ainsi réparti sur ses deux instances). Staging, service et relais supprimés après.

**Garde-fou du poste** (8 cœurs, 7 Gio) : arrêt si la charge moyenne dépasse 7 trois relevés de suite, ou si la mémoire
disponible passe sous 1 000 Mo. La mémoire n'a jamais été le facteur limitant (au moins 3,2 Gio disponibles).

| Utilisateurs | Durée | Requêtes | Débit | Échecs | p95 | p99 | CPU max par back | Charge max du poste |
|---|---|---|---|---|---|---|---|---|
| 60 | 5 min | 172 758 | 579 /s | 0 % | 7 ms | 13 ms | 646m et 867m (démarrage à froid) | 4,9 |
| 75 | 5 min | 216 732 | 722 /s | 0 % | 7 ms | 10 ms | 310m et 290m | 5,3 |
| 90 | 5 min | 260 533 | 868 /s | 0 % | 7 ms | 10 ms | 378m et 367m | 7,2 |
| 110 | interrompu (~2 min 30) | 159 720 | 1 063 /s | 0 % | 6 ms | 9 ms | 433m et 421m | 8,4 |
| 150 | interrompu (~3 min 40) | 320 552 | 1 454 /s | 0 % | 5 ms | 8 ms | 575m et 625m | 8,8 |

Le palier à 300 utilisateurs, prévu d'abord, n'a pas été lancé. Ordre d'exécution : 60, 150, 90, 110, 75.

### Lecture

- **Trois paliers complets de 5 minutes** (60, 75, 90) : aucun échec, p95 de 7 ms.
- **L'application n'est pas saturée, même à 1 454 requêtes par seconde** : la limite atteinte est celle du poste, qui
  porte à la fois k6, le relais et le cluster. La capacité réelle n'est donc pas connue.
- Le CPU du back croît avec le débit (environ 300m par instance à 722 /s, 370m à 868 /s, 420 à 430m à 1 063 /s). La
  base reste en dessous (472m au maximum), le front aussi (373m).
- Mémoire du back stable (environ 350 Mio, limite 768 Mio), aucun redémarrage de pod.

### Conséquences pour l'HPA (non mis en place)

- Avec une requête de 250m et une cible à 70 % (175m), un HPA **ajouterait des instances dès 75 utilisateurs**, alors que
  la latence reste excellente. La requête CPU est sous-estimée pour le dimensionnement : la relever (par exemple à 500m,
  à vérifier contre le quota), ou viser une cible plus haute, avant d'activer l'HPA.
- Le pic du démarrage à froid dépasse largement toute cible : prévoir `behavior.scaleUp.stabilizationWindowSeconds`.
- Le plafond d'instances reste borné par `(instances + 1) × pool ≤ max_connections`.

### Limites

- Injecteur sur le même poste : pour trouver le point de rupture, il faut une seconde machine ou limiter volontairement le
  CPU du back (`limits.cpu`).
- Lecture seule ; les écritures ne sont pas mesurées. Pas fixe de 0,1 s : on mesure à charge imposée.

### Captures

Sources (JSON, texte, relevés des pods et du poste) : [`2026-12-02-campagne-2/`](2026-12-02-campagne-2/).

#### 60 utilisateurs
![Résumé k6, 60 utilisateurs](2026-12-02-campagne-2/resume-60.png)
![Graphiques k6, 60 utilisateurs](2026-12-02-campagne-2/rapport-60.png)

#### 75 utilisateurs
![Résumé k6, 75 utilisateurs](2026-12-02-campagne-2/resume-75.png)
![Graphiques k6, 75 utilisateurs](2026-12-02-campagne-2/rapport-75.png)

#### 90 utilisateurs
![Résumé k6, 90 utilisateurs](2026-12-02-campagne-2/resume-90.png)
![Graphiques k6, 90 utilisateurs](2026-12-02-campagne-2/rapport-90.png)

#### 110 utilisateurs (interrompu)
![Résumé k6, 110 utilisateurs (interrompu)](2026-12-02-campagne-2/resume-110.png)
![Graphiques k6, 110 utilisateurs (interrompu)](2026-12-02-campagne-2/rapport-110.png)

#### 150 utilisateurs (interrompu)
![Résumé k6, 150 utilisateurs (interrompu)](2026-12-02-campagne-2/resume-150.png)
![Graphiques k6, 150 utilisateurs (interrompu)](2026-12-02-campagne-2/rapport-150.png)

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
