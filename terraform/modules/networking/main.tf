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

# ── ALB Security Group ─────────────────────────
resource "aws_security_group" "alb" {
  name_prefix = "${var.project}-alb-sg-"
  vpc_id      = data.aws_vpc.selected.id
  description = "Security group for ${var.project} Application Load Balancer"

  ingress {
    description = "HTTP from internet"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS from internet"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, {
    Name      = "${var.project}-alb-sg"
    Component = "load-balancer"
  })

  lifecycle {
    create_before_destroy = true
  }
}

# ── EC2 Security Group ──────────────────────────
resource "aws_security_group" "ec2" {
  name_prefix = "${var.project}-ec2-sg-"
  vpc_id      = data.aws_vpc.selected.id
  description = "Security group for ${var.project} application servers"

  # HTTP only from ALB — not open to internet
  ingress {
    description     = "HTTP from ALB"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  ingress {
    description     = "HTTPS from ALB"
    from_port       = 443
    to_port         = 443
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  # SSH restricted to operator CIDR — empty disables SSH entirely (use SSM)
  dynamic "ingress" {
    for_each = var.allowed_ssh_cidr != "" ? [var.allowed_ssh_cidr] : []
    content {
      description = "SSH from operator CIDR"
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = [ingress.value]
    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, {
    Name      = "${var.project}-ec2-sg"
    Component = "webserver"
  })

  lifecycle {
    create_before_destroy = true
  }
}

# ── RDS Security Group ──────────────────────────
resource "aws_security_group" "rds" {
  name_prefix = "${var.project}-rds-sg-"
  vpc_id      = data.aws_vpc.selected.id
  description = "Security group for ${var.project} RDS — ingress from EC2 only"

  # MySQL/MariaDB only from EC2 security group — never from internet
  ingress {
    description     = "MySQL from application servers"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.ec2.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, {
    Name      = "${var.project}-rds-sg"
    Component = "database"
  })

  lifecycle {
    create_before_destroy = true
  }
}
