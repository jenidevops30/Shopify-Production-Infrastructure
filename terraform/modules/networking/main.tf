# ─────────────────────────────────────────────────────────────
# Module: networking
#
# Two modes — controlled by var.create_vpc:
#
#   create_vpc = true  (default, recommended for demo/greenfield)
#     Creates a full VPC with public + private subnet tiers,
#     IGW, NAT Gateway, and route tables across two AZs.
#
#   create_vpc = false
#     Uses an existing VPC (pass vpc_id + subnet_ids).
#     Useful when adopting infrastructure already in place.
#
# Security groups are always created by this module.
# ─────────────────────────────────────────────────────────────

# ── AZ discovery ───────────────────────────────────────────────
data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  # Use first two available AZs
  azs = slice(data.aws_availability_zones.available.names, 0, 2)

  # When creating a VPC, derive subnet CIDRs from var.vpc_cidr
  public_cidrs  = [cidrsubnet(var.vpc_cidr, 4, 0), cidrsubnet(var.vpc_cidr, 4, 1)]
  private_cidrs = [cidrsubnet(var.vpc_cidr, 4, 2), cidrsubnet(var.vpc_cidr, 4, 3)]
  db_cidrs      = [cidrsubnet(var.vpc_cidr, 4, 4), cidrsubnet(var.vpc_cidr, 4, 5)]

  # Final VPC ID and subnet IDs — resolved from either mode
  vpc_id     = var.create_vpc ? aws_vpc.this[0].id : var.vpc_id
  subnet_ids = var.create_vpc ? aws_subnet.private[*].id : var.existing_subnet_ids
}

# ══════════════════════════════════════════════
# GREENFIELD MODE (create_vpc = true)
# ══════════════════════════════════════════════

resource "aws_vpc" "this" {
  count = var.create_vpc ? 1 : 0

  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = merge(var.tags, { Name = "${var.project}-vpc" })
}

# ── Public subnets (ALB tier) ──────────────────
resource "aws_subnet" "public" {
  count = var.create_vpc ? 2 : 0

  vpc_id                  = aws_vpc.this[0].id
  cidr_block              = local.public_cidrs[count.index]
  availability_zone       = local.azs[count.index]
  map_public_ip_on_launch = false # ALB gets public IPs via its own resource

  tags = merge(var.tags, {
    Name = "${var.project}-public-${count.index + 1}"
    Tier = "public"
  })
}

# ── Private app subnets (EC2 tier) ────────────
resource "aws_subnet" "private" {
  count = var.create_vpc ? 2 : 0

  vpc_id            = aws_vpc.this[0].id
  cidr_block        = local.private_cidrs[count.index]
  availability_zone = local.azs[count.index]

  tags = merge(var.tags, {
    Name = "${var.project}-private-${count.index + 1}"
    Tier = "application"
  })
}

# ── Private DB subnets (RDS tier) ─────────────
resource "aws_subnet" "db" {
  count = var.create_vpc ? 2 : 0

  vpc_id            = aws_vpc.this[0].id
  cidr_block        = local.db_cidrs[count.index]
  availability_zone = local.azs[count.index]

  tags = merge(var.tags, {
    Name = "${var.project}-db-${count.index + 1}"
    Tier = "database"
  })
}

# ── Internet Gateway ───────────────────────────
resource "aws_internet_gateway" "this" {
  count  = var.create_vpc ? 1 : 0
  vpc_id = aws_vpc.this[0].id

  tags = merge(var.tags, { Name = "${var.project}-igw" })
}

# ── Elastic IP + NAT Gateway (single AZ) ──────
# Single NAT keeps cost low for non-prod.
# For prod HA, set nat_gateway_per_az = true.
resource "aws_eip" "nat" {
  count  = var.create_vpc ? (var.nat_gateway_per_az ? 2 : 1) : 0
  domain = "vpc"

  tags = merge(var.tags, { Name = "${var.project}-nat-eip-${count.index + 1}" })
}

resource "aws_nat_gateway" "this" {
  count = var.create_vpc ? (var.nat_gateway_per_az ? 2 : 1) : 0

  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = aws_subnet.public[count.index].id

  depends_on = [aws_internet_gateway.this]

  tags = merge(var.tags, { Name = "${var.project}-nat-${count.index + 1}" })
}

# ── Route tables ───────────────────────────────

# Public: route to IGW
resource "aws_route_table" "public" {
  count  = var.create_vpc ? 1 : 0
  vpc_id = aws_vpc.this[0].id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this[0].id
  }

  tags = merge(var.tags, { Name = "${var.project}-public-rt" })
}

resource "aws_route_table_association" "public" {
  count          = var.create_vpc ? 2 : 0
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public[0].id
}

# Private: route to NAT Gateway (one per AZ when nat_gateway_per_az = true)
resource "aws_route_table" "private" {
  count  = var.create_vpc ? (var.nat_gateway_per_az ? 2 : 1) : 0
  vpc_id = aws_vpc.this[0].id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.this[count.index].id
  }

  tags = merge(var.tags, { Name = "${var.project}-private-rt-${count.index + 1}" })
}

resource "aws_route_table_association" "private" {
  count          = var.create_vpc ? 2 : 0
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private[var.nat_gateway_per_az ? count.index : 0].id
}

# DB subnets: no outbound internet route — isolated
# (RDS only needs inbound from EC2, no outbound needed)

# ══════════════════════════════════════════════
# SECURITY GROUPS (always created)
# ══════════════════════════════════════════════

# ── ALB Security Group ─────────────────────────
resource "aws_security_group" "alb" {
  name_prefix = "${var.project}-alb-sg-"
  vpc_id      = local.vpc_id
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

  lifecycle { create_before_destroy = true }
}

# ── EC2 Security Group ─────────────────────────
resource "aws_security_group" "ec2" {
  name_prefix = "${var.project}-ec2-sg-"
  vpc_id      = local.vpc_id
  description = "Security group for ${var.project} application servers"

  # HTTP/HTTPS only from ALB — not open to internet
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

  # SSH restricted to operator CIDR (empty = SSH disabled, use SSM instead)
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

  lifecycle { create_before_destroy = true }
}

# ── RDS Security Group ─────────────────────────
resource "aws_security_group" "rds" {
  name_prefix = "${var.project}-rds-sg-"
  vpc_id      = local.vpc_id
  description = "Security group for ${var.project} RDS — ingress from EC2 only"

  # MySQL only from EC2 SG — never from internet or a CIDR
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

  lifecycle { create_before_destroy = true }
}
