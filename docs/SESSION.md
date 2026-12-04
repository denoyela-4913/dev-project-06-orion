# État de session

Fichier de passage de relais entre sessions (Claude CLI, Claude dans VS Code). À mettre à jour à la fin de chaque
lot de travail. Les règles de travail sont dans `CLAUDE.md`, les tâches dans `docs/BACKLOG.md`.

**Dernière mise à jour: 04/12/2026**

## 04/12 : `helm-deploy.sh install staging` réparé (branche `ci/helm-sans-terraform`)

Le chart refusait le rendu depuis le passage à 2 instances du back (base désactivée par le script). Réglages réunis dans
`values-sans-terraform.yaml` (une instance), contrôlés par `infra-check` ; textes périmés sur HSQLDB corrigés.
`infra-check` et tests Python réussis sur le poste ; CI de la branche et workflow « Scripts développeur » verts, dont
`dev-helm` (installation, mise à niveau et désinstallation en dev et en staging).

## 04/12 : Quality Gates Sonar bloquants (PR #130, fusionnée)

Décision de l'utilisateur. Les trois scans attendent leur gate ; un échec arrête les images, sur PR comme sur `main`
(donc aussi la publication). Documentation, schéma, fiches et suivi alignés. `main` reste **non protégée**. Non vérifié :
le comportement sur un gate réellement en échec.

## 04/12 au matin : livrables de l'option B (branche `docs/option-b`)

Deux pièces ajoutées à `docs/inputs/` (livrables et soutenance ; conseils de lecture). Fait : « Option B » dans les
titres, `docs/CHOIX_TECHNIQUES.md` (AWS contre Azure, environnements), section conteneurisation du README, captures dans
le plan de CD, rapport et documentation alignés, `docs/livrables/preparer_depot.py` (archive dans `~/orion-depot`),
fiches et audit corrigés. **Ansible réessayé sur une instance AWS vierge** (changed=0), puis tout détruit
(`terraform destroy`, 25 ressources). Commit, PR et fusion demandés par l'utilisateur, qui confirme que GitHub
est acté avec le mentor. Date de démarrage supposée dans l'archive : 112026, **à confirmer**.

## Nuit du 03 au 04/12 : préparation de la soutenance

Demande de l'utilisateur, avec fusion autorisée pour ces travaux (point avec le mentor le 04/12 à 10 h 30) : suivi
(#127), audit ([`soutenance/AUDIT.md`](soutenance/AUDIT.md)), captures de la chaîne, quatre fiches et deux jeux de
cartes `soutenance-*` (essentiel, questions, scénarios, évolutions). **Les scénarios n'ont pas été répétés cette
nuit** ; les corrections proposées par l'audit ne sont **pas** faites (à décider par l'utilisateur).

## 03/12 au soir : organisations d'une personne en une seule sauvegarde (#123)

Signalé par l'utilisateur : impossible d'ajouter une organisation avant la première sauvegarde. « + » et « X » ne
changent désormais que l'écran, « Save » enregistre la personne puis les retraits et les ajouts (nouvelle personne ou
existante ; les champs saisis ne sont plus perdus). 65 tests du front et 6 essais de bout en bout réussis. Publié en
pré-version **v0.12.3**, **pas encore promue** ni déployée sur la production d'essai (v0.12.2).

**Poste :** pendant ces essais (charge élevée), les conteneurs `microcrm-*` et minikube se sont arrêtés, probablement
par un redémarrage de Docker (non vérifié) ; non relancés. Éviter de lancer des constructions lourdes depuis deux
sessions à la fois, et utiliser un dossier de travail (`git worktree`) par session.

## 03/12 : Ansible, commentaires, renommage et ménage

