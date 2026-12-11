# Contrôles sans compte AWS : le fournisseur est simulé, rien n'est créé.
mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "000000000000", arn = "arn:aws:sts::000000000000:assumed-role/administrateur/session" }
  }
  mock_resource "aws_iam_openid_connect_provider" {
    defaults = { arn = "arn:aws:iam::000000000000:oidc-provider/token.actions.githubusercontent.com" }
  }
  # Le rendu JSON n'existe pas avec un fournisseur simulé : les contrôles lisent les conditions de la source de données.
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{}" }
  }
  mock_resource "aws_iam_role" {
    defaults = { id = "exemple" }
  }
  mock_resource "aws_iam_policy" {
    defaults = { arn = "arn:aws:iam::000000000000:policy/microcrm-staging-limite-instance" }
  }
  mock_data "aws_iam_openid_connect_provider" {
    defaults = { arn = "arn:aws:iam::000000000000:oidc-provider/token.actions.githubusercontent.com" }
  }
  mock_data "aws_iam_session_context" {
    defaults = { issuer_arn = "arn:aws:iam::000000000000:role/administrateur" }
  }
}

# Toutes les variables sont fixées ici : `terraform test` lit aussi un terraform.tfvars local, qui ne doit pas changer le résultat.
variables {
  github_repository     = "exemple/depot"
  github_subject_prefix = ""
  create_test_role      = false
  production            = false
}

run "seul_le_depot_et_l_environnement_prennent_le_role" {
  assert {
    condition = anytrue([
      for c in data.aws_iam_policy_document.trust.statement[0].condition :
      c.variable == "token.actions.githubusercontent.com:sub" && one(c.values) == "repo:exemple/depot:environment:staging-aws"
    ])
    error_message = "le sub doit désigner exactement le dépôt et l'environnement, sans joker"
  }
  assert {
    condition = anytrue([
      for c in data.aws_iam_policy_document.trust.statement[0].condition :
      c.variable == "token.actions.githubusercontent.com:aud" && one(c.values) == "sts.amazonaws.com"
    ])
    error_message = "le jeton doit être destiné à AWS"
  }
  assert {
    condition     = aws_iam_role.ci.max_session_duration == 7200
    error_message = "session de 2 h par défaut"
  }
}

run "le_role_des_pr_est_en_lecture_seule_et_a_son_environnement" {
  assert {
    condition = anytrue([
      for c in data.aws_iam_policy_document.plan_trust.statement[0].condition :
      c.variable == "token.actions.githubusercontent.com:sub" && one(c.values) == "repo:exemple/depot:environment:staging-aws-plan"
    ])
    error_message = "le rôle des PR n'est pas celui de l'environnement du cycle complet"
  }
  assert {
    condition = alltrue([
      for st in data.aws_iam_policy_document.plan.statement :
      alltrue([for a in st.actions : contains(["ec2:DescribeAvailabilityZones", "ssm:GetParameter"], a)])
    ])
    error_message = "le rôle des PR ne lit que ce que `plan` lit : aucune écriture"
  }
}

run "toute_modification_ec2_est_limitee_au_staging" {
  assert {
    condition = alltrue([
      for st in local.ci_statements :
      st.sid == "Ec2ReglesDeGroupeDeSecurite" ? true :
      anytrue([for a in st.actions : can(regex("^ec2:(Delete|Terminate|Modify|Detach|Attach|Associate|Disassociate|Revoke|Authorize)|^ec2:CreateRoute$", a))]) ?
      anytrue([for c in st.condition : c.variable == "ec2:ResourceTag/Projet"]) : true
    ])
    error_message = "une action EC2 qui modifie ou détruit doit exiger l'étiquette Projet du staging"
  }
}

run "les_regles_de_securite_ne_sont_ouvertes_que_sur_leur_propre_type" {
  assert {
    condition = alltrue([
      for st in local.ci_statements :
      st.sid == "Ec2ReglesDeGroupeDeSecurite" ? alltrue([for r in st.resources : endswith(r, ":security-group-rule/*")]) : true
    ])
    error_message = "la déclaration sans étiquette ne vise que security-group-rule/*"
  }
}

