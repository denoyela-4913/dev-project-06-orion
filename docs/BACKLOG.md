# Backlog

## À faire

- [ ] cd (à décider, avec l'hébergement): `promote.yml` ne sait qu'installer. Sur une production existante il échoue
  (« namespaces "microcrm-production" already exists », essai du 27/11) et il ne fait ni sauvegarde ni retour arrière
  après un test en échec. Options: (A) état Terraform distant et verrouillé, plus sauvegarde, test et
  `rollback.sh` autour de l'`apply` (après un retour arrière, l'état Terraform diffère du cluster); (B) mise à niveau
  par `deploy.sh` (sauvegarde et retour arrière déjà éprouvés), Terraform réservé à la plateforme (le module
  `microcrm` ne gérerait plus la release). Le schéma (case 9) signale cette limite

### Actions demandées par l'utilisateur le 27/11

- [ ] docs: justifier le maintien de Caddy (décision du 27/11, remplacement par nginx abandonné)
  - Raison donnée par l'utilisateur: Caddy s'intègre bien avec ELK pour générer les rapports.
  - À écrire dans `docs/DEPLOIEMENT.md` (et les livrables si concernés). ELK n'est pas en place dans le dépôt:
    vérifier l'argument avant de le rédiger (format des journaux de Caddy, activation des journaux d'accès absente
    du `Caddyfile`, collecte vers ELK) et le comparer honnêtement à nginx. Premiers éléments :
    [`ELK.md`](ELK.md), « Caddy ».

### ELK et métriques DORA (étape 4 du sujet)

Étude du 29/11 : [`ELK.md`](ELK.md). Rien n'est mis en place : **accord de l'utilisateur nécessaire** avant de
commencer, avec les décisions listées dans l'étude (lieu d'exécution, alertes et licence, source des incidents,
conservation).

- [x] journaux JSON du front et du back, adresses électroniques écartées, adresses IP gardées, `check_logs.sh` dans
      `compose-test` (lot 1, 29/11)
- [x] `deploy/elk/` : pile reliée, authentification, droits, TLS, cycle de vie et rotation des journaux Docker
      (lot 2, 01/12 ; essayée en environnement dev sur le poste)
- [x] ELK : lignes de journal de plus de 16 Ko recollées (essai T10, 01/12)
- [x] tableaux de bord performance et sécurité (01/12)
- [x] collecte et définitions des métriques DORA (`docs/DORA.md`, `scripts/dora_collect.py`, 01/12)
- [x] DORA : tableau de bord Kibana (01/12)
- [ ] DORA : déclarer les incidents réels ; programmer la collecte
- [x] job `dev-elk`, documentation, captures et début du rapport de performance (01/12)
- [x] ELK : essai avec l'environnement staging ; note de dimensionnement et seuils d'alerte proposés (01/12)
- [ ] ELK : mettre en place les alertes et une sonde de disponibilité ; essai sur Kubernetes
- [ ] ELK : confirmer le volume cible avec le mentor ; essai sur plus de 8 jours avant toute production
- [ ] back : répondre 400 ou 404, et non 500, à un identifiant non numérique
- [ ] chiffrement du disque et des sauvegardes (second temps pour la démonstration ; avant toute donnée réelle)
- [x] adresse IP vue par Caddy mesurée ; proxys de confiance réglables (`TRUSTED_PROXIES`, `front.trustedProxies`)
- [ ] en déploiement : renseigner `front.trustedProxies` avec l'ingress réel et le vérifier ; essayer Linux natif

### Priorité (donnée par l'utilisateur le 26/11): sécurité et accélération de la CI

- [ ] sécurité (en attente de décision: réglage du dépôt GitHub, hors des fichiers versionnés): protéger `main` en
  exigeant les jobs de CI. Aujourd'hui `main` n'a ni protection ni règle: une PR en échec reste fusionnable
- [ ] sécurité: le journal de l'action de scan Sonar signale que la sous-clé de signature du scanner est révoquée
  (motif: remplacement), la vérification réussissant quand même. Non étudié

### Pipeline CI/CD cible (schéma `docs/livrables/schema_pipeline_ci_cd.png`), mandat du 26/11 au soir

Objectif: toutes les cases du schéma « faites », ou une entrée « en attente de décision ». Une PR par lot.

- [ ] ci (en attente de décision: supprimer ou porter): `.gitlab-ci.yml` d'origine n'est plus fonctionnel pour
  les tests du front (options de Karma, cf. `docs/KARMA.md`)

### Autres tâches

- [ ] sécurité: 7 vulnérabilités MOYENNES relevées dans les images publiées `0.2.2`, à mesurer de nouveau (aucun
  relevé à ce niveau n'est consigné pour les versions suivantes). Paquets Alpine, correctifs alors disponibles:
  OpenSSL `3.5.9-r1` pour CVE-2026-107496, CVE-2026-95691 et CVE-2026-95692, sur `libcrypto3` et `libssl3`; zlib
  `1.4-r0` pour CVE-2026-4738). L'image de base figée par digest garde les anciennes versions: mettre à jour le
  digest d'`alpine:3.24` s'il les contient (rôle de Dependabot), sinon décider d'un `apk upgrade` à la construction
  (au prix de la reproductibilité). Niveau moyen: traitement planifié (document de normalisation, §2.7). Le job
  `scan` ne bloque pas à ce niveau
- [x] ci: ShellCheck dans la CI (`scripts/lint_scripts.sh`, job `infra-check`, 27/11)
- [ ] ci (priorité accélération): la détection du projet Gradle par le scan de `sonar-back` prend encore 31 s
  (« Build system information detected in 31260ms », run 45926860668) malgré le cache de la distribution: 39 s
  avant. Le job est passé de 84-91 s à 63-74 s. Piste à essayer: restaurer aussi les dépendances Gradle
  (`~/.gradle/caches`, avec `cache: gradle` de `setup-java`) et mesurer
- [ ] front (en attente de décision: format de téléphone accepté): le message « Phone must be a valid phone number. »
  attend une erreur `tel` qu'aucun validateur ne produit; ajouter un validateur (quel format?) ou retirer le message
- [ ] sonar (en attente de décision: Quality Gates bloquants): `-Dsonar.qualitygate.wait=true` dans les `args` des
  trois jobs `sonar-*` de `ci.yml`, et commentaires, `docs/SECURITE.md`, schéma et livrables à jour. Les trois gates
  de `main` sont verts le 27/11; le schéma annonçait ce passage « à v0.1.0 », publiée le 27/11. Non fait: la
  décision n'est pas prise (l'autorisation donnée portait sur les seuils de couverture)
- [ ] tests: charge et performance, accessibilité au-delà des règles ESLint, autres navigateurs que Chromium
- [ ] ci (priorité accélération): raccourcir encore la CI. Mesure du 28/11 sur une PR (run 46081585709, une seule
  mesure): 592 s, dont `staging` 271 s, `test-back` 120 s, `sonar-infra` 66 s, `scan` 65 s, `sonar-back` 63 s,
  `test-front` 60 s, `e2e` 57 s, `sonar-front` 55 s, `compose-test` 46 s, `images` 32 s. Les durées de jobs en
  parallèle ne s'additionnent pas. Aussi: une branche avec PR lance deux runs par push
