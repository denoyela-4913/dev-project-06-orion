# Fournisseur d'identité de GitHub. Depuis 2023 AWS valide le certificat de GitHub par sa propre liste d'autorités :
# aucune empreinte à fournir ni à renouveler.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}
