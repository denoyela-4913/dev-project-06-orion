# Valeurs par défaut des conteneurs qui n'en déclarent pas (pod temporaire de sauvegarde, tests) : sans elles,
# le quota les refuserait.
resource "kubernetes_limit_range_v1" "this" {
  metadata {
    name      = "container-defaults"
    namespace = kubernetes_namespace_v1.this.metadata[0].name
  }

  spec {
    limit {
      type = "Container"
      default = {
        memory = "256Mi"
      }
      default_request = {
        cpu    = "20m"
        memory = "64Mi"
      }
    }
  }
}
