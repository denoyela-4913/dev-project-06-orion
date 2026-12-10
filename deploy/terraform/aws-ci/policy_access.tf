# Image de la machine, commandes et tunnel Session Manager, identité.
data "aws_iam_policy_document" "access" {
  # Image Ubuntu : paramètre public publié par Canonical.
  statement {
    sid       = "ImageUbuntu"
    actions   = ["ssm:GetParameter"]
    resources = ["arn:aws:ssm:${var.region}::parameter/aws/service/canonical/*"]
  }

  # Commandes sur l'instance du staging et tunnel Session Manager : seulement sur une instance étiquetée du projet.
  statement {
    sid     = "CommandesSurLInstanceDuStaging"
    actions = ["ssm:SendCommand", "ssm:StartSession"]
    resources = [
      "arn:aws:ec2:${var.region}:${local.account}:instance/*",
    ]

    condition {
      test     = "StringEquals"
      variable = "ssm:resourceTag/Projet"
      values   = [var.name]
    }
  }

  statement {
    sid     = "DocumentsSessionManager"
    actions = ["ssm:SendCommand", "ssm:StartSession"]
    resources = [
      "arn:aws:ssm:${var.region}::document/AWS-RunShellScript",
      "arn:aws:ssm:${var.region}::document/AWS-StartPortForwardingSession",
      # Session sans document précisé (celle d'Ansible) : AWS contrôle le document de préférences du compte.
      "arn:aws:ssm:${var.region}:${local.account}:document/SSM-SessionManagerRunShell",
    ]
  }

  statement {
    sid       = "SuivreCommandesEtSessions"
    actions   = ["ssm:GetCommandInvocation", "ssm:ListCommandInvocations", "ssm:DescribeInstanceInformation", "ssm:TerminateSession", "ssm:ResumeSession"]
    resources = ["*"] # ces actions n'acceptent pas de restriction utile par ressource
  }

  statement {
    sid       = "IdentiteDuCompte"
    actions   = ["sts:GetCallerIdentity"]
    resources = ["*"]
  }
}
