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

# Aucun identifiant ici : le fournisseur lit la session `aws login` (via scripts/aws/env_credentials.sh) ou le profil.
provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Projet  = "${var.name}-ci"
      Gestion = "terraform"
    }
  }
}
