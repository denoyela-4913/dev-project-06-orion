# Soutenance : questions probables et réponses

Règle : **répondre court, donner la preuve, dire la limite.** Ne jamais annoncer un essai qui n'a pas eu lieu.

## Les questions qui dérangent

> **« Votre API est ouverte à tous. »**
> Oui. C'est le principal risque, écrit dans `docs/SECURITE.md`. Pour cette raison rien n'est exposé : sur AWS, aucun
> port entrant. La solution choisie est planifiée (Spring Security avec session, 6 étapes) ; je ne l'ai pas développée.

> **« Où est votre production ? »**
> Il n'y a pas d'hébergement permanent. La production est démontrée de trois façons : un cluster neuf à chaque
> promotion, une production d'essai sur minikube (mises à jour, retours arrière), et AWS (cloud, sauvegarde, charge).

> **« Vos métriques DORA ont-elles un sens ? »**
> Elles sont calculées sur l'historique réel, mais six des sept mises en production datent de la même heure, sur des
> clusters jetables. Elles démontrent la **mesure**, pas la performance d'une équipe.

> **« Pourquoi autant d'outils pour une si petite application ? »**
> Le sujet les demande. Pour cette taille seule, je garderais la CI, Compose, une base gérée et des alertes.

> **« Vous êtes-vous fait aider par une IA ? »**
> Dire la vérité : ce qui a été demandé, ce qui a été produit, comment vous l'avez vérifié (tests qui échouent avant
> la correction, essais réels, relecture) et ce que vous avez décidé vous-même. Préparer deux exemples personnels,
> dont un où le résultat était faux ou incomplet.

> **« Que feriez-vous autrement ? »**
> Choisir l'hébergement plus tôt ; protéger l'API avant d'empiler la supervision ; protéger `main` et rendre le
> contrôle qualité bloquant dès qu'il passe.

## Les quatre sujets annoncés pour la discussion

**L'analyse du pipeline d'Orion.** Au départ : 4 jobs, tests et builds seulement, images `latest`, couverture 37 %,
39 défauts Sonar, déploiements à la main, composants en fin de vie. Cause commune : rien ne vérifiait le **déploiement**.

**Les préconisations.** Authentifier l'API ; protéger `main` ; héberger durablement ; état Terraform distant ; alertes.

**Les choix.** GitHub Actions, GHCR, AWS, kind en staging, Compose sur AWS : voir la fiche « l'essentiel ».

**Les difficultés et leurs solutions** (toutes vécues et documentées dans le dépôt) :

| Difficulté | Comment elle a été vue | Solution |
|---|---|---|
| Adresses électroniques recopiées dans les erreurs du back | essais de la pile ELK | masquage dans les journaux, contrôlé à chaque test |
| Une requête perdue pendant une mise à jour | essai sans coupure | arrêt en douceur (`preStop`) |
| Événements du front datés de 1970 | tableaux de bord | traitement de la date corrigé |
| Premier déploiement AWS en échec (magasin snap) | essai du 01/12 | reprises bornées |
| Ansible réécrivait la liste des images sans registre | essai du 03/12 | arrêt avant toute écriture |
| Chaîne de publication de Trivy compromise | veille de sécurité | image officielle épinglée par empreinte |
| Ajouter une organisation demandait deux sauvegardes | usage de l'application | une seule sauvegarde, test ajouté |

## AWS, Azure et environnements

**Pourquoi AWS et pas Azure ?** Compte déjà ouvert, et la machine gratuite d'AWS que j'utilise (`t3.small`, 2 Gio)
suffit ; les machines gratuites d'Azure ont 1 Gio, alors que le back seul est plafonné à 1 Gio.

**Avez-vous essayé Azure ?** Non. Il conviendrait avec une machine payante ou pendant le crédit de 30 jours.

**Que lance un développeur ?** L'application directement, avec rechargement à chaud ; Compose avant de pousser ;
minikube seulement s'il touche au chart.

**Votre staging est sur Kubernetes et votre production AWS sur Compose : est-ce cohérent ?** C'est un écart assumé :
mêmes images par empreinte, fichiers Compose vérifiés par `compose-test` ; à terme un seul chemin.

## CI/CD

**Pourquoi construire une seule fois ?** Ce qui est testé est ce qui est livré. L'empreinte désigne un contenu exact ;
une étiquette peut être déplacée.

**Que se passe-t-il si un test échoue ?** Le job échoue, les suivants ne partent pas, rien n'est publié. Mais `main`
n'est pas protégée : une PR en échec reste fusionnable. C'est une décision à prendre.

