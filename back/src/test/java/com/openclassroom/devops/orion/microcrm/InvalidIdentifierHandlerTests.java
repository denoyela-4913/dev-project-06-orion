package com.openclassroom.devops.orion.microcrm;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.core.convert.ConversionFailedException;
import org.springframework.core.convert.TypeDescriptor;
import org.springframework.http.HttpStatus;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;

// Le gestionnaire ne traite que l'identifiant non numérique : une autre conversion en échec est un défaut du service et
// doit le rester (erreur 500, visible dans les journaux et les mesures), au lieu d'être présentée comme un 404.
@ExtendWith(OutputCaptureExtension.class)
class InvalidIdentifierHandlerTests {

    private final InvalidIdentifierHandler handler = new InvalidIdentifierHandler();

    private static ConversionFailedException failure(Class<?> target, Throwable cause) {
        return new ConversionFailedException(TypeDescriptor.valueOf(String.class), TypeDescriptor.valueOf(target),
                "abc", cause);
    }

    @Test
    void whenANumberIdentifierCannotBeRead_thenItAnswers404() {
        assertEquals(HttpStatus.NOT_FOUND,
                handler.handle(failure(Long.class, new NumberFormatException())).getStatusCode());
    }

    // La demande reste visible dans les journaux (contrôlée par scripts/essais/check_logs.sh), sans la valeur reçue.
    @Test
    void whenItAnswers404_thenAWarningIsLoggedWithoutTheReceivedValue(CapturedOutput output) {
        handler.handle(failure(Long.class, new NumberFormatException()));

        assertTrue(output.getOut().contains("Failed to convert"));
        assertFalse(output.getOut().contains("abc"));
    }

    @Test
    void whenTheTargetIsNotAnIdentifier_thenTheErrorIsKept() {
        ConversionFailedException other = failure(Integer.class, new NumberFormatException());

        assertSame(other, assertThrows(ConversionFailedException.class, () -> handler.handle(other)));
    }

    @Test
    void whenTheCauseIsNotTheNumberFormat_thenTheErrorIsKept() {
        ConversionFailedException other = failure(Long.class, new IllegalStateException());

        assertSame(other, assertThrows(ConversionFailedException.class, () -> handler.handle(other)));
    }
}
