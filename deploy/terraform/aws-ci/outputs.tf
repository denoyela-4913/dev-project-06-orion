output "role_arn" {
  description = "À mettre dans la variable de dépôt GitHub AWS_ROLE_ARN (ce n'est pas un secret : seul un job de l'environnement peut le prendre)."
  value       = aws_iam_role.ci.arn
}

output "session_seconds" {
  description = "À mettre dans la variable de dépôt GitHub AWS_ROLE_SESSION_SECONDS (durée demandée par le workflow)."
  value       = aws_iam_role.ci.max_session_duration
}

output "plan_role_arn" {
  description = "À mettre dans la variable de dépôt GitHub AWS_PLAN_ROLE_ARN (rôle en lecture seule des PR)."
  value       = aws_iam_role.plan.arn
}
