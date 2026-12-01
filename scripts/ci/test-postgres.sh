#!/usr/bin/env bash
# But: job `test-postgres` de la CI : l'application sur un vrai PostgreSQL jetable (Testcontainers). Flyway crée le
# schéma, Hibernate le valide contre les entités, et les scénarios de l'API (ceux du front) sont rejoués.
# Pourquoi un job à part : `test-back` lance les tests dans un conteneur de l'étape de compilation, sans accès à Docker.
# Ici, Gradle tourne sur le poste ou le runner, qui ont Docker. Il faut un JDK 21 (celui de build.gradle).
# Usage: scripts/ci/test-postgres.sh     ou  scripts/ci_local.sh test-postgres       (Docker et JDK 21 requis)
set -euo pipefail
cd "$(dirname "$0")/../../back"

command -v java >/dev/null || { echo "ÉCHEC: JDK 21 introuvable" >&2; exit 1; }
./gradlew --console=plain testPostgres
