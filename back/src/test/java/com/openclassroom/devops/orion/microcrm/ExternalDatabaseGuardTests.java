package com.openclassroom.devops.orion.microcrm;

import org.junit.jupiter.api.Test;
import org.springframework.boot.WebApplicationType;
import org.springframework.boot.builder.SpringApplicationBuilder;
import org.springframework.context.ConfigurableApplicationContext;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

// En staging et en production (app.require-external-database=true), une base HSQLDB, donc des données perdues au
// prochain redémarrage, doit empêcher le démarrage : sans cela, un profil `postgres` oublié passe inaperçu (sondes
// de santé vertes). Le cas inverse, avec PostgreSQL, est couvert par PostgresApiScenarioTests.
class ExternalDatabaseGuardTests {

    // Arguments de ligne de commande : les valeurs de `properties(...)` passeraient après application.properties.
    private static ConfigurableApplicationContext start(String... arguments) {
        return new SpringApplicationBuilder(MicroCRMApplication.class)
                .web(WebApplicationType.NONE)
                .run(arguments);
    }

    @Test
    void whenAnExternalDatabaseIsRequiredButHsqldbIsConfigured_thenTheApplicationDoesNotStart() {
        Exception failure = assertThrows(Exception.class, () -> start("--app.require-external-database=true"));

        Throwable cause = failure;
        while (cause.getCause() != null) {
            cause = cause.getCause();
        }
        assertTrue(cause.getMessage().contains("PostgreSQL"), cause.getMessage());
    }

    @Test
    void whenNothingIsRequired_thenHsqldbRemainsTheDefaultDatabase() {
        try (ConfigurableApplicationContext context = assertDoesNotThrow(() -> start())) {
            assertTrue(context.isRunning());
        }
    }
}
