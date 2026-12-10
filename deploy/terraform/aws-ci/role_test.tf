# --- Rôle d'essai : les droits de la CI, depuis un poste ---------------------------------------------------------------
# Sert à trouver un droit manquant avant de pousser : `AWS_PROFILE=<profil de ce rôle> scripts/aws/staging_aws.sh all`.
# Créé seulement sur demande (`create_test_role`). Seul le rôle IAM de la personne qui applique le module peut le prendre :
# aucun numéro de compte ni nom d'utilisateur n'est écrit dans le dépôt. Il n'essaie pas la confiance OIDC de la CI.
data "aws_iam_session_context" "current" {
  count = var.create_test_role ? 1 : 0
  arn   = data.aws_caller_identity.current.arn
}

data "aws_iam_policy_document" "essai_trust" {
  count = var.create_test_role ? 1 : 0

  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = [data.aws_iam_session_context.current[0].issuer_arn]
    }
  }
}

resource "aws_iam_role" "essai" {
  count                = var.create_test_role ? 1 : 0
  name                 = "${var.name}-essai"
  description          = "Essais depuis un poste avec les droits de la CI du staging jetable."
  assume_role_policy   = data.aws_iam_policy_document.essai_trust[0].json
  max_session_duration = 3600 # prendre un rôle depuis une session déjà prise limite la durée à 1 h
}

resource "aws_iam_role_policy" "essai" {
  count  = var.create_test_role ? 1 : 0
  name   = "staging-jetable"
  role   = aws_iam_role.essai[0].id
  policy = data.aws_iam_policy_document.permissions.json
}
