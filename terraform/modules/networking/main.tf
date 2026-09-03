# ─────────────────────────────────────────────
# Module: networking
# Provides: VPC data source, subnet list, and
#           Security Groups for EC2, ALB, RDS
# ─────────────────────────────────────────────

data "aws_vpc" "selected" {
  default = var.use_default_vpc

  dynamic "filter" {
    for_each = var.vpc_id != "" ? [var.vpc_id] : []
    content {
      name   = "vpc-id"
      values = [filter.value]
    }
  }
}

data "aws_subnets" "selected" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.selected.id]
  }
}

# ── EC2 Security Group (Wishlist-SG) ───────────────
resource "aws_security_group" "ec2" {
  name            = "Wishlist-SG"
  vpc_id          = data.aws_vpc.selected.id
  description     = "Wishlist-SG created 2025-11-17T07:23:28.921Z"

  ingress {
    description     = ""
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    cidr_blocks     = ["0.0.0.0/0"]
    security_groups = []
  }

  ingress {
    description     = "SSH between instances in ASG"
    from_port       = 22
    to_port         = 22
    protocol        = "tcp"
    cidr_blocks     = ["163.53.179.127/32"]
    security_groups = ["sg-00c56b8bcfb045340"]
  }

  ingress {
    description     = ""
    from_port       = 6379
    to_port         = 6379
    protocol        = "tcp"
    security_groups = ["sg-00c56b8bcfb045340"]
  }

  ingress {
    description     = ""
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = ["sg-00c56b8bcfb045340"]
  }

  ingress {
    description = "Node Exporter (Prometheus)"
    from_port   = 9100
    to_port     = 9100
    protocol    = "tcp"
    cidr_blocks = ["163.53.179.127/32"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    "Name" = "Wishlist-SG"
  }

  lifecycle {
    create_before_destroy = true
    ignore_changes        = [ingress, egress]
  }
}

# ── ALB Security Group ─────────────────────────
resource "aws_security_group" "alb" {
  name            = "wishlist-alb-sg"
  vpc_id          = data.aws_vpc.selected.id
  description     = "Security group for Wishlist Application Load Balancer"

  ingress {
    description = ""
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = [
      "173.245.48.0/20",
      "103.21.244.0/22",
      "103.22.200.0/22",
      "103.31.4.0/22",
      "141.101.64.0/18",
      "108.162.192.0/18",
      "190.93.240.0/20",
      "188.114.96.0/20",
      "197.234.240.0/22",
      "198.41.128.0/17",
      "162.158.0.0/15",
      "104.16.0.0/13",
      "104.24.0.0/14",
      "172.64.0.0/13",
      "131.0.72.0/22",
      "0.0.0.0/0"
    ]
    ipv6_cidr_blocks = [
      "2400:cb00::/32",
      "2606:4700::/32",
      "2803:f800::/32",
      "2405:b500::/32",
      "2405:8100::/32",
      "2a06:98c0::/29",
      "2c0f:f248::/32"
    ]
  }

  ingress {
    description = ""
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [
      "173.245.48.0/20",
      "103.21.244.0/22",
      "103.22.200.0/22",
      "103.31.4.0/22",
      "141.101.64.0/18",
      "108.162.192.0/18",
      "190.93.240.0/20",
      "188.114.96.0/20",
      "197.234.240.0/22",
      "198.41.128.0/17",
      "162.158.0.0/15",
      "104.16.0.0/13",
      "104.24.0.0/14",
      "172.64.0.0/13",
      "131.0.72.0/22",
      "0.0.0.0/0"
    ]
    ipv6_cidr_blocks = [
      "2400:cb00::/32",
      "2606:4700::/32",
      "2803:f800::/32",
      "2405:b500::/32",
      "2405:8100::/32",
      "2a06:98c0::/29",
      "2c0f:f248::/32"
    ]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    "Project"     = "Wishlist"
    "Tier"        = "infrastructure"
    "Component"   = "load-balancer"
    "Owner"       = "DevOps"
    "CostCenter"  = "Wishlist-Production"
    "Name"        = "Wishlist-alb-sg"
    "Service"     = "Wishlist-lb"
    "Environment" = "Production"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# ── RDS Security Group (Wishlist-RDS-SG) ───────────────
resource "aws_security_group" "rds" {
  name            = "Wishlist-RDS-SG"
  vpc_id          = data.aws_vpc.selected.id
  description     = "Created by RDS management console"

  ingress {
    description     = ""
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = ["sg-0035b44c1e3c98f9b", "sg-00c56b8bcfb045340"]
    cidr_blocks     = ["49.43.32.74/32", "163.53.179.127/32"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    "Name" = "Wishlist-RDS-SG"
  }

  lifecycle {
    create_before_destroy = true
  }
}
