terraform {
  required_version = ">= 1.6.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 5.0" }
  }
  backend "s3" {
    bucket         = "your-tfstate-bucket"   # Replace before use
    key            = "wishlist/dev/terraform.tfstate"
    region         = "ap-south-1"
    encrypt        = true
    dynamodb_table = "terraform-locks"
  }
}

provider "aws" {
  region = var.aws_region
  default_tags { tags = local.common_tags }
}

locals {
  common_tags = {
    Project     = "Wishlist"
    Environment = "dev"
    ManagedBy   = "terraform"
  }
}

module "networking" {
  source = "../../modules/networking"

  project            = "Wishlist-dev"
  create_vpc         = true         # Greenfield: creates VPC, subnets, IGW, NAT, route tables
  vpc_cidr           = "10.1.0.0/16"
  nat_gateway_per_az = false        # Single NAT for dev — saves ~$32/month vs HA
  allowed_ssh_cidr   = var.allowed_ssh_cidr
  tags               = local.common_tags
}

module "iam" {
  source  = "../../modules/iam"
  project = "Wishlist-dev"
  tags    = local.common_tags
}

module "database" {
  source                      = "../../modules/database"
  project                     = "Wishlist-dev"
  subnet_ids                  = module.networking.db_subnet_ids  # Isolated DB subnet tier
  rds_sg_id                   = module.networking.rds_sg_id
  instance_class              = "db.t4g.micro"
  allocated_storage           = 20
  max_allocated_storage       = 50
  db_name                     = var.db_name
  db_username                 = var.db_username
  db_password                 = var.db_password
  backup_retention_days       = 1
  deletion_protection         = false
  skip_final_snapshot         = true  # Dev: no final snapshot on destroy
  enable_performance_insights = false
  tags                        = local.common_tags
}

module "alb" {
  source            = "../../modules/alb"
  project           = "Wishlist-dev"
  vpc_id            = module.networking.vpc_id
  subnet_ids        = module.networking.public_subnet_ids  # ALB in public subnets
  alb_sg_id         = module.networking.alb_sg_id
  health_check_path = "/health"
  tags              = local.common_tags
}

module "compute" {
  source                    = "../../modules/compute"
  project                   = "Wishlist-dev"
  ami_id                    = var.ami_id
  instance_type             = "t4g.small"
  ec2_sg_id                 = module.networking.ec2_sg_id
  instance_profile_name     = module.iam.instance_profile_name
  subnet_ids                = module.networking.subnet_ids  # EC2 in private subnets
  target_group_arn          = module.alb.target_group_arn
  health_check_grace_period = 180  # Shorter grace period for dev
  asg_min_size              = 1
  asg_max_size              = 2
  asg_desired_capacity      = 1
  db_host                   = module.database.address
  db_name                   = var.db_name
  db_username               = var.db_username
  db_password               = var.db_password
  app_env                   = "development"
  app_url                   = "http://${module.alb.alb_dns_name}"
  tags                      = local.common_tags
}
