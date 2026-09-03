output "vpc_id" {
  description = "VPC ID (created or existing)"
  value       = local.vpc_id
}

output "subnet_ids" {
  description = "Private application subnet IDs for EC2/ASG"
  value       = local.subnet_ids
}

output "public_subnet_ids" {
  description = "Public subnet IDs for ALB (only set when create_vpc = true)"
  value       = var.create_vpc ? aws_subnet.public[*].id : []
}

output "db_subnet_ids" {
  description = "DB subnet IDs for RDS subnet group (only set when create_vpc = true)"
  value       = var.create_vpc ? aws_subnet.db[*].id : []
}

output "alb_sg_id" {
  description = "ALB security group ID"
  value       = aws_security_group.alb.id
}

output "ec2_sg_id" {
  description = "EC2 application server security group ID"
  value       = aws_security_group.ec2.id
}

output "rds_sg_id" {
  description = "RDS security group ID"
  value       = aws_security_group.rds.id
}

output "nat_gateway_ids" {
  description = "NAT Gateway IDs (only set when create_vpc = true)"
  value       = var.create_vpc ? aws_nat_gateway.this[*].id : []
}
