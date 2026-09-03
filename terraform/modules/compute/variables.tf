variable "project" {
  description = "Project name prefix"
  type        = string
}

variable "ami_id" {
  description = "AMI ID for EC2 instances"
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "c6g.xlarge"
}

variable "key_name" {
  description = "EC2 Key Pair name (leave empty to disable SSH; use SSM Session Manager instead)"
  type        = string
  default     = ""
}

variable "ec2_sg_id" {
  description = "Security group ID for EC2 instances"
  type        = string
}

variable "instance_profile_name" {
  description = "IAM instance profile name"
  type        = string
}

variable "root_volume_size_gb" {
  description = "Root EBS volume size in GB"
  type        = number
  default     = 30
}

variable "subnet_ids" {
  description = "Subnet IDs for the Auto Scaling Group"
  type        = list(string)
}

variable "target_group_arn" {
  description = "ALB Target Group ARN"
  type        = string
}

variable "health_check_grace_period" {
  description = "Seconds after launch before ELB health checks count (allow app to fully boot)"
  type        = number
  default     = 300
}

variable "asg_min_size" {
  description = "Minimum number of EC2 instances"
  type        = number
  default     = 1
}

variable "asg_max_size" {
  description = "Maximum number of EC2 instances"
  type        = number
  default     = 4
}

variable "asg_desired_capacity" {
  description = "Desired number of EC2 instances"
  type        = number
  default     = 1
}

variable "cpu_scale_out_threshold" {
  description = "CPU % threshold to trigger scale-out (sustained 2 minutes)"
  type        = number
  default     = 75
}

variable "cpu_scale_in_threshold" {
  description = "CPU % threshold to trigger scale-in (sustained 10 minutes — conservative)"
  type        = number
  default     = 30
}

variable "db_host" {
  description = "RDS endpoint passed to user-data"
  type        = string
}

variable "db_name" {
  description = "Database name passed to user-data"
  type        = string
}

variable "db_username" {
  description = "DB username passed to user-data"
  type        = string
}

variable "db_password" {
  description = "DB password passed to user-data (source from Secrets Manager at call-site)"
  type        = string
  sensitive   = true
}

variable "app_env" {
  description = "Application environment (production, staging, development)"
  type        = string
  default     = "production"
}

variable "app_url" {
  description = "Public URL of the application"
  type        = string
}

variable "tags" {
  description = "Tags applied to all resources"
  type        = map(string)
  default     = {}
}
