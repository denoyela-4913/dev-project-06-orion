output "namespace" {
  value = module.platform.namespace
}

output "front_service" {
  description = "Service à joindre par port-forward quand l'ingress est désactivé."
  value       = module.release.front_service
}

output "values" {
  description = "Valeurs données au chart, dans l'ordre."
  value       = module.release.values
}

output "storage_class_name" {
  description = "Classe demandée pour la base ; null : celle du cluster, ou pas de base."
  value       = one(module.database[*].storage_class_name)
}
