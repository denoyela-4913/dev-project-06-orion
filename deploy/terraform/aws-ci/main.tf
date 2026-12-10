# Rôle que la CI GitHub prend, sans aucun secret stocké, pour répéter la mise en production sur le staging jetable
# (scripts/aws/staging_aws.sh). À appliquer UNE FOIS, à la main, avec des droits d'administration (`aws login`) : ce module
# a son propre état local et n'est jamais détruit avec le staging, sans quoi la CI perdrait son accès à chaque cycle.
# Pas de verrou ni de sauvegarde de l'état : il ne contient que ce fournisseur et ce rôle, sans valeur sensible.

data "aws_caller_identity" "current" {}

locals {
  account = data.aws_caller_identity.current.account_id
  # Début du `sub` du jeton : celui que GitHub donne au dépôt, ou à défaut le nom du dépôt.
  subject_prefix = var.github_subject_prefix != "" ? var.github_subject_prefix : "repo:${var.github_repository}"
}

# Un fichier par sujet : oidc.tf (fournisseur d'identité), role_ci.tf, role_plan.tf, role_test.tf, et les droits du rôle
# de la CI dans policy_*.tf.
