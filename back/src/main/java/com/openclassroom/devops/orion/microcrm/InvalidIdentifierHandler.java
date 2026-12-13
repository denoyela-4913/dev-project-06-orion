package com.openclassroom.devops.orion.microcrm;

import org.springframework.core.convert.ConversionFailedException;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ControllerAdvice;
import org.springframework.web.bind.annotation.ExceptionHandler;

// Spring Data REST convertit l'identifiant de l'adresse en Long ; « abc » levait une erreur 500, alors qu'il ne désigne
// aucune ressource : 404. Seule cette conversion est traitée ; toute autre reste une erreur du service.
@ControllerAdvice
public class InvalidIdentifierHandler {

    @ExceptionHandler
    public ResponseEntity<Void> handle(ConversionFailedException exception) {
        if (Long.class.equals(exception.getTargetType().getType())
                && exception.getCause() instanceof NumberFormatException) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND).build();
        }
        throw exception;
    }
}
