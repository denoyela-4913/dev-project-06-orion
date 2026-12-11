# Droits propres à la production éphémère : l'état Terraform distant (détruit par un autre job que celui qui l'a créé),
# l'échéance de la session et, depuis EKS, la sauvegarde de session : sans machine, c'est le job qui l'écrit et la relit
# (des données personnelles passent par le runner). Il ne supprime aucune sauvegarde et ne relit pas l'historique.
# Document vide pour le staging.
data "aws_iam_policy_document" "production" {
  dynamic "statement" {
    for_each = var.production ? {
      ListerLEtat = { actions = ["s3:ListBucket"], resources = ["arn:aws:s3:::${var.name}-etat-*"] }
      EtatTerraform = {
        actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"] # DeleteObject : le verrou
        resources = [for key in ["production", "eks", "eks-app"] : "arn:aws:s3:::${var.name}-etat-*/${key}.tfstate*"]
      }
      EcheanceDeLaSession = {
        actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        resources = ["arn:aws:s3:::${var.name}-sauvegardes-*/sessions/echeance"]
      }
      ListerLesSauvegardes = { actions = ["s3:ListBucket"], resources = ["arn:aws:s3:::${var.name}-sauvegardes-*"] }
      CopieDeSession = {
        actions   = ["s3:GetObject", "s3:PutObject"]
        resources = ["arn:aws:s3:::${var.name}-sauvegardes-*/sessions/derniere.dump"]
      }
      SauvegardeDatee = { actions = ["s3:PutObject"], resources = ["arn:aws:s3:::${var.name}-sauvegardes-*/${var.name}-*.dump"] }
    } : {}

    content {
      sid       = statement.key
      actions   = statement.value.actions
      resources = statement.value.resources
    }
  }
}
