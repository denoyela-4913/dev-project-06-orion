# Les trois rôles du cluster : plan de contrôle, nœuds, pilote des volumes. Chacun porte le plafond quand il est fourni.
data "aws_caller_identity" "current" {}

locals {
  boundary = var.permissions_boundary_name == "" ? null : "arn:aws:iam::${data.aws_caller_identity.current.account_id}:policy/${var.permissions_boundary_name}"
  trust = { for key, value in {
    cluster = { service = "eks.amazonaws.com", actions = ["sts:AssumeRole"] }
    node    = { service = "ec2.amazonaws.com", actions = ["sts:AssumeRole"] }
    ebs     = { service = "pods.eks.amazonaws.com", actions = ["sts:AssumeRole", "sts:TagSession"] }
    } : key => jsonencode({
      Version   = "2012-10-17"
      Statement = [{ Effect = "Allow", Action = value.actions, Principal = { Service = value.service } }]
  }) }
}

resource "aws_iam_role" "cluster" {
  name                 = "${var.name}-eks-cluster"
  permissions_boundary = local.boundary
  assume_role_policy   = local.trust.cluster
}

resource "aws_iam_role" "node" {
  name                 = "${var.name}-eks-noeud"
  permissions_boundary = local.boundary
  assume_role_policy   = local.trust.node
}

resource "aws_iam_role" "ebs" {
  name                 = "${var.name}-eks-ebs"
  permissions_boundary = local.boundary
  assume_role_policy   = local.trust.ebs
}

resource "aws_iam_role_policy_attachment" "cluster" {
  role       = aws_iam_role.cluster.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}

resource "aws_iam_role_policy_attachment" "node" {
  for_each = toset(["AmazonEKSWorkerNodePolicy", "AmazonEKS_CNI_Policy", "AmazonEC2ContainerRegistryPullOnly"])

  role       = aws_iam_role.node.name
  policy_arn = "arn:aws:iam::aws:policy/${each.value}"
}

resource "aws_iam_role_policy_attachment" "ebs" {
  role       = aws_iam_role.ebs.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
}
