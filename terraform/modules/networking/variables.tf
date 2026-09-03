variable "project" {
  description = "Project name prefix applied to all resources"
  type        = string
}

variable "create_vpc" {
  description = "When true, creates a new VPC with subnets, IGW, NAT, and route tables (greenfield). When false, uses an existing VPC via vpc_id + existing_subnet_ids."
  type        = bool
  default     = true
}

variable "vpc_cidr" {
  description = "CIDR block for the new VPC (only used when create_vpc = true)"
  type        = string
  default     = "10.0.0.0/16"
}

variable "nat_gateway_per_az" {
  description = "Create one NAT Gateway per AZ for HA (doubles NAT cost). Set true for prod, false for dev/staging."
  type        = bool
  default     = false
}

variable "vpc_id" {
  description = "Existing VPC ID to use (only used when create_vpc = false)"
  type        = string
  default     = ""
}

variable "existing_subnet_ids" {
  description = "Existing subnet IDs to use for EC2 (only used when create_vpc = false)"
  type        = list(string)
  default     = []
}

variable "allowed_ssh_cidr" {
  description = "CIDR block allowed to SSH into EC2 instances. Leave empty to disable SSH entirely and use SSM Session Manager."
  type        = string
  default     = ""
}

variable "tags" {
  description = "Tags applied to all resources"
  type        = map(string)
  default     = {}
}
