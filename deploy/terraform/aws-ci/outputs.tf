output "role_arn" {
  description = "À mettre dans le secret AWS_ROLE_ARN de l'environnement GitHub `staging-aws` (secret pour être masqué : l'ARN contient le numéro de compte)."
  value       = aws_iam_role.ci.arn
}

output "session_seconds" {
  description = "À mettre dans la variable de dépôt GitHub AWS_ROLE_SESSION_SECONDS (durée demandée par le workflow)."
  value       = aws_iam_role.ci.max_session_duration
}

output "plan_role_arn" {
  description = "À mettre dans le secret AWS_ROLE_ARN de l'environnement GitHub `staging-aws-plan` (rôle en lecture seule des PR)."
  value       = one(aws_iam_role.plan[*].arn)
}

output "essai_role_arn" {
  description = "Rôle d'essai, à mettre dans un profil de ~/.aws/config (null s'il n'est pas créé)."
  value       = one(aws_iam_role.essai[*].arn)
}
