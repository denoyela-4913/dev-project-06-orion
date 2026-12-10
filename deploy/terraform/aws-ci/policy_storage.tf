# Compartiments S3 du staging et leur clé de chiffrement.
data "aws_iam_policy_document" "storage" {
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
    # En production, le seau des sauvegardes est permanent : la CI ne le crée, ne le règle ni ne le supprime.
    resources = concat(["arn:aws:s3:::${var.name}-ansible-*"], var.production ? [] : ["arn:aws:s3:::${var.name}-sauvegardes-*"])
  }

  # Vider le compartiment avant de le supprimer : toutes les versions et marqueurs de suppression, rien d'autre sur les objets.
  statement {
    sid       = "ViderLeCompartiment"
    actions   = ["s3:DeleteObject", "s3:DeleteObjectVersion"]
    resources = concat(["arn:aws:s3:::${var.name}-ansible-*/*"], var.production ? [] : ["arn:aws:s3:::${var.name}-sauvegardes-*/*"])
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
}
