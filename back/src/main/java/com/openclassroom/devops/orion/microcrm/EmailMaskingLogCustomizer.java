package com.openclassroom.devops.orion.microcrm;

import java.util.regex.Matcher;
import java.util.regex.Pattern;

import org.springframework.boot.json.JsonWriter;
import org.springframework.boot.logging.structured.StructuredLoggingJsonMembersCustomizer;

/**
 * Masque les adresses électroniques dans les journaux structurés (JSON). Spring et Tomcat recopient dans leurs
 * messages d'erreur les valeurs reçues : une adresse envoyée à la place d'un identifiant, dans un Content-Type ou
 * dans une requête mal formée se retrouve dans le message et dans la trace de l'exception. Toutes les valeurs
 * texte de chaque ligne sont donc traitées. Les journaux en texte simple (poste de développement) ne le sont pas.
 * Les noms et les numéros de téléphone ne sont pas reconnus.
 *
 * <p>Activé par {@code logging.structured.json.customizer} (application.properties).
 */
public class EmailMaskingLogCustomizer implements StructuredLoggingJsonMembersCustomizer<Object> {

    // Un mot, tel qu'une adresse apparaît dans un message : sans espaces, guillemets, crochets ni séparateurs
    // d'URL. L'apostrophe est permise (o'neil@…). Une seule répétition possessive, sans retour arrière : la durée
    // reste proportionnelle à la longueur du texte, même sur une trace très longue (Sonar S8786).
    private static final Pattern WORD = Pattern.compile("[^\\s\"<>()\\[\\]{},;:=?&/\\\\|]++");

    private static final String MASK = "masque";

    @Override
    public void customize(JsonWriter.Members<Object> members) {
        members.applyingValueProcessor(JsonWriter.ValueProcessor.of(String.class, EmailMaskingLogCustomizer::mask));
    }

    static String mask(String text) {
        if (text == null || (text.indexOf('@') < 0 && !text.contains("%40"))) {
            return text;
        }
        // « %40 » : le « @ » d'une adresse dans une URL. Le texte n'est rendu modifié que si une adresse est trouvée.
        String decoded = text.replace("%40", "@");
        // quoteReplacement : un mot gardé peut contenir « $ » (classes internes dans une trace).
        String masked = WORD.matcher(decoded).replaceAll(
                word -> isAddress(word.group()) ? MASK : Matcher.quoteReplacement(word.group()));
        return masked.equals(decoded) ? text : masked;
    }

    // Un « @ » précédé et suivi de quelque chose : « @Annotation » et « @ » seul ne sont pas des adresses.
    private static boolean isAddress(String word) {
        return word.indexOf('@') > 0 && !word.endsWith("@");
    }
}
