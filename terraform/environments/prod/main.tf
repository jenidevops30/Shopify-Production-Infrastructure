# ═══════════════════════════════════════════════
# Environment: prod
# All sensitive vars (db_password etc.) must be
# passed via TF_VAR_ env vars or Secrets Manager
# — never stored in prod.tfvars
# ═══════════════════════════════════════════════

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Remote state — S3 backend with DynamoDB lock
  # Create bucket + table before first apply:
  #   aws s3api create-bucket --bucket <your-tfstate-bucket> --region <region>
  #   aws dynamodb create-table --table-name terraform-locks \
  #     --attribute-definitions AttributeName=LockID,AttributeType=S \
  #     --key-schema AttributeName=LockID,KeyType=HASH \
  #     --billing-mode PAY_PER_REQUEST
  backend "s3" {
    bucket         = "your-tfstate-bucket"   # Replace before use
    key            = "wishlist/prod/terraform.tfstate"
    region         = "ap-south-1"
    dynamodb_table = "terraform-locks"
    encrypt        = true
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = local.common_tags
  }
}

locals {
  common_tags = {
    Project     = "Wishlist"
    Environment = "prod"
    ManagedBy   = "terraform"
    Owner       = "devops"
  }
}

# ── Networking ─────────────────────────────────
module "networking" {
  source = "../../modules/networking"

  project             = "Wishlist"
  create_vpc          = true          # Greenfield: creates VPC, subnets, IGW, NAT, route tables
  vpc_cidr            = "10.0.0.0/16"
  nat_gateway_per_az  = true          # HA NAT: one per AZ for prod
  allowed_ssh_cidr    = var.allowed_ssh_cidr
  tags                = local.common_tags
}

# ── IAM ────────────────────────────────────────
module "iam" {
  source = "../../modules/iam"

  project       = "Wishlist"
  db_secret_arn = var.db_secret_arn
  tags          = local.common_tags
}

# ── Database ───────────────────────────────────
module "database" {
  source = "../../modules/database"

  project               = "Wishlist"
  subnet_ids            = module.networking.db_subnet_ids  # Isolated DB subnet tier
  rds_sg_id             = module.networking.rds_sg_id
  instance_class        = var.db_instance_class
  allocated_storage     = var.db_allocated_storage
  max_allocated_storage = var.db_max_allocated_storage
  db_name               = var.db_name
  db_username           = var.db_username
  db_password           = var.db_password # Pass via TF_VAR_db_password
  backup_retention_days = 14
  deletion_protection   = true
  skip_final_snapshot   = false
  enable_performance_insights = true
  tags                  = local.common_tags
}

# ── ALB ────────────────────────────────────────
module "alb" {
  source = "../../modules/alb"

  project                    = "Wishlist"
  vpc_id                     = module.networking.vpc_id
  subnet_ids                 = module.networking.public_subnet_ids  # ALB lives in public subnets
  alb_sg_id                  = module.networking.alb_sg_id
  certificate_arn            = var.certificate_arn
  enable_deletion_protection = true
  access_logs_bucket         = var.alb_logs_bucket
  health_check_path          = "/health"
  tags                       = local.common_tags
}

# ── Compute ────────────────────────────────────
module "compute" {
  source = "../../modules/compute"

  project                  = "Wishlist"
  ami_id                   = var.ami_id
  instance_type            = var.instance_type
  key_name                 = var.key_name
  ec2_sg_id                = module.networking.ec2_sg_id
  instance_profile_name    = module.iam.instance_profile_name
  subnet_ids               = module.networking.subnet_ids
  target_group_arn         = module.alb.target_group_arn
  health_check_grace_period = 300
  asg_min_size             = 1
  asg_max_size             = 4
  asg_desired_capacity     = 2
  cpu_scale_out_threshold  = 75
  cpu_scale_in_threshold   = 30
  db_host                  = module.database.address
  db_name                  = var.db_name
  db_username              = var.db_username
  db_password              = var.db_password
  app_env                  = "production"
  app_url                  = var.app_url
  tags                     = local.common_tags
}
