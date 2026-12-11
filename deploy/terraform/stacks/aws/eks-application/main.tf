# MicroCRM sur EKS : le même module que sur le poste, avec les volumes EBS. Valeurs : envs/<environnement>.public.tfvars.

module "application" {
  source = "../../../modules/kubernetes/application"

  environment             = var.environment
  storage_class_name      = kubernetes_storage_class_v1.database.metadata[0].name
  image_tag               = var.image_tag
  image_digests           = var.image_digests
  image_repository_prefix = var.image_repository_prefix
  public_url              = var.public_url
  # Pas d'ingress_host : l'API n'a pas d'authentification, aucun accès depuis Internet.
}
