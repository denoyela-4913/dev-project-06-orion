# Pile ELK (journaux et métriques DORA)

Elasticsearch, Logstash, Kibana et Filebeat, dans un projet Compose séparé de l'application. Pilotée par
`scripts/elk/elk.sh` ; **8 Gio de mémoire au minimum** (environ 3,6 Gio utilisés par les quatre services).

```bash
scripts/compose.sh dev up -d --build --wait          # l'application
scripts/elk/elk.sh start                                 # ELK : https://localhost:5601, comptes dans deploy/elk/.env
python3 scripts/elk/elk_check.py http://localhost:4280   # essais ; arrête puis relance Logstash
scripts/elk/elk.sh stop                                  # `destroy` supprime aussi les données d'ELK
```

Une application déjà lancée doit être **recréée** (`up -d`) pour recevoir l'étiquette et la rotation des journaux.

## Garder les données avant de détruire ELK

```bash
scripts/elk/elk.sh export                                   # ELK local
scripts/aws/elk_aws.sh export production                    # ELK sur AWS, avant « destroy »
scripts/elk/elk.sh import ../elk-archives/<…>/<date>        # dans un ELK local démarré
scripts/aws/elk_aws.sh import production ../elk-archives/<…>/<date>   # dans un ELK AWS créé
```

- Une archive contient **tous** les journaux, les mesures DORA et les tableaux de bord avec leurs retouches. Elle est
  écrite hors du dépôt (`../elk-archives/`, ou `ELK_ARCHIVE_DIR`) : les journaux ont des **adresses IP**, elle ne se
  publie pas et ne se commite pas.
- Les journaux réimportés vont dans les flux `logs-microcrm.*-archive` : les tableaux de bord les lisent avec les
  nouveaux, et la conservation de 7 jours ne les supprime pas. **Élargir la période affichée** pour les voir.
- L'import se relance sans rien doubler. Il remplace les tableaux de bord par ceux de l'archive : pour garder ceux du
  code, retirer `tableaux-de-bord.ndjson` du dossier.

| Compte | Droits |
|---|---|
| `elastic` | administration (mise en place seulement) |
| `microcrm_viewer` | lecture des journaux (avec les adresses IP) et des mesures DORA |
| `microcrm_direction` | lecture des mesures DORA seulement, donc aucune IP |
| `microcrm_logstash` | écriture de nouveaux événements, sans lecture ni suppression |
| `microcrm_dora` | écriture des mesures DORA |
| `kibana_system` | compte technique de Kibana |

- Mots de passe et certificats : créés au premier `start` (`deploy/elk/.env`, `deploy/elk/certs`), non suivis par Git.
  Autorité de certification : `deploy/elk/certs/ca/ca.crt` (à importer dans le navigateur, ou accepter l'avertissement).
  Certificats valables 397 jours : pour les recréer, supprimer `deploy/elk/certs` puis relancer `start`.
- Trois tableaux de bord (performance, sécurité par adresse IP, DORA) sont importés à la mise en place
  (`scripts/elk/elk_dashboards.py`) : Kibana, menu **Dashboards**.
- Le job `dev-elk` (chaque lundi, ou `scripts/ci_local.sh dev-elk`) rejoue l'installation, 17 essais et l'ouverture de
  chaque tableau de bord ; rapports et captures : artefact `elk-rapport`.
- Métriques DORA : `scripts/elk/elk.sh dora [--index]` (`gh` connecté).
- Les adresses IP sont gardées pour les analyses, en clair sur le disque : ne pas y mettre de données réelles avant
  chiffrement du disque et règles de conservation.
