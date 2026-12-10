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
  mock_resource "aws_kms_key" {
    defaults = { arn = "arn:aws:kms:eu-west-3:000000000000:key/exemple" }
  }
  mock_resource "aws_iam_role" {
    defaults = { id = "exemple", name = "exemple" }
  }
}

variables {
  alert_email = "alerte@example.net"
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
      aws_s3_bucket_public_access_block.backups[0].block_public_acls,
      aws_s3_bucket_public_access_block.backups[0].block_public_policy,
      aws_s3_bucket_public_access_block.backups[0].ignore_public_acls,
      aws_s3_bucket_public_access_block.backups[0].restrict_public_buckets,
    ])
    error_message = "les sauvegardes ne doivent jamais être publiques"
  }
  assert {
    condition     = aws_s3_bucket_versioning.backups[0].versioning_configuration[0].status == "Enabled"
    error_message = "versionnage des sauvegardes"
  }
  assert {
    condition     = !strcontains(aws_iam_role_policy.backups.policy, "s3:Delete")
    error_message = "l'instance ne doit pas pouvoir supprimer des sauvegardes"
  }
}

run "le_budget_voit_la_depense_meme_couverte_par_des_credits" {
  assert {
    condition = (length(aws_budgets_budget.monthly[0].cost_types) == 1
      && !aws_budgets_budget.monthly[0].cost_types[0].include_credit
    && !aws_budgets_budget.monthly[0].cost_types[0].include_refund)
    error_message = "crédits et remboursements déduits : l'alerte ne partirait pas tant qu'ils couvrent la dépense"
  }
}

run "la_machine_est_nue_ansible_la_configure" {
  assert {
    condition     = aws_instance.app.user_data == null
    error_message = "aucun script de démarrage : la configuration est celle de deploy/ansible, et elle seule"
  }
}

run "le_compartiment_d_echange_d_ansible_est_prive_et_se_vide_seul" {
  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.transfer.block_public_acls,
      aws_s3_bucket_public_access_block.transfer.block_public_policy,
      aws_s3_bucket_public_access_block.transfer.ignore_public_acls,
      aws_s3_bucket_public_access_block.transfer.restrict_public_buckets,
    ])
    error_message = "le compartiment d'échange ne doit jamais être public"
  }
  assert {
    condition     = aws_s3_bucket_lifecycle_configuration.transfer.rule[0].expiration[0].days == 1
    error_message = "les fichiers d'échange ne sont pas gardés"
  }
  assert {
    condition     = aws_s3_bucket.transfer.force_destroy
    error_message = "il doit pouvoir être détruit avec le reste : il ne contient rien à garder"
  }
  assert {
    condition     = !strcontains(aws_iam_role_policy.backups.policy, "ansible")
    error_message = "l'instance n'a aucun droit sur ce compartiment : Ansible passe par des adresses signées"
  }
}

run "l_echange_est_chiffre_par_une_cle_propre_a_l_environnement" {
  assert {
    condition     = one(aws_s3_bucket_server_side_encryption_configuration.transfer.rule).apply_server_side_encryption_by_default[0].kms_master_key_id == aws_kms_key.transfer.arn
    error_message = "le compartiment d'échange est chiffré avec la clé de cette pile"
  }
  assert {
    condition     = aws_kms_alias.transfer.name == "alias/microcrm-ansible"
    error_message = "le nom de la clé porte celui de l'environnement"
  }
  assert {
    condition     = aws_kms_key.transfer.enable_key_rotation && aws_kms_key.transfer.deletion_window_in_days == 7
    error_message = "rotation annuelle, et suppression au délai minimum : la clé ne protège que des fichiers temporaires"
  }
}

run "le_plafond_du_role_de_la_machine_est_facultatif" {
  assert {
    condition     = aws_iam_role.instance.permissions_boundary == null
    error_message = "sans nom de plafond (production appliquée à la main), le rôle n'en a pas"
  }
}

run "le_plafond_du_role_de_la_machine_est_pose_quand_il_est_donne" {
  variables {
    permissions_boundary_name = "microcrm-staging-limite-instance"
  }
  assert {
    condition     = aws_iam_role.instance.permissions_boundary == "arn:aws:iam::000000000000:policy/microcrm-staging-limite-instance"
    error_message = "le staging doit créer son rôle avec le plafond, sans quoi la CI est refusée"
  }
}

run "une_instance_arm_est_refusee" {
  command = plan
  variables {
    instance_type = "t4g.small"
  }
  expect_failures = [var.instance_type]
}

run "un_seau_et_des_alertes_permanents_ne_sont_pas_recrees" {
  variables {
    alert_email     = ""
    backup_bucket   = "exemple-permanent"
    alert_topic_arn = "arn:aws:sns:eu-north-1:000000000000:exemple-permanent"
  }
  assert {
    condition = (length(aws_s3_bucket.backups) == 0 && length(aws_sns_topic.alerts) == 0
    && length(aws_sns_topic_subscription.email) == 0 && length(aws_budgets_budget.monthly) == 0)
    error_message = "rien de permanent ne doit être créé par la pile jetable"
  }
  assert {
    condition     = output.backup_bucket == "exemple-permanent"
    error_message = "la machine doit sauvegarder dans le seau permanent"
  }
  assert {
    condition     = length(aws_iam_role_policy.alerts) == 1
    error_message = "la machine doit pouvoir envoyer l'alerte d'échéance"
  }
}
