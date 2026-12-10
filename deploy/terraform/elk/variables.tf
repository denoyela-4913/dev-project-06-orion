variable "region" {
  description = "Région AWS : celle de l'application (deploy/terraform/aws)."
  type        = string
  default     = "eu-north-1"
}

# Pas de valeur par défaut : se tromper d'environnement créerait ou détruirait le mauvais ELK. Un ELK par environnement :
# un changement d'ELK (version, traitements) s'essaie ailleurs que sur celui qui surveille la production.
variable "environment" {
  description = "Environnement surveillé par cet ELK."
  type        = string

  validation {
    condition     = contains(["staging", "production"], var.environment)
    error_message = "staging ou production."
  }
}

variable "name" {
  description = "Début du nom des ressources ; le nom complet est <name>-<environment> (comme elk_aws_name, deploy/ansible/vars/elk_aws.yml)."
  type        = string
  default     = "microcrm-elk"
}

# Pile de l'application dont ELK reçoit les journaux (sa variable `name` : microcrm-staging, ou microcrm). Vide : aucune.
variable "app_name" {
  type    = string
  default = ""
}

# 8 Gio de mémoire au minimum (étude de dimensionnement), x86 comme les images. `m7i-flex.large` : 2 processeurs, 8 Gio.
# Choisi parce que le compte est en offre gratuite d'AWS, qui refuse les autres types (essai du 07/12/2026 : t3.large
# refusé, « not eligible for Free Tier ») ; seul type éligible à 8 Gio.
variable "instance_type" {
  type    = string
  default = "m7i-flex.large"

  validation {
    condition     = !can(regex("^[a-z]+[0-9]+g[a-z]*\\.", var.instance_type))
    error_message = "Type ARM refusé : les images sont en amd64."
  }
}

# 20 Gio libres pour ELK, plus le système et les images (environ 5 Gio).
variable "volume_size_gb" {
  type    = number
  default = 40
}
