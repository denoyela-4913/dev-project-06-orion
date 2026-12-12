# Le cluster, ses deux nœuds et ses extensions. Les rôles de nœud n'ont pas SSH : aucun accès aux machines.
resource "aws_eks_cluster" "this" {
  name     = var.name
  version  = var.kubernetes_version
  role_arn = aws_iam_role.cluster.arn

  vpc_config {
    subnet_ids = aws_subnet.public[*].id
    # API joignable d'Internet : les runners de la CI n'ont pas d'adresse fixe. L'accès exige une identité AWS inscrite.
    endpoint_public_access  = true
    endpoint_private_access = true
  }

  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = true
  }

  # Après la fin du support standard, AWS met le cluster à niveau au lieu de facturer le support étendu.
  upgrade_policy {
    support_type = "STANDARD"
  }

  depends_on = [aws_iam_role_policy_attachment.cluster]
}

resource "aws_eks_node_group" "this" {
  cluster_name    = aws_eks_cluster.this.name
  node_group_name = var.name
  node_role_arn   = aws_iam_role.node.arn
  subnet_ids      = aws_subnet.public[*].id
  instance_types  = [var.node_instance_type]

  scaling_config {
    desired_size = 2
    min_size     = 2
    max_size     = 2
  }

  depends_on = [aws_iam_role_policy_attachment.node, aws_route_table_association.public, aws_eks_addon.vpc_cni]
}

# Le réseau des pods est installé avant les nœuds. `enableNetworkPolicy` : sans lui, les NetworkPolicy sont ignorées.
resource "aws_eks_addon" "vpc_cni" {
  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = "vpc-cni"
  configuration_values        = jsonencode({ enableNetworkPolicy = "true" })
  resolve_conflicts_on_create = "OVERWRITE" # EKS en installe déjà une version non gérée
}

resource "aws_eks_addon" "kube_proxy" {
  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = "kube-proxy"
  resolve_conflicts_on_create = "OVERWRITE"
}

# Ces extensions ont des pods ordinaires : elles attendent les nœuds.
resource "aws_eks_addon" "coredns" {
  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = "coredns"
  resolve_conflicts_on_create = "OVERWRITE"

  depends_on = [aws_eks_node_group.this]
}

resource "aws_eks_addon" "pod_identity" {
  cluster_name = aws_eks_cluster.this.name
  addon_name   = "eks-pod-identity-agent"

  depends_on = [aws_eks_node_group.this]
}

# Volumes EBS de la base. Étiquetés : un volume resté après la destruction se retrouve (et reste facturé sinon).
resource "aws_eks_addon" "ebs" {
  cluster_name         = aws_eks_cluster.this.name
  addon_name           = "aws-ebs-csi-driver"
  configuration_values = jsonencode({ controller = { extraVolumeTags = { Projet = "${var.name}-eks" } } })

  pod_identity_association {
    role_arn        = aws_iam_role.ebs.arn
    service_account = "ebs-csi-controller-sa"
  }

  depends_on = [aws_eks_addon.pod_identity, aws_iam_role_policy_attachment.ebs]
}

resource "aws_eks_access_entry" "admin" {
  count = var.admin_principal_arn == "" ? 0 : 1

  cluster_name  = aws_eks_cluster.this.name
  principal_arn = var.admin_principal_arn
}

resource "aws_eks_access_policy_association" "admin" {
  count = var.admin_principal_arn == "" ? 0 : 1

  cluster_name  = aws_eks_cluster.this.name
  principal_arn = aws_eks_access_entry.admin[0].principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }
}

# La CI (promotion, arrêt à l'échéance) doit aussi entrer dans un cluster créé depuis un poste. Son rôle, `<nom>-ci`, est
# celui de deploy/terraform/aws-ci (un préalable : le plafond des rôles vient de là). Quand c'est la CI qui crée, elle a
# déjà son entrée de créateur ; EKS refuse deux entrées pour un même rôle. L'ARN du créateur se lit sans droit IAM en plus.
# Limite : une ouverture ratée par la CI ne se reprend pas depuis un poste (« stop --sans-sauvegarde », puis « start »).
locals {
  ci_role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${var.name}-ci"
  add_ci_access = (!strcontains(data.aws_caller_identity.current.arn, ":assumed-role/${var.name}-ci/")
  && var.admin_principal_arn != local.ci_role_arn)
}

resource "aws_eks_access_entry" "ci" {
  count = local.add_ci_access ? 1 : 0

  cluster_name  = aws_eks_cluster.this.name
  principal_arn = local.ci_role_arn
}

resource "aws_eks_access_policy_association" "ci" {
  count = local.add_ci_access ? 1 : 0

  cluster_name  = aws_eks_cluster.this.name
  principal_arn = aws_eks_access_entry.ci[0].principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }
}
