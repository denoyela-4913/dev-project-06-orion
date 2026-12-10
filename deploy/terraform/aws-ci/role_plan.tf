# --- Second rôle : lecture seule, pour les PR -----------------------------------------------------------------------------
# Une PR qui change deploy/** lance `staging_aws.sh plan` : il montre ce qui serait créé et ne crée rien. Le code de la PR
# s'exécute avec ce rôle, donc il ne reçoit que ce que `plan` lit sur un état vide : zones de disponibilité, image Ubuntu,
# identité. Aucune écriture, aucun accès au compartiment, aux instances ni à Session Manager. Environnement distinct, sans
# relecteur obligatoire (rien de facturé) ; le rôle du cycle complet reste derrière l'environnement `staging-aws`.
data "aws_iam_policy_document" "plan_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["${local.subject_prefix}:environment:${var.github_plan_environment}"]
    }
  }
}

resource "aws_iam_role" "plan" {
  name                 = "${var.name}-ci-plan"
  description          = "CI GitHub : plan Terraform du staging en lecture seule (OIDC, sans secret)."
  assume_role_policy   = data.aws_iam_policy_document.plan_trust.json
  max_session_duration = 3600 # le plan dure quelques minutes
}

data "aws_iam_policy_document" "plan" {
  statement {
    sid       = "ZonesDeDisponibilite"
    actions   = ["ec2:DescribeAvailabilityZones"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.region]
    }
  }

  statement {
    sid       = "ImageUbuntu"
    actions   = ["ssm:GetParameter"]
    resources = ["arn:aws:ssm:${var.region}::parameter/aws/service/canonical/*"]
  }

  # `sts:GetCallerIdentity` est toujours permis ; rien d'autre à écrire.
}

resource "aws_iam_role_policy" "plan" {
  name   = "plan-lecture-seule"
  role   = aws_iam_role.plan.id
  policy = data.aws_iam_policy_document.plan.json
}
