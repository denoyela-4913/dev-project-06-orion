resource "kubernetes_stateful_set_v1" "database" {
  metadata {
    name      = local.name
    namespace = var.namespace
    labels    = local.labels
  }

  # Attend que la base réponde avant que Terraform installe l'application (qui la contacte au démarrage).
  wait_for_rollout = true

  spec {
    service_name = kubernetes_service_v1.database.metadata[0].name
    replicas     = 1

    selector {
      match_labels = local.labels
    }

    template {
      metadata {
        labels = local.labels
      }

      spec {
        automount_service_account_token = false

        # Niveau « restricted » du pod (l'espace de noms le impose) : 999 est l'utilisateur `postgres` de l'image,
        # fs_group rend le volume inscriptible par lui.
        security_context {
          run_as_non_root = true
          run_as_user     = 999
          run_as_group    = 999
          fs_group        = 999
          seccomp_profile {
            type = "RuntimeDefault"
          }
        }

        container {
          name  = "postgresql"
          image = var.image

          env {
            name  = "POSTGRES_DB"
            value = "microcrm"
          }
          env {
            name  = "POSTGRES_USER"
            value = "microcrm"
          }
          env {
            name  = "POSTGRES_PASSWORD_FILE"
            value = "/run/secrets/db/password"
          }

          port {
            name           = "postgresql"
            container_port = 5432
          }

          # `run_as_non_root` est répété ici : le fournisseur écrit sinon `false` sur le conteneur, que le niveau
          # « restricted » refuse.
          security_context {
            run_as_non_root            = true
            allow_privilege_escalation = false
            read_only_root_filesystem  = true
            capabilities {
              drop = ["ALL"]
            }
          }

          readiness_probe {
            exec {
              command = ["pg_isready", "-U", "microcrm", "-d", "microcrm"]
            }
            period_seconds    = 5
            timeout_seconds   = 3
            failure_threshold = 6
          }

          liveness_probe {
            exec {
              command = ["pg_isready", "-U", "microcrm", "-d", "microcrm"]
            }
            period_seconds    = 10
            timeout_seconds   = 3
            failure_threshold = 6
          }

          resources {
            requests = {
              cpu                 = "100m"
              memory              = "256Mi"
              "ephemeral-storage" = "100Mi"
            }
            limits = {
              memory              = "512Mi"
              "ephemeral-storage" = "500Mi"
            }
          }

          # PostgreSQL 18 : le volume se monte sur /var/lib/postgresql (et non plus .../data).
          volume_mount {
            name       = "data"
            mount_path = "/var/lib/postgresql"
          }
          volume_mount {
            name       = "tmp"
            mount_path = "/tmp"
          }
          volume_mount {
            name       = "run"
            mount_path = "/var/run/postgresql"
          }
          volume_mount {
            name       = "secret"
            mount_path = "/run/secrets/db"
            read_only  = true
          }
        }

        volume {
          name = "tmp"
          empty_dir {}
        }
        volume {
          name = "run"
          empty_dir {}
        }
        volume {
          name = "secret"
          secret {
            secret_name = kubernetes_secret_v1.database.metadata[0].name
          }
        }
      }
    }

    volume_claim_template {
      metadata {
        name = "data"
      }

      spec {
        access_modes       = ["ReadWriteOnce"]
        storage_class_name = var.storage_class_name == "" ? null : var.storage_class_name
        resources {
          requests = {
            storage = var.storage_size
          }
        }
      }
    }
  }
}
