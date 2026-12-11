# Tests du module avec des fournisseurs simulés : aucun cluster n'est nécessaire (`terraform test`).
mock_provider "kubernetes" {}
mock_provider "random" {}

variables {
  namespace   = "microcrm-test"
  environment = "staging"
}

run "the_database_runs_as_non_root_without_extra_privileges" {
  command = plan

  assert {
    condition = (
      kubernetes_stateful_set_v1.database.spec[0].template[0].spec[0].container[0].security_context[0].run_as_non_root &&
      !kubernetes_stateful_set_v1.database.spec[0].template[0].spec[0].container[0].security_context[0].allow_privilege_escalation &&
      kubernetes_stateful_set_v1.database.spec[0].template[0].spec[0].container[0].security_context[0].read_only_root_filesystem
    )
    error_message = "La base doit tourner sans root, sans élévation de droits et avec un système de fichiers en lecture seule."
  }
}

run "the_image_is_pinned_by_digest" {
  command = plan

  assert {
    condition     = can(regex("@sha256:[0-9a-f]{64}$", kubernetes_stateful_set_v1.database.spec[0].template[0].spec[0].container[0].image))
    error_message = "L'image de la base doit être épinglée par empreinte."
  }
}

run "the_password_is_a_file_not_an_environment_variable" {
  command = plan

  assert {
    condition = alltrue([
      for e in kubernetes_stateful_set_v1.database.spec[0].template[0].spec[0].container[0].env : e.name != "POSTGRES_PASSWORD"
    ])
    error_message = "Le mot de passe ne doit pas passer par l'environnement du conteneur (POSTGRES_PASSWORD_FILE)."
  }
}

run "only_the_back_of_the_release_can_reach_the_database" {
  command = plan

  variables {
    release_name = "demo"
  }

  assert {
    condition = (
      kubernetes_network_policy_v1.database.spec[0].ingress[0].from[0].pod_selector[0].match_labels["app.kubernetes.io/component"] == "back" &&
      kubernetes_network_policy_v1.database.spec[0].ingress[0].from[0].pod_selector[0].match_labels["app.kubernetes.io/instance"] == "demo"
    )
    error_message = "Seul le back de la release doit joindre la base."
  }
}
