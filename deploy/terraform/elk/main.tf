# Machine d'ELK sur AWS, jetable : elle est facturée tant qu'elle existe, et ses données disparaissent avec elle. Terraform
# crée les ressources, Ansible la configure (deploy/ansible/elk_installer.yml) ; scripts/aws/elk_aws.sh enchaîne les deux.
# Le réseau est celui par défaut du compte (ou celui de l'application, voir application.tf) : rien à créer ni à supprimer.

locals {
  name     = "${var.name}-${var.environment}" # nom des ressources et valeur de l'étiquette Projet
  attached = var.app_name != ""
}

data "aws_caller_identity" "current" {}

# Ubuntu 24.04 LTS, comme l'instance de l'application : l'agent Session Manager y est préinstallé.
data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

data "aws_vpc" "this" {
  default = true
}

data "aws_subnets" "this" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.this.id]
  }
  filter {
    name   = "default-for-az"
    values = ["true"]
  }
}

resource "aws_iam_role" "instance" {
  name = local.name

  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "ec2.amazonaws.com" } }]
  })
}

# Session Manager seulement : Ansible passe ses fichiers par des adresses signées, l'instance n'a aucun droit sur S3.
resource "aws_iam_role_policy_attachment" "session_manager" {
  role       = aws_iam_role.instance.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "instance" {
  name = local.name
  role = aws_iam_role.instance.name
}

# Aucune règle entrante : l'accès se fait par Session Manager.
resource "aws_security_group" "elk" {
  name        = local.name
  description = "ELK de MicroCRM, aucun acces entrant" # ASCII seulement : AWS refuse les accents ici
  vpc_id      = local.attached ? data.aws_vpc.app[0].id : data.aws_vpc.this.id
}

# Sortie web seulement : paquets Ubuntu (80), images, S3 et Session Manager (443). Les adresses derrière ces noms changent et
# un groupe de sécurité ne filtre pas par nom : la destination reste ouverte (Trivy AWS-0104, .trivyignore.yaml).
resource "aws_vpc_security_group_egress_rule" "web" {
  for_each = toset(["80", "443"])

  security_group_id = aws_security_group.elk.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = tonumber(each.value)
  to_port           = tonumber(each.value)
}

# Adresse publique pour les seules connexions sortantes : aucune règle entrante. Exception Sonar (S6329) accordée le
# 10/12/2026 ; une passerelle NAT, à environ 32 USD par mois, éviterait l'adresse.
resource "aws_instance" "elk" {
  ami                         = data.aws_ssm_parameter.ubuntu.value
  instance_type               = var.instance_type
  subnet_id                   = sort(local.attached ? data.aws_subnets.app[0].ids : data.aws_subnets.this.ids)[0]
  vpc_security_group_ids      = [aws_security_group.elk.id]
  iam_instance_profile        = aws_iam_instance_profile.instance.name
  associate_public_ip_address = true # NOSONAR : choix expliqué plus haut

  # IMDSv2 obligatoire et un seul saut : un conteneur ne peut pas lire les droits de l'instance.
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  # `default_tags` n'atteint pas le disque : il est étiqueté ici, pour être retrouvé après la destruction.
  root_block_device {
    volume_type = "gp3"
    volume_size = var.volume_size_gb
    encrypted   = true
    tags        = { Projet = local.name, Name = local.name }
  }

  lifecycle {
    ignore_changes = [ami]
  }

  tags = { Name = local.name }

  depends_on = [aws_iam_role_policy_attachment.session_manager, aws_vpc_security_group_egress_rule.web]
}
