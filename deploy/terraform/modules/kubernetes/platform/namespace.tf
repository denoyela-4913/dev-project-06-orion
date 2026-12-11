# Socle d'un environnement : l'espace de noms et ses garde-fous. Rien de propre à l'application ici.

resource "kubernetes_namespace_v1" "this" {
  metadata {
    name = var.namespace

    labels = {
      "app.kubernetes.io/part-of"    = "microcrm"
      "app.kubernetes.io/managed-by" = "terraform"
      environment                    = var.environment

      # Niveau « restricted » des normes de sécurité des pods : Kubernetes refuse tout pod qui tourne en root,
      # peut gagner des droits ou garde des capacités autres que NET_BIND_SERVICE.
      "pod-security.kubernetes.io/enforce" = "restricted"
      "pod-security.kubernetes.io/warn"    = "restricted"
    }
  }
}
