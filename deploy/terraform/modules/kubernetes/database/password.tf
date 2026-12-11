# Généré une fois et gardé dans l'état Terraform : un second `apply` ne le change pas (PostgreSQL ne le relit pas après
# l'initialisation du volume, un changement couperait le back). L'état contient donc ce secret : à protéger (backend
# distant chiffré avant tout vrai hébergement, docs/DEPLOIEMENT.md).
resource "random_password" "database" {
  length  = 32
  special = false
}

resource "kubernetes_secret_v1" "database" {
  metadata {
    name      = local.name
    namespace = var.namespace
    labels    = local.labels
  }

  data = {
    password = random_password.database.result
  }
}
