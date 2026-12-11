# Ce qui change d'un environnement à l'autre, sans cluster : les fournisseurs sont simulés.
mock_provider "kubernetes" {}
mock_provider "helm" {}
mock_provider "random" {}

variables {
  environment = "staging"
  image_tag   = "1.2.3"
}

run "le_staging_a_une_base_dans_son_espace" {
  assert {
    condition     = length(module.database) == 1 && output.namespace == "microcrm-staging"
    error_message = "staging : espace microcrm-staging et base PostgreSQL"
  }
}

run "le_dev_n_a_pas_de_base" {
  variables {
    environment = "dev"
  }
  assert {
    condition     = length(module.database) == 0
    error_message = "dev : pas de base séparée"
  }
}

run "un_environnement_inconnu_est_refuse" {
  command = plan
  variables {
    environment = "demo"
  }
  expect_failures = [var.environment]
}
