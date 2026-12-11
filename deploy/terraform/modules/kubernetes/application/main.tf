# Une installation de MicroCRM sur un cluster : le socle, la base, puis l'application. Le même module sert sur le poste, en
# CI et sur EKS ; seules les valeurs et le dossier appliqué (deploy/terraform/stacks) changent.

module "platform" {
  source = "../platform"

  namespace   = "microcrm-${var.environment}"
  environment = var.environment
  quota       = var.quota
}

# Base PostgreSQL, à part de la release Helm de l'application (un retour arrière Helm ne la touche pas). Pas en dev.
module "database" {
  source = "../database"
  count  = var.environment == "dev" ? 0 : 1

  namespace          = module.platform.namespace
  environment        = var.environment
  storage_class_name = var.storage_class_name
}

module "release" {
  source = "../release"

  namespace               = module.platform.namespace
  environment             = var.environment
  image_tag               = var.image_tag
  image_repository_prefix = var.image_repository_prefix
  image_digests           = var.image_digests
  image_pull_secrets      = var.image_pull_secrets
  public_url              = var.public_url
  ingress_host            = var.ingress_host

  # Le back contacte la base au démarrage : elle doit exister (et être prête) avant l'installation du chart.
  depends_on = [module.database]
}
