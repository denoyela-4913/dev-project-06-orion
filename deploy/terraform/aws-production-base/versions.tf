terraform {
  # Même version que les autres environnements (deploy/terraform/environments).
  required_version = "~> 1.17"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

# Aucun identifiant ici : le fournisseur lit le profil de l'AWS CLI (AWS_PROFILE) ou les variables d'environnement.
provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Projet  = "${var.name}-base"
      Gestion = "terraform"
    }
  }
}
