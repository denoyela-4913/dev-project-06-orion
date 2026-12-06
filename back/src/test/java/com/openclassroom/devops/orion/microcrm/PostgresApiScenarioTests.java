package com.openclassroom.devops.orion.microcrm;

import org.junit.jupiter.api.Tag;
import org.springframework.context.annotation.Import;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.TestPropertySource;

// Les scénarios de l'API (ceux du front, de la création à la suppression) rejoués sur PostgreSQL : même comportement
// que sur HSQLDB, sans réécrire un seul scénario. Avec l'exigence d'une base séparée des environnements réels : le
// démarrage sur PostgreSQL doit réussir (ExternalDatabaseGuardTests couvre le refus avec HSQLDB).
@Tag("postgres")
@Import(PostgresTestConfiguration.class)
@ActiveProfiles("postgres")
@TestPropertySource(properties = "app.require-external-database=true")
class PostgresApiScenarioTests extends ApiScenarioTests {
}
