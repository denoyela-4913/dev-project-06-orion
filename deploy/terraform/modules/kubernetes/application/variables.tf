variable "environment" {
  description = "dev, staging ou production : espace de noms microcrm-<environment> et valeurs du chart."
  type        = string

  validation {
    condition     = contains(["dev", "staging", "production"], var.environment)
    error_message = "Environnement attendu : dev, staging ou production."
  }
}

variable "quota" {
  description = "Plafonds de l'espace de noms. Par défaut ceux de la production, que le staging doit avoir à l'identique."
  type = object({
    pods            = number
    requests_cpu    = string
    requests_memory = string
    limits_memory   = string
    storage         = string
  })
  nullable = false # un dossier appliqué qui transmet « null » reçoit la valeur par défaut
  default = {
    pods            = 20
    requests_cpu    = "2"
    requests_memory = "3Gi"
    limits_memory   = "6Gi"
    storage         = "20Gi"
  }
}

variable "image_tag" {
  description = "Version des images à déployer."
  type        = string

  validation {
    condition     = can(regex("^[0-9A-Za-z][0-9A-Za-z._-]*$", var.image_tag))
    error_message = "Version d'image invalide ou vide."
  }
}

variable "image_digests" {
  description = "Empreintes sha256 des images. Vides : les images sont désignées par image_tag."
  type = object({
    back  = string
    front = string
  })
  default = { back = "", front = "" }

  validation {
    condition     = alltrue([for digest in values(var.image_digests) : digest == "" || can(regex("^sha256:[0-9a-f]{64}$", digest))])
    error_message = "Empreinte attendue : sha256: suivi de 64 caractères hexadécimaux."
  }
}

variable "image_repository_prefix" {
  description = "Préfixe du registre avec le « / » final (ex. ghcr.io/<propriétaire>/<dépôt>/). Vide : images locales."
  type        = string
  default     = ""

  validation {
    condition     = var.image_repository_prefix == "" || endswith(var.image_repository_prefix, "/")
    error_message = "Le préfixe doit se terminer par « / »."
  }
}

variable "image_pull_secrets" {
  description = "Noms des Secrets existants pour lire un registre privé."
  type        = list(string)
  default     = []
}

variable "public_url" {
  description = "Origine publique du front. Vide : celle du fichier values de l'environnement."
  type        = string
  default     = ""
}

variable "ingress_host" {
  description = "Nom de domaine de l'ingress. Vide : pas d'ingress (accès par port-forward)."
  type        = string
  default     = ""
}

variable "storage_class_name" {
  description = "Classe de stockage du volume de la base. Vide : celle du cluster par défaut."
  type        = string
  default     = ""
}
