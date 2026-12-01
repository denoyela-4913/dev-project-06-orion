# Contrôles sans compte AWS : le fournisseur est simulé, rien n'est créé.
mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = { names = ["eu-west-3a", "eu-west-3b"] }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "000000000000" }
  }
  mock_data "aws_ssm_parameter" {
    defaults = { value = "ami-00000000000000000" }
  }
  mock_resource "aws_s3_bucket" {
    defaults = { arn = "arn:aws:s3:::exemple", id = "exemple" }
  }
  mock_resource "aws_sns_topic" {
    defaults = { arn = "arn:aws:sns:eu-west-3:000000000000:exemple" }
  }
  mock_resource "aws_iam_role" {
    defaults = { id = "exemple", name = "exemple" }
  }
}

variables {
  image_prefix = "ghcr.io/exemple/depot/"
  front_digest = "sha256:0000000000000000000000000000000000000000000000000000000000000000"
  back_digest  = "sha256:1111111111111111111111111111111111111111111111111111111111111111"
  alert_email  = "alerte@example.net"
}

run "rien_n_est_ouvert_et_tout_est_chiffre" {
  assert {
    condition     = length(aws_security_group.instance.ingress) == 0
    error_message = "le groupe de sécurité ne doit avoir aucune règle entrante"
  }
  assert {
    condition     = toset([for rule in aws_vpc_security_group_egress_rule.web : rule.to_port]) == toset([80, 443])
    error_message = "sortie web seulement"
  }
  assert {
    condition     = aws_instance.app.root_block_device[0].encrypted
    error_message = "le disque de l'instance doit être chiffré"
  }
  assert {
    condition = (aws_instance.app.metadata_options[0].http_tokens == "required"
    && aws_instance.app.metadata_options[0].http_put_response_hop_limit == 1)
    error_message = "IMDSv2 obligatoire et limité à l'instance"
  }
  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.backups.block_public_acls,
      aws_s3_bucket_public_access_block.backups.block_public_policy,
      aws_s3_bucket_public_access_block.backups.ignore_public_acls,
      aws_s3_bucket_public_access_block.backups.restrict_public_buckets,
    ])
    error_message = "les sauvegardes ne doivent jamais être publiques"
  }
  assert {
    condition     = aws_s3_bucket_versioning.backups.versioning_configuration[0].status == "Enabled"
    error_message = "versionnage des sauvegardes"
  }
  assert {
    condition     = !strcontains(aws_iam_role_policy.backups.policy, "s3:Delete")
    error_message = "l'instance ne doit pas pouvoir supprimer des sauvegardes"
  }
}

run "le_budget_voit_la_depense_meme_couverte_par_des_credits" {
  assert {
    condition = (length(aws_budgets_budget.monthly.cost_types) == 1
      && !aws_budgets_budget.monthly.cost_types[0].include_credit
    && !aws_budgets_budget.monthly.cost_types[0].include_refund)
    error_message = "crédits et remboursements déduits : l'alerte ne partirait pas tant qu'ils couvrent la dépense"
  }
}

run "l_application_n_ecoute_que_localement_et_par_empreinte" {
  assert {
    condition     = strcontains(aws_instance.app.user_data, "BIND_ADDRESS=127.0.0.1")
    error_message = "l'application ne doit écouter que sur l'interface locale"
  }
  assert {
    condition     = strcontains(aws_instance.app.user_data, "ghcr.io/exemple/depot/microcrm-back@sha256:1111")
    error_message = "les images doivent être désignées par leur empreinte"
  }
  assert {
    # Limite d'EC2 pour les données de démarrage.
    condition     = length(aws_instance.app.user_data) < 16000
    error_message = "données de démarrage trop volumineuses"
  }
}

run "une_etiquette_est_refusee" {
  command = plan
  variables {
    back_digest = "latest"
  }
  expect_failures = [var.back_digest]
}

run "une_instance_arm_est_refusee" {
  command = plan
  variables {
    instance_type = "t4g.small"
  }
  expect_failures = [var.instance_type]
}
