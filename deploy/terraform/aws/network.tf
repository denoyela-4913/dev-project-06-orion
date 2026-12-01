# Réseau dédié, pour ne dépendre d'aucun réglage du réseau par défaut du compte. Un seul sous-réseau public : l'instance
# doit sortir vers GHCR, les dépôts Ubuntu et les services AWS. Une passerelle NAT coûterait plus que l'instance.
data "aws_availability_zones" "available" {
  state = "available"
}

resource "aws_vpc" "this" {
  cidr_block           = "10.20.0.0/16"
  enable_dns_hostnames = true
  tags                 = { Name = var.name }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.this.id
  cidr_block              = "10.20.1.0/24"
  availability_zone       = data.aws_availability_zones.available.names[0]
  map_public_ip_on_launch = true
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# AUCUNE règle entrante : l'API de MicroCRM n'a pas d'authentification (docs/SECURITE.md). On l'atteint par un tunnel
# Session Manager, qui part de l'instance. Pas de SSH, pas de clé.
resource "aws_security_group" "instance" {
  name        = "${var.name}-instance"
  description = "Aucune entree ; sortie web seulement"
  vpc_id      = aws_vpc.this.id
}

resource "aws_vpc_security_group_egress_rule" "web" {
  for_each = toset(["80", "443"]) # 80 : dépôts de paquets d'Ubuntu.

  security_group_id = aws_security_group.instance.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = tonumber(each.value)
  to_port           = tonumber(each.value)
}
