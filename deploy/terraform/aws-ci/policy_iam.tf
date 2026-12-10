# Plafond des droits du rôle de la machine (permissions boundary) : quoi qu'on lui attache, il ne peut jamais faire plus
# que Session Manager et ses sauvegardes. Seul un administrateur peut le modifier. La CI ne lit aucun paramètre SSM par
# la machine (la politique gérée d'AWS le permettrait sur tout le compte).
data "aws_iam_policy_document" "instance_boundary" {
  statement {
    sid = "SessionManager"
    actions = [
      "ssm:DescribeAssociation", "ssm:DescribeDocument", "ssm:GetDeployablePatchSnapshotForInstance", "ssm:GetDocument",
      "ssm:GetManifest", "ssm:ListAssociations", "ssm:ListInstanceAssociations", "ssm:PutComplianceItems",
      "ssm:PutConfigurePackageResult", "ssm:PutInventory", "ssm:UpdateAssociationStatus",
      "ssm:UpdateInstanceAssociationStatus", "ssm:UpdateInstanceInformation",
      "ssmmessages:CreateControlChannel", "ssmmessages:CreateDataChannel", "ssmmessages:OpenControlChannel",
      "ssmmessages:OpenDataChannel", "ec2messages:AcknowledgeMessage", "ec2messages:DeleteMessage",
      "ec2messages:FailMessage", "ec2messages:GetEndpoint", "ec2messages:GetMessages", "ec2messages:SendReply",
    ]
    resources = ["*"] # ces actions n'acceptent pas de restriction utile par ressource
  }

  statement {
    sid     = "SauvegardesDuStaging"
    actions = ["s3:PutObject", "s3:GetObject", "s3:ListBucket"]
    resources = [
      "arn:aws:s3:::${var.name}-sauvegardes-*",
      "arn:aws:s3:::${var.name}-sauvegardes-*/*",
    ]
  }
}

# La machine de production envoie elle-même l'alerte d'échéance.
data "aws_iam_policy_document" "instance_boundary_all" {
  source_policy_documents = [data.aws_iam_policy_document.instance_boundary.json]

  dynamic "statement" {
    for_each = var.production ? [1] : []
    content {
      sid       = "AlerteDEcheance"
      actions   = ["sns:Publish"]
      resources = ["arn:aws:sns:${var.region}:${local.account}:${var.name}-alertes"]
    }
  }
}

resource "aws_iam_policy" "instance_boundary" {
  name        = "${var.name}-limite-instance"
  description = "Plafond des droits du role de la machine du staging" # ASCII : AWS refuse les accents ici
  policy      = data.aws_iam_policy_document.instance_boundary_all.json
}

# Rôle et profil de la machine du staging.
data "aws_iam_policy_document" "iam" {
  # Rôle et profil de la machine, désignés par leur nom EXACT : un préfixe `microcrm-staging-*` visait aussi le rôle de la CI,
  # qui pouvait alors réécrire ses propres droits (corrigé le 10/12/2026). Créer ce rôle ou lui donner des droits exige en
  # plus le plafond (`aws_iam_policy.instance_boundary`) : sans lui, la CI s'élèverait en passant par la machine.
  statement {
    sid       = "DonnerDesDroitsAuRoleDeLaMachineAvecPlafond"
    actions   = ["iam:CreateRole", "iam:PutRolePolicy", "iam:DeleteRolePolicy"]
    resources = ["arn:aws:iam::${local.account}:role/${var.name}-instance"]

    condition {
      test     = "StringEquals"
      variable = "iam:PermissionsBoundary"
      values   = [aws_iam_policy.instance_boundary.arn]
    }
  }

  statement {
    sid = "RoleEtProfilDeLaMachine"
    actions = [
      "iam:DeleteRole", "iam:GetRole", "iam:TagRole", "iam:UntagRole", "iam:UpdateRole",
      "iam:ListRolePolicies", "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole", "iam:GetRolePolicy",
      "iam:CreateInstanceProfile", "iam:DeleteInstanceProfile", "iam:GetInstanceProfile",
      "iam:TagInstanceProfile", "iam:AddRoleToInstanceProfile", "iam:RemoveRoleFromInstanceProfile",
    ]
    resources = [
      "arn:aws:iam::${local.account}:role/${var.name}-instance",
      "arn:aws:iam::${local.account}:instance-profile/${var.name}-instance",
    ]
  }

  statement {
    sid       = "SeulementLaPolitiqueSessionManager"
    actions   = ["iam:AttachRolePolicy", "iam:DetachRolePolicy"]
    resources = ["arn:aws:iam::${local.account}:role/${var.name}-instance"]

    condition {
      test     = "ArnEquals"
      variable = "iam:PolicyARN"
      values   = ["arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"]
    }
    condition {
      test     = "StringEquals"
      variable = "iam:PermissionsBoundary"
      values   = [aws_iam_policy.instance_boundary.arn]
    }
  }

  statement {
    sid       = "PasserLeRoleDInstanceAEc2"
    actions   = ["iam:PassRole"]
    resources = ["arn:aws:iam::${local.account}:role/${var.name}-instance"]

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ec2.amazonaws.com"]
    }
  }
}
