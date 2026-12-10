# Alertes par courriel et budget. La mémoire et le disque ne sont pas mesurés par EC2 : il faudrait l'agent CloudWatch
# (non installé).
# Sujet non chiffré (S6327) : les alertes ne portent que des noms d'alarme et des mesures. CloudWatch ne peut pas
# publier avec la clé gérée `alias/aws/sns` ; il faudrait une clé KMS à nous, payante.
# La production éphémère a un sujet et un budget permanents (aws-production-base), désignés par `alert_topic_arn` :
# l'abonnement par courriel se confirme une seule fois.
locals {
  own_alerts      = var.alert_topic_arn == ""
  alert_topic_arn = local.own_alerts ? aws_sns_topic.alerts[0].arn : var.alert_topic_arn
}

resource "aws_sns_topic" "alerts" { # NOSONAR : choix expliqué ci-dessus
  count = local.own_alerts ? 1 : 0

  name = "${var.name}-alertes"
}

# AWS envoie un courriel de confirmation : sans clic sur le lien, aucune alerte n'arrive.
resource "aws_sns_topic_subscription" "email" {
  count = local.own_alerts ? 1 : 0

  topic_arn = local.alert_topic_arn
  protocol  = "email"
  endpoint  = var.alert_email
}

locals {
  alarms = {
    # Panne du matériel d'AWS : l'instance est relancée ailleurs, disque et données conservés.
    systeme = {
      metric = "StatusCheckFailed_System", threshold = 0, periods = 2, statistic = "Maximum",
      action = "arn:aws:automate:${var.region}:ec2:recover"
    }
    # Système qui ne répond plus : redémarrage.
    instance = {
      metric = "StatusCheckFailed_Instance", threshold = 0, periods = 3, statistic = "Maximum",
      action = "arn:aws:automate:${var.region}:ec2:reboot"
    }
    processeur = { metric = "CPUUtilization", threshold = 80, periods = 15, statistic = "Average", action = null }
  }
}

resource "aws_cloudwatch_metric_alarm" "instance" {
  for_each = local.alarms

  alarm_name          = "${var.name}-${each.key}"
  namespace           = "AWS/EC2"
  metric_name         = each.value.metric
  statistic           = each.value.statistic
  period              = 60
  evaluation_periods  = each.value.periods
  comparison_operator = "GreaterThanThreshold"
  threshold           = each.value.threshold
  dimensions          = { InstanceId = aws_instance.app.id }
  alarm_actions       = compact([each.value.action, local.alert_topic_arn])
}

resource "aws_budgets_budget" "monthly" {
  count = local.own_alerts ? 1 : 0

  name         = "${var.name}-mensuel"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  # Dépense AVANT crédits et remboursements : par défaut AWS les déduit, et avec des crédits (formule gratuite) le coût
  # resterait à zéro, donc sans alerte, pendant qu'ils s'épuisent.
  cost_types {
    include_credit = false
    include_refund = false
  }

  # Porte sur tout le compte : mieux vaut être averti aussi d'une dépense faite hors de ce module.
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
