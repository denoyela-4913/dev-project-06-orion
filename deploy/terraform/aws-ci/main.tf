# Rôle que la CI GitHub prend, sans aucun secret stocké, pour répéter la mise en production sur le staging jetable
# (scripts/aws/staging_aws.sh). À appliquer UNE FOIS, à la main, avec des droits d'administration (`aws login`) : ce module
# a son propre état local et n'est jamais détruit avec le staging, sans quoi la CI perdrait son accès à chaque cycle.
# Pas de verrou ni de sauvegarde de l'état : il ne contient que ce fournisseur et ce rôle, sans valeur sensible.

data "aws_caller_identity" "current" {}

locals {
  account = data.aws_caller_identity.current.account_id
  # Début du `sub` du jeton : celui que GitHub donne au dépôt, ou à défaut le nom du dépôt.
  subject_prefix = var.github_subject_prefix != "" ? var.github_subject_prefix : "repo:${var.github_repository}"
}

# Fournisseur d'identité de GitHub. Depuis 2023 AWS valide le certificat de GitHub par sa propre liste d'autorités :
# aucune empreinte à fournir ni à renouveler.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

# Qui peut prendre le rôle : un job du dépôt, lancé dans l'environnement GitHub voulu, et personne d'autre.
# - `aud` : le jeton est destiné à AWS ;
# - `sub` en égalité stricte (pas de joker) : une PR venue d'un fork, une autre branche ou un autre dépôt n'a pas le
#   même `sub`. Avec un environnement, ce sont ses règles (relecteurs, branches autorisées) qui décident.
data "aws_iam_policy_document" "trust" {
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

resource "aws_iam_policy" "instance_boundary" {
  name        = "${var.name}-limite-instance"
  description = "Plafond des droits du role de la machine du staging" # ASCII : AWS refuse les accents ici
  policy      = data.aws_iam_policy_document.instance_boundary.json
}

# Droits : ceux de deploy/terraform/aws, limités au préfixe du staging chaque fois qu'AWS sait le faire. Brouillon à
# resserrer : il n'a pas encore été essayé sur le compte ; un refus au premier `plan` en CI indique le droit manquant.
data "aws_iam_policy_document" "permissions" {
  # Réseau et instance. Le rôle ne doit pas pouvoir toucher la production, qui vit dans la même région : ce qui modifie
  # ou détruit n'agit que sur des ressources étiquetées `Projet=<préfixe du staging>` (étiquette posée par Terraform à la
  # création, `default_tags`). La production porte une autre valeur de `Projet`.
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
      values   = [var.name]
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

  # Compartiment des sauvegardes : nom `<préfixe>-sauvegardes-<compte>-<région>`. Les actions sont celles que Terraform utilise
  # pour ce compartiment (création, réglages lus et écrits, suppression) et que `empty_bucket` utilise pour le vider : pas de
  # `s3:*` (Trivy AWS-0345). Les lectures `GetBucket*` couvrent ce que le fournisseur relit à chaque `plan`.
  statement {
    sid = "CompartimentDesSauvegardes"
    actions = [
      "s3:CreateBucket", "s3:DeleteBucket", "s3:ListBucket", "s3:ListBucketVersions", "s3:GetBucket*",
      "s3:PutBucketTagging", "s3:PutBucketPolicy", "s3:DeleteBucketPolicy", "s3:PutBucketPublicAccessBlock",
      "s3:PutBucketVersioning", "s3:PutBucketOwnershipControls",
      "s3:GetEncryptionConfiguration", "s3:PutEncryptionConfiguration",
      "s3:GetLifecycleConfiguration", "s3:PutLifecycleConfiguration",
      "s3:GetReplicationConfiguration", "s3:GetAccelerateConfiguration",
    ]
    resources = ["arn:aws:s3:::${var.name}-sauvegardes-*", "arn:aws:s3:::${var.name}-ansible-*"]
  }

  # Vider le compartiment avant de le supprimer : toutes les versions et marqueurs de suppression, rien d'autre sur les objets.
  statement {
    sid       = "ViderLeCompartiment"
    actions   = ["s3:DeleteObject", "s3:DeleteObjectVersion"]
    resources = ["arn:aws:s3:::${var.name}-sauvegardes-*/*", "arn:aws:s3:::${var.name}-ansible-*/*"]
  }

  # Ansible dépose ses fichiers dans le compartiment d'échange, et la machine les reprend par des adresses signées avec les
  # droits de ce rôle. Les sauvegardes, elles, ne sont ni lues ni écrites.
  statement {
    sid       = "FichiersDAnsible"
    actions   = ["s3:PutObject", "s3:GetObject"]
    resources = ["arn:aws:s3:::${var.name}-ansible-*/*"]
  }

  # Clé de chiffrement du compartiment d'échange. AWS ne permet pas de borner une clé par son nom : tout passe par
  # l'étiquette `Projet`, posée à la création. La clé de la production, étiquetée autrement, est hors de portée.
  statement {
    sid       = "CreerUneCleDuStaging"
    actions   = ["kms:CreateKey"]
    resources = ["*"] # la clé n'existe pas encore

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/Projet"
      values   = [var.name]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.region]
    }
  }

  # Étiqueter : à la création seulement (la clé n'a pas encore de `Projet`), pour qu'une clé de la production ne puisse
  # pas être réétiquetée « staging » puis supprimée. Reste possible sur une clé du compte sans aucune étiquette `Projet`.
  statement {
    sid       = "EtiqueterUneCleALaCreation"
    actions   = ["kms:TagResource"]
    resources = ["arn:aws:kms:${var.region}:${local.account}:key/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/Projet"
      values   = [var.name]
    }
    condition {
      test     = "Null"
      variable = "aws:ResourceTag/Projet"
      values   = ["true"]
    }
  }

  statement {
    sid = "ClesDuStaging"
    actions = [
      "kms:DescribeKey", "kms:GetKeyPolicy", "kms:GetKeyRotationStatus", "kms:ListResourceTags", "kms:EnableKeyRotation",
      "kms:ScheduleKeyDeletion", "kms:TagResource", "kms:UntagResource", "kms:CreateAlias", "kms:DeleteAlias",
      "kms:GenerateDataKey", "kms:Decrypt",
    ]
    resources = ["arn:aws:kms:${var.region}:${local.account}:key/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Projet"
      values   = [var.name]
    }
  }

  statement {
    sid       = "NomDesClesDuStaging"
    actions   = ["kms:CreateAlias", "kms:DeleteAlias"]
    resources = ["arn:aws:kms:${var.region}:${local.account}:alias/${var.name}-*"]
  }

  statement {
    sid       = "ListerLesNomsDeCles"
    actions   = ["kms:ListAliases"]
    resources = ["*"] # cette action n'accepte pas de ressource
  }

  statement {
    sid       = "AlertesEtAlarmes"
    actions   = ["sns:*"]
    resources = ["arn:aws:sns:${var.region}:${local.account}:${var.name}-*"]
  }

  statement {
    sid       = "AlarmesCloudWatch"
    actions   = ["cloudwatch:PutMetricAlarm", "cloudwatch:DeleteAlarms", "cloudwatch:TagResource", "cloudwatch:UntagResource", "cloudwatch:ListTagsForResource"]
    resources = ["arn:aws:cloudwatch:${var.region}:${local.account}:alarm:${var.name}-*"]
  }

  statement {
    sid       = "LireLesAlarmes"
    actions   = ["cloudwatch:DescribeAlarms"]
    resources = ["*"] # cette action n'accepte pas de ressource
  }

  statement {
    sid       = "BudgetDuStaging"
    actions   = ["budgets:*"]
    resources = ["arn:aws:budgets::${local.account}:budget/${var.name}-*"]
  }

  statement {
    sid       = "LireLesBudgets"
    actions   = ["budgets:DescribeBudgets", "budgets:ViewBudget"]
    resources = ["*"] # `DescribeBudgets` n'accepte pas de ressource
  }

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

resource "aws_iam_role_policy" "ci" {
  name   = "staging-jetable"
  role   = aws_iam_role.ci.id
  policy = data.aws_iam_policy_document.permissions.json
}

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
