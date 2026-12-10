# Sauvegardes de la base, hors de l'instance : chiffrées, versionnées, jamais publiques.
data "aws_caller_identity" "current" {}

# La production éphémère garde ses sauvegardes dans un seau permanent (deploy/terraform/aws-production-base) : il est
# alors désigné par `backup_bucket` et rien de ce fichier n'est créé. Le staging, lui, crée le sien et le détruit.
locals {
  own_backups   = var.backup_bucket == ""
  backup_bucket = local.own_backups ? aws_s3_bucket.backups[0].bucket : var.backup_bucket
  backup_arn    = local.own_backups ? aws_s3_bucket.backups[0].arn : "arn:aws:s3:::${var.backup_bucket}"
}

# Pas de journal des accès (S6258) : il faudrait un second compartiment, pour un accès réservé à l'instance et au
# compte. À revoir si les sauvegardes contiennent de vraies données personnelles (docs/SECURITE.md).
resource "aws_s3_bucket" "backups" { # NOSONAR : choix expliqué ci-dessus
  count = local.own_backups ? 1 : 0

  # Les noms de compartiments sont uniques au monde : le numéro de compte évite les collisions.
  bucket = "${var.name}-sauvegardes-${data.aws_caller_identity.current.account_id}-${var.region}"
}

resource "aws_s3_bucket_public_access_block" "backups" {
  count = local.own_backups ? 1 : 0

  bucket                  = aws_s3_bucket.backups[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "backups" {
  count = local.own_backups ? 1 : 0

  bucket = aws_s3_bucket.backups[0].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "backups" {
  count = local.own_backups ? 1 : 0

  bucket = aws_s3_bucket.backups[0].id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "backups" {
  count = local.own_backups ? 1 : 0

  bucket     = aws_s3_bucket.backups[0].id
  depends_on = [aws_s3_bucket_versioning.backups]

  rule {
    id     = "expiration"
    status = "Enabled"
    filter {}

    expiration {
      days = var.backup_retention_days
    }

    noncurrent_version_expiration {
      noncurrent_days = var.backup_retention_days
    }
  }
}

# Toute requête sans TLS est refusée.
resource "aws_s3_bucket_policy" "backups" {
  count = local.own_backups ? 1 : 0

  bucket     = aws_s3_bucket.backups[0].id
  depends_on = [aws_s3_bucket_public_access_block.backups]

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "RefuserSansTLS"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.backups[0].arn, "${aws_s3_bucket.backups[0].arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
}
