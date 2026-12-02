# Base de données de l'application : un PostgreSQL à une instance, géré à part de la release Helm. Un `helm rollback` ou
# un `helm uninstall` ne touche donc ni à la base ni à son mot de passe. Une seule instance reste un point de panne
# unique : la haute disponibilité est hors périmètre (docs/BACKLOG.md). Sur un vrai hébergement, préférer une base gérée.

locals {
  name = "${var.release_name}-db"
  labels = {
    "app.kubernetes.io/name"       = "microcrm-db"
    "app.kubernetes.io/instance"   = var.release_name
    "app.kubernetes.io/component"  = "db"
    "app.kubernetes.io/part-of"    = "microcrm"
    "app.kubernetes.io/managed-by" = "terraform"
    environment                    = var.environment
  }
  # Les mêmes étiquettes que le sélecteur du back dans le chart (templates/_helpers.tpl).
  back_labels = {
    "app.kubernetes.io/name"      = "microcrm"
    "app.kubernetes.io/instance"  = var.release_name
    "app.kubernetes.io/component" = "back"
  }
}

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
