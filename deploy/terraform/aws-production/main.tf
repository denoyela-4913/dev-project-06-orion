# La pile jetable de la production AWS : la même que celle du staging et de l'essai (deploy/terraform/aws), avec le seau et
# les alertes permanents de deploy/terraform/aws-production-base, et l'état dans S3 : la machine est détruite par un autre
# job que celui qui l'a créée. Pilotée par scripts/aws/production_aws.sh, qui donne le seau d'état à `init` :
#   terraform init -backend-config="bucket=<state_bucket>" -backend-config="region=<région>"
terraform {
  required_version = "~> 1.17"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  backend "s3" {
    key          = "production.tfstate"
    encrypt      = true
    use_lockfile = true # deux opérations simultanées : la seconde échoue
  }
}

module "app" {
  source = "../aws"

  region                    = var.region
  backup_bucket             = var.backup_bucket
  alert_topic_arn           = var.alert_topic_arn
  permissions_boundary_name = var.permissions_boundary_name
}

variable "region" {
  type    = string
  default = "eu-north-1"
}

variable "backup_bucket" {
  description = "Sortie backup_bucket d'aws-production-base."
  type        = string
}

variable "alert_topic_arn" {
  description = "Sortie alert_topic_arn d'aws-production-base."
  type        = string
}

variable "permissions_boundary_name" {
  description = "Plafond du rôle de la machine, exigé par le rôle de la CI (deploy/terraform/aws-ci)."
  type        = string
  default     = ""
}

output "instance_id" {
  value = module.app.instance_id
}

output "backup_bucket" {
  value = module.app.backup_bucket
}

output "transfer_bucket" {
  value = module.app.transfer_bucket
}

output "alert_topic" {
  value = module.app.alert_topic
}

output "region" {
  value = module.app.region
}

output "url" {
  value = module.app.url
}

output "tunnel_command" {
  value = module.app.tunnel_command
}
