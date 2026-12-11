locals {
  chart = "${path.module}/../../../../helm/microcrm"

  # Seules les valeurs fournies remplacent celles du fichier de l'environnement.
  overrides = merge(
    {
      images = {
        repositoryPrefix = var.image_repository_prefix
        tag              = var.image_tag
        digests          = var.image_digests
      }
      imagePullSecrets = [for name in var.image_pull_secrets : { name = name }]
      ingress = merge(
        { enabled = var.ingress_host != "" },
        var.ingress_host != "" ? { host = var.ingress_host } : {},
      )
    },
    var.public_url != "" ? { publicUrl = var.public_url } : {},
  )
}