**Comment revient-on en arrière ?** Helm annule un déploiement dont les pods ne deviennent pas prêts ; `deploy.sh`
revient en arrière si le test échoue ; `rollback.sh` à la demande. **Les données ne sont pas restaurées d'office** :
après un changement de schéma, il faut restaurer la sauvegarde, et ce cas n'a pas été essayé.

**Et si la CI est en panne ?** `deploy.sh` ne dépend que de `kubectl` et `helm` : c'est la livraison de secours.

**Pourquoi le job de staging est-il long ?** Il installe, sauvegarde, restaure, provoque des échecs et supprime un pod.

## Sécurité

**Quels contrôles ?** Dépendances, secrets, configurations et images (Trivy, bloquant sur critique ou haute avec
correctif), analyse statique (SonarQube), linters, actions et images épinglées, conteneurs non root en lecture seule.

**Pourquoi des `# NOSONAR` ?** Six signalements acceptés, chacun expliqué dans le code et dans `SECURITE.md`. Cinq
autres ont été corrigés. Exemple accepté : adresse publique de l'instance, sans aucune règle entrante.

**Où sont les secrets ?** Jetons dans les secrets GitHub ; mot de passe de la base généré et monté en fichier ; session
AWS dans `~/.aws`. Limite : le mot de passe est dans l'état Terraform, local aujourd'hui.

**Données personnelles ?** Les adresses électroniques sont masquées dans les journaux ; les adresses IP sont gardées.
Chiffrement du disque et des sauvegardes locales : à faire avant toute donnée réelle.

## Docker et Kubernetes

**Différence entre image et conteneur ?** L'image est le modèle figé, le conteneur son exécution.

**Que fait une sonde de disponibilité ?** Tant qu'elle échoue, le pod ne reçoit pas de trafic. Une sonde de vie, elle,
le fait redémarrer.

**Mise à jour sans coupure : comment ?** `maxUnavailable: 0` et `maxSurge: 1`, sondes, arrêt en douceur
(`preStop: sleep 5`). Sans l'arrêt en douceur, une requête sur 15 échouait.

**Pourquoi pas de HPA ?** La requête CPU du back (250m) est trop basse : à 70 %, il doublerait les instances dès
75 utilisateurs sans besoin. La relever d'abord, puis mesurer.

**Pourquoi une seule base ?** La haute disponibilité de PostgreSQL est hors périmètre : point de panne assumé.

## Terraform, Ansible, AWS

**Différence entre Terraform et Ansible ?** Terraform déclare des ressources et garde un état ; Ansible configure une
machine par des tâches.

**Que veut dire idempotent ?** Rejouer ne change rien : second passage à `changed=0`.

**`ansible-pull` ?** La machine tire la configuration et se l'applique : aucun accès entrant.

**Que contient l'état Terraform ?** La correspondance entre le code et les ressources, et des valeurs sensibles : le
chiffrer et le partager à distance est la prochaine étape.

**Que se passe-t-il si la machine tombe ?** Récupération automatique configurée, **non déclenchée en essai**. Les
données sont sur son disque ; la sauvegarde quotidienne part sur S3.

**Coût ?** Environ 22 USD par mois allumée (estimation de sources tierces, à vérifier au calculateur AWS). Après
chaque essai, `terraform destroy`.

## ELK et mesures

**Rôle de chaque brique ?** Filebeat collecte, Logstash transforme, Elasticsearch indexe, Kibana affiche.

**Pourquoi l'ELK n'est-il pas sur AWS ?** Il demande environ 3,6 Gio : plus que la machine d'essai. Essayé avec
Compose en staging, 17 contrôles sur 17.

**Combien de disque ?** 10 Go pour 10 événements/s gardés 8 jours, **sous l'hypothèse** de 1 Ko par événement.

**Les quatre métriques DORA ?** Fréquence de déploiement, délai de livraison, taux d'échec des changements, temps de
rétablissement. Les deux premières mesurent la vitesse, les deux autres la stabilité.

**Qu'est-ce qu'un p95 ?** 95 % des requêtes répondent plus vite que cette valeur.

## Questions à poser au jury ou au mentor

- Quel hébergement et quel volume viseriez-vous ?
- Jusqu'où Ansible est-il attendu quand les conteneurs sont déjà orchestrés ?

## Dans Orion

`docs/SECURITE.md`, `docs/DEPLOIEMENT.md`, `docs/AWS.md`, `docs/ELK.md`, `docs/DORA.md`, `docs/charge/`.
