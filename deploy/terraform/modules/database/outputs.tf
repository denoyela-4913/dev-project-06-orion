output "host" {
  description = "Nom du service de la base (à donner au chart : database.host)."
  value       = kubernetes_service_v1.database.metadata[0].name
}

output "secret_name" {
  description = "Secret du mot de passe, clé « password » (à donner au chart : database.secretName)."
  value       = kubernetes_secret_v1.database.metadata[0].name
}

output "storage_class_name" {
  description = "Classe demandée pour le volume de la base ; null : celle du cluster."
  value       = kubernetes_stateful_set_v1.database.spec[0].volume_claim_template[0].spec[0].storage_class_name
}
