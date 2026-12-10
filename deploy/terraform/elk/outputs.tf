output "instance_id" {
  value = aws_instance.elk.id
}

output "region" {
  value = var.region
}

# Adresse à laquelle la machine de l'application envoie ses journaux.
output "private_ip" {
  value = aws_instance.elk.private_ip
}
