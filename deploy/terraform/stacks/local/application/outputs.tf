output "namespace" {
  value = module.application.namespace
}

output "front_service" {
  description = "Service à joindre par port-forward quand l'ingress est désactivé."
  value       = module.application.front_service
}