Playbooks et rôles commentés, `site.yml` renommé `application.yml` (#124). Puis retrait de ce qui ne servait pas
(valeurs par défaut des rôles `docker` et `elk`, handler du noyau, `inventory/hosts.yml`) et mise à jour des fiches,
cartes, TD et documents périmés. Pas d'essai sur une machine depuis ces changements. **Reste :** Ansible ne règle pas
`vm.max_map_count` (voir `BACKLOG.md`).

## Suite du 02/12 au matin (mandat étendu jusqu'à 10 h 00)

Décisions de l'utilisateur: exceptions Trivy justifiées pour le module AWS accordées; étapes 3 à 5 du plan PostgreSQL à
faire; essai d'idempotence d'Ansible; création de ressources AWS autorisée, **toujours détruites ensuite par
`terraform destroy`**.

**Fusionnées:** #100 AWS (module Terraform, correctif de premier démarrage, `.trivyignore.yaml` de cinq exceptions
justifiées, utilisées par `scripts/trivy.sh repo`); #101 AWS et Ansible adaptés à PostgreSQL (secret de la base, outil
`microcrm` en `pg_dump`) et cache Gradle de `test-postgres` (429 de Maven Central); #103 étape 3: module Terraform
`database` (StatefulSet, Secret généré par `random_password`, NetworkPolicy), chart branché (`database.enabled`),
`backup.sh` et `restore.sh` en `pg_dump`/`pg_restore`; #104 étapes 4 et 5: 2 instances du back et du front, PDB, arrêt en
douceur, garde-fou des connexions, `scripts/test_replicas.sh`, fiche, cartes, TD ([`base-postgresql-kubernetes-orion`](../learning/fiches/base-postgresql-kubernetes-orion.md)).


**Ansible, essai d'idempotence réel (AWS eu-north-1):** deuxième `ansible-pull` à `changed=0`, application saine, sauvegarde
et restauration `pg_dump` réussies; voir [`ANSIBLE.md`](ANSIBLE.md). **AWS: 25 ressources détruites** (`terraform destroy`,
seau vidé avant car versionné), plus aucune instance ni seau. Le serveur de la veille n'existe donc plus: un nouveau
déploiement repart de zéro (il faut des images à jour: la v0.6.1 de `terraform.tfvars` n'a pas PostgreSQL, prendre la
dernière pré-version).

**Essais Kubernetes (minikube, `scripts/deploy_demo.sh`):** base PostgreSQL, sauvegarde/restauration, annulation et retour
arrière, puis 2 instances: donnée lue 12 fois sur 12, perte d'un pod et mise à jour sans requête échouée (une requête sur
15 échouait avant l'arrêt en douceur). La CI (`staging` sous kind) l'a confirmé sur #103.

**Corrections après ces fusions (02/12, matin):** le job `staging` de `main` échouait sur `test_replicas.sh` (défaut de mon test:
« trop peu de requêtes » sur kind), corrigé par #107; le job `scan` a échoué sur CVE-2026-140044 (BusyBox 1.37.0-r31,
gravité haute), corrigée par #108 (mise à niveau explicite de `busybox`, `busybox-binsh`, `ssl_client` dans les deux
images, à retirer quand l'image de base sera reconstruite). `main` est revenu au vert, pré-version **v0.12.0**
(`b490c97`). #109: piste d'évolution du volume EBS conservé après `destroy` (`BACKLOG.md`, **non réalisée**).
**Mandat de fusion: expiré à 10 h 00.** #109 (docs seulement) a été fusionnée à 11 h 30, soit hors mandat: signalé à
l'utilisateur, qui a ensuite demandé la suite. Depuis, les PR sont ouvertes mais **pas fusionnées sans accord**.

**Ansible sur machine vierge (02/12, midi):** instance AWS sans script de démarrage, `ansible-pull` au commit `1118ef7`: 1ᵉʳ passage
`ok=19 changed=13`, 2ᵉ `changed=0`, pile saine (voir [`ANSIBLE.md`](ANSIBLE.md)); 25 ressources détruites ensuite.

