# Compartiment d'échange d'Ansible : sa connexion par Session Manager y dépose les fichiers que la machine télécharge par
# des adresses signées (l'instance n'a donc aucun droit dessus). Rien n'y est gardé : séparé des sauvegardes, détruit même
# s'il n'est pas vide, et ses objets expirent au bout d'un jour.
resource "aws_s3_bucket" "transfer" { # NOSONAR : ni versionnage ni journal, fichiers temporaires sans secret
  bucket        = "${var.name}-ansible-${data.aws_caller_identity.current.account_id}-${var.region}"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "transfer" {
  bucket                  = aws_s3_bucket.transfer.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "transfer" {
  bucket = aws_s3_bucket.transfer.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "transfer" {
  bucket = aws_s3_bucket.transfer.id

  rule {
    id     = "expiration"
    status = "Enabled"
    filter {}

    expiration {
      days = 1
    }
  }
}

# Toute requête sans TLS est refusée.
resource "aws_s3_bucket_policy" "transfer" {
  bucket     = aws_s3_bucket.transfer.id
  depends_on = [aws_s3_bucket_public_access_block.transfer]

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "RefuserSansTLS"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.transfer.arn, "${aws_s3_bucket.transfer.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
}
