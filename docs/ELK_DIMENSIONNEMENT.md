# Dimensionnement de la pile ELK

Note du 01/12/2026. Elle répond au point de vigilance du sujet : « ne sous-estimez pas l'importance du
dimensionnement ».

## En bref

| Question | Réponse |
|---|---|
| Volume cible | **hypothèse à confirmer** : 10 événements par seconde en moyenne, pointes à 100 |
| Le volume cible passe-t-il ? | oui sur l'essai de 30 minutes : aucune perte, aucun redémarrage |
| Disque à prévoir pour les données | **10 Go** (budget prudent de 1 Ko par événement), plus environ 7 Go d'images |
| Mémoire | environ 3,6 à 3,9 Gio utilisés ; plafonds des quatre services : 5,25 Gio |
| Capacité maximale | **inconnue** : l'essai n'a pas cherché la limite |

**L'hypothèse de volume n'est donnée ni par le sujet ni par des mesures d'usage** (il n'y a pas d'utilisateurs réels).
Elle représente 864 000 événements par jour. Question à poser au mentor : quel volume et quelle durée de conservation
retenir, et un staging Docker Compose sur le poste suffit-il ?

## Essai prolongé

`scripts/elk_sizing.py`, sur le poste (Docker Desktop, WSL 2 ; 8 processeurs, 7,8 Gio), application en **staging**
(HTTPS, certificat vérifié), pile ELK neuve. Requêtes de lecture variées, 2 % d'écritures refusées. Le générateur
tourne sur la même machine. Mesures complètes :
[`mesures/dimensionnement_2026-12-01.json`](mesures/dimensionnement_2026-12-01.json). L'essai du tableau a été fait avec
la version du script d'avant deux retouches sans effet sur le trafic ni les mesures (lecture des seuils de disque,
corrigée avant l'essai ; tirage au sort par `secrets`, après, rejoué en court : 900 sur 900).

```bash
scripts/app.sh start staging && scripts/elk.sh start                          # application et pile
APP_PROJECT=microcrm-staging python3 scripts/elk_sizing.py https://localhost:4443   # environ 32 minutes
```

| Palier | Durée | Débit obtenu |
|---|---|---|
| 10 requêtes/s | 20 min | 10,0 |
| 100 requêtes/s | 10 min | 100,0 |

| Mesure | Résultat |
|---|---|
| Requêtes terminées / événements du front indexés | 72 000 / **72 000** ; 0 erreur d'envoi |
| Âge maximal du dernier événement indexé, aux relevés (toutes les 30 s) | 13 s |
| Événements en attente, au plus | 1 312 ; à 10/s, environ 115, sans croissance |
| Rattrapage après le dernier envoi | 11 s |
| Redémarrages, arrêts par manque de mémoire, rejets d'écriture | 0, 0, 0 |
| Mémoire Java d'Elasticsearch, au plus | 69 % |

| Service | Mémoire maximale relevée (% du plafond) | Processeur maximal (100 % = un cœur) |
|---|---|---|
| Elasticsearch (plafond 2 Gio) | 85 % | 24 % |
| Logstash (1 Gio) | 80 % | 18 % |
| Kibana (2 Gio), sans consultation pendant l'essai | 51 % | 4 % |
| Filebeat (256 Mio) | 73 % | 20 % |

Lors d'essais avec consultation des tableaux de bord, Kibana a atteint environ 1,46 Gio. Avec 768 Mo de tas, il
redémarrait en boucle à la relance : ne pas réduire sa mémoire sans le retester.

Le retard est plus élevé à 10/s (environ 11 s) qu'au milieu du palier à 100/s : probablement parce que la collecte
envoie par lots, avec un délai maximal d'attente. **Cause non vérifiée.**

## Disque

### Taille d'un événement : ne pas retenir la valeur de cet essai

| Mesure | Octets par événement (index) | Contenu |
|---|---|---|
| essai prolongé | 59 | événements d'accès du front seulement, courts et réguliers |
| essais précédents, poste | environ 160 | front et back mêlés |
| essais précédents, runner GitHub | environ 270 | front et back mêlés |

La taille dépend du contenu et de la compression. Une erreur du back avec sa trace est bien plus longue qu'une ligne
d'accès, et l'essai prolongé n'en a pas produit. **Budget retenu : 1 Ko par événement**, choisi par prudence et non
mesuré. Il laisse aussi de la place à ce que la taille des index ne compte pas (journal de transactions, fusions).

