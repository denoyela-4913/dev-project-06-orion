package com.openclassroom.devops.orion.microcrm;

import java.sql.Connection;
import java.sql.SQLException;

import javax.sql.DataSource;

import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.stereotype.Component;

/**
 * Refuse de démarrer sur la base HSQLDB, interne au processus, quand l'environnement exige une base séparée.
 *
 * <p>Le jar est le même partout et HSQLDB est son défaut : un profil {@code postgres} oublié ou mal écrit en
 * staging ou en production ferait démarrer l'application sur une base en mémoire, avec des sondes de santé vertes et
 * des données perdues au prochain redémarrage. Compose et le chart Helm règlent
 * {@code app.require-external-database=true} (variable APP_REQUIRE_EXTERNAL_DATABASE) à part du profil : les deux
 * réglages doivent se tromper ensemble pour que l'erreur passe.
 */
@Component
@ConditionalOnProperty(name = "app.require-external-database", havingValue = "true")
public final class ExternalDatabaseGuard {

    // Classe `final` et vérification à la construction, sans garder la DataSource (SpotBugs CT_CONSTRUCTOR_THROW et
    // EI_EXPOSE_REP2) : une exception ici arrête le démarrage. Injection par constructeur (Sonar S6813).
    public ExternalDatabaseGuard(DataSource dataSource) throws SQLException {
        try (Connection connection = dataSource.getConnection()) {
            String url = connection.getMetaData().getURL();
            if (url != null && url.startsWith("jdbc:hsqldb:")) {
                throw new IllegalStateException("Une base PostgreSQL séparée est exigée "
                        + "(app.require-external-database=true) mais l'application utilise HSQLDB : "
                        + "le profil Spring `postgres` et SPRING_DATASOURCE_URL sont-ils réglés ?");
            }
        }
    }
}
