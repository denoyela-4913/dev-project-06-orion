# Option B : les choix d'hébergement et d'environnements

Étape préalable de la partie 2 (M2-0). Rédigé le 04/12/2026.

| Question | Décision |
|---|---|
| Local ou cloud ? | **les deux** : local pour développer et vérifier, cloud pour la production d'essai |
| AWS ou Azure ? | **AWS** |
| Que lance un développeur ? | l'application **sans orchestrateur** ; Compose avant de pousser ; minikube seulement pour Kubernetes |
| Où vérifie-t-on le déploiement ? | **staging** : cluster Kubernetes jetable de la CI |
| Où tourne la production ? | **AWS** pour le cloud ; minikube pour montrer mises à jour et retours arrière |

## 1. Local ou cloud

| | Option locale (Docker, minikube, kind) | Option cloud |
|---|---|---|
| Coût | nul | consommé à l'heure |
| Reproductible par l'équipe et la CI | oui | demande un compte et des droits |
| Montre le réseau, les droits, la sauvegarde distante, les alarmes | non | oui |

Le local couvre le quotidien sans risque de facture. Le cloud est utilisé là où il apporte une preuve que le local ne
donne pas (étape M2-5), puis **détruit** après chaque essai.

## 2. AWS plutôt qu'Azure

**Besoin mesuré sur le code** : le back est plafonné à 1 Gio de mémoire, le front à 128 Mio, et PostgreSQL s'ajoute sur
la même machine. Il faut une machine `amd64` (les images n'existent qu'en `amd64`) d'environ 2 Gio.

| Critère | AWS | Azure |
|---|---|---|
| Compte | **déjà ouvert**, formule gratuite active (vérifiée le 04/12) | à créer |
| Machines couvertes gratuitement | `t3.micro`, **`t3.small` (2 Gio)**, `c7i-flex.large`, `m7i-flex.large` et d'autres | `B1s`, `B2ats v2`, `B2pts v2` : **1 Gio chacune**, la dernière en Arm |
| Forme de la gratuité | crédits (100 USD, jusqu'à 100 de plus), 6 mois | 750 h par mois sur ces tailles pendant 12 mois ; crédit de 200 USD pendant 30 jours |
| Adéquation à Orion | `t3.small` convient, et a été essayée | aucune des tailles gratuites ne suffit sans le crédit de 30 jours |

Sources, lues le 04/12/2026 :
[offre gratuite EC2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-free-tier-usage.html),
[services gratuits Azure](https://learn.microsoft.com/en-us/azure/cost-management-billing/manage/create-free-services),
tailles [Basv2](https://learn.microsoft.com/en-us/azure/virtual-machines/sizes/general-purpose/basv2-series),
[Bpsv2](https://learn.microsoft.com/en-us/azure/virtual-machines/sizes/general-purpose/bpsv2-series),
[Bv1](https://learn.microsoft.com/en-us/azure/virtual-machines/sizes/general-purpose/bv1-series) (série annoncée en fin
de vie). Les offres changent : à revérifier avant la soutenance.

**Ce que cela ne dit pas.** Azure saurait héberger Orion, avec une machine payante ou pendant les 30 jours de crédit.
Azure n'a pas été essayé : le choix repose sur le compte existant et l'adéquation de la gratuité, **pas sur une
comparaison technique des deux plateformes**. La documentation d'Azure permet de créer les services gratuits dans toute
région où ils sont disponibles : les contraintes de région ou d'image sont à présenter comme une difficulté de
disponibilité, pas comme une règle.

**Conséquence assumée** : le code Terraform d'AWS n'est pas portable tel quel. Les images, Compose et le chart Helm,
eux, le sont.

## 3. Les environnements

| Environnement | Ce qu'il vérifie | Outil | Quand |
|---|---|---|---|
| **dev**, au quotidien | « mon code fonctionne » | `./gradlew bootRun` et `npm start` (rechargement à chaud) | en écrivant |
| **dev**, empaqueté | « mon code fonctionne dans les images » | Compose : `scripts/app.sh start` | avant de pousser |
| **dev**, Kubernetes | « mes manifestes fonctionnent » | minikube : `scripts/install-dev.sh` | seulement si le chart change |
| **staging** | « le déploiement fonctionne » | kind jetable dans la CI (Terraform, Helm, secours) ; Compose staging sur le poste | à chaque PR et sur `main` |
| **production** (cloud) | « le service tourne hors du poste » | AWS : EC2 et Compose, Terraform | pour un essai, puis détruite |
| **production** (essai local) | « mettre à jour et revenir en arrière » | minikube, espace `microcrm-production` | pour les montées de version |

### Pourquoi le développeur n'utilise pas minikube par défaut

- **Boucle courte** : le rechargement à chaud évite de reconstruire une image à chaque changement.
- **Mémoire** : un cluster local pèse sur une machine déjà chargée (8 Gio ici).
- **Équipe** : le sondage décrit des développeurs peu à l'aise avec Java et une équipe junior ; Kubernetes ajoute des
  notions sans rien dire sur le code.
- **Parité suffisante** : Compose exécute les mêmes images ; Kubernetes est vérifié par la CI.

### L'écart à connaître

La production AWS tourne avec **Compose**, la CI vérifie surtout le staging sur **Kubernetes**. Deux choses réduisent
l'écart : ce sont les **mêmes images, désignées par empreinte**, et le job `compose-test` vérifie aussi les fichiers
Compose des trois environnements, staging et production étant tenus identiques (`check_parity.sh`). Il reste deux
chemins de déploiement à maintenir : à terme, un seul hébergement doit être choisi (Kubernetes managé si la disponibilité
l'exige, Compose sinon).

## 4. Que déployer pour la soutenance

La soutenance dure 30 minutes, dont 15 de présentation **des livrables** : **aucune démonstration en direct n'est
demandée**. Recommandation :

| Élément | Le jour J | Pourquoi |
|---|---|---|
| minikube (staging ou production d'essai) | démarré à l'avance, **une** démonstration de 2 à 3 min | local, gratuit, montre Kubernetes et le retour arrière |
| AWS | **captures** préparées ; instance en service seulement si vous voulez la montrer | le réseau et le temps sont les deux risques ; une capture suffit à prouver |
| ELK | captures du rapport | trop lourd à lancer à côté de minikube |

Si l'instance AWS est montrée : la créer le matin (environ 5 minutes avec le premier démarrage), la détruire après.
Prendre **les captures de la console AWS** lors d'un essai avant la soutenance : il n'y en a pas encore dans le dépôt.

La disponibilité de ces ressources après la soutenance relève de la consigne du sujet : les ressources payantes peuvent
être supprimées **une fois montrées**.
