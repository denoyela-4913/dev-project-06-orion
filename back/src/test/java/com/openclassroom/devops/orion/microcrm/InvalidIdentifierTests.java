package com.openclassroom.devops.orion.microcrm;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;

import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;

import static org.junit.jupiter.api.Assertions.assertEquals;

// Un identifiant non numérique dans une adresse ne désigne aucune ressource : l'API répond 404, et non 500 (qui
// compterait comme une panne du service dans les journaux et les mesures).
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class InvalidIdentifierTests {

    private final HttpClient client = HttpClient.newHttpClient();

    @LocalServerPort
    private int port;

    @ParameterizedTest
    @CsvSource({
            "GET, /persons/abc",
            "GET, /organizations/abc",
            "GET, /persons/abc/organizations",
            "DELETE, /persons/abc",
            "PUT, /organizations/abc",
    })
    void whenTheIdentifierIsNotANumber_thenApiAnswers404(String method, String path) throws Exception {
        HttpRequest request = HttpRequest.newBuilder(URI.create("http://localhost:" + port + path))
                .header("Content-Type", "application/json")
                .method(method, "PUT".equals(method)
                        ? HttpRequest.BodyPublishers.ofString("{\"name\":\"x\"}")
                        : HttpRequest.BodyPublishers.noBody())
                .build();

        assertEquals(404, client.send(request, HttpResponse.BodyHandlers.discarding()).statusCode());
    }
}
