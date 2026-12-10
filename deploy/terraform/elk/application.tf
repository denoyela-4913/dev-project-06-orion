# Journaux de l'application. Avec `app_name`, ELK est placé dans le réseau de cette pile (deploy/terraform/aws) et reçoit
# ses journaux sur 5044 ; sans, il reste seul dans le réseau par défaut du compte. Les deux règles appartiennent à la pile
# ELK : elles disparaissent avec elle, et deploy/terraform/aws, qui déclare ses règles une par une, ne les efface pas.
# ELK doit être détruit AVANT la pile de l'application : sinon AWS refuse de supprimer son réseau.
data "aws_vpc" "app" {
  count = local.attached ? 1 : 0

  filter {
    name   = "tag:Projet"
    values = [var.app_name]
  }
}

data "aws_subnets" "app" {
  count = local.attached ? 1 : 0

  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.app[0].id]
  }
}

data "aws_security_group" "app" {
  count  = local.attached ? 1 : 0
  vpc_id = data.aws_vpc.app[0].id

  filter {
    name   = "group-name"
    values = ["${var.app_name}-instance"]
  }
}

# Seule entrée d'ELK : la machine de l'application, désignée par son groupe, sur le port de Logstash. Rien depuis Internet.
# Logstash exige en plus un certificat client (TLS mutuel).
resource "aws_vpc_security_group_ingress_rule" "logs" {
  count = local.attached ? 1 : 0

  security_group_id            = aws_security_group.elk.id
  referenced_security_group_id = data.aws_security_group.app[0].id
  ip_protocol                  = "tcp"
  from_port                    = 5044
  to_port                      = 5044
}

# La machine de l'application ne sort que vers le web : ouverture vers ELK seulement, tant qu'ELK existe.
resource "aws_vpc_security_group_egress_rule" "app_to_elk" {
  count = local.attached ? 1 : 0

  security_group_id            = data.aws_security_group.app[0].id
  referenced_security_group_id = aws_security_group.elk.id
  ip_protocol                  = "tcp"
  from_port                    = 5044
  to_port                      = 5044
}
