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

variable "image_prefix" {
  description = "Registre et dépôt des images, avec la barre finale : ghcr.io/<propriétaire>/<dépôt>/ (en minuscules)."
  type        = string

  validation {
    condition     = can(regex("^ghcr\\.io/[a-z0-9._-]+/[a-z0-9._-]+/$", var.image_prefix))
    error_message = "Attendu : ghcr.io/<propriétaire>/<dépôt>/ en minuscules."
  }
}

# Les images sont désignées par leur empreinte, celles que le staging a validées (fichier images-digests.env de la
# version publiée sur GitHub) : on déploie exactement ce qui a été testé.
variable "front_digest" {
  type = string

  validation {
    condition     = can(regex("^sha256:[0-9a-f]{64}$", var.front_digest))
    error_message = "Empreinte attendue : sha256:<64 caractères hexadécimaux>."
  }
}

variable "back_digest" {
  type = string

  validation {
    condition     = can(regex("^sha256:[0-9a-f]{64}$", var.back_digest))
    error_message = "Empreinte attendue : sha256:<64 caractères hexadécimaux>."
  }
}

variable "tunnel_port" {
  description = "Port du poste par lequel le tunnel Session Manager sert l'application (https://localhost:<port>)."
  type        = number
  default     = 4443
}

variable "alert_email" {
  description = "Destinataire des alarmes et des alertes de budget. À écrire dans terraform.tfvars, jamais commité."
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

variable "volume_size_gb" {
  type    = number
  default = 20
}
