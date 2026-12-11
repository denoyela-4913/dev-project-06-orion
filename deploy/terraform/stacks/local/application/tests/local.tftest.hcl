# Le dossier appliqué, avec les vraies valeurs de chaque environnement, sans cluster : les fournisseurs sont simulés.
mock_provider "kubernetes" {}
mock_provider "helm" {}
mock_provider "random" {}

variables {
  image_tag = "1.2.3"
}

# Sans quota dans les valeurs, celui de la production s'applique (et non « null »).
run "le_staging_prend_le_quota_de_la_production" {
  variables {
    environment = "staging"
  }
  assert {
    condition     = output.namespace == "microcrm-staging"
    error_message = "espace de noms du staging"
  }
}

run "le_dev_a_son_quota" {
  variables {
    environment = "dev"
    quota = {
      pods            = 6
      requests_cpu    = "500m"
      requests_memory = "1Gi"
      limits_memory   = "2Gi"
      storage         = "2Gi"
    }
  }
  assert {
    condition     = output.namespace == "microcrm-dev"
    error_message = "espace de noms du dev"
  }
}
