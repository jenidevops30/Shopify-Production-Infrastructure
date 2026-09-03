output "load_balancer_dns" {
  value = module.alb.alb_dns_name
}
output "rds_endpoint" {
  value     = module.database.endpoint
  sensitive = true
}
