variable "region" {
  description = "Région AWS (celle de deploy/terraform/aws)."
  type        = string
  default     = "eu-north-1"
}

variable "name" {
  description = "Préfixe des ressources de la production."
  type        = string
  default     = "microcrm"
}

variable "alert_email" {
  description = "Destinataire des alertes (échéance dépassée, budget). À écrire dans terraform.tfvars, jamais commité."
  type        = string
  sensitive   = true

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.alert_email))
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
