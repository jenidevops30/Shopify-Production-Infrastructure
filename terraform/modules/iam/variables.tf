variable "project" {
  description = "Project name prefix"
  type        = string
}

variable "s3_deploy_bucket" {
  description = "S3 bucket name for deployment artefacts (leave empty to skip)"
  type        = string
  default     = ""
}

variable "db_secret_arn" {
  description = "ARN of the Secrets Manager secret holding DB credentials (leave empty to skip)"
  type        = string
  default     = ""
}

variable "tags" {
  description = "Tags applied to all resources"
  type        = map(string)
  default     = {}
}
