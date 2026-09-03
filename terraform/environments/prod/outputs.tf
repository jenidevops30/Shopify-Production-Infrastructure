output "load_balancer_dns" {
  description = "ALB DNS name — point your Route53 alias here"
  value       = module.alb.alb_dns_name
}

output "rds_endpoint" {
  description = "RDS connection endpoint"
  value       = module.database.endpoint
  sensitive   = true
}

output "asg_name" {
  description = "Auto Scaling Group name"
  value       = module.compute.asg_name
}

output "launch_template_id" {
  description = "Launch Template ID"
  value       = module.compute.launch_template_id
}
