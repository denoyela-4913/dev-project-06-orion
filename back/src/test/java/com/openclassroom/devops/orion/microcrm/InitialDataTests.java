package com.openclassroom.devops.orion.microcrm;

import java.util.stream.StreamSupport;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;

import static org.junit.jupiter.api.Assertions.assertEquals;

// Par défaut (HSQLDB, développement à une instance), les données d'exemple sont chargées au démarrage. Avec le profil
// `postgres`, elles ne le sont pas (PostgresSchemaTests).
@SpringBootTest
class InitialDataTests {

    @Autowired
    private OrganizationRepository organizations;

    @Test
    void whenTheApplicationStartsWithTheDefaultDatabase_thenTheExampleOrganizationIsLoaded() {
        assertEquals(1, StreamSupport.stream(organizations.findAll().spliterator(), false)
                .filter(o -> "Orion Incorporated".equals(o.getName())).count());
    }
}
