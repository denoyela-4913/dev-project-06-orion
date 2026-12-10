variable "region" {
  description = "Région AWS du staging (celle de deploy/terraform/aws)."
  type        = string
  default     = "eu-north-1"
}

variable "name" {
  description = "Préfixe des ressources du staging que le rôle a le droit de gérer (celui de scripts/aws/staging_aws.sh)."
  type        = string
  default     = "microcrm-staging"
}

# Pas de valeur par défaut : le dépôt ne porte pas d'identifiant GitHub en dur. À écrire dans terraform.tfvars.
variable "github_repository" {
  description = "Dépôt autorisé à prendre le rôle, au format <propriétaire>/<dépôt> (casse exacte de GitHub)."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$", var.github_repository))
    error_message = "Attendu : <propriétaire>/<dépôt>, sans joker."
  }
}

# Si le dépôt utilise les sujets OIDC immuables (réglage « Use immutable subject claim », actif sur ce dépôt), le `sub` du jeton
# ne contient pas le nom du dépôt mais les identifiants numériques du propriétaire et du dépôt : `repo:<propriétaire>@<id>/<dépôt>@<id>`.
# Ce préfixe est donné par GitHub : `gh api repos/<propriétaire>/<dépôt>/actions/oidc/customization/sub --jq .sub_claim_prefix`.
# Il est plus sûr que le nom : un dépôt supprimé puis recréé sous le même nom, ou transféré, n'aurait pas les mêmes identifiants.
variable "github_subject_prefix" {
  description = "Préfixe du `sub` OIDC du dépôt (sub_claim_prefix de l'API GitHub). Vide : `repo:<github_repository>`, pour un dépôt sans sujet immuable."
  type        = string
  default     = ""

  validation {
    condition     = var.github_subject_prefix == "" || (startswith(var.github_subject_prefix, "repo:") && !strcontains(var.github_subject_prefix, "*"))
    error_message = "Attendu : le sub_claim_prefix de GitHub (repo:…), sans joker."
  }
}

variable "github_environment" {
  description = "Environnement GitHub dont les jobs peuvent prendre le rôle. Y mettre des relecteurs obligatoires."
  type        = string
  default     = "staging-aws"
}

variable "max_session_hours" {
  description = "Durée maximale d'une session du rôle. Un cycle dure environ 5 minutes (4 min 10 s mesurés) ; 2 h laissent une marge sans rendre un jeton volé utile longtemps."
  type        = number
  default     = 2

  validation {
    condition     = var.max_session_hours >= 1 && var.max_session_hours <= 12
    error_message = "AWS accepte de 1 à 12 heures."
  }
}

variable "github_plan_environment" {
  description = "Environnement GitHub des jobs `plan` des PR (lecture seule). Sans relecteur : ils ne créent rien."
  type        = string
  default     = "staging-aws-plan"
}

variable "allowed_instance_types" {
  description = "Types d'instance que le rôle du cycle complet peut lancer (celui de deploy/terraform/aws est t3.small par défaut)."
  type        = list(string)
  default     = ["t3.small", "t3.medium"]
}

variable "production" {
  description = "Rôle de la production éphémère (name = microcrm, state et variables à part) : sauvegardes ni vidées ni supprimées, accès à l'état distant et à l'échéance, pas de rôle de plan ni de fournisseur OIDC (déjà créé par le staging)."
  type        = bool
  default     = false
}

variable "create_test_role" {
  description = "Créer le rôle d'essai `<name>-essai` : droits de la CI, pris depuis un poste par la personne qui applique le module."
  type        = bool
  default     = false
}
