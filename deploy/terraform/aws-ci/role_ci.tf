# Qui peut prendre le rôle : un job du dépôt, lancé dans l'environnement GitHub voulu, et personne d'autre.
# - `aud` : le jeton est destiné à AWS ;
# - `sub` en égalité stricte (pas de joker) : une PR venue d'un fork, une autre branche ou un autre dépôt n'a pas le
#   même `sub`. Avec un environnement, ce sont ses règles (relecteurs, branches autorisées) qui décident.
data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["${local.subject_prefix}:environment:${var.github_environment}"]
    }
  }
}

resource "aws_iam_role" "ci" {
  name                 = "${var.name}-ci"
  description          = "CI GitHub : répétition de la mise en production sur le staging jetable (OIDC, sans secret)."
  assume_role_policy   = data.aws_iam_policy_document.trust.json
  max_session_duration = var.max_session_hours * 3600
}

# Droits : ceux de deploy/terraform/aws, limités au préfixe du staging chaque fois qu'AWS sait le faire. Un refus en
# CI ou avec le rôle d'essai indique le droit manquant. La liste ci-dessous est la seule : le document appliqué et les
# déclarations que les tests contrôlent (`ci_statements`) en sont tirés, un fichier oublié ne passerait pas inaperçu.
locals {
  ci_documents = [
    data.aws_iam_policy_document.network,
    data.aws_iam_policy_document.iam,
    data.aws_iam_policy_document.storage,
    data.aws_iam_policy_document.monitoring,
    data.aws_iam_policy_document.access,
    data.aws_iam_policy_document.production,
  ]
  ci_statements = flatten(local.ci_documents[*].statement)
}

data "aws_iam_policy_document" "permissions" {
  source_policy_documents = local.ci_documents[*].json
}

resource "aws_iam_role_policy" "ci" {
  name   = "staging-jetable"
  role   = aws_iam_role.ci.id
  policy = data.aws_iam_policy_document.permissions.json
}

