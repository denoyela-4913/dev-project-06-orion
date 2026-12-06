package com.openclassroom.devops.orion.microcrm;

import java.sql.Connection;
import java.sql.DatabaseMetaData;
import java.sql.SQLException;

import javax.sql.DataSource;

import org.junit.jupiter.api.Test;
import org.springframework.boot.WebApplicationType;
import org.springframework.boot.builder.SpringApplicationBuilder;
import org.springframework.context.ConfigurableApplicationContext;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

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

    // Sans Docker : la vérification elle-même, sur l'URL que la base déclare (le démarrage réel sur PostgreSQL est
    // couvert par PostgresApiScenarioTests, qui demande Docker).
    private static DataSource databaseAt(String url) throws SQLException {
        DatabaseMetaData metaData = mock(DatabaseMetaData.class);
        when(metaData.getURL()).thenReturn(url);
        Connection connection = mock(Connection.class);
        when(connection.getMetaData()).thenReturn(metaData);
        DataSource dataSource = mock(DataSource.class);
        when(dataSource.getConnection()).thenReturn(connection);
        return dataSource;
    }

    @Test
    void whenTheDatabaseIsPostgresql_thenTheGuardAccepts() throws SQLException {
        DataSource dataSource = databaseAt("jdbc:postgresql://db:5432/microcrm");

        assertDoesNotThrow(() -> new ExternalDatabaseGuard(dataSource));
    }

    @Test
    void whenTheDatabaseDoesNotReportItsUrl_thenTheGuardAccepts() throws SQLException {
        DataSource dataSource = databaseAt(null);

        assertDoesNotThrow(() -> new ExternalDatabaseGuard(dataSource));
    }

    @Test
    void whenTheDatabaseIsHsqldbOnAFile_thenTheGuardRefuses() throws SQLException {
        DataSource dataSource = databaseAt("jdbc:hsqldb:file:/data/microcrm");

        assertThrows(IllegalStateException.class, () -> new ExternalDatabaseGuard(dataSource));
    }
}
