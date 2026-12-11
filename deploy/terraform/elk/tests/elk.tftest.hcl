# Contrôles sans compte AWS : le fournisseur est simulé, rien n'est créé.
mock_provider "aws" {
  mock_data "aws_security_group" {
    defaults = { id = "sg-application" }
  }
  mock_resource "aws_security_group" {
    defaults = { id = "sg-elk" }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "000000000000" }
  }
  mock_data "aws_ssm_parameter" {
    defaults = { value = "ami-00000000000000000" }
  }
  mock_data "aws_vpc" {
    defaults = { id = "vpc-00000000" }
  }
  mock_data "aws_subnets" {
    defaults = { ids = ["subnet-00000000"] }
  }
  mock_resource "aws_s3_bucket" {
    defaults = { arn = "arn:aws:s3:::exemple", id = "exemple" }
  }
  mock_resource "aws_kms_key" {
    defaults = { arn = "arn:aws:kms:eu-north-1:000000000000:key/exemple" }
  }
  mock_resource "aws_iam_role" {
    defaults = { id = "exemple", name = "exemple" }
  }
}

variables {
  environment = "staging"
  app_name    = "" # fixé ici : un terraform.tfvars local ne doit pas changer le résultat
}

run "aucune_entree_et_tout_est_chiffre" {
  assert {
    condition     = length(aws_security_group.elk.ingress) == 0
    error_message = "le groupe de sécurité ne doit avoir aucune règle entrante"
  }
  assert {
    condition     = aws_instance.elk.root_block_device[0].encrypted
    error_message = "le disque doit être chiffré : il contient les journaux, adresses IP comprises"
  }
  assert {
    condition = (aws_instance.elk.metadata_options[0].http_tokens == "required"
    && aws_instance.elk.metadata_options[0].http_put_response_hop_limit == 1)
    error_message = "IMDSv2 obligatoire et limité à l'instance"
  }
  assert {
    condition     = aws_iam_role_policy_attachment.session_manager.policy_arn == "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
    error_message = "l'instance n'a que Session Manager"
  }
}

run "le_compartiment_d_echange_est_prive_et_porte_le_nom_attendu_par_ansible" {
  assert {
    # Le rôle elk_commun d'Ansible reconstruit ce nom : le changer casserait la connexion.
    condition     = aws_s3_bucket.transfer.bucket == "microcrm-elk-staging-000000000000"
    error_message = "nom attendu : <nom>-<environnement>-<compte>"
  }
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
    condition     = aws_s3_bucket.transfer.force_destroy
    error_message = "il doit pouvoir être détruit avec le reste"
  }
}

run "huit_gio_et_le_disque_est_etiquete" {
  assert {
    condition     = aws_instance.elk.instance_type == "m7i-flex.large" && aws_instance.elk.root_block_device[0].volume_size == 40
    error_message = "dimensionnement d'ELK : 8 Gio de mémoire, 40 Gio de disque"
  }
  assert {
    # Le contrôle d'après destruction cherche les disques par cette étiquette.
    condition     = aws_instance.elk.root_block_device[0].tags["Projet"] == "microcrm-elk-staging"
    error_message = "le disque doit porter l'étiquette Projet"
  }
}

run "la_sortie_est_limitee_au_web" {
  assert {
    condition = (toset([for rule in aws_vpc_security_group_egress_rule.web : rule.to_port]) == toset([80, 443])
    && alltrue([for rule in aws_vpc_security_group_egress_rule.web : rule.ip_protocol == "tcp"]))
    error_message = "sortie web seulement, comme la machine de l'application"
  }
}

run "chaque_environnement_a_ses_ressources_et_sa_cle" {
  variables {
    environment = "production"
  }
  assert {
    condition = (aws_iam_role.instance.name == "microcrm-elk-production" && aws_security_group.elk.name == "microcrm-elk-production"
    && aws_kms_alias.transfer.name == "alias/microcrm-elk-production-ansible")
    error_message = "le nom porte l'environnement : l'ELK d'essai et celui de la production ne se mélangent pas"
  }
  assert {
    condition     = one(aws_s3_bucket_server_side_encryption_configuration.transfer.rule).apply_server_side_encryption_by_default[0].kms_master_key_id == aws_kms_key.transfer.arn
    error_message = "le compartiment d'échange est chiffré avec la clé de cet ELK"
  }
}

run "environnement_inconnu_refuse" {
  command = plan
  variables {
    environment = "essai"
  }
  expect_failures = [var.environment]
}

run "une_instance_arm_est_refusee" {
  command = plan
  variables {
    instance_type = "m7g.large"
  }
  expect_failures = [var.instance_type]
}

run "sans_application_aucun_port_n_est_ouvert" {
  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.logs) == 0 && length(aws_vpc_security_group_egress_rule.app_to_elk) == 0
    error_message = "sans pile d'application, ni entrée sur ELK ni règle chez elle"
  }
}

run "avec_l_application_seul_5044_s_ouvre_et_seulement_a_elle" {
  variables {
    app_name = "microcrm-staging"
  }
  assert {
    condition = (aws_vpc_security_group_ingress_rule.logs[0].referenced_security_group_id == "sg-application"
      && aws_vpc_security_group_ingress_rule.logs[0].cidr_ipv4 == null
    && aws_vpc_security_group_ingress_rule.logs[0].from_port == 5044 && aws_vpc_security_group_ingress_rule.logs[0].to_port == 5044)
    error_message = "une seule entrée : 5044, depuis le groupe de l'application et aucune adresse"
  }
  assert {
    condition = (aws_vpc_security_group_egress_rule.app_to_elk[0].security_group_id == "sg-application"
      && aws_vpc_security_group_egress_rule.app_to_elk[0].referenced_security_group_id == "sg-elk"
    && aws_vpc_security_group_egress_rule.app_to_elk[0].to_port == 5044)
    error_message = "l'application ne s'ouvre que vers ELK, sur 5044"
  }
}

# Cluster EKS (deploy/terraform/aws-eks) : réseau étiqueté « -eks », et les nœuds portent le groupe de sécurité du cluster,
# créé par EKS ; il n'y a pas de groupe « <nom>-instance ».
run "avec_un_cluster_eks_les_noeuds_sont_designes_par_le_groupe_du_cluster" {
  variables {
    app_name = "microcrm-eks"
  }
  override_data {
    target = data.aws_security_group.app
    values = { id = "sg-cluster" }
  }
  assert {
    condition = (one(data.aws_security_group.app[0].filter).name == "tag:aws:eks:cluster-name"
    && one(one(data.aws_security_group.app[0].filter).values) == "microcrm")
    error_message = "le groupe des nœuds est celui qu'EKS pose sur le cluster"
  }
  assert {
    condition = (aws_vpc_security_group_ingress_rule.logs[0].from_port == 5044
    && aws_vpc_security_group_ingress_rule.logs[0].referenced_security_group_id == "sg-cluster")
    error_message = "seuls les nœuds du cluster atteignent Logstash"
  }
}
