variable "region" {
  type    = string
  default = "eu-north-1"
}

variable "name" {
  description = "Nom du cluster et préfixe de ses ressources : un par environnement."
  type        = string
  default     = "microcrm"

  validation {
    condition     = contains(["microcrm", "microcrm-eks-staging"], var.name)
    error_message = "name : microcrm (production) ou microcrm-eks-staging."
  }
}

variable "kubernetes_version" {
  description = "1.36 : support standard jusqu'au 02/08/2027."
  type        = string
  default     = "1.36"
}

variable "node_instance_type" {
  description = "Le compte est en formule gratuite : un type éligible (scripts/aws/list_free_tier_types.sh) d'au moins 4 Gio."
  type        = string
  default     = "c7i-flex.large"
}

variable "permissions_boundary_name" {
  description = "Plafond des trois rôles du cluster, exigé par le rôle de la CI (deploy/terraform/aws-ci)."
  type        = string
  default     = ""
}

variable "admin_principal_arn" {
  description = "Administrateur à ajouter quand le cluster est créé par un autre (la CI). Vide : le créateur seul."
  type        = string
  default     = ""
}
