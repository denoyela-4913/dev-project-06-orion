package com.openclassroom.devops.orion.microcrm;

import java.util.Arrays;

import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.stereotype.Component;

import ro.polak.springboot.datafixtures.DataFixture;
import ro.polak.springboot.datafixtures.DataFixtureSet;

// Désactivable (app.initial-data.enabled=false, profil `postgres`) : voir application-postgres.properties.
@Component
@ConditionalOnProperty(name = "app.initial-data.enabled", havingValue = "true", matchIfMissing = true)
public class InitialDataFixture implements DataFixture {

    private final PersonRepository personRepository;

    private final OrganizationRepository organizationRepository;

    // Injection par constructeur (Sonar S6813): les dépendances sont obligatoires, finales et remplaçables en test.
    public InitialDataFixture(PersonRepository personRepository, OrganizationRepository organizationRepository) {
        this.personRepository = personRepository;
        this.organizationRepository = organizationRepository;
    }

    @Override
    public boolean canBeLoaded() {
        return personRepository.count() == 0;
    }

    @Override
    public DataFixtureSet getSet() {
        return DataFixtureSet.DICTIONARY;
    }

    @Override
    public void load() {

        Person jdoe = new Person("John", "Doe", "jdoe@example.net");

        Organization orionInc = new Organization();
        orionInc.setName("Orion Incorporated");
        orionInc.addPerson(jdoe);

        organizationRepository.saveAll(Arrays.asList(orionInc));
    }

}