**Tests de charge (02/12 au soir, autorisés par l'utilisateur):** 3 paliers de 2 min sur `minikube` (10, 30, 60
utilisateurs, jusqu'à 577 req/s): 0 % d'échec, p95 de 6 à 7 ms, saturation non atteinte; base vide (limite majeure).
Staging détruit après. Résultats et captures: [`charge/README.md`](charge/README.md).

**Campagne de charge 2 (02/12 au soir):** base remplie (10 000 personnes), paliers complets de 5 min à 60, 75, 90
utilisateurs et paliers interrompus à 110 et 150 par le garde-fou du poste (jusqu'à 1 454 req/s): 0 % d'échec, p95 ≤ 7 ms,
application non saturée. La requête CPU du back (250m) est trop basse pour un HPA. Détails: [`charge/README.md`](charge/README.md).

**Chauffe du back mesurée (03/12):** environ 2 cœurs par instance pendant 10 s, palier (300-330m) après environ une
minute; `scripts/mesurer_chauffe.sh`, résultats dans [`charge/README.md`](charge/README.md).

**Reste:** HPA (relever la requête CPU ou la cible d'abord); point de rupture à chercher avec un injecteur séparé; état Terraform distant et chiffré (le mot de passe de la base y est); essai
d'Ansible `elk.yml`; `deploy.yml`, `restaurer.yml`, `filebeat`; redémarrage de l'instance AWS non
essayé; branches distantes à supprimer (voir le bilan de nuit ci-dessous).

**Points Sonar de l'infrastructure (03/12, #115):** 11 vulnérabilités traitées (5 corrigées: fichiers de l'application
réservés à root; 6 acceptées avec `# NOSONAR` expliqué, cf. [`SECURITE.md`](SECURITE.md)). Les trois Quality Gates sont
OK sur `main`. Droits resserrés **non essayés sur une machine**.

**Rapport de performance et de sécurité (03/12):** version finale dans `docs/livrables/rapport_performance/`
(`python3 docs/livrables/rapport_performance/generer_pdf.py`). Reste pour M2-6: documentation d'infrastructure.

**Documentation (03/12):** `docs/livrables/documentation/` (documentation d'infrastructure et CI/CD au plan du modèle,
plan de CD, schéma cloud). PDF: `python3 docs/livrables/documentation/generer_pdf.py`; schéma cloud:
`dessiner_schema_cloud.py`. Dependabot #98 et #99 repris dans une seule branche (Gradle 9.9.2, scan Sonar 8.5.1).
Mandat de fusion de l'utilisateur (03/12): Dependabot, documentation, essai AWS.

**Mises en production (03/12):** v0.9.0 à v0.12.2 passées en release (6 `promote.yml` réussis; DORA production: 7
déploiements). Production d'essai **conservée sur minikube** (`microcrm-production`, v0.12.2): 2 retours arrière
essayés (`DEPLOIEMENT.md`, §6). Son état Terraform (local, `environments/production/terraform.tfstate`) décrit
toujours 0.9.0: ne pas lancer `apply` sans mettre les valeurs à jour. Sauvegardes dans
`~/microcrm-production-sauvegardes/`. 
**Essai AWS (03/12):** premier démarrage, droits, Ansible (défaut du préfixe corrigé, #119), sauvegarde, versions,
retours arrière, restauration, redémarrage, charge (saturation vers 380 req/s), alarme forcée; **25 ressources
détruites**, plus rien dans le compte. Résultats: [`AWS.md`](AWS.md), [`charge/README.md`](charge/README.md). Reste:
confirmer l'abonnement aux alertes pour en vérifier la réception.

**Scripts AWS (03/12, #120):** `scripts/aws/` (`source scripts/aws/env_credentials.sh [login]`, `diag_env.sh`, listes).
Les originaux de l'utilisateur (`env_aws/`, `aws-diag-env.sh`) restent non suivis: ne pas les commiter. Une explication
dev / staging / prod a été donnée à l'utilisateur, avec la fiche `learning/fiches/environnements-orion.html`.
**Authentification de l'API (décision du 03/12):** solution Spring Security avec session, planifiée dans
`docs/BACKLOG.md`, **à ne pas développer** sans nouvelle demande.

## Bilan du mandat de nuit du 02/12 (jusqu'à 6 h 00 le 03/12)

Mandat: fusionner en automatique, ordre db, elk, ansible puis le reste; en cas d'attente de décision, laisser la branche
de côté. Fiches, flashcards et TD au fil de l'eau; fiche sur les ports.

**Fusionnées (rebase):**
- #87 fiche, cartes et PDF/CSV sur les **ports** (dev, staging, production, ELK, AWS, CI).
- #88 correctif OpenSSL dans les images (le job `scan` échouait pour toutes les PR).
- #90 base **PostgreSQL** du back: pilote, Flyway, schéma, Testcontainers, job `test-postgres` (étape 1 du plan).
- #91 **Ansible**: `deploy/ansible/` (`site.yml`, devenu `application.yml` ; `elk.yml`, six rôles), contrôle dans `infra-check`, [`ANSIBLE.md`](ANSIBLE.md),
  fiches mises à jour, TD.
- #95 correctif zlib (CVE-2026-4738) dans l'image front: nouvelle alerte Trivy apparue pendant la nuit.
- #96 **PostgreSQL séparé dans le Compose** de staging et de production (étape 2), fiche A4, cartes, TD.

**ELK:** les branches `ci/elk*` et `docs/elk*` étaient déjà dans `main` (vérifié avec `git cherry`); rien à fusionner.

**Laissé de côté, en attente de décision:**
- **#94 déploiement AWS** (module Terraform, correctif de premier démarrage, récit du 01/12; branche
  `ci/aws-deploiement-2`). Le contrôle Trivy du dépôt échoue sur cinq alertes de configuration du module AWS:
  AWS-0104 (sortie ouverte, limitée aux ports 80 et 443), AWS-0164 (adresse publique, sans règle entrante), AWS-0132
  (chiffrement S3 sans clé gérée par le client), AWS-0095 (rubrique SNS non chiffrée; CloudWatch ne publie pas dans une
  rubrique chiffrée par la clé AWS) et AWS-0178 (journaux de flux, moyenne, hors seuil). **Décision à vous:** accepter
  ces alertes par un fichier d'exceptions justifiées (`.trivyignore.yaml`, non écrit: ajouter des exceptions de sécurité
  demande votre accord), ou les corriger (clé gérée par le client à 1 USD/mois pour S3 et SNS, journaux de flux).
- **Étapes 3 à 5 du plan PostgreSQL** (module Terraform `database` en StatefulSet, scripts `pg_dump`, 2 réplicas):
  non commencées. Le job `staging` ne tourne que sur `main`: une erreur ne se verrait qu'après la fusion. À faire avec un
  essai sur minikube avant toute fusion; question ouverte sur les données locales (base vide recommandée).

**Incidents à connaître:** les branches déjà poussées ne peuvent pas être réécrites (push forcé interdit): les PR #86,
#89, #92 et #93 ont été remplacées par #90, #91, #94 et #96. Une fusion de `main` dans une branche empêche la fusion en
rebase (« can't be rebased »): préférer une nouvelle branche refaite sur `main`. Un 429 de Maven Central a fait échouer
`test-postgres` une fois (transitoire). **Branches distantes à supprimer** (la suppression m'a été refusée):
`ci/ansible-elk-2` (sans PR) et les anciennes branches déjà fusionnées de `git branch -r`.

**À constater demain:** la CI de `main` après #96 (un `feat` publie une pré-version, staging compris); l'essai
d'idempotence d'Ansible sur une machine; la réponse du mentor sur Ansible.

## Dernier lot: premier déploiement AWS (01/12 au soir)

Accord de l'utilisateur: « apply autorisé, version v0.6.1. Arret auto juste apres ». 25 ressources créées à Stockholm,
essayées, puis **instance arrêtée** (18 h 49, heure du poste); elle n'est **pas supprimée** (disque, sauvegarde, S3,
VPC, alarmes et budget restent). Premier démarrage en échec (magasin snap joignable une fois sur deux), repris à la main;
tunnel, test de déploiement et sauvegarde/restauration réussis. Détail: [`AWS.md`](AWS.md#premier-déploiement-réel-0112).
Correctif (reprise des téléchargements, `scripts/test_aws_boot.py`) et documentation commités (PR du 02/12). `terraform.tfstate`
local (ignoré, à conserver); l'ancien `tfplan` est consommé. Restent: confirmer le courriel d'abonnement SNS, essayer le
redémarrage, tests de charge, push et PR (non autorisés). Tout nouveau démarrage ou `apply` demande un accord.

## Lot précédent: préparation du déploiement AWS (01/12, branche locale `ci/aws-deploiement`, commitée, **non poussée**)

`deploy/terraform/aws/` et [`AWS.md`](AWS.md). **Rien de créé sur AWS.** `terraform plan` fait le 01/12 à Stockholm
(profil `default`, 25 à créer; `tfplan` local, ignoré). Budget corrigé pour compter avant crédits. Aucun port entrant (API sans
authentification), accès par tunnel Session Manager. Vérifié sans AWS: 5 `terraform test`, répétition sur le poste avec
les images publiées et un faux S3 (un défaut corrigé: sauvegarde rendue avant que le back soit prêt). Attendent
l'utilisateur: accord pour pousser et ouvrir la PR; accord explicite avant tout `apply` (coûts,
environ 22 USD/mois estimés à Stockholm, région choisie: eu-north-1); version à déployer. CI de `main` après la #83 réussie (v0.6.1).

## Lot précédent: ELK en staging et dimensionnement (01/12, PR #83 et #84)

- #83: `dev-elk` en staging (certificat vérifié, `scripts/elk_app.py`), essais limités au projet Compose essayé;
  `scripts/elk_sizing.py`. Fusionnée, CI et Sonar verts. **À constater: la CI de `main` après la #83** (commits
  `test`/`fix` de scripts seulement: un `fix` publie une pré-version).
- #84: [`ELK_DIMENSIONNEMENT.md`](ELK_DIMENSIONNEMENT.md), rapport, suivi. Essai de 30 min: 72 000 sur 72 000.
- **Volume cible = hypothèse (10 évt/s, pointes 100) à confirmer par le mentor.** Aucune alerte en place; rien sur
  plusieurs jours; capacité maximale inconnue.
- Questions au mentor en attente: Ansible, « GlossaLearn », cloud réel exigé, volume et conservation d'ELK.
- L'autorisation de fusionner couvrait ces deux compléments: **la redemander**.

## Lot précédent: suivi de la mission et fin d'ELK (01/12, PR #80 à #82)

- #80: `docs/suivi/`, règle dans `CLAUDE.md`, lien dans le README. GitHub accepté par le mentor (risque R2 levé).
- #81: tableaux de bord, job `dev-elk`, trafic d'essai, captures; corrigés: Kibana en boucle à la relance, durées
  nulles des réponses interrompues. Essais 17/17 sur le poste et sur un runner (run 46635116830). **À constater: la CI
  de `main` après la #81** (pré-version attendue).
- #82: documentation et début du rapport (`docs/livrables/rapport_performance/`, PDF par `generer_pdf.py`).
- Suivi: 9 étapes sur 13. Restent: M2-0, M2-3 (**Ansible: question au mentor sans réponse**), M2-5 (cloud), M2-6.
- Hors périmètre fait: chiffrement du disque (procédure dans `docs/ELK.md`, non exécutée), alertes, staging,
  Kubernetes, ingress réel.
- L'autorisation de fusionner couvrait le suivi et la fin d'ELK: **la redemander**.

## Lot précédent: correctifs d'ELK et métriques DORA (01/12, PR #77 et #78)

Demande: les deux correctifs jusqu'à la fusion, puis DORA jusqu'à la fusion, puis un point de situation.
- #77: lignes de plus de 16 Ko recollées; adresse du visiteur derrière un proxy déclaré (`TRUSTED_PROXIES`,
  `front.trustedProxies`). **Non corrigeable:** par un port publié de Docker Desktop, Caddy ne voit que la passerelle.
  Proxy simulé seulement; ingress réel et Linux natif non essayés. Série ELK sur la branche: 16/16.
- #78: `scripts/elk.sh dora [--index]` et `docs/DORA.md`. Incidents: fichier versionné, vide.
- CI de `main` après la #78 réussie (run 46623522377): pré-version **v0.5.0** (v0.4.2 après la #77). Dernière
  stable: v0.2.4, aucune promotion.
- Reste: tableaux de bord Kibana (dont DORA), captures, job `dev-elk`, rapport de performance, chiffrement du disque.
- Suivi de la mission par étape: [`docs/suivi/`](suivi/README.md) (règle de mise à jour dans `CLAUDE.md`).

## Lot précédent: pile ELK, lot 2 (01/12, PR #74 à #76), et fiches opérateur

`deploy/elk/` et `scripts/elk.sh`; essais `scripts/elk_check.py`. Défaut trouvé après la #74: événements du front
datés de 1970 (et T08 ne les examinait pas), corrigé par la #75. Fiches `learning/`: opérateur dev et ops, cartes, TD
et corrigé; recherches KQL non essayées dans Kibana. Détail: `docs/ELK.md`.

## Lot précédent: journaux avec adresses IP, lot 1 d'ELK (29 et 30/11, PR #72), et fiche A4

Caddy écrit accès et erreurs en JSON sans paramètres ni en-têtes; le back écrit en ECS dans son image, adresses
électroniques masquées (`EmailMaskingLogCustomizer`). **Décision du 30/11 (utilisateur): les adresses IP sont gardées**
(nécessaires aux analyses) et le chiffrement est prévu en transit et au stockage, disque dans un second temps pour la
démonstration. `docs/ELK.md` complété. La #72 remplace la #71 (fermée sans fusion, branche
`back/journaux-sans-adresses` conservée). Fusionnée avec accord: CI de `main` réussie (run 46515044805), pré-version
**v0.3.0** (la dernière version stable reste v0.2.4; aucune promotion lancée). Fiche A4:
`learning/fiches/stack-elk-orion.html`. L'autorisation de fusionner valait pour ces deux PR: **la redemander**.
Reste à vérifier avant les analyses: l'adresse IP réellement vue par Caddy (Docker, WSL, ingress).