run "sujet_immuable_utilise_les_identifiants_de_github" {
  variables {
    github_subject_prefix = "repo:exemple@111/depot@222"
  }
  assert {
    condition = anytrue([
      for c in data.aws_iam_policy_document.trust.statement[0].condition :
      c.variable == "token.actions.githubusercontent.com:sub" && one(c.values) == "repo:exemple@111/depot@222:environment:staging-aws"
    ])
    error_message = "avec un sujet immuable, le sub du rôle du cycle porte les identifiants numériques"
  }
  assert {
    condition = anytrue([
      for c in data.aws_iam_policy_document.plan_trust.statement[0].condition :
      c.variable == "token.actions.githubusercontent.com:sub" && one(c.values) == "repo:exemple@111/depot@222:environment:staging-aws-plan"
    ])
    error_message = "idem pour le rôle des PR"
  }
}

run "prefixe_avec_joker_refuse" {
  variables {
    github_subject_prefix = "repo:exemple@111/*"
  }
  command         = plan
  expect_failures = [var.github_subject_prefix]
}

run "depot_avec_joker_refuse" {
  variables {
    github_repository = "exemple/*"
  }
  command         = plan
  expect_failures = [var.github_repository]
}

run "pas_de_role_d_essai_sans_le_demander" {
  assert {
    condition     = length(aws_iam_role.essai) == 0
    error_message = "le rôle d'essai n'est créé que sur demande"
  }
}

run "le_role_d_essai_a_les_droits_de_la_ci_et_n_est_pris_que_par_son_createur" {
  variables {
    create_test_role = true
  }
  assert {
    condition     = aws_iam_role_policy.essai[0].policy == aws_iam_role_policy.ci.policy
    error_message = "mêmes droits que la CI, sinon l'essai ne prouve rien"
  }
  assert {
    condition     = one(one(data.aws_iam_policy_document.essai_trust[0].statement[0].principals).identifiers) == "arn:aws:iam::000000000000:role/administrateur"
    error_message = "seul le rôle de la personne qui applique le module peut le prendre"
  }
}

run "les_cles_du_staging_seulement" {
  assert {
    # Hors création, toute action sur une clé exige l'étiquette Projet du staging : la clé de la production est hors de portée.
    condition = alltrue([
      for st in local.ci_statements :
      contains(st.actions, "kms:ScheduleKeyDeletion") || contains(st.actions, "kms:Decrypt") ?
      anytrue([for c in st.condition : c.variable == "aws:ResourceTag/Projet" && one(c.values) == "microcrm-staging"]) : true
    ])
    error_message = "supprimer ou utiliser une clé exige l'étiquette du staging"
  }
  assert {
    condition = anytrue([
      for st in local.ci_statements :
      st.sid == "EtiqueterUneCleALaCreation" && anytrue([for c in st.condition : c.test == "Null" && c.variable == "aws:ResourceTag/Projet"])
    ])
    error_message = "une clé déjà étiquetée (production) ne peut pas être réétiquetée en staging"
  }
}

run "les_droits_iam_ne_visent_que_le_role_de_la_machine" {
  assert {
    # Un préfixe `microcrm-staging-*` visait aussi le rôle de la CI, qui pouvait alors réécrire ses propres droits.
    condition = alltrue([
      for st in local.ci_statements :
      anytrue([for a in st.actions : startswith(a, "iam:")]) ?
      alltrue([for r in st.resources : endswith(r, "/microcrm-staging-instance")]) : true
    ])
    error_message = "toute action IAM doit désigner exactement le rôle ou le profil de la machine"
  }
}