- [ ] ci: à la première release (v0.1.0), l'envoi d'une image (la troisième, `standalone`, supprimée depuis) sur
  GHCR a été refusé (`denied`); la relance du job a réussi. Cause non identifiée: si cela se répète, réessayer
  l'envoi dans le script
- [ ] cd (en attente de décision: canal de notification): créer le secret `NOTIFY_WEBHOOK_URL` (Slack, Teams…); en
  attendant, résumé du run, commentaire du commit et courriels de GitHub
- [ ] cd (en attente de décision: hébergement): créer un environnement permanent (cluster, domaine, certificat,
  stockage). Terraform devrait alors aussi créer le cluster, avec un état distant, chiffré et verrouillé à la place
  de l'état local
- [ ] cd: sauvegardes planifiées et stockées hors de la machine qui les lance (aujourd'hui: à la demande et avant
  chaque mise à jour, en local); procédure de rétention. Lié au choix de l'hébergement
- [ ] ci: suivre les mises à jour des images de Trivy et de Playwright (références par digest dans
  `scripts/trivy.sh`, `scripts/e2e.sh` et `scripts/lint_scripts.sh`, que Dependabot ne voit pas), ainsi que celle de hadolint (`scripts/ci/lint.sh`) et
  les versions de kind, Helm et Terraform
