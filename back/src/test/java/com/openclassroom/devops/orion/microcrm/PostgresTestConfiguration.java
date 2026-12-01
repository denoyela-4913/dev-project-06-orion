package com.openclassroom.devops.orion.microcrm;

import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
import org.springframework.context.annotation.Bean;
import org.testcontainers.postgresql.PostgreSQLContainer;
import org.testcontainers.utility.DockerImageName;

// PostgreSQL jetable pour les essais (Docker requis). Image épinglée par empreinte, comme les autres : PostgreSQL 18.7
// (Debian), pris en charge jusqu'au 14/11/2030. Testcontainers n'accepte pas « étiquette + empreinte » : l'empreinte
// seule, déclarée compatible avec `postgres`. Dependabot ne voit pas cette référence : à suivre avec les autres images
// épinglées hors Dockerfile (BACKLOG).
@TestConfiguration(proxyBeanMethods = false)
class PostgresTestConfiguration {

    static final DockerImageName IMAGE = DockerImageName
            .parse("postgres@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328")
            .asCompatibleSubstituteFor("postgres");

    // @ServiceConnection: Spring Boot branche l'URL, l'utilisateur et le mot de passe sur ce conteneur.
    @Bean
    @ServiceConnection
    PostgreSQLContainer postgres() {
        return new PostgreSQLContainer(IMAGE);
    }
}
