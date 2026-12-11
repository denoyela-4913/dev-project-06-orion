# Contrôles sans cluster : les fournisseurs sont simulés.
mock_provider "kubernetes" {}
mock_provider "helm" {}
mock_provider "random" {}

variables {
  environment = "production"
  image_tag   = "1.2.3"
}

run "les_volumes_de_la_base_sont_des_ebs_chiffres" {
  assert {
    condition = (kubernetes_storage_class_v1.database.storage_provisioner == "ebs.csi.aws.com"
      && kubernetes_storage_class_v1.database.parameters.type == "gp3"
    && kubernetes_storage_class_v1.database.parameters.encrypted == "true")
    error_message = "EKS n'a pas de classe de stockage par défaut : gp3 chiffré"
  }
  assert {
    condition     = module.application.storage_class_name == kubernetes_storage_class_v1.database.metadata[0].name
    error_message = "la base doit demander son volume à cette classe"
  }
  assert {
    condition     = kubernetes_storage_class_v1.database.reclaim_policy == "Delete"
    error_message = "un volume gardé après destruction resterait facturé"
  }
}

run "aucun_acces_depuis_internet" {
  assert {
    condition     = yamldecode(module.application.values[length(module.application.values) - 1]).ingress.enabled == false
    error_message = "l'ingress des valeurs de production doit être coupé"
  }
  assert {
    condition     = yamldecode(module.application.values[length(module.application.values) - 1]).publicUrl == "http://localhost:18080"
    error_message = "l'origine du navigateur est celle du port-forward"
  }
}

run "l_environnement_nomme_l_espace" {
  variables {
    environment = "staging"
  }
  assert {
    condition     = output.namespace == "microcrm-staging"
    error_message = "espace de noms de l'environnement"
  }
}
