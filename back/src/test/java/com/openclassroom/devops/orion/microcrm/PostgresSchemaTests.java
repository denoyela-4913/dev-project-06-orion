package com.openclassroom.devops.orion.microcrm;

import java.util.List;

import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.ActiveProfiles;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

// Le profil `postgres` sur un vrai PostgreSQL : Flyway crée le schéma, Hibernate le valide contre les entités (le
// démarrage échoue en cas d'écart), et les données d'exemple ne sont pas chargées.
@Tag("postgres")
@SpringBootTest
@Import(PostgresTestConfiguration.class)
@ActiveProfiles("postgres")
class PostgresSchemaTests {

    @Autowired
    private JdbcTemplate jdbc;

    @Autowired
    private ApplicationContext context;

    @Autowired
    private PersonRepository persons;

    @Autowired
    private OrganizationRepository organizations;

    @Test
    void whenTheApplicationStarts_thenFlywayHasAppliedTheInitialMigration() {
        List<String> versions = jdbc.queryForList(
                "select version from flyway_schema_history where success order by installed_rank", String.class);
        assertEquals(List.of("1"), versions);
    }

    @Test
    void whenTheApplicationStarts_thenIdentifiersComeFromSequencesByBlocksOf50() {
        // Plusieurs instances du back réservent chacune un bloc : jamais d'identifiant en double.
        List<Integer> increments = jdbc.queryForList(
                "select increment_by::int from pg_sequences where sequencename in ('person_seq', 'organization_seq')",
                Integer.class);
        assertEquals(List.of(50, 50), increments);
    }

    @Test
    void whenThePostgresProfileIsActive_thenTheExampleDataIsNotLoaded() {
        assertTrue(context.getBeansOfType(InitialDataFixture.class).isEmpty());
    }

    @Test
    void whenAnOrganizationIsSavedWithAPerson_thenTheLinkIsStoredAndFoundByEmail() {
        Organization organization = new Organization();
        organization.setName("Schema Corp");
        organization.addPerson(new Person("Grace", "Hopper", "grace@example.net"));
        organizations.save(organization);

        Person found = persons.findByEmail("grace@example.net").orElseThrow();
        assertEquals("Hopper", found.getLastName());
        assertEquals(1, jdbc.queryForObject(
                "select count(*) from organization_persons where persons_id = ?", Integer.class, found.getId()));
    }
}
