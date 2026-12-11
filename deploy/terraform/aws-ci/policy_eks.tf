# Droits de la production sur EKS, dans une politique à part (une politique en ligne est limitée en taille) et le plafond
# des trois rôles du cluster (deploy/terraform/aws-eks). Production seulement. La CI crée ces rôles mais ne peut ni leur
# écrire de droits, ni leur attacher autre chose que les cinq politiques d'AWS prévues, ni toucher au plafond.
locals {
  eks_roles = [for suffix in ["cluster", "noeud", "ebs"] : "arn:aws:iam::${local.account}:role/${var.name}-eks-${suffix}"]
  eks_arn   = "arn:aws:eks:${var.region}:${local.account}"
}

# Plafond : l'union des services des cinq politiques d'AWS. Sans S3, STS ni IAM : même détourné (la CI choisit qui peut
# prendre ces rôles), un rôle du cluster n'atteint ni les sauvegardes ni les droits du compte.
data "aws_iam_policy_document" "eks_boundary" {
  count = var.production ? 1 : 0

  statement {
    sid = "ServicesDuCluster"
    actions = [
      "ec2:*", "autoscaling:*", "elasticloadbalancing:*", "kms:DescribeKey", "eks:DescribeCluster",
      "eks-auth:AssumeRoleForPodIdentity", "ecr:GetAuthorizationToken", "ecr:BatchCheckLayerAvailability",
      "ecr:GetDownloadUrlForLayer", "ecr:BatchGetImage",
    ]
    resources = ["*"] # un plafond ne donne rien : les droits réels sont ceux des politiques attachées

    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.region]
    }
  }

  statement {
    sid       = "RoleLieAuRepartiteur"
    actions   = ["iam:CreateServiceLinkedRole"]
    resources = ["arn:aws:iam::${local.account}:role/aws-service-role/elasticloadbalancing.amazonaws.com/*"]
  }
}

resource "aws_iam_policy" "eks_boundary" {
  count = var.production ? 1 : 0

  name        = "${var.name}-limite-eks"
  description = "Plafond des droits des roles du cluster EKS" # ASCII : AWS refuse les accents ici
  policy      = data.aws_iam_policy_document.eks_boundary[0].json
}

data "aws_iam_policy_document" "eks" {
  count = var.production ? 1 : 0

  statement {
    sid       = "LireLesVersionsEtClusters"
    actions   = ["eks:ListClusters", "eks:DescribeAddonVersions", "eks:DescribeClusterVersions"]
    resources = ["*"] # ces lectures n'acceptent pas de ressource
  }

  statement {
    sid = "GererLeClusterDeLaProduction"
    actions = [
      "eks:CreateCluster", "eks:CreateNodegroup", "eks:CreateAddon", "eks:CreateAccessEntry",
      "eks:CreatePodIdentityAssociation", "eks:Describe*", "eks:List*", "eks:Update*", "eks:Delete*",
      "eks:TagResource", "eks:UntagResource", "eks:AssociateAccessPolicy", "eks:DisassociateAccessPolicy",
    ]
    resources = [
      "${local.eks_arn}:cluster/${var.name}",
      "${local.eks_arn}:nodegroup/${var.name}/*",
      "${local.eks_arn}:addon/${var.name}/*",
      "${local.eks_arn}:access-entry/${var.name}/*",
      "${local.eks_arn}:podidentityassociation/${var.name}/*",
    ]
  }

  statement {
    sid       = "CreerLesRolesDuClusterAvecPlafond"
    actions   = ["iam:CreateRole"]
    resources = local.eks_roles

    condition {
      test     = "StringEquals"
      variable = "iam:PermissionsBoundary"
      values   = [aws_iam_policy.eks_boundary[0].arn]
    }
  }

  statement {
    sid       = "AttacherSeulementLesPolitiquesPrevues"
    actions   = ["iam:AttachRolePolicy", "iam:DetachRolePolicy"]
    resources = local.eks_roles

    condition {
      test     = "ArnEquals"
      variable = "iam:PolicyARN"
      values = [for policy in [
        "AmazonEKSClusterPolicy", "AmazonEKSWorkerNodePolicy", "AmazonEKS_CNI_Policy",
        "AmazonEC2ContainerRegistryPullOnly", "service-role/AmazonEBSCSIDriverPolicy",
      ] : "arn:aws:iam::aws:policy/${policy}"]
    }
    condition {
      test     = "StringEquals"
      variable = "iam:PermissionsBoundary"
      values   = [aws_iam_policy.eks_boundary[0].arn]
    }
  }

  statement {
    sid = "RolesDuCluster"
    actions = [
      "iam:DeleteRole", "iam:GetRole", "iam:TagRole", "iam:UntagRole", "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole",
    ]
    resources = local.eks_roles
  }

  statement {
    sid       = "PasserLesRolesAuCluster"
    actions   = ["iam:PassRole"]
    resources = local.eks_roles

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["eks.amazonaws.com", "ec2.amazonaws.com", "pods.eks.amazonaws.com"]
    }
  }

  statement {
    sid       = "RolesLiesDEks"
    actions   = ["iam:CreateServiceLinkedRole"]
    resources = ["arn:aws:iam::${local.account}:role/aws-service-role/*"]

    condition {
      test     = "StringEquals"
      variable = "iam:AWSServiceName"
      values   = ["eks.amazonaws.com", "eks-nodegroup.amazonaws.com"]
    }
  }

  # CreateNodegroup vérifie avec les droits de l'appelant que le rôle lié existe déjà ;
  # sans iam:GetRole il échoue (« missing permissions for iam:GetRole »), même si le rôle est là.
  statement {
    sid     = "LireLesRolesLiesDEks"
    actions = ["iam:GetRole"]
    resources = [
      "arn:aws:iam::${local.account}:role/aws-service-role/eks.amazonaws.com/*",
      "arn:aws:iam::${local.account}:role/aws-service-role/eks-nodegroup.amazonaws.com/*",
    ]
  }
}

resource "aws_iam_policy" "eks_ci" {
  count = var.production ? 1 : 0

  name        = "${var.name}-ci-eks"
  description = "CI GitHub : production sur EKS" # ASCII : AWS refuse les accents ici
  policy      = data.aws_iam_policy_document.eks[0].json
}

resource "aws_iam_role_policy_attachment" "eks_ci" {
  count = var.production ? 1 : 0

  role       = aws_iam_role.ci.name
  policy_arn = aws_iam_policy.eks_ci[0].arn
}
