# Environnement « staging » : le socle, puis l'application.

module "platform" {
  source = "../../modules/platform"

  namespace   = "microcrm-staging"
  environment = "staging"

  # Identique à la production (scripts/deploy/check_parity.sh).
  quota = {
    pods            = 20
    requests_cpu    = "2"
    requests_memory = "3Gi"
    limits_memory   = "6Gi"
    storage         = "20Gi"
  }
}

# Base PostgreSQL, à part de la release Helm de l'application (un retour arrière Helm ne la touche pas).
module "database" {
  source = "../../modules/database"

  namespace   = module.platform.namespace
  environment = "staging"
}

module "microcrm" {
  source = "../../modules/microcrm"

  namespace               = module.platform.namespace
  environment             = "staging"
  image_tag               = var.image_tag
  image_repository_prefix = var.image_repository_prefix
  image_digests           = var.image_digests
  image_pull_secrets      = var.image_pull_secrets
  public_url              = var.public_url
  ingress_host            = var.ingress_host

  # Le back contacte la base au démarrage : elle doit exister (et être prête) avant l'installation du chart.
  depends_on = [module.database]
}
