terraform {
  # Même version que les autres environnements (deploy/terraform/environments).
  required_version = "~> 1.17"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Le cluster est détruit par un autre job que celui qui l'a créé : l'état est dans S3.
  #   terraform init -backend-config="bucket=<state_bucket>" -backend-config="region=<région>" [-backend-config="key=…"]
  backend "s3" {
    key          = "eks.tfstate"
    encrypt      = true
    use_lockfile = true # deux opérations simultanées : la seconde échoue
  }
}

# Aucun identifiant ici : le fournisseur lit le profil de l'AWS CLI (AWS_PROFILE) ou les variables d'environnement.
# « -eks » : production_aws.sh cherche sa machine et son réseau par Projet=microcrm, ils ne doivent pas se confondre.
provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Projet  = "${var.name}-eks"
      Gestion = "terraform"
    }
  }
}