run "le_role_de_la_machine_est_plafonne" {
  assert {
    condition = alltrue([
      for st in local.ci_statements :
      anytrue([for a in st.actions : contains(["iam:CreateRole", "iam:PutRolePolicy", "iam:AttachRolePolicy"], a)]) ?
      anytrue([for c in st.condition : c.variable == "iam:PermissionsBoundary" && one(c.values) == aws_iam_policy.instance_boundary.arn]) : true
    ])
    error_message = "créer ce rôle ou lui donner des droits exige le plafond"
  }
  assert {
    condition = alltrue([
      for st in local.ci_statements :
      !anytrue([for a in st.actions : contains(["iam:DeleteRolePermissionsBoundary", "iam:PutRolePermissionsBoundary", "iam:CreatePolicyVersion", "iam:*", "*"], a)])
    ])
    error_message = "la CI ne doit pouvoir ni retirer ni modifier le plafond"
  }
  assert {
    condition = alltrue([
      for st in data.aws_iam_policy_document.instance_boundary.statement :
      alltrue([for a in st.actions : can(regex("^(ssm|ssmmessages|ec2messages):|^s3:(PutObject|GetObject|ListBucket)$", a))])
    ])
    error_message = "le plafond se limite à Session Manager et aux sauvegardes du staging"
  }
}

# Sans ce contrôle, une liste vide rendrait vrais tous les `alltrue` ci-dessus.
run "les_controles_portent_sur_toutes_les_declarations" {
  assert {
    condition     = length(local.ci_statements) == 29 && length(distinct(local.ci_statements[*].sid)) == 29
    error_message = "29 déclarations attendues, aux noms distincts : mettre à jour ce nombre en ajoutant un droit"
  }
}

run "le_role_de_production_ne_peut_ni_vider_ni_supprimer_les_sauvegardes" {
  variables {
    name               = "microcrm"
    production         = true
    github_environment = "production-aws"
  }
  assert {
    condition = alltrue([
      for st in local.ci_statements :
      anytrue([for a in st.actions : can(regex("^s3:(DeleteBucket$|DeleteObjectVersion|CreateBucket|Put.*Lifecycle|PutBucket)", a))])
      ? alltrue([for r in st.resources : !strcontains(r, "-sauvegardes-")]) : true
    ])
    error_message = "le seau permanent des sauvegardes ne se gère pas depuis la CI"
  }
  # Depuis EKS, la sauvegarde de session passe par la CI (kubectl), et non plus par la machine : elle écrit les copies et
  # relit celle de session. Elle n'en supprime aucune.
  assert {
    condition = alltrue([
      for st in local.ci_statements : contains(st.actions, "s3:DeleteObject") && anytrue([for r in st.resources : strcontains(r, "-sauvegardes-")])
      ? alltrue([for r in st.resources : endswith(r, "/sessions/echeance")]) : true
    ])
    error_message = "des sauvegardes, la CI ne supprime que l'échéance"
  }
  assert {
    condition = alltrue([
      for st in local.ci_statements : contains(st.actions, "s3:GetObject") && anytrue([for r in st.resources : strcontains(r, "-sauvegardes-")])
      ? alltrue([for r in st.resources : endswith(r, "/sessions/echeance") || endswith(r, "/sessions/derniere.dump")]) : true
    ])
    error_message = "la CI ne relit que l'échéance et la copie de session, pas l'historique"
  }
  assert {
    condition     = length(aws_iam_openid_connect_provider.github) == 0 && length(aws_iam_role.plan) == 0
    error_message = "ni second fournisseur OIDC ni rôle de plan"
  }
}

run "le_staging_n_a_aucun_droit_eks" {
  assert {
    condition     = length(aws_iam_policy.eks_ci) == 0 && length(aws_iam_policy.eks_boundary) == 0
    error_message = "seule la production tourne sur EKS depuis la CI"
  }
  assert {
    condition = alltrue([
      for st in local.ci_statements : alltrue([for c in st.condition : !contains(c.values, "microcrm-staging-eks")])
    ])
    error_message = "le rôle du staging ne gagne rien"
  }
}

