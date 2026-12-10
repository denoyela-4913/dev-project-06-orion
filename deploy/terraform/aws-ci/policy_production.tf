# Droits propres à la production éphémère : l'état Terraform distant (la machine est détruite par un autre job que celui
# qui l'a créée) et l'échéance de la session. Les sauvegardes sont écrites et relues par la machine, jamais par la CI.
# Document vide pour le staging.
data "aws_iam_policy_document" "production" {
  dynamic "statement" {
    for_each = var.production ? {
      ListerLEtat = { actions = ["s3:ListBucket"], resources = ["arn:aws:s3:::${var.name}-etat-*"] }
      EtatTerraform = {
        actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"] # DeleteObject : le verrou
        resources = ["arn:aws:s3:::${var.name}-etat-*/production.tfstate*"]
      }
      EcheanceDeLaSession = {
        actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        resources = ["arn:aws:s3:::${var.name}-sauvegardes-*/sessions/echeance"]
      }
    } : {}

    content {
      sid       = statement.key
      actions   = statement.value.actions
      resources = statement.value.resources
    }
  }
}
