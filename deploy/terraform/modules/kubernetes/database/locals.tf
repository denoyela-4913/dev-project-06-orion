# Base de données de l'application : un PostgreSQL à une instance, géré à part de la release Helm. Un `helm rollback` ou
# un `helm uninstall` ne touche donc ni à la base ni à son mot de passe. Une seule instance reste un point de panne
# unique : la haute disponibilité est hors périmètre. Sur un vrai hébergement, préférer une base gérée.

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
