# L'application sur EKS : les modules des environnements Kubernetes, plus la classe de stockage qu'EKS n'a pas.
# Mêmes quotas que environments/production et staging (le staging doit être identique à la production).
resource "kubernetes_storage_class_v1" "database" {
  metadata {
    name = "gp3"
  }

  storage_provisioner = var.storage_provisioner
  # Détruit avec la demande de volume : un disque gardé resterait facturé. Les données passent par la sauvegarde S3.
  reclaim_policy      = "Delete"
  volume_binding_mode = "WaitForFirstConsumer" # le volume naît dans la zone du nœud qui le monte
  parameters = {
    type      = "gp3"
    encrypted = "true"
  }
}

module "platform" {
  source = "../modules/platform"

  namespace   = "microcrm-${var.environment}"
  environment = var.environment

  quota = {
    pods            = 20
    requests_cpu    = "2"
    requests_memory = "3Gi"
    limits_memory   = "6Gi"
    storage         = "20Gi"
  }
}

module "database" {
  source = "../modules/database"

  namespace          = module.platform.namespace
  environment        = var.environment
  storage_class_name = kubernetes_storage_class_v1.database.metadata[0].name
}

module "microcrm" {
  source = "../modules/microcrm"

  namespace               = module.platform.namespace
  environment             = var.environment
  image_tag               = var.image_tag
  image_digests           = var.image_digests
  image_repository_prefix = var.image_repository_prefix
  public_url              = var.public_url
  # Pas d'ingress_host : l'API n'a pas d'authentification, aucun accès depuis Internet.

  depends_on = [module.database]
}
