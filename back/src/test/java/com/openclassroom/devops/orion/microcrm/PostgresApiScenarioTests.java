package com.openclassroom.devops.orion.microcrm;

import org.junit.jupiter.api.Tag;
import org.springframework.context.annotation.Import;
import org.springframework.test.context.ActiveProfiles;

// Les scénarios de l'API (ceux du front, de la création à la suppression) rejoués sur PostgreSQL : même comportement
// que sur HSQLDB, sans réécrire un seul scénario.
@Tag("postgres")
@Import(PostgresTestConfiguration.class)
@ActiveProfiles("postgres")
class PostgresApiScenarioTests extends ApiScenarioTests {
}
