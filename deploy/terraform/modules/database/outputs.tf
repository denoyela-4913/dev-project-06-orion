output "host" {
  description = "Nom du service de la base (à donner au chart : database.host)."
  value       = kubernetes_service_v1.database.metadata[0].name
}

output "secret_name" {
  description = "Secret du mot de passe, clé « password » (à donner au chart : database.secretName)."
  value       = kubernetes_secret_v1.database.metadata[0].name
}
