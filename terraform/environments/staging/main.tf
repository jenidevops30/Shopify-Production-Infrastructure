# ═══════════════════════════════════════════════
# Environment: staging
# All sensitive vars (db_password etc.) must be
# passed via TF_VAR_ env vars or Secrets Manager
# — never stored in staging.tfvars
# ═══════════════════════════════════════════════

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # ── Remote state — configure before first apply ──
  backend "s3" {
    bucket         = "Wishlist-terraform-state-staging"
    key            = "staging/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "Wishlist-terraform-lock"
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
    Environment = "staging"
    ManagedBy   = "terraform"
    Owner       = "devops"
  }
}

# ── Networking ─────────────────────────────────
module "networking" {
  source = "../../modules/networking"

  project          = "Wishlist"
  allowed_ssh_cidr = var.allowed_ssh_cidr
  tags             = local.common_tags
}

# ── IAM ────────────────────────────────────────
module "iam" {
  source = "../../modules/iam"

  project        = "Wishlist"
  db_secret_arn  = var.db_secret_arn
  tags           = local.common_tags
}

# ── Database ───────────────────────────────────
module "database" {
  source = "../../modules/database"

  project               = "Wishlist"
  subnet_ids            = module.networking.subnet_ids
  rds_sg_id             = module.networking.rds_sg_id
  instance_class        = var.db_instance_class
  allocated_storage     = var.db_allocated_storage
  max_allocated_storage = var.db_max_allocated_storage
  db_name               = var.db_name
  db_username           = var.db_username
  db_password           = var.db_password  # Pass via TF_VAR_db_password
  backup_retention_days = 3
  deletion_protection   = false
  skip_final_snapshot   = true
  enable_performance_insights = true
  tags                  = local.common_tags
}

# ── ALB ────────────────────────────────────────
module "alb" {
  source = "../../modules/alb"

  project                    = "Wishlist"
  vpc_id                     = module.networking.vpc_id
  subnet_ids                 = module.networking.subnet_ids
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

  project               = "Wishlist"
  ami_id                = var.ami_id
  instance_type         = var.instance_type
  key_name              = var.key_name
  ec2_sg_id             = module.networking.ec2_sg_id
  instance_profile_name = module.iam.instance_profile_name
  subnet_ids            = module.networking.subnet_ids
  target_group_arn      = module.alb.target_group_arn
  asg_min_size          = 1
  asg_max_size          = 3
  asg_desired_capacity  = 1
  cpu_target_value      = 60
  db_host               = module.database.address
  db_name               = var.db_name
  db_username           = var.db_username
  db_password           = var.db_password
  app_env               = "staginguction"
  app_url               = var.app_url
  tags                  = local.common_tags
}
