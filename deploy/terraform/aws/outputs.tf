output "instance_id" {
  value = aws_instance.app.id
}

output "backup_bucket" {
  value = local.backup_bucket
}

output "alert_topic" {
  description = "Sujet permanent des alertes, vide pour une pile qui a le sien (la machine n'envoie alors rien)."
  value       = var.alert_topic_arn
}

output "url" {
  description = "Adresse de l'application une fois le tunnel ouvert."
  value       = "https://localhost:${var.tunnel_port}"
}

output "tunnel_command" {
  value = join(" ", [
    "aws ssm start-session --region ${var.region} --target ${aws_instance.app.id}",
    "--document-name AWS-StartPortForwardingSession",
    "--parameters portNumber=443,localPortNumber=${var.tunnel_port}",
  ])
}

output "shell_command" {
  value = "aws ssm start-session --region ${var.region} --target ${aws_instance.app.id}"
}

output "transfer_bucket" {
  description = "Compartiment par lequel Ansible passe ses fichiers (scripts/aws/configure_app.sh)."
  value       = aws_s3_bucket.transfer.bucket
}

output "region" {
  value = var.region
}
