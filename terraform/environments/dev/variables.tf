variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "ami_id" {
  description = "AMI ID for EC2 instances (use Graviton ARM AMI)"
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "c6g.xlarge"
}

variable "key_name" {
  description = "EC2 Key Pair name (fallback SSH; use SSM Session Manager instead)"
  type        = string
  default     = ""
}

variable "allowed_ssh_cidr" {
  description = "CIDR allowed for SSH access (e.g. VPN/office IP)"
  type        = string
  default     = "10.0.0.0/8"
}

variable "db_instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t4g.medium"
}

variable "db_allocated_storage" {
  description = "Initial RDS storage in GB"
  type        = number
  default     = 200
}

variable "db_max_allocated_storage" {
  description = "Max auto-scaled RDS storage in GB"
  type        = number
  default     = 500
}

variable "db_name" {
  description = "Database name"
  type        = string
  default     = "Wishlist"
}

variable "db_username" {
  description = "Master DB username"
  type        = string
  default     = "admin"
}

variable "db_password" {
  description = "Master DB password — supply via TF_VAR_db_password, never commit this"
  type        = string
  sensitive   = true
}

variable "db_secret_arn" {
  description = "Required Secrets Manager ARN containing the database password"
  type        = string

  validation {
    condition     = can(regex("^arn:[^:]+:secretsmanager:", var.db_secret_arn))
    error_message = "db_secret_arn must be a Secrets Manager ARN."
  }
}

variable "certificate_arn" {
  description = "ACM certificate ARN for HTTPS"
  type        = string
  default     = ""
}

variable "alb_logs_bucket" {
  description = "S3 bucket for ALB access logs"
  type        = string
  default     = ""
}

variable "app_url" {
  description = "Public application URL"
  type        = string
  default     = "https://Wishlist.webcontrive.com"
}
