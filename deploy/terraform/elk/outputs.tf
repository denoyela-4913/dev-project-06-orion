output "instance_id" {
  value = aws_instance.elk.id
}

output "region" {
  value = var.region
}
