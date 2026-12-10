# Lus par scripts/aws/production_aws.sh, ou reportés dans les réglages GitHub (docs/DEPLOIEMENT_AWS.md).
output "backup_bucket" {
  value = aws_s3_bucket.this["sauvegardes"].bucket
}

output "state_bucket" {
  value = aws_s3_bucket.this["etat"].bucket
}

output "alert_topic_arn" {
  value = aws_sns_topic.alerts.arn
}
