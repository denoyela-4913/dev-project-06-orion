# Réseau et instance. Le rôle ne doit pas pouvoir toucher la production, qui vit dans la même région : ce qui modifie
# ou détruit n'agit que sur des ressources étiquetées `Projet=<préfixe du staging>` (étiquette posée par Terraform à la
# création, `default_tags`). La production porte une autre valeur de `Projet`.
data "aws_iam_policy_document" "network" {
  statement {
    sid       = "Ec2Lecture"
    actions   = ["ec2:Describe*"]
    resources = ["*"] # les actions de lecture n'acceptent pas de ressource

    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.region]
    }
  }

  # Créer ne peut pas être limité par étiquette de façon fiable (la ressource n'existe pas encore) : la région borne.
  statement {
    sid = "Ec2Creer"
    actions = [
      "ec2:CreateVpc", "ec2:CreateSubnet", "ec2:CreateInternetGateway", "ec2:CreateRouteTable",
      "ec2:CreateSecurityGroup",
    ]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.region]
    }
  }

  # Une étiquette ne se pose qu'à la création : sinon le rôle pourrait étiqueter une ressource de la production « staging »
  # puis la détruire.
  statement {
    sid       = "Ec2EtiquettesALaCreationSeulement"
    actions   = ["ec2:CreateTags"]
    resources = ["arn:aws:ec2:${var.region}:${local.account}:*/*"]

    condition {
      test     = "StringEquals"
      variable = "ec2:CreateAction"
      values = [
        "CreateVpc", "CreateSubnet", "CreateInternetGateway", "CreateRouteTable", "CreateSecurityGroup", "RunInstances",
        "AuthorizeSecurityGroupEgress", "AuthorizeSecurityGroupIngress",
      ]
    }
  }

  # Règles d'un groupe de sécurité (premier essai du 09/12 : `AuthorizeSecurityGroupEgress` refusé sur `security-group-rule/*`).
  # Ces actions touchent deux types de ressources : le groupe (étiquette `Projet` exigée, déclaration ci-dessous) et la règle, qui n'existe pas
  # encore à sa création et ne peut donc pas porter d'étiquette à tester. La règle est autorisée sans condition : elle ne vit que dans un
  # groupe, et seuls les groupes du staging sont accessibles. Ses étiquettes se posent à la création (voir `CreateAction` plus haut).
  statement {
    sid = "Ec2ReglesDeGroupeDeSecurite"
    actions = [
      "ec2:AuthorizeSecurityGroupEgress", "ec2:AuthorizeSecurityGroupIngress",
      "ec2:RevokeSecurityGroupEgress", "ec2:RevokeSecurityGroupIngress", "ec2:ModifySecurityGroupRules",
    ]
    resources = ["arn:aws:ec2:${var.region}:${local.account}:security-group-rule/*"]
  }

  statement {
    sid = "Ec2ModifierEtDetruireLeStagingSeulement"
    actions = [
      "ec2:DeleteVpc", "ec2:ModifyVpcAttribute", "ec2:DeleteSubnet", "ec2:ModifySubnetAttribute",
      "ec2:DeleteInternetGateway", "ec2:AttachInternetGateway", "ec2:DetachInternetGateway",
      "ec2:DeleteRouteTable", "ec2:CreateRoute", "ec2:DeleteRoute", "ec2:AssociateRouteTable",
      "ec2:DisassociateRouteTable", "ec2:DeleteSecurityGroup", "ec2:AuthorizeSecurityGroupEgress",
      "ec2:AuthorizeSecurityGroupIngress", "ec2:RevokeSecurityGroupEgress", "ec2:RevokeSecurityGroupIngress",
      "ec2:TerminateInstances", "ec2:ModifyInstanceAttribute", "ec2:ModifyInstanceMetadataOptions",
    ]
    resources = ["arn:aws:ec2:${var.region}:${local.account}:*/*"]

    condition {
      test     = "StringEquals"
      variable = "ec2:ResourceTag/Projet"
      # La production a aussi un réseau pour son cluster, étiqueté « -eks » (deploy/terraform/aws-eks).
      values = var.production ? [var.name, "${var.name}-eks"] : [var.name]
    }
  }

  # Lancer une instance : seulement des types prévus (une demande détournée ne peut pas démarrer une machine coûteuse)…
  statement {
    sid       = "Ec2LancerUneInstanceDUnTypePrevu"
    actions   = ["ec2:RunInstances"]
    resources = ["arn:aws:ec2:${var.region}:${local.account}:instance/*"]

    condition {
      test     = "StringEquals"
      variable = "ec2:InstanceType"
      values   = var.allowed_instance_types
    }
  }

  # … et les autres ressources que `RunInstances` utilise (disque, interface réseau, sous-réseau, groupe, image).
  statement {
    sid     = "Ec2LancerUneInstanceRessourcesAssociees"
    actions = ["ec2:RunInstances"]
    resources = [
      "arn:aws:ec2:${var.region}:${local.account}:volume/*",
      "arn:aws:ec2:${var.region}:${local.account}:network-interface/*",
      "arn:aws:ec2:${var.region}:${local.account}:subnet/*",
      "arn:aws:ec2:${var.region}:${local.account}:security-group/*",
      "arn:aws:ec2:${var.region}::image/*",
    ]
  }
}
