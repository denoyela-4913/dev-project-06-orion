# Seul le back de la release joint la base : ni le front, ni un autre pod de l'espace de noms.
resource "kubernetes_network_policy_v1" "database" {
  metadata {
    name      = local.name
    namespace = var.namespace
    labels    = local.labels
  }

  spec {
    pod_selector {
      match_labels = local.labels
    }
    policy_types = ["Ingress"]

    ingress {
      from {
        pod_selector {
          match_labels = local.back_labels
        }
      }
      ports {
        port     = "5432"
        protocol = "TCP"
      }
    }
  }
}
