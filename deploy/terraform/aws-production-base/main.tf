# Ce qui survit entre deux sessions de la production AWS : sauvegardes, état Terraform de la pile jetable, alertes et
# budget. Appliqué une fois depuis le poste par un administrateur (état local), jamais détruit par la CI.
# La machine et son réseau sont dans deploy/terraform/aws-production, créés et détruits à chaque session.
data "aws_caller_identity" "current" {}

locals {
  suffix = "${data.aws_caller_identity.current.account_id}-${var.region}"
}

# Pas de journal des accès (S6258) : même choix que deploy/terraform/aws/backup.tf.
resource "aws_s3_bucket" "this" { # NOSONAR : choix expliqué ci-dessus
  for_each = toset(["sauvegardes", "etat"])

  bucket = "${var.name}-${each.key}-${local.suffix}"

  # Les sauvegardes sont les seules données de la production, et l'état dit ce qui est à détruire.
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_public_access_block" "this" {
  for_each = aws_s3_bucket.this

  bucket                  = each.value.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  for_each = aws_s3_bucket.this

  bucket = each.value.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "this" {
  for_each = aws_s3_bucket.this

  bucket = each.value.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Seules les sauvegardes datées expirent. `sessions/derniere.dump` reste, même après des mois sans session ; ses
# anciennes versions expirent, comme les autres.
resource "aws_s3_bucket_lifecycle_configuration" "backups" {
  bucket     = aws_s3_bucket.this["sauvegardes"].id
  depends_on = [aws_s3_bucket_versioning.this]

  rule {
    id     = "sauvegardes-datees"
    status = "Enabled"
    filter {
      prefix = "${var.name}-"
    }

    expiration {
      days = var.backup_retention_days
    }
  }

  rule {
    id     = "anciennes-versions"
    status = "Enabled"
    filter {}

    noncurrent_version_expiration {
      noncurrent_days = var.backup_retention_days
    }
  }
}

# Toute requête sans TLS est refusée.
resource "aws_s3_bucket_policy" "this" {
  for_each = aws_s3_bucket.this

  bucket     = each.value.id
  depends_on = [aws_s3_bucket_public_access_block.this]

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "RefuserSansTLS"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [each.value.arn, "${each.value.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
}

# Sujet non chiffré (S6327) : même choix que deploy/terraform/aws/monitoring.tf.
resource "aws_sns_topic" "alerts" { # NOSONAR : choix expliqué ci-dessus
  name = "${var.name}-alertes"
}

# AWS envoie un courriel de confirmation : sans clic sur le lien, aucune alerte n'arrive.
resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

resource "aws_budgets_budget" "monthly" {
  name         = "${var.name}-mensuel"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  # Dépense AVANT crédits : voir deploy/terraform/aws/monitoring.tf.
  cost_types {
    include_credit = false
    include_refund = false
  }

  dynamic "notification" {
    for_each = { reel = { type = "ACTUAL", threshold = 50 }, prevision = { type = "FORECASTED", threshold = 100 } }

    content {
      comparison_operator        = "GREATER_THAN"
      notification_type          = notification.value.type
      threshold                  = notification.value.threshold
      threshold_type             = "PERCENTAGE"
      subscriber_email_addresses = [var.alert_email]
    }
  }
}
