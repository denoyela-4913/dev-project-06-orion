# Contrôles sans compte AWS : le fournisseur est simulé, rien n'est créé.
mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "000000000000" }
  }
  mock_resource "aws_s3_bucket" {
    defaults = { arn = "arn:aws:s3:::exemple" }
  }
  mock_resource "aws_sns_topic" {
    defaults = { arn = "arn:aws:sns:eu-north-1:000000000000:exemple" }
  }
}

variables {
  alert_email = "alerte@example.net"
}

run "la_copie_de_session_n_expire_jamais" {
  assert {
    condition = alltrue([for rule in aws_s3_bucket_lifecycle_configuration.backups.rule :
    length(rule.expiration) == 0 || rule.filter[0].prefix == "microcrm-"])
    error_message = "seules les sauvegardes datées peuvent expirer, pas sessions/"
  }
}

run "les_compartiments_sont_prives_et_versionnes" {
  assert {
    condition = alltrue([for block in aws_s3_bucket_public_access_block.this : (block.block_public_acls
    && block.block_public_policy && block.ignore_public_acls && block.restrict_public_buckets)])
    error_message = "ni les sauvegardes ni l'état ne doivent être publics"
  }
  assert {
    condition = (length(aws_s3_bucket_versioning.this) == 2 &&
    alltrue([for v in aws_s3_bucket_versioning.this : v.versioning_configuration[0].status == "Enabled"]))
    error_message = "versionnage des deux compartiments"
  }
}
