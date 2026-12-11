terraform {
  # À part du cluster (deploy/terraform/aws-eks) : l'application est détruite avant lui. Dans S3 : détruite par un autre
  # job que celui qui l'a créée. L'état contient le mot de passe de la base : compartiment chiffré et privé.
  backend "s3" {
    key          = "eks-app.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}
