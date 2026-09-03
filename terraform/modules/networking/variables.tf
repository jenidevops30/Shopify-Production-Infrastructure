variable "project" {
  description = "Project name prefix applied to all resources"
  type        = string
}

variable "use_default_vpc" {
  description = "Use the default VPC (set false when vpc_id is provided)"
  type        = bool
  default     = true
}

variable "vpc_id" {
  description = "Explicit VPC ID to use (leave empty to use the default VPC)"
  type        = string
  default     = ""
}

variable "allowed_ssh_cidr" {
  description = "CIDR block allowed to SSH into EC2 instances (never use 0.0.0.0/0 in prod)"
  type        = string
}

variable "tags" {
  description = "Tags applied to all resources"
  type        = map(string)
  default     = {}
}
