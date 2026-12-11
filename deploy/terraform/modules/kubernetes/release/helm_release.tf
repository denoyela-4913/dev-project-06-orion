# La release Helm de l'application. Le chart est celui du dépôt : mêmes gabarits que scripts/deploy/deploy.sh.
resource "helm_release" "microcrm" {
  name      = var.release_name
  namespace = var.namespace
  chart     = local.chart

  # Même ordre que scripts/deploy/deploy.sh : réglages partagés par staging et production, puis ceux de l'environnement.
  values = concat(
    var.environment == "dev" ? [] : [file("${local.chart}/values-prodlike.yaml")],
    [
      file("${local.chart}/values-${var.environment}.yaml"),
      yamlencode(local.overrides),
    ],
  )

  # Attend que les pods soient prêts ; sinon, annule (retour à la révision précédente).
  wait            = true
  atomic          = true
  cleanup_on_fail = true
  timeout         = var.timeout_seconds
  max_history     = 10
}
