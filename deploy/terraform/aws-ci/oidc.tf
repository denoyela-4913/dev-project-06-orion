# Fournisseur d'identité de GitHub. Depuis 2023 AWS valide le certificat de GitHub par sa propre liste d'autorités :
# aucune empreinte à fournir ni à renouveler.
# Un seul fournisseur par compte : le module du staging le crée, celui de la production le lit.
data "aws_iam_openid_connect_provider" "github" {
  count = var.production ? 1 : 0
  url   = "https://token.actions.githubusercontent.com"
}

locals {
  oidc_provider_arn = var.production ? data.aws_iam_openid_connect_provider.github[0].arn : aws_iam_openid_connect_provider.github[0].arn
}

moved {
  from = aws_iam_openid_connect_provider.github
  to   = aws_iam_openid_connect_provider.github[0]
}

resource "aws_iam_openid_connect_provider" "github" {
  count = var.production ? 0 : 1

  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}