- [ ] données: séparer la base du back pour pouvoir lancer plusieurs réplicas du back avec une seule base
  - Besoin donné par l'utilisateur le 27/11. HSQLDB, interne au processus, limite à une instance et à une coupure
    par mise à jour. Le lot staging, qui touchait les mêmes fichiers Helm, Terraform et Compose, est fusionné
    (PR #58): à commencer après accord de l'utilisateur. Plan ci-dessous: proposition, ajoutée au backlog à la
    demande de l'utilisateur.
  - Choix proposés: PostgreSQL 18 (version et fin de support à vérifier au démarrage), image épinglée par digest;
    Flyway et `ddl-auto=validate`; tests avec Testcontainers; base gérée à part de la release Helm de
    l'application (un `helm rollback` ne la touche pas); en cluster, un StatefulSet dans un module Terraform
    `database` (CloudNativePG jugé trop lourd; base managée à préférer sur un vrai hébergement); URL JDBC en
    configuration, mot de passe dans un Secret absent de Git.
  - **État au 02/12: PR 1 (#90), PR 2 (#96) et PR 3 (module `database`, scripts `pg_dump`), PR 4 (2 réplicas, `scripts/test_replicas.sh`) et PR 5 (documentation, fiche, TD) faites.** Reste: HPA après les tests de charge; état Terraform distant et chiffré (le mot de passe de la base y est).
  - PR 1, back: pilote, Flyway, schéma initial (séquences conformes à `GenerationType.AUTO`), Testcontainers.
    `InitialDataFixture` (table vide puis insertion: doublons possibles si deux réplicas démarrent ensemble)
    désactivé en staging et en production, réservé au développement à une instance. Un seul réplica à ce stade.
  - PR 2, Compose: service `db`, volume, sonde de santé, secret.
  - PR 3, Kubernetes: module `database`, accès à la base réservé au back, `backup.sh`, `restore.sh` et
    `test_recovery.sh` passés à `pg_dump` et `pg_restore`, parité staging et production (`check_parity.sh`).
  - PR 4, réplicas: retirer le blocage du chart, 2 réplicas en staging et en production, `RollingUpdate` et
    PodDisruptionBudget; vérifier que réplicas × taille du pool, marge de mise à jour comprise, reste sous
    `max_connections`; tester démarrage simultané, perte d'un pod et mise à jour sans coupure. Migrations
    compatibles avec la version précédente (ajouter d'abord, supprimer dans une version ultérieure).
  - PR 5, documentation: déploiement, sécurité, schéma, livrables.
  - Limite: une seule instance de base reste un point de panne unique (haute disponibilité hors périmètre). HPA
    après les tests de charge (première campagne le 02/12, [`charge/README.md`](charge/README.md): saturation non
    atteinte, base vide; seconde campagne faite le 02/12, base remplie: pas de saturation avant la limite du poste; requête CPU du
    back à relever avant l'HPA).
  - En attente de réponse: données locales à conserver ou base vide au départ (recommandé: aucun environnement
    permanent). La question sur `standalone` est close: la cible est supprimée.
  - Décision du 01/12: l'utilisateur valide **PostgreSQL** et la mise en place. Cible de production: **2 réplicas du
    back et 2 du front**, pour la charge et la mise à jour progressive (c'est la PR 4). Hypothèse retenue, à confirmer:
    base vide au départ (seules des données fictives existent, y compris sur l'instance AWS d'essai).
- [ ] iac (02/12, fusionné #91: playbooks `application.yml` (ex-`site.yml`) et `elk.yml`, rôles `docker`, `aws_cli`, `microcrm`, `sauvegarde`, `durcissement`, `elk` écrits et contrôlés par `infra-check`, voir [`ANSIBLE.md`](ANSIBLE.md); reste: essai d'idempotence sur machine, `deploy.yml`, `restaurer.yml`, `filebeat`; secrets d'ELK: créés sur la machine par `elk.sh`) Ansible, proposé le 01/12 (fiches `learning/fiches/ansible-orion-*`). Rôles `docker`, `aws_cli` (avec
  reprises: le téléchargement snap a échoué au premier déploiement AWS), `microcrm`, `sauvegarde`, `durcissement`,
  `filebeat` et `elk`; playbooks `deploy.yml` et `restaurer.yml`. Le serveur n'a aucun port entrant: `ansible-pull`
  à un commit fixé, sans SSH. Décision de l'utilisateur le 01/12: gérer la configuration d'ELK avec Ansible. À décider:
  où mettre les secrets d'ELK (le dépôt est public; `ansible-vault` ou service de secrets), certificats pour un vrai
  nom de machine, essais d'idempotence dans `infra-check`. Le serveur AWS existant s'y configure à la main
  (`ignore_changes` sur le script de démarrage). Question au mentor: Ansible est-il exigé, et jusqu'où?
- [ ] aws: **piste d'évolution, non réalisée** (proposée le 02/12, à la demande de l'utilisateur: la documenter sans la faire).
  Conserver les données de l'instance AWS lors d'un `terraform destroy`, sur un volume EBS distinct.
  - Situation actuelle: la base est sur le disque racine de l'instance (`root_block_device` de `deploy/terraform/aws/instance.tf`,
    gp3 chiffré, taille `var.volume_size_gb`), supprimé avec l'instance. `ignore_changes = [ami, user_data]` interdit de
    recréer l'instance pour changer d'image; une nouvelle version se déploie par `microcrm deploy`.
  - Coût: un volume EBS se paie tant qu'il existe, instance arrêtée ou non (gp3: environ 0,08 à 0,09 USD par Go et par
    mois d'après ma mémoire, **à vérifier** sur la grille de la région `eu-north-1`; pour 20 à 30 Go, de l'ordre de 2 à
    3 USD par mois, à recalculer avec `volume_size_gb`). Les sauvegardes S3 se paient à part (rétention limitée).
  - Principe: déplacer les données (`/var/lib/docker`, ou seulement le dossier de PostgreSQL) sur un `aws_ebs_volume`
    séparé, attaché et monté par `user_data`/Ansible. Le volume est lié à **une zone de disponibilité**: l'instance
    doit être recréée dans la même, avec le même sous-réseau.
  - `terraform destroy` supprime tout ce que Terraform gère, volume compris. Trois façons de le garder: (1)
    `lifecycle { prevent_destroy = true }` (le `destroy` échoue, sauf si l'on retire le volume de l'état par
    `terraform state rm`); (2) un module ou une racine Terraform à part, jamais détruit; (3) `delete_on_termination =
    false` sur un volume attaché, qui devient orphelin hors de l'état (à éviter: il reste facturé sans être suivi).
  - Complément utile: snapshots automatiques (AWS Data Lifecycle Manager), pour ne pas dépendre du seul `pg_dump`.
  - Avis: **ne pas le faire pour des essais détruits à chaque fois** (coût continu et état qui peut diverger de la
    configuration). Les sauvegardes S3 couvrent le besoin: `microcrm.sh` fait `pg_dump` et `pg_restore` (test de
    restauration fait), il suffit de redéployer et de restaurer la dernière sauvegarde. Le volume séparé ne vaut que
    pour un **déploiement durable**, où il évite de perdre la base si l'on recrée l'instance (changement d'AMI).
  - Rappel: le bucket S3 versionné doit être vidé avant le `destroy` (voir `docs/AWS.md`).
  - Décision attendue: déploiement durable ou non. Sinon, rien à faire.
- [ ] cloud: ELK sur AWS et Kubernetes managé, question de l'utilisateur le 01/12. Il faudrait **une machine d'au
  moins 8 Gio** (3,6 à 3,9 Gio mesurés, plafonds 5,25 Gio). Un plan de contrôle Kubernetes ne se gère pas soi-même
  dans le cloud: on prend le service managé (EKS), dont le plan de contrôle est déjà réparti sur plusieurs zones et
  facturé à part (environ 0,10 USD/h d'après ma mémoire, **à vérifier** sur la grille d'AWS), plus les nœuds de
  calcul. Ne pas confondre les « 3 nœuds maîtres » du plan de contrôle (fournis par le service) et les 3 nœuds
  Elasticsearch éligibles maître, utiles pour le quorum d'une pile de production. Recommandation: ne pas viser un
  cluster pour la démonstration (crédits de la formule gratuite: 137 USD au 01/12); ELK à un seul nœud sur une instance
  EC2 dédiée, ou un cluster seulement si le mentor l'exige.
- [ ] back (à vérifier, non testé): `Organization.persons` est en `CascadeType.ALL`; d'après le code, supprimer
  une organisation pourrait supprimer ses personnes. Écrire d'abord un test qui le montre
- [ ] ci: mettre en cache les couches Docker d'un run à l'autre. Gain attendu faible depuis la PR #59: le job
  `images` reprend les produits des tests sans recompiler (32 s, dont 15 s de construction, run 46081585709). Les
  jobs de tests compilent dans le Dockerfile: c'est là qu'un cache serait à mesurer. Autre piste à essayer: prêter
  le cache Gradle du runner à `docker build` en lecture seule (`GRADLE_RO_DEP_CACHE`)
- [ ] ci (priorité accélération, en attente de décision: ordre du schéma): ne plus faire attendre `images` après les
  jobs Sonar (les ajouter aux `needs` de `candidate`); gain estimé d'environ 70 s sur les PR et `main`
- [ ] cd: la livraison manuelle avec `publish` reconstruit et publie avant tout staging, sans pré-version ni
  empreintes: à aligner sur la règle « staging d'abord », ou à limiter au redéploiement d'une version existante
- [ ] cd: nettoyer les étiquettes `candidate-*` sur GHCR; empêcher de promouvoir une pré-version plus ancienne que la
  version en production
- [ ] back: `spring.jpa.open-in-view` est actif par défaut (avertissement au démarrage); à désactiver après
  vérification des accès paresseux de Spring Data REST
- [ ] front: passer les composants en `ChangeDetectionStrategy.OnPush` (règle ESLint
  `prefer-on-push-component-change-detection` désactivée): les composants changent leur état après des promesses
  et comptent sur la détection par défaut; à faire avec des signaux, composant par composant
- [ ] ci (en attente de décision: vitesse ou ordre du schéma): le job `lint` précède les tests, comme sur le
  schéma; chaque run réussi attend sa durée. Le lancer en parallèle des tests (les builds attendant les deux)
  raccourcirait le chemin
- [ ] ci: ajouter le cache npm (`cache:` de `setup-node`; le cache Gradle est fait, cf. « Fait »). Priorité
  accélération, gain attendu faible: `npm ci` prend 4 à 8 s par job
  - Pré-requis: mesurer les durées de run sans cache (`gh run view`), puis avec cache.
  - Mesure sans cache (premier run, 18/11/2026): test-back ~48 s, test-front ~59 s, build-front ~45 s,
    build-back ~45 s, soit environ 2 min au total.
  - Justification: gain non démontré, retiré du premier workflow.

### Résoudre les CVE (en particulier les critiques) en mettant à jour les briques obsolètes

Constat sur l'état initial (tag `v0.0.1`, analyse du 18/11/2026, dates de fin de support d'après endoflife.date):
`npm install` du front signale 90 vulnérabilités (7 low, 27 moderate, 51 high, 5 critical),
cf. `docs/logbook/0.0.1-initial-state/front.log`. Les 8 vulnérabilités des dépendances de production
viennent d'Angular et ne se corrigent qu'avec Angular 22. Les 5 critiques sont transitives
(`piscina`, `tar`, `proxy-addr`, `shell-quote`, `websocket-driver`): `piscina` et `tar` disparaissent avec
`@angular-devkit/build-angular` et `@angular/cli` récents, les trois autres se corrigent sans montée majeure.

Critère de choix des versions: version LTS quand elle existe, et fin de support postérieure à 05/2027.

| Brique | Actuelle (fin de support) | Cible (fin de support) |
|---|---|---|
| Angular | 17.3 (15/05/2025, dépassée) | 22 (30/06/2028) |
| Spring Boot | 3.2.5 (31/12/2024, dépassée) | 4.1.x (31/07/2027) |
| Alpine | 3.19 (01/11/2025, dépassée) | 3.24 (01/06/2028) |
| Node.js | 20 (30/04/2026, dépassée) | 24 LTS (30/04/2028) |
| Java | 17 pour compiler, 21 dans l'image | 21 LTS (31/12/2029) partout |
| Gradle | 8.7 | 9.x, dernière mineure (pas de LTS ni de date de support, cf. ci-dessous) |

Gradle n'a pas de LTS (vérifié sur la politique officielle, docs.gradle.org, feature_lifecycle, et sur
endoflife.date). Seule la dernière mineure de la dernière majeure est pleinement supportée (9.9.1 au
18/11/2026). La majeure précédente (8.14.x) ne reçoit plus que les correctifs critiques et de sécurité,
jusqu'à la sortie de la majeure suivante, sans date publiée. Le critère « fin de support après 05/2027 »
ne peut donc pas être garanti pour Gradle: on vise la dernière mineure de la 9.x et on met à jour le
wrapper (`./gradlew wrapper --gradle-version <x>`) à chaque nouvelle mineure.

Les cibles Spring Boot 4.1 et Angular 22 dépassent 05/2027 de peu pour Spring Boot (07/2027): réévaluer
la cible au moment de la migration si une version plus récente est sortie.

- [ ] back: vérifier la maintenance de `ro.polak:spring-boot-data-fixtures:0.2.0`
  - Fonctionne avec Spring Boot 4.1.2 (jeu de données de démonstration chargé), mais l'état de maintenance de
    la bibliothèque n'a pas été vérifié: la remplacer si elle est abandonnée.
- [ ] ci: améliorer la précision de l'analyse Java de Sonar (`sonar.java.libraries`)
  - Constat: le scan signale `Missing 'sonar.java.libraries'` et des types non résolus, car le scanner générique
    (choisi pour garder un seul projet Sonar) ne connaît pas le classpath Gradle, contrairement au plugin
    `org.sonarqube`.
  - Piste: une tâche Gradle qui écrit le classpath de compilation, passé au scan via `-Dsonar.java.libraries=...`.
  - À faire après la migration de Spring Boot (le classpath change), et à comparer au nombre d'issues Java actuel.
- [ ] sécurité: CORS n'est pas un contrôle d'accès, protéger l'API (portée et solution non décidées)
  - Constat (26/11): aucune dépendance ni configuration de sécurité dans le back. Spring Data REST expose les
    personnes et les organisations (`PersonRepository`, `OrganizationRepository`), lecture et écriture, sur le port
    8080, que le README publie avec `docker run -p 8080:8080`. Les données comprennent des informations
    personnelles (dont l'email).
  - La restriction des origines (cf. « Fait ») ne concerne que les navigateurs: elle empêche une page d'une autre
    origine de lire les réponses de l'API ou d'envoyer les requêtes soumises au preflight. `curl`, un script ou un
    autre serveur ne sont pas concernés.
  - **Décidé (03/12) : solution 2 ci-dessous, planifiée mais non développée.** Écartées : un mot de passe au proxy
    (`basic_auth` de Caddy : secret partagé, aucun utilisateur) et un fournisseur d'identité OIDC (un service de plus
    à exploiter, disproportionné ici).
  - Une correction devra avoir des tests qui échouent d'abord (requête sans identification refusée).

### Plan : authentification par Spring Security avec session (non développé)

Cible : un ou quelques comptes, page de connexion, cookie de session. Toute l'API est refusée sans identification,
**lectures comprises** (données personnelles), sauf les sondes `actuator/health`. Estimation : 2 à 4 jours, non
mesurée. Pas de rôles au départ.

Une branche et une PR par étape ; la protection n'est activée qu'à l'étape 4, pour que `main` reste utilisable.

1. **Back, désactivé par défaut** (`back/`) : `spring-boot-starter-security` (et `-test`), verrou Gradle ; propriété
   `app.security.enabled=false` ; comptes lus d'un secret (empreinte bcrypt, jamais de mot de passe dans Git) ;
   connexion, déconnexion, « qui suis-je » ; 401 sans redirection ; protection CSRF lisible par Angular (cookie
   `XSRF-TOKEN`) ; cookie `HttpOnly`, `SameSite=Strict`, `Secure` hors dev. Tests, protection activée : anonyme → 401,
   écriture sans jeton CSRF → 403, connecté → 200, santé → 200.
2. **Sessions partagées** : Spring Session JDBC, table ajoutée par une migration Flyway (`V2__`). Sans cela, avec deux
   instances du back, l'utilisateur est déconnecté au hasard. Test : session ouverte sur une instance, lue par l'autre.
3. **Front** : page de connexion, déconnexion, garde sur les trois routes, intercepteur (401 → connexion), envoi des
   cookies et du jeton CSRF. En développement, le front (4200) et le back (8080) sont sur des origines différentes :
   préférer un proxy du serveur Angular vers `/api` à l'assouplissement de CORS. Tests Vitest et Playwright.
4. **Secret et activation** (`deploy/`) : même chemin que le mot de passe de la base (`scripts/compose.sh`, secrets
   Compose, Secret Kubernetes par Terraform, `user_data.sh.tftpl`, rôle Ansible). Activer en staging et production.
5. **Adapter les appels à l'API** : test de fumée, bout en bout, charge k6, `elk_traffic.py`, `elk_check.py`,
   `elk_sizing.py`, `check_logs.sh`, `test_replicas.sh`, `test_recovery.sh`, `scripts/ci/dev-run.sh` et `dev-app.sh`.
   À faire dans la même PR que l'activation, sinon la CI échoue.
6. **Avant toute mise en ligne** : HTTPS obligatoire, limitation des tentatives de connexion, journalisation des
   échecs sans adresse électronique en clair ; mettre à jour `docs/SECURITE.md`, les livrables et la fiche
   `environnements-orion`.

Critères de fin : aucune donnée lisible ni modifiable sans connexion, en direct sur le back comme par le proxy ;
connexion conservée pendant une mise à jour progressive ; CI et staging verts ; aucun secret dans Git ni les journaux.

À trancher avant l'étape 1 : le nombre de comptes et qui les crée ; la durée d'une session.

## Fait

- [x] ci: contrôle hebdomadaire des scripts développeur (`dev-scripts.yml`, branche `ci/dev-scripts-weekly`, 28/11):
  `deps.sh`, `app.sh`, `run_*.sh` et les scripts Helm réellement exécutés. Essai sur des runners GitHub: les quatre
  jobs échouent avec une panne introduite chacun (run 46160823029) et réussissent sans (run 46161104615)
- [x] ci: un job rejouable porte le nom de son script (`scripts/ci/<job>.sh`), lancé par la CI et par
  `ci_local.sh` (branche `ci/scripts-par-job`, 28/11). Correspondance vérifiée par `scripts/test_ci_scripts.py`
- [x] outillage: scripts pour tester la CI à la main (`ci_local.sh`, lancement manuel) et pour utiliser l'application
  et l'infrastructure (`app.sh`, `run_*.sh`, Helm sur minikube), ShellCheck dans la CI (27/11). Helm sur minikube
  validé sur un runner GitHub (run 46070319151)
- [x] docs: schéma du pipeline (`.drawio` et `.png`, rendu par `docs/livrables/render_schema.py`) et livrables à
  jour au 27/11, après les PR #59 à #62 (travail commencé par une autre session, repris et complété)
- [x] cd: promotion, retour arrière de production et de staging essayés (27/11). `v0.2.4` promue (run
  46061528997); retour arrière entre `0.2.4` et `0.2.2` et secours en production (run 46061833182); staging éprouvé
  par la CI. Détail: `docs/DEPLOIEMENT.md`, §4 et §6
- [x] ci: jobs `build-front` et `build-back` supprimés; Checkstyle et SpotBugs dans `test-back` (`check --continue`),
  résultats importés dans Sonar (branche `ci/qualite-dans-les-tests`, 27/11). 
- [x] docker/ci: suppression de la cible `standalone`; images construites à partir des artefacts des jobs de tests
  (branche `ci/images-depuis-artefacts`, 27/11)
  - `test-front` et `test-back` testent dans l'étape de compilation du Dockerfile (`ci_test.sh`); `images` reprend
    leurs produits par `--build-context` (`build_images.sh`). Vérifié en local: JAR et front identiques à ceux
    extraits de l'étape testée, aucune compilation; sans artefact, le Dockerfile compile. **Pas encore vérifié sur
    GitHub.**
- [x] outillage: `run_back.sh`, `run_front.sh`, `run_all.sh` (ports et réglages des conteneurs), essayés avec de
  vrais conteneurs en HTTP et en HTTPS
- [x] docker: remplacement de Caddy par nginx étudié puis abandonné (décision de l'utilisateur, 27/11). Caddy est
  conservé; justification à rédiger (cf. « À faire »)
- [x] ci/cd: staging avant la release et même binaires en production (branche `ci/staging-release`, 27/11)
  - Un seul job `images`; `standalone` réutilise les étapes compilées et son démarrage est testé; `bootJar` dans le
    Dockerfile.
  - Jobs `candidate`, `staging`, `release` (pré-version) et workflow `promote.yml`; images désignées par empreinte.
  - Staging identique à la production (Helm, Terraform, Compose), contrôlé par `scripts/check_parity.sh`.
  - Essayé en local sur un cluster jetable: dev, staging (secours compris) et production avec les mêmes empreintes.
    Depuis: `candidate`, `release` (`v0.2.3`, `v0.2.4`) et `promote.yml` (`v0.2.4`) ont réussi sur GitHub (27/11).

- [x] docs: audit et état des lieux de la nuit (à écrire vers 04h00 le 27/11, tenu à jour jusqu'à la fin)
  - `docs/AUDIT-2026-11-27.md`: preuves par case du schéma, PR, effets visibles, défauts et erreurs, décisions prises
    et en attente, durées, sécurité, points non vérifiés.
- [x] docs: `README.md` périmé (Spring Boot 3, Angular 17, OpenJDK 17, `npx @angular/cli serve`, GitLab CI)
  - Réécrit le 27/11: versions réelles, démarrage, Compose, tests, pipeline, images.
- [x] docs: documentation CI/CD et déploiement à jour, schéma à jour
  - `docs/DEPLOIEMENT.md`, `docs/TESTS.md`, `docs/SECURITE.md`, `deploy/terraform/README.md`, livrables 01 et 02
    (état au 27/11), schéma, `README.md`, `CLAUDE.md`.
- [x] docs: fiches et flashcards sur le projet, dont les processus CI et CD (`learning/`)
  - Cinq fiches et leurs cartes (processus CI/CD, conteneurs, Kubernetes-Helm-Terraform, qualité et sécurité, tests),
    PDF et CSV Anki générés; pense-bête existant mis à jour (il indiquait que seul Docker était utilisé). 85 cartes au
    total.
- [x] front: défauts d'affichage et de navigation relevés pendant le lot des promesses (26-27/11)
  - Plus de « liste vide » après un chargement en échec, plus de titre au nom vide, lien « Create one » des
    organisations corrigé, bouton « + » actif au clavier (PR du lint). Chaque correctif a un test qui échouait sur
    l'ancien code. Reste le message du téléphone (entrée « À faire »).
- [x] cd: essayer une fois le workflow « Livraison manuelle de secours » (sans `publish` sur une version existante)
  - Fait le 27/11 sans publication (run 45922352264, 394 s): v0.2.0 relue depuis GHCR, trois environnements
    déployés, secours éprouvés, notification. L'option `publish` n'a pas été essayée (elle publie une version).
- [x] tests: compléter les tests unitaires, fonctionnels et de bout en bout
  - Back: 6 scénarios fonctionnels sur un port réel (`ApiScenarioTests`). Front: 6 tests d'états d'affichage. Bout en
    bout: 5 parcours Playwright dans Chromium contre l'application construite (job `e2e`, préalable à la release et
    au déploiement). Stratégie: `docs/TESTS.md`. Couverture: front 100 % des lignes et 92,7 % des branches (Vitest).
  - Les seuils de couverture à 80 % étaient déjà atteints et bloquants (PR #42, autre session).
- [x] ci: éviter que le scan Sonar télécharge la distribution Gradle (étape « Detecting build system
  information », 27 à 38 s mesurées sur les runs à un seul scan après la PR #19, contre 8 s avant). À remesurer
  avec les trois scans parallèles (PR #33) avant de corriger
  - Cache de `~/.gradle/wrapper/dists` dans `sonar-back` (38 s de téléchargement sur 91 s, run 45921077822).
    Gain à mesurer sur les runs suivants (le premier remplit le cache).
  - Même PR: pod de sauvegarde supprimé sans attendre 30 s (12 s au lieu de 39 s par sauvegarde en local), délai du
    scénario « version qui ne démarre pas » ramené à 60 s, et `deploy-demo` limité aux PR et à `main`.
- [x] cd: livraison manuelle de secours
  - Workflow « Livraison manuelle de secours » (construction, scan et publication facultatifs, puis déploiement), et
    scripts utilisables depuis un poste (`publish_images.sh`, `deploy.sh`). **Le workflow n'a pas été lancé**: il
    publie des images, à essayer à la première occasion (entrée « À faire »).
- [x] cd: retour arrière automatique (`helm rollback`) et sauvegarde des données
  - Annulation par Helm si les pods ne sont pas prêts, `helm rollback` si le test de santé échoue, sauvegarde et
    restauration à froid. Éprouvés à chaque run sur staging (`scripts/test_recovery.sh`).
- [x] cd: déploiement de démonstration, test de santé HTTP, notification du résultat
  - Job `deploy-demo`: dev, staging et production déployés avec Terraform et Helm sur un cluster kind jetable, test de
    santé de chacun; après une release, images relues depuis GHCR. Job `notify`: résumé du run, commentaire du commit
    sur `main`, webhook si `NOTIFY_WEBHOOK_URL` existe. Limite: pas d'environnement permanent (en attente de
    décision: hébergement).
- [x] ci: release sur `main` (version SemVer et tag, images publiées sur GHCR, notes de release)
  - Job `release`: version SemVer calculée par `scripts/release.py` (13 tests), images testées et scannées
    publiées sur GHCR (`scripts/publish_images.sh`, refuse d'écraser une version; un premier essai local a montré
    que le contrôle laissait passer la republication, corrigé), release GitHub avec tag, notes et paquet du chart.
- [x] cd: Terraform, découpé en modules et en environnements
  - `deploy/terraform/`: modules `platform` (espace de noms « restricted », quota, valeurs par défaut; testé avec un
    fournisseur simulé) et `microcrm` (release Helm), un dossier et un état par environnement, fournisseurs
    verrouillés. CI (`infra-check`): format, validation des trois environnements, tests. `apply` vérifié sur minikube.
    Aucune ressource payante n'est créée: Terraform suppose un cluster existant.
- [x] cd: charts Helm avec des valeurs par environnement (dev, staging, production)
  - Chart `deploy/helm/microcrm` avec `values-dev`, `values-staging` et `values-production`; pods sans root,
    lecture seule, compatibles « restricted »; back limité à une instance (le chart refuse davantage). Vérifié en
    CI (`infra-check`) et sur minikube. Défaut trouvé par le test de santé et corrigé: derrière le proxy, une
    écriture de la même origine était refusée (403) dès que l'adresse différait de celle configurée.
- [x] sécurité: auditer les dépendances du back et les images Docker, puis scanner dans la CI (cf. l'entrée
  « auditer le back et les images » plus bas)
  - Audit du 26/11 au soir: 0 vulnérabilité (verrous npm et Gradle, trois images), 0 secret, 0 erreur de
    configuration du Dockerfile. Détail: `docs/SECURITE.md`.
- [x] ci/sécurité: scan Trivy (images, Dockerfile, dépendances), avec un scan hebdomadaire
  - Job `scan` (dépôt et trois images, bloquant sur critique ou haute avec correctif), rescan le lundi (workflow
    « Scan de sécurité »), `scripts/trivy.sh`. Image officielle 0.76.2 par digest, sans action Trivy (compromission
    de mars 2026). Le script échoue bien sur un verrou de test vulnérable.
- [x] ci: construction des images Docker dans la CI
  - Jobs `images` (front, back, standalone, transmises par artefact) et `compose-test` (les trois environnements).
- [x] docker: images prêtes au déploiement (sonde de santé, adresse de l'API réglable) et Docker Compose
  (dev, staging, production)
  - Sondes de santé (Actuator, seul `health` exposé; `/healthz` côté front), adresse de l'API réglable au
    démarrage (`/config.js`), proxy `/api` dans Caddy, données en fichier possible (`/data`). Compose: socle et un
    fichier par environnement (`deploy/compose/`, `scripts/compose.sh`), test de déploiement `scripts/smoke_test.sh`.
    Les trois environnements vérifiés en local (données conservées après recréation en staging, 403 sur une origine
    étrangère, écriture en HTTPS en production). Défaut trouvé par ce test et corrigé: les volumes de Caddy
    appartenaient à root. Documentation: `docs/DEPLOIEMENT.md`.
- [x] ci: stage lint (ESLint pour le front, hadolint pour les Dockerfile)
  - Job `lint` avant les tests: hadolint (image 2.15.1 épinglée par digest) et ESLint (10.15, angular-eslint 22.8,
    typescript-eslint 8.73, `no-floating-promises`), zéro avertissement toléré. 23 écarts ESLint et 10 remarques
    hadolint corrigés: `inject()`, types HAL, `USER` numérique, paquets Alpine épinglés à la mineure.
  - Défaut corrigé au passage: sur la page d'une personne, le clic était sur le texte du bouton « + » et non sur le
    bouton (clavier sans effet, bouton sans `type`). Test qui échoue sans le correctif.
- [x] back: corriger les 2 code smells `java:S6813` (injection par champ, `InitialDataFixture.java` lignes 14 et 17)
  - Fait le 26/11: injection par constructeur dans `InitialDataFixture`.
- [x] ci/back: ajouter Checkstyle et SpotBugs au build Gradle (décision du 26/11)
  - Checkstyle 14.4.0 (règles ciblées, `back/config/checkstyle/`) et SpotBugs (plugin 6.5.13), bloquants avec zéro
    écart, lancés par `./gradlew build`. Premiers résultats: 26 écarts Checkstyle (tabulations, import inutilisé, fin
    de fichier, noms de test `whenX_thenY`, convention autorisée dans la règle) et 8 `EI_EXPOSE_REP` SpotBugs:
    dates et tableau CORS corrigés par des copies (test qui échoue sans elles), liste JPA et bean injecté exclus avec
    justification (`back/config/spotbugs/exclude.xml`). Choix « bloquant » fait pendant le mandat de nuit,
    réversible (`ignoreFailures`).
- [x] ci: seuils de couverture en mode bloquant, par une PR dédiée (26/11)
  - `COVERAGE_BLOCKING: "true"` dans le job `coverage`. Les 4 taux sont bloquants: tout le code et code nouveau, pour
    le front et le back. Au passage: front 97,5 % (242/248), back 93,9 % (77/82).
  - Vérifié en local sur de vrais rapports avec `--blocking`: code de sortie 0 au seuil de 80 %, 1 avec
    `--threshold 99`.
  - Commentaire périmé de `ci.yml` corrigé (il parlait encore d'un seul gate Sonar commun aux deux parties).
  - Les Quality Gates Sonar (un par projet) ne sont pas concernés (`sonar.qualitygate.wait`, protection de `main`:
    non décidés). `main` n'étant pas protégée, un job en échec n'empêche pas à lui seul une fusion.
- [x] ci: nom des projets Sonar et export d'un jalon en une commande (26/11)
  - `sonar.projectName` dans les trois `sonar-project.properties`: sans lui, le scanner reprenait le nom du projet
    Gradle et npm, et le front et le back s'affichaient tous deux « microcrm ».
  - `scripts/sonar-export-release.sh <tag>`: exporte les trois projets sous `docs/quality/<tag>/<partie>/`. Il
    refuse d'écrire si la dernière analyse de `main` ne porte pas sur le commit du tag (Sonar ne garde que l'état
    courant): créer le tag, attendre la CI de `main`, puis lancer (`-f` pour forcer). Essayé avec un tag local
    temporaire sur `main`, avec `v0.0.2` (refus attendu) et avec `-f`.
- [x] ci: trois projets Sonar (`_front`, `_back`, `_infra`) et trois scans en parallèle (PR #33, fusionnée le 26/11)
  - Demande de l'utilisateur: un Quality Gate par partie. Un gate par projet Sonar: `infra` regroupe le Dockerfile, les
    workflows et les scripts (pas de couverture mesurée). Un `sonar-project.properties` par dossier de base (`front/`,
    `back/`, racine). Les chemins lcov du front n'ont plus besoin d'être réécrits. L'ancien projet
    `denoyela-4913_dev-project-06-orion` n'est plus analysé (conservé comme référence des clichés `docs/quality/`).
  - Mesuré (run 45880516355 sur `main`): run 131 s (181 s avec un seul scan, 127 s à `v0.0.2`); scans front 48 s, back
    62 s, infra 50 s (un seul scan: 104 s). Quality Gate de la PR: OK pour les trois projets.
  - `main` après la PR: front 993 lignes, 78,2 % de couverture, 0 issue; back 220 lignes, 93,9 %, 2 code smells; infra
    483 lignes (docker 32, py 124, shell 104, yaml 223), 0 issue. Le statut du gate sur la branche `main` n'est pas
    encore affiché par l'API (à revérifier après une seconde analyse).
  - Le jeton `SONAR_TOKEN` existant a suffi pour les trois projets.
  - `docs/` est exclu du projet infra (exports JSON, pas du code): `docs/quality/` n'est plus analysé (9 lignes avant).
- [x] ci: workflow GitHub Actions équivalent à `.gitlab-ci.yml` (PR #1)
- [x] ci: vulnérabilités Sonar du workflow corrigées (`S6505`, `S8543`): Angular CLI lancé depuis le lockfile
  (`npm test`, `npm run build`) au lieu de `npx @angular/cli`, et `npm ci --ignore-scripts`
- [x] ci: actions GitHub épinglées par SHA avec la version en commentaire (`checkout` v7.0.1, `setup-node` v7.1.0,
  `setup-java` v6.3.0, ce qui supprime les avertissements Node 20), runner `ubuntu-26.04` à la place de
  `ubuntu-latest`, et Dependabot pour les actions GitHub (`.github/dependabot.yml`)
- [x] ci: analyse SonarQube lancée depuis la CI (`sonarqube-scan-action` v8.5.0, un seul projet) à la place de
  l'analyse automatique, avec la couverture de tests (JaCoCo pour le back, lcov pour le front). Le job `sonar` ne
  tourne que sur les PR (hors forks) et sur `main`; organisation et clé du projet déduites du contexte GitHub
- [x] docker: images du `Dockerfile` épinglées par version et digest, version en commentaire (`node:24-slim`,
  `gradle:8.7-jdk17`, `alpine:3.19`), `npm ci --ignore-scripts` et `npm run build` à la place de `npx`
  (Sonar `S6505`, `S8543`), `as` → `AS`, et Dependabot pour Docker limité aux correctifs et digests.
  Vérifié par un build des 3 cibles et un test de démarrage (front HTTPS, repli SPA, gzip, API back)
- [x] qualité: cliché SonarQube de l'état initial dans `docs/quality/0.0.1-initial-state/`
  (35 issues, 262 risques de dépendances) et script `scripts/sonar-export.sh`
- [x] état initial: logbooks dans `docs/logbook/0.0.1-initial-state/` et tag `v0.0.1`
- [x] front: Bulma servi depuis npm au lieu du CDN (`S5725`). Version exacte `1.0.0` (la même, rendu identique,
  comparé à la version initiale). Bulma est compilé en modulaire (`front/src/bulma.scss`: seuls les modules
  utilisés, dont `themes` indispensable pour les variables CSS): 434 kB au lieu de 647 kB pour le CSS complet.
  Le budget Angular `maximumWarning` passe de 500 kB à 800 kB, car le CSS est maintenant dans le bundle
  (total initial en production: 745 kB). Pistes non faites: retirer le thème sombre (environ 100 kB, mais change le
  rendu en mode sombre), monter Bulma de version avec la migration Angular
- [x] versions: montée de toutes les briques obsolètes (branche `chore/upgrade-versions`, un commit par étape,
  tests et build verts à chaque étape)
  - Back: Spring Boot 3.2.5 → 3.5.16 → 4.0.9 → 4.1.2, Gradle 8.7 → 9.9.1, Java 17 → 21 (`sourceCompatibility`).
    Spring Boot 4 découpe ses modules de test: ajout de `spring-boot-starter-data-jpa-test` et nouveaux packages
    de `@DataJpaTest` et `TestEntityManager`. Vérifié sur le jar: API `/organizations` et `/persons`, CORS.
  - Front: Angular 17 → 18 → 19 → 20 → 21 → 22, TypeScript 5.4 → 6.0, zone.js 0.15, avec les migrations
    officielles de `ng update` à chaque étape. `npm audit`: 0 vulnérabilité (90 dans l'état initial, dont 5
    critiques). Budget Angular `maximumWarning` à 850 kB (804 kB en production).
  - Docker: Alpine 3.19 → 3.24, `gradle:9.9.1-jdk21`, `EXPOSE 8080` du stage `back`; les trois cibles se
    construisent et l'image `standalone` sert l'API et le front (HTTPS, gzip, repli SPA).
  - CI: Node 20 → 24 et Java 17 → 21 dans le workflow.
- [x] back: dépendances Gradle verrouillées (`S8569`): `dependencyLocking { lockAllConfigurations(); lockMode = STRICT }`
  dans `back/build.gradle` et `back/gradle.lockfile` versionné (134 lignes). Vérifié: le build passe, échoue si
  une version du fichier est modifiée, et le build Docker du back (`COPY ./back`) fonctionne. Mise à jour voulue
  d'une dépendance: `./gradlew dependencies --write-locks` puis commiter le fichier. Dependabot n'est pas
  activé pour Gradle: les mises à jour du back restent manuelles
- [x] docker: images exécutées en utilisateur non privilégié (`S6471`). Utilisateur `app` (uid 10001) dans les trois
  stages, `USER app`. Caddy garde les ports 80 et 443 (donc README et `docker run` inchangés) grâce à
  `setcap cap_net_bind_service=+ep` sur son binaire; le choix d'un port élevé aurait imposé de changer la
  redirection HTTP→HTTPS. `supervisord`: socket, journal et PID déplacés dans `/tmp` (non-root ne peut pas écrire
  dans `/var/run`). `skip_install_trust` dans le `Caddyfile`: sans root, Caddy ne peut pas installer son autorité
  interne dans le magasin système (erreur au démarrage, sans intérêt dans un conteneur). Vérifié sur les trois
  cibles: processus en uid 10001, ports 80/443, redirection 308, gzip, repli SPA, API sur 8080, journaux sans erreur.
  Limite: la capacité est ignorée avec `no-new-privileges` ou si `NET_BIND_SERVICE` est retirée du conteneur
- [x] front/back: bug fonctionnel, l'ajout d'une organisation à une personne ne mettait pas à jour la liste de l'organisation.
  La piste du backlog (promesse non attendue) était vraie mais incomplète. Reproduit sur l'API: (1) l'ajout utilisait
  `PUT` sur `/organizations/{id}/persons`, qui REMPLACE toute la liste (les autres personnes étaient retirées),
  il faut `POST`; (2) le retrait appelait `DELETE /persons/{id}/organizations/{org}`, qui répond 204 mais ne retire
  rien (`Person.organizations` est le côté inverse, `mappedBy`), il faut `DELETE /organizations/{org}/persons/{id}`;
  (3) `addSelectedOrganization` et `removeOrganization` n'attendaient pas la fin de l'appel avant `refresh()`;
  (4) vu à la validation visuelle: le tableau de la page personne parcourait `organizations` (toutes) au lieu de
  `person.organizations`, ce qui masquait les ajouts et retraits (corrigé, avec un test).
  Corrigé dans `organization.service.ts` et `person-details.component.ts`, avec 4 tests qui échouent sur l'ancien code
- [x] front/back: bug fonctionnel, le format du champ email n'était pas vérifié. Front: l'attribut `email` manquait sur
  l'`<input>` (le message d'erreur existait mais le validateur n'était pas actif). Back: `@Email` sur
  `Person.email` et `spring-boot-starter-validation`; le validateur est branché sur les événements `beforeCreate` et
  `beforeSave` de Spring Data REST, sinon l'API répondait 500 au lieu de 400 pour une valeur invalide. Un email vide
  reste accepté (champ facultatif). Tests: 3 côté front, 3 côté back (dont un test HTTP qui échoue sans la
  configuration). Test manuel de l'API: invalide 400 avec le détail, valide 201, vide 201
- [x] ci: le job `sonar` ne relance plus les tests, il récupère la couverture et les classes Java des jobs de tests
  par artefacts (PR #19). Il garde `npm ci` (types lus par l'analyse TypeScript) et n'utilise plus `setup-java`.
  Mêmes mesures Sonar sur PR qu'avant (191 lignes à couvrir, 93 non couvertes, couverture 48,2 %). Durée sur un
  run de PR: 201 s (run 45772862781) contre 246 s et 280 s avec l'ancien pipeline (runs 45719775318 et
  45771763791), `sonar` 91 s contre 132 s et 168 s. Un seul run mesuré, et la durée varie d'un run à l'autre.
  `build-back` (`./gradlew build`) relance les tests du back: conservé (décision du 26/11, cf. « ajouter Checkstyle
  et SpotBugs »). `./gradlew assemble` a été essayé en local, sans commit: plus court (environ 1 s contre 8 s,
  daemon déjà démarré), mais il ne lance pas `check`
- [x] ci: cache Gradle de `setup-java` dans `test-back` et `build-back` (PR #21). Fichiers de la clé listés (le choix
  par défaut ignore `gradle.lockfile`), cache du JDK désactivé. Commande Gradle sans cache sur 7 runs: 34 à 55 s
  (`test-back`) et 41 à 54 s (`build-back`); avec cache restauré dans `build-back`: 28 s et 30 s (runs 45806595627
  et 45807484510). Durée totale du premier run de `main` avec cache: 201 s (200 s au run précédent)
- [x] back: CORS limité aux origines du front (`java:S5122` ×3). Une seule configuration (plus de `@CrossOrigin`),
  origines dans `app.cors.allowed-origins` (`APP_CORS_ALLOWED_ORIGINS`), par défaut `http://localhost:4200` et
  `https://localhost`. `PUT` ajouté aux méthodes: le front l'utilise et il ne passait que grâce à `@CrossOrigin`.
  Tests `CorsTests`; vérifié sur le jar avec curl. Limite: CORS n'est pas un contrôle d'accès, l'API n'a pas
  d'authentification. Une autre adresse du front (ex. `http://127.0.0.1:4200`, autre port) doit être déclarée
- [x] front: promesses non gérées (`typescript:S9383`). Dans les trois composants, chaque échec affiche un message
  (`role="alert"`, module Bulma `notification`) et écrit sa cause dans la console: ni `void` ni `.catch` vide. Les
  ajouts et retraits d'organisation, appelés par le template et non signalés par Sonar, sont traités aussi. Quand
  l'action réussit mais pas la navigation ou le rechargement, le message le dit. Tests
  `error-handling.spec.ts`: les 18 tests d'erreur échouent sur l'ancien code; 36 tests sur 36 ensuite. Bundle de
  production 814 kB. Vérifié dans Chromium sans interface, back arrêté, pour les erreurs de chargement seulement
- [x] front: Karma (déprécié) remplacé par Vitest 5 avec `jsdom`, et builders `@angular-devkit/build-angular`
  migrés vers `@angular/build`. Justification, coût et vérifications: `docs/KARMA.md`. Pas de LTS pour Vitest:
  même règle que Gradle (dernière mineure, mise à jour régulière). `front/src/test-setup.ts` restaure les espions
  après chaque test. L'asset de test `favicon.ico`, absent, a disparu avec l'ancienne cible `test`
- [x] ci: seuils de couverture à 80 % pour le front et pour le back, sur tout le code et sur le code nouveau (job
  `coverage`, `scripts/coverage_gate.py`, décision du 26/11). Non bloquant jusqu'à ce que front et back
  atteignent 80 %; le passage en bloquant sera une PR dédiée (cf. « À faire »). Même formule que Sonar (lignes et
  branches, sources TypeScript et Java; templates HTML non comptés). Au 26/11: front 78,1 %, back 67,8 %
  (valeurs tronquées). Le Quality Gate Sonar reste inchangé et non bloquant
- [x] sonar: issues de l'état initial traitées, sauf les 2 `java:S6813` apparues ensuite (cf. « À faire »). Référence:
  `docs/quality/sonar-ci-scan-baseline/sonar-main-issues.json` (39 issues). Sur `main` à `9614697`: 0 bug,
  0 vulnérabilité, 0 % de duplication dans les trois projets
  - Lot 1, promesses non gérées: cf. l'entrée « front: promesses non gérées ».
  - Lot 2 (PR #30): `id` et `label for` sur les champs (`Web:InputWithoutLabelCheck`, `Web:S6853`), label et
    `thead` masqués visuellement (`is-sr-only`, `Web:S5256`), `Number.parseInt` (`S7773`), chargement des
    organisations dans `ngOnInit` (`S7059`). Analyse de `main` après la PR (projet unique): 0 bug, 2 code smells,
    couverture 75,6 %, duplication 1,3 %
  - Lot 3, duplication (PR #32): identifiant et horodatages communs dans `AuditedEntity` (`@MappedSuperclass`),
    après des tests de caractérisation des entités et du JSON de l'API (30 tests back verts)
  - Lot 3, couverture (PR #37 et #39): `main.ts`, `app.config.ts` et `app.routes.ts` exclus de la mesure (aucune
    logique propre; même liste dans `angular.json` et `front/sonar-project.properties`, ils restent analysés), puis
    tests des appels HTTP des deux services (50 tests front verts). Couverture du projet front: 79,4 % après les
    exclusions, 97,6 % après les tests
