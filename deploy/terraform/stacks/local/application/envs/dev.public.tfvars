# Développement : pas de base séparée, une seule instance, quota réduit.
environment = "dev"
quota = {
  pods            = 6
  requests_cpu    = "500m"
  requests_memory = "1Gi"
  limits_memory   = "2Gi"
  storage         = "2Gi"
}
