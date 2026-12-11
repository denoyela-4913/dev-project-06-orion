resource "kubernetes_service_v1" "database" {
  metadata {
    name      = local.name
    namespace = var.namespace
    labels    = local.labels
  }

  spec {
    selector = local.labels
    port {
      name        = "postgresql"
      port        = 5432
      target_port = "postgresql"
    }
  }
}