### Calcul

`données = débit × 86 400 × 8 jours × octets par événement` ; un index est clos chaque jour puis supprimé 7 jours
après, donc les données restent jusqu'à 8 jours.

`disque = données / 0,75 + 0,6 Go` : on vise au plus 75 % d'occupation, sous le premier seuil d'Elasticsearch (85 %),
et on ajoute la file de Logstash (512 Mo au plus) et les journaux Docker de l'application (2 × 50 Mo).

| Débit moyen | Taille | Données gardées | Disque à prévoir |
|---|---|---|---|
| 10/s | 270 o | 1,9 Go | 3,1 Go |
| **10/s** | **1 Ko** | **7,1 Go** | **10,0 Go** (retenu) |
| 100/s | 270 o | 18,7 Go | 25,5 Go |
| 100/s | 1 Ko | 70,8 Go | 95,0 Go |

À ajouter : les images des quatre services (environ 6,9 Go). Les sauvegardes ne sont pas comptées (aucune aujourd'hui).
La fonction de calcul est `disk_estimate_gb` (`scripts/elk_sizing.py`, testée).

## Machine

| Usage | Recommandation |
|---|---|
| Démonstration (poste actuel, 7,8 Gio) | possible mais juste : arrêter minikube et les autres piles ; un seul environnement à la fois |
| Installation durable au volume cible | ELK sur une machine ou une réservation à part, au moins 8 Gio, 20 Go de disque libre pour ELK ; **proposition non essayée** |

Réglage du noyau : `vm.max_map_count` valait 262144 sur le poste, sans incident pendant ces essais. La documentation
Docker d'Elastic demande 1048576 (relevé pendant l'étude) : à régler sur une installation durable.

## Seuils d'alerte proposés

**Aucune alerte n'est en place** : voici les seuils à surveiller. Ils partent des mesures ci-dessus avec une marge ;
ils sont à ajuster après quelques semaines d'usage.

| Signal | Avertissement | Critique | Relevé à l'essai | Que faire |
|---|---|---|---|---|
| Disque utilisé | 75 % | 85 % | non pertinent (disque du poste presque vide) | libérer, réduire la conservation ou agrandir |
| Retard d'ingestion | plus de 60 s pendant 5 min | plus de 5 min | 13 s au plus | journaux de Logstash et Filebeat, charge |
| Aucun événement | 5 min alors que l'application reçoit du trafic | 15 min | – | collecte ; à combiner avec une sonde, sinon fausse alerte sans visiteur |
| Mémoire Java d'Elasticsearch | plus de 80 % pendant 5 min | plus de 90 % | 69 % | augmenter le tas, réduire la charge |
| Mémoire d'un conteneur, durablement | 90 % du plafond | 97 % | 85 % (Elasticsearch) | augmenter le plafond ; la marge d'Elasticsearch est faible |
| File de Logstash | 50 % de 512 Mo | 80 % | non mesurée en remplissage | Elasticsearch indisponible ou trop lent |
| Rejets d'écriture | plus de 0 | en hausse continue | 0 | réduire le débit, agrandir |
| Redémarrage ou arrêt par manque de mémoire | – | 1 | 0 | journaux du service |

Seuils d'Elasticsearch lus sur la pile : **85 %** (n'y affecte plus de nouveaux fragments, sauf les fragments primaires des index neufs), **90 %**
(déplace les données ailleurs, ce qu'un seul nœud ne peut pas faire) et **95 %** (index passés en lecture seule). Sur
un grand disque, Elasticsearch les remplace par un espace libre minimal (200, 150 et 100 Go de marge maximale). Le sens
de ces trois seuils vient de la documentation connue d'Elasticsearch, non relue pour cette note ; leurs valeurs, elles,
ont été lues.

## Ce que l'essai ne démontre pas

- **Rien sur plusieurs jours** : clôture et suppression des index, fusions, croissance réelle du disque.
- Pas de rafale d'erreurs du back, dont les événements sont les plus lourds.
- Pas de consultation intensive de Kibana pendant la charge.
- Pas de limite maximale : le débit n'a pas été poussé au-delà de 100/s soutenus.
- Un seul nœud, sans réplique ; générateur et pile sur le même poste.

**Avant la production** : refaire l'essai sur la machine visée avec le volume confirmé, sur au moins 24 heures et de
préférence au-delà de la première suppression d'index (plus de 8 jours).
