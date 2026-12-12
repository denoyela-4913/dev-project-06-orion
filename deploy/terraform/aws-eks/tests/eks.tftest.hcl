# Contrôles sans compte AWS : le fournisseur est simulé, rien n'est créé.
mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = { names = ["eu-north-1a", "eu-north-1b"] }
  }
  # Par défaut, le cluster est créé depuis un poste (rôle qui n'est pas celui de la CI).
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "000000000000"
      arn        = "arn:aws:sts::000000000000:assumed-role/exemple-poste/session"
    }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::000000000000:role/exemple" }
  }
  mock_resource "aws_eks_cluster" {
    defaults = { arn = "arn:aws:eks:eu-north-1:000000000000:cluster/exemple" }
  }
}

run "deux_zones_et_deux_noeuds_sans_passerelle_payante" {
  assert {
    condition     = length(toset([for subnet in aws_subnet.public : subnet.availability_zone])) == 2
    error_message = "EKS exige des sous-réseaux dans deux zones"
  }
  assert {
    condition = (aws_eks_node_group.this.scaling_config[0].desired_size == 2
    && aws_eks_node_group.this.instance_types == tolist(["c7i-flex.large"]))
    error_message = "deux nœuds d'un type autorisé par la formule gratuite"
  }
}

run "acces_par_l_api_et_support_standard" {
  assert {
    condition     = aws_eks_cluster.this.access_config[0].authentication_mode == "API"
    error_message = "les accès se donnent par des entrées d'accès"
  }
  assert {
    condition     = aws_eks_cluster.this.upgrade_policy[0].support_type == "STANDARD"
    error_message = "le support étendu est facturé en plus"
  }
  assert {
    condition     = length(aws_eks_access_entry.admin) == 0
    error_message = "sans administrateur désigné, aucune entrée d'administrateur"
  }
}

run "les_network_policy_sont_appliquees" {
  assert {
    condition     = jsondecode(aws_eks_addon.vpc_cni.configuration_values).enableNetworkPolicy == "true"
    error_message = "sans ce réglage, les NetworkPolicy du chart et de la base sont ignorées"
  }
}

run "chaque_role_porte_le_plafond" {
  variables {
    permissions_boundary_name = "plafond"
  }
  assert {
    condition = alltrue([for role in [aws_iam_role.cluster, aws_iam_role.node, aws_iam_role.ebs] :
    role.permissions_boundary == "arn:aws:iam::000000000000:policy/plafond"])
    error_message = "un rôle sans plafond laisserait la CI s'élever"
  }
}

run "l_administrateur_designe_a_son_entree" {
  variables {
    admin_principal_arn = "arn:aws:iam::000000000000:user/exemple"
  }
  assert {
    condition     = length(aws_eks_access_entry.admin) == 1 && length(aws_eks_access_policy_association.admin) == 1
    error_message = "un cluster créé par la CI doit rester administrable depuis le poste"
  }
}

# Sans son entrée, la CI ne pourrait ni sauvegarder ni détruire à l'échéance un cluster ouvert depuis un poste.
run "cree_depuis_un_poste_la_ci_a_son_entree" {
  assert {
    condition = (length(aws_eks_access_entry.ci) == 1
    && aws_eks_access_entry.ci[0].principal_arn == "arn:aws:iam::000000000000:role/microcrm-ci")
    error_message = "le rôle de la CI de production doit pouvoir entrer dans le cluster"
  }
  assert {
    condition = (length(aws_eks_access_policy_association.ci) == 1
    && endswith(aws_eks_access_policy_association.ci[0].policy_arn, "AmazonEKSClusterAdminPolicy"))
    error_message = "l'entrée seule ne donne aucun droit Kubernetes"
  }
}

run "en_staging_c_est_le_role_de_la_ci_du_staging" {
  variables {
    name = "microcrm-eks-staging"
  }
  assert {
    condition     = aws_eks_access_entry.ci[0].principal_arn == "arn:aws:iam::000000000000:role/microcrm-eks-staging-ci"
    error_message = "chaque environnement a son rôle de CI"
  }
}

# Le créateur a déjà une entrée (bootstrap) : une seconde pour le même rôle serait refusée par EKS.
run "cree_par_la_ci_pas_de_seconde_entree" {
  override_data {
    target = data.aws_caller_identity.current
    values = {
      account_id = "000000000000"
      arn        = "arn:aws:sts::000000000000:assumed-role/microcrm-ci/production-1"
    }
  }
  assert {
    condition     = length(aws_eks_access_entry.ci) == 0 && length(aws_eks_access_policy_association.ci) == 0
    error_message = "la CI est déjà administratrice du cluster qu'elle crée"
  }
}

run "le_role_de_la_ci_designe_comme_administrateur_n_a_qu_une_entree" {
  variables {
    admin_principal_arn = "arn:aws:iam::000000000000:role/microcrm-ci"
  }
  assert {
    condition     = length(aws_eks_access_entry.admin) == 1 && length(aws_eks_access_entry.ci) == 0
    error_message = "EKS refuse deux entrées pour le même rôle"
  }
}

run "les_volumes_sont_reconnaissables" {
  assert {
    condition     = jsondecode(aws_eks_addon.ebs.configuration_values).controller.extraVolumeTags.Projet == "microcrm-eks"
    error_message = "un volume resté après destruction doit pouvoir être retrouvé"
  }
}

run "le_nom_est_limite_aux_deux_environnements" {
  command = plan
  variables {
    name = "autre"
  }
  expect_failures = [var.name]
}

run "le_staging_a_son_propre_nom" {
  command = plan

  variables {
    name = "microcrm-eks-staging"
  }

  assert {
    condition     = aws_eks_cluster.this.name == "microcrm-eks-staging" && aws_iam_role.cluster.name == "microcrm-eks-staging-eks-cluster"
    error_message = "le cluster et ses rôles doivent porter le nom du staging EKS"
  }
}

run "un_autre_nom_est_refuse" {
  command = plan

  variables {
    name = "microcrm-staging"
  }

  expect_failures = [var.name]
}
