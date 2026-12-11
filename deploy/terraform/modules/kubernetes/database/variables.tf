variable "namespace" {
  description = "Espace de noms de l'environnement (créé par le module platform)."
  type        = string
}

variable "environment" {
  description = "Nom de l'environnement (étiquette)."
  type        = string
}

variable "release_name" {
  description = "Nom de la release Helm de l'application : le back de cette release est le seul client autorisé."
  type        = string
  default     = "microcrm"
}

variable "image" {
  description = "Image PostgreSQL, épinglée par empreinte. Même image que deploy/compose/compose.hardened.yaml."
  type        = string
  # PostgreSQL 18.7 (Debian), pris en charge jusqu'au 14/11/2030.
  default = "postgres:18.7@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328"
}

variable "storage_size" {
  description = "Taille du volume de la base."
  type        = string
  default     = "5Gi"
}

variable "storage_class_name" {
  description = "Classe de stockage. Vide : celle du cluster par défaut."
  type        = string
  default     = ""
}