## Lot précédent: étude ELK (29/11)

[`docs/ELK.md`](ELK.md): où insérer ELK et comment, métriques DORA, lots proposés. **Rien n'est mis en place**:
attendre l'accord de l'utilisateur et ses décisions (fin de l'étude). Versions, licence des alertes et
dimensionnement restent à vérifier. L'autorisation de fusionner valait pour ce lot: **la redemander**.

## Lot précédent: contrôle hebdomadaire des scripts développeur (28 et 29/11, PR #69)

Workflow `dev-scripts.yml` (lundi 04 h 30 UTC et à la main, rien de publié, pas de déclenchement sur push ni PR):
jobs `dev-deps`, `dev-app`, `dev-run`, `dev-helm`, rejouables par `ci_local.sh` (hors `all`). Vérifié: les trois
premiers sur le poste; les quatre sur des runners GitHub, chacun en échec avec une panne introduite (run
46160823029) puis réussi sans (run 46161104615). `dev-helm` pas lancé sur le poste. Premier lancement
programmé constaté le lundi 30/11: réussi (run 46456579187). GitHub suspend les lancements programmés après
60 jours sans activité.
Sur `main` après la fusion (29/11): les quatre jobs réussis (run 46241273008), aucune publication. La PR #69
remplace la #68 (même contenu, historique sans les essais sur Sonar). Les essais avec panne précèdent la dernière
version de `dev-run`, sabotée sur le poste seulement.
Sonar (`shell:S5332`) sur une relecture dans `dev-run`: passer la seule relecture en HTTPS ne suffisait pas;
l'alerte a disparu avec la création **et** la relecture en HTTPS (cause probable, règle non lue: l'identifiant
issu d'une requête HTTP).
L'autorisation de fusionner valait pour ce lot: **la redemander**.

## Lot du 28/11: un script par job (PR #66)

Chaque job rejouable de `ci.yml` lance `scripts/ci/<job>.sh`, que `ci_local.sh <job>` lance aussi (les anciennes
étapes `test`, `infra` et `compose` n'existent plus). Vérifié: `ci_local.sh all` sur le poste; les deux chemins de
`ci/staging.sh` sur des runners GitHub (minikube, et « version prévue » avec les empreintes de `v0.2.4`, run
46080588509).

Documentation alignée ensuite (branche `docs/scripts-par-job`): déploiement, tests, livrable 02 et son `.docx`,
passages périmés du backlog et de ces notes. Schéma inchangé (noms des jobs identiques). L'autorisation de fusionner
valait pour ce lot: **la redemander**.

## Lot du 27/11: documentation et scripts

- PR #59 à #62: `standalone` supprimée, images construites à partir des artefacts des tests, jobs de build supprimés,
  Checkstyle et SpotBugs dans `test-back` et dans Sonar, `v0.2.4` **promue**, retours arrière essayés.
- PR #63: schéma et livrables.
- PR #64: lancement manuel de la CI, ShellCheck, `ci_local.sh`, `app.sh`, Helm sur minikube. CI locale complète
  réussie sur le poste (hors staging sur cluster); minikube validé sur un runner GitHub (run 46070319151), pas sur le
  poste; lancement manuel réussi sur `main` (run 46072510868), sans publication.
- Ménage du 27/11, après comparaison avec `main` (rien à récupérer): worktrees `../orion-staging-wt` et
  `../orion-artefacts-wt` et 8 branches locales supprimés; dossier principal remis sur `main`. Sauvegarde des
  modifications non commitées et des branches, hors du dépôt: `../orion-sauvegarde-menage-2026-11-27/` (à supprimer
  quand l'utilisateur n'en a plus besoin).
- Les autorisations de commiter et fusionner valaient pour ces lots seulement: **les redemander**.
- À décider: promotion capable de mettre à niveau la production (backlog). Reste aussi la justification de Caddy.

## Priorité et mandat

- **Priorité de l'utilisateur (26/11)**: sécurité et accélération de la CI.
- **Mandat de nuit (du 26/11 au soir au 27/11 avant 06h00)**: réalisé, état détaillé et vérifications dans
  [`docs/AUDIT-2026-11-27.md`](AUDIT-2026-11-27.md). L'autorisation de commiter et fusionner valait pour ce mandat
  seulement: **la redemander désormais**.

## En attente d'une décision de l'utilisateur

Détail dans le backlog: hébergement (environnement permanent, état Terraform distant, sauvegardes); protection de
l'API; protection de `main`; séparation de la base (détails); canal de notification;
format de téléphone; ordre ou parallélisme du job `lint`; sort de `.gitlab-ci.yml`.

## Où on en est

- Fin de la nuit du 26 au 27/11: PR #43 à #56 ([`docs/AUDIT-2026-11-27.md`](AUDIT-2026-11-27.md)).
- Dernière release au 28/11: `v0.2.4` (promue). Les trois Quality Gates Sonar n'étaient pas bloquants.
- **Une fusion sur `main` contenant `feat`, `fix`, `perf`, `build` ou un changement cassant publie des images
  candidates, puis une pré-version après le staging.**
- Historique détaillé (mesures, incidents, branches supprimées): [`docs/HISTORIQUE-SESSIONS.md`](HISTORIQUE-SESSIONS.md),
  à ne consulter qu'au besoin.

## À savoir pour travailler

- Quand deux sessions utilisent le même dossier, travailler dans un worktree (`git worktree add`).
- Dépôt fork: sur ce poste, le dépôt par défaut de `gh` est celui d'`origin` (`gh repo set-default --view`). Sur un
  poste sans ce réglage, passer `--repo` à `gh pr create` pour ne pas viser le dépôt d'OpenClassrooms.
- Aucun fichier de licence trouvé, ni ici ni dans le dépôt d'origine: le dépôt est public, pas open source.
- `docs/inputs/` (sujet, mails, modèles) reste dans le dépôt (décision du 26/11).

## Prochaine étape (proposée, non décidée)

1. Prendre les décisions ci-dessus, en commençant par la sécurité (API, `main`).
2. Mesurer de nouveau les vulnérabilités moyennes des images publiées (relevé sur `0.2.2`), puis corriger.
3. Accélération: détection Gradle du scan `sonar-back` (31 s au 27/11). Le job `images` est court (32 s): un cache
   Docker serait à mesurer sur les jobs de tests.

Aussi: séparation de la base (besoin donné le 27/11), plan en 5 PR dans le backlog, à commencer après accord de
l'utilisateur; une réponse attendue (données à conserver).

Seuils de couverture: 80 % pour le front et pour le back, tout le code et code nouveau, **bloquants**. Sonar ne
compte pas les templates HTML.

## Questions ouvertes

- GitHub au lieu de GitLab (le mail 2 demande un lien GitLab public): **accepté par le mentor** (dit par l'utilisateur le 01/12).
- Règle `ignore` de Dependabot pour Docker: non confirmée (il n'a pas encore ouvert de PR).
