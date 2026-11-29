package com.openclassroom.devops.orion.microcrm;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.WebApplicationType;
import org.springframework.boot.builder.SpringApplicationBuilder;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.context.ConfigurableApplicationContext;

// Les journaux structurés, ceux des images (cf. Dockerfile), ne contiennent aucune adresse électronique : ni dans
// le message, ni dans le texte d'une exception et de sa cause, que le back écrit avec les valeurs reçues.
@ExtendWith(OutputCaptureExtension.class)
class StructuredLogMaskingTests {

    private static final Logger LOG = LoggerFactory.getLogger(StructuredLogMaskingTests.class);

    // Application vide mais réelle : elle lit application.properties (qui active le masquage) et règle les journaux
    // à son démarrage. Le format des journaux est global : un contexte de test déjà en cache ne le réglerait plus,
    // et le résultat dépendrait de l'ordre des tests.
    private static ConfigurableApplicationContext startWithStructuredLogs() {
        return new SpringApplicationBuilder(Object.class).web(WebApplicationType.NONE)
                .run("--logging.structured.format.console=ecs");
    }

    @Test
    void emailAddressesAreMaskedInMessagesAndStackTraces(CapturedOutput output) {
        try (var context = startWithStructuredLogs()) {
            IllegalArgumentException cause =
                    new IllegalArgumentException("For input string: \"cause.o'neil@example.net\" Outer$Inner");

            LOG.error("repere {} {} {} {}", "[jean+crm@example.net]", "/persons?email=encodee%40example.net",
                    "double@@example", "élise@exemple.fr",
                    new IllegalStateException("value [exception@localhost]", cause));
        }

        String line = output.getOut().lines().filter(text -> text.contains("repere")).findFirst().orElseThrow();
        assertThat(line).startsWith("{").contains("\"error\"", "For input string", "masque", "Outer$Inner")
                .doesNotContain("jean", "encodee", "double", "lise", "o'neil", "exception@", "example.net",
                        "exemple.fr");
    }

    @Test
    void textWithoutAddressIsKept(CapturedOutput output) {
        try (var context = startWithStructuredLogs()) {
            LOG.info("temoin 100% intact : java.lang.Object, /persons/1, @Email, remise %40");
        }

        assertThat(output.getOut()).contains("temoin 100% intact : java.lang.Object, /persons/1, @Email, remise %40");
    }
}
