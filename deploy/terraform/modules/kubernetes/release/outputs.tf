output "release_name" {
  value = helm_release.microcrm.name
}

output "front_service" {
  description = "Service à joindre (port-forward) quand l'ingress est désactivé."
  value       = "${helm_release.microcrm.name}-front"
}

output "values" {
  description = "Valeurs données au chart, dans l'ordre : les dernières l'emportent."
  value       = helm_release.microcrm.values
}
