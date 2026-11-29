package com.openclassroom.devops.orion.microcrm;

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

    // Ce qui ne peut pas faire partie d'une adresse telle qu'elle apparaît dans un message : espaces, guillemets,
    // crochets, séparateurs d'URL. L'apostrophe est permise (o'neil@…).
    private static final String PART = "[^\\s\"<>()\\[\\]{},;:=?&/\\\\|@]";

    // Quantificateurs possessifs et début imposé en tête de mot : durée proportionnelle à la longueur du texte,
    // sans retour arrière, même sur une trace très longue.
    private static final Pattern ADDRESS = Pattern.compile("(?<!" + PART + ")" + PART + "++@++" + PART + "++");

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
        var matcher = ADDRESS.matcher(decoded);
        return matcher.find() ? matcher.replaceAll(MASK) : text;
    }
}
