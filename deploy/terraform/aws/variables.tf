variable "region" {
  description = "Région AWS. Stockholm par défaut (choix de l'utilisateur) : données hébergées dans l'Union européenne."
  type        = string
  default     = "eu-north-1"
}

variable "name" {
  description = "Préfixe des ressources."
  type        = string
  default     = "microcrm"
}

variable "instance_type" {
  description = "Taille de l'instance (x86_64 : les images publiées n'existent qu'en amd64)."
  type        = string
  default     = "t3.small"

  validation {
    # Les familles ARM (t4g, m7g…) ne peuvent pas lancer des images amd64.
    condition     = !can(regex("^[a-z]+[0-9]+g[a-z]*\\.", var.instance_type))
    error_message = "Type ARM refusé : les images de MicroCRM sont en amd64."
  }
}

variable "permissions_boundary_name" {
  description = "Nom d'une politique du compte qui plafonne les droits du rôle de la machine (le staging créé par la CI l'exige : deploy/terraform/aws-ci). Vide : pas de plafond."
  type        = string
  default     = ""
}

variable "tunnel_port" {
  description = "Port du poste par lequel le tunnel Session Manager sert l'application (https://localhost:<port>)."
  type        = number
  default     = 4443
}

variable "backup_bucket" {
  description = "Seau permanent des sauvegardes à utiliser. Vide : la pile crée le sien."
  type        = string
  default     = ""
}

variable "alert_topic_arn" {
  description = "Sujet permanent des alertes à utiliser. Vide : la pile crée le sien, l'abonne à alert_email et pose un budget."
  type        = string
  default     = ""
}

variable "alert_email" {
  description = "Destinataire des alarmes et des alertes de budget. À écrire dans terraform.tfvars, jamais commité. Inutile avec alert_topic_arn."
  type        = string
  sensitive   = true
  default     = ""

  validation {
    condition     = var.alert_topic_arn != "" || can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.alert_email))
    error_message = "Adresse électronique attendue."
  }
}

variable "monthly_budget_usd" {
  description = "Budget mensuel : alerte à 50 % dépensés et si la prévision dépasse 100 %. N'arrête rien."
  type        = number
  default     = 30
}

variable "backup_retention_days" {
  type    = number
  default = 30
}

variable "volume_size_gb" {
  type    = number
  default = 20
}
