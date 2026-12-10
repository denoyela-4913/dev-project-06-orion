# Alertes, alarmes et budget.
data "aws_iam_policy_document" "monitoring" {
  dynamic "statement" {
    for_each = var.production ? [] : [1] # permanents en production
    content {
      sid       = "AlertesEtAlarmes"
      actions   = ["sns:*"]
      resources = ["arn:aws:sns:${var.region}:${local.account}:${var.name}-*"]
    }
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

  dynamic "statement" {
    for_each = var.production ? [] : [1] # permanents en production
    content {
      sid       = "BudgetDuStaging"
      actions   = ["budgets:*"]
      resources = ["arn:aws:budgets::${local.account}:budget/${var.name}-*"]
    }
  }

  dynamic "statement" {
    for_each = var.production ? [] : [1] # permanents en production
    content {
      sid       = "LireLesBudgets"
      actions   = ["budgets:DescribeBudgets", "budgets:ViewBudget"]
      resources = ["*"] # `DescribeBudgets` n'accepte pas de ressource
    }
  }
}
