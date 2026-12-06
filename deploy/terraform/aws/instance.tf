# Une instance qui exécute les fichiers Compose de production du dépôt, ceux que le staging essaie.
# Ubuntu 24.04 LTS (maintenue au-delà de 05/2027) : l'agent Session Manager y est préinstallé d'après la documentation
# d'AWS, qui ne le dit pas encore de 26.04. Tout l'accès en dépend.
data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

resource "aws_iam_role" "instance" {
  name = "${var.name}-instance"

  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "ec2.amazonaws.com" } }]
  })
}

resource "aws_iam_role_policy_attachment" "session_manager" {
  role       = aws_iam_role.instance.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# Sauvegardes : déposer et relire, sans droit de supprimer. Une instance compromise ne peut pas effacer l'historique
# (le versionnage garde ce qu'un envoi du même nom remplacerait).
resource "aws_iam_role_policy" "backups" {
  name = "sauvegardes"
  role = aws_iam_role.instance.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["s3:PutObject", "s3:GetObject"], Resource = "${aws_s3_bucket.backups.arn}/*" },
      { Effect = "Allow", Action = "s3:ListBucket", Resource = aws_s3_bucket.backups.arn },
    ]
  })
}

resource "aws_iam_instance_profile" "instance" {
  name = "${var.name}-instance"
  role = aws_iam_role.instance.name
}

locals {
  repo_root = "${path.module}/../../.."

  user_data = templatefile("${path.module}/files/user_data.sh.tftpl", {
    compose_base     = base64encode(file("${local.repo_root}/deploy/compose/compose.yaml"))
    compose_hardened = base64encode(file("${local.repo_root}/deploy/compose/compose.hardened.yaml"))
    tool             = base64gzip(file("${path.module}/files/microcrm.sh"))
    image_prefix     = var.image_prefix
    front_digest     = var.front_digest
    back_digest      = var.back_digest
    tunnel_port      = var.tunnel_port
    bucket           = aws_s3_bucket.backups.bucket
    region           = var.region
  })
}

# Adresse publique voulue (S6329) : elle sert aux seules connexions SORTANTES (GHCR, paquets, services AWS), une
# passerelle NAT coûterait plus que l'instance. Aucune règle entrante (network.tf, contrôlé par tests/aws.tftest.hcl).
resource "aws_instance" "app" { # NOSONAR : choix expliqué ci-dessus
  ami                    = data.aws_ssm_parameter.ubuntu.value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.instance.id]
  iam_instance_profile   = aws_iam_instance_profile.instance.name
  user_data              = local.user_data

  # IMDSv2 obligatoire, et réponses limitées à l'instance : un conteneur ne peut pas lire les droits de l'instance.
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = var.volume_size_gb
    encrypted   = true
  }

  # Les données sont sur le disque de l'instance : la remplacer les détruirait. Une nouvelle version se déploie par
  # `microcrm deploy` (docs/DEPLOIEMENT_AWS.md), jamais en recréant l'instance ; une nouvelle image Ubuntu non plus.
  lifecycle {
    ignore_changes = [ami, user_data]
  }

  tags = { Name = var.name }

  depends_on = [aws_route_table_association.public, aws_iam_role_policy_attachment.session_manager]
}