run "les_droits_eks_de_la_production_sont_bornes" {
  variables {
    name               = "microcrm"
    production         = true
    github_environment = "production-aws"
  }
  override_resource {
    target = aws_iam_policy.eks_boundary
    values = { arn = "arn:aws:iam::000000000000:policy/microcrm-limite-eks" }
  }
  assert {
    condition = (length(aws_iam_policy.eks_ci) == 1 && length(aws_iam_role_policy_attachment.eks_ci) == 1
    && aws_iam_policy.eks_boundary[0].name == "microcrm-limite-eks")
    error_message = "politique EKS attachée au rôle, et plafond au nom que scripts/aws/eks_aws.sh attend"
  }
  assert {
    # Hors lecture (sans ressource désignable), toute action EKS vise le cluster « microcrm ».
    condition = alltrue([
      for st in data.aws_iam_policy_document.eks[0].statement :
      st.sid == "LireLesVersionsEtClusters" ? alltrue([for a in st.actions : can(regex("^eks:(List|Describe)", a))]) :
      anytrue([for a in st.actions : startswith(a, "eks:")]) ?
      alltrue([for r in st.resources : can(regex(":(cluster|nodegroup|addon|access-entry|podidentityassociation)/microcrm(/\\*)?$", r))]) : true
    ])
    error_message = "la CI ne doit pouvoir toucher aucun autre cluster"
  }
  assert {
    condition = alltrue([
      for st in data.aws_iam_policy_document.eks[0].statement :
      anytrue([for a in st.actions : contains(["iam:CreateRole", "iam:AttachRolePolicy", "iam:DetachRolePolicy"], a)]) ?
      anytrue([for c in st.condition : c.variable == "iam:PermissionsBoundary" && one(c.values) == "arn:aws:iam::000000000000:policy/microcrm-limite-eks"]) : true
    ])
    error_message = "créer un rôle du cluster ou y attacher une politique exige le plafond"
  }
  assert {
    condition = alltrue([
      for st in data.aws_iam_policy_document.eks[0].statement :
      st.sid != "LireLesRolesLiesDEks" && anytrue([for a in st.actions : startswith(a, "iam:") && a != "iam:CreateServiceLinkedRole"]) ?
      alltrue([for r in st.resources : can(regex(":role/microcrm-eks-(cluster|noeud|ebs)$", r))]) : true
    ])
    error_message = "les actions IAM ne visent que les trois rôles du cluster"
  }
  assert {
    condition = anytrue([for st in data.aws_iam_policy_document.eks[0].statement :
      st.sid == "LireLesRolesLiesDEks" && st.actions == toset(["iam:GetRole"]) &&
      alltrue([for r in st.resources : can(regex(":role/aws-service-role/eks(-nodegroup)?\\.amazonaws\\.com/\\*$", r))])
    ])
    error_message = "EKS vérifie par iam:GetRole que ses rôles liés existent : lecture seule, limitée à ces deux services"
  }
  assert {
    condition = alltrue([
      for st in data.aws_iam_policy_document.eks[0].statement : !anytrue([for a in st.actions : contains([
        "iam:PutRolePolicy", "iam:UpdateAssumeRolePolicy", "iam:PutRolePermissionsBoundary",
      "iam:DeleteRolePermissionsBoundary", "iam:CreatePolicyVersion", "iam:*", "*"], a)])
    ])
    error_message = "la CI ne doit pouvoir ni écrire des droits libres ni toucher au plafond"
  }
  assert {
    condition = anytrue([for st in data.aws_iam_policy_document.eks[0].statement :
    st.sid == "AttacherSeulementLesPolitiquesPrevues" && anytrue([for c in st.condition : c.variable == "iam:PolicyARN" && length(c.values) == 5])])
    error_message = "cinq politiques d'AWS peuvent être attachées, aucune autre"
  }
  assert {
    condition = alltrue([
      for st in data.aws_iam_policy_document.eks_boundary[0].statement :
      alltrue([for a in st.actions : !can(regex("^(s3|sts):|^iam:(?!CreateServiceLinkedRole)|^\\*", a))])
    ])
    error_message = "le plafond ne donne ni S3, ni STS, ni IAM"
  }
  assert {
    condition = alltrue([
      for st in local.ci_statements : anytrue([for c in st.condition : c.variable == "ec2:ResourceTag/Projet"])
      ? anytrue([for c in st.condition : c.variable == "ec2:ResourceTag/Projet" && contains(c.values, "microcrm-eks")]) : true
    ])
    error_message = "le réseau du cluster est étiqueté microcrm-eks : la production doit pouvoir le détruire"
  }
}
