# ─────────────────────────────────────────────
# Module: database
# Provides: RDS MySQL 8.x + DB Subnet Group
# ─────────────────────────────────────────────

resource "aws_db_subnet_group" "this" {
  name        = "default-vpc-0ec2ce320cc53e3a7"
  description = "Created from the RDS Management Console"
  subnet_ids  = var.subnet_ids

  tags = merge(var.tags, { Name = "default-vpc-0ec2ce320cc53e3a7" })
}

resource "aws_db_instance" "this" {
  identifier     = "${lower(var.project)}-db"
  engine         = "mysql"
  engine_version = var.engine_version
  instance_class = var.instance_class

  allocated_storage     = var.allocated_storage
  max_allocated_storage = var.max_allocated_storage
  storage_type          = "gp3"
  storage_encrypted     = true  # Non-negotiable

  db_name  = var.db_name
  username = var.db_username
  password = var.db_password  # Pull from Secrets Manager at call-site; never hardcode

  vpc_security_group_ids = [var.rds_sg_id]
  db_subnet_group_name   = aws_db_subnet_group.this.name

  # Backups
  backup_retention_period = var.backup_retention_days
  backup_window           = "03:00-04:00"
  maintenance_window      = "sun:04:00-sun:05:00"

  auto_minor_version_upgrade = true
  copy_tags_to_snapshot      = true

  # Prod hardening — override per environment
  deletion_protection = var.deletion_protection
  skip_final_snapshot = var.skip_final_snapshot
  final_snapshot_identifier = var.skip_final_snapshot ? null : "${var.project}-db-final-${formatdate("YYYYMMDDHHmm", timestamp())}"

  # Performance Insights
  performance_insights_enabled          = var.enable_performance_insights
  performance_insights_retention_period = var.enable_performance_insights ? 7 : null

  # Enhanced monitoring (60s granularity)
  monitoring_interval = 60
  monitoring_role_arn = var.rds_monitoring_role_arn != "" ? var.rds_monitoring_role_arn : null

  tags = merge(var.tags, { Name = "${var.project}-database" })

  lifecycle {
    # Prevent accidental password rotation from causing replacement
    ignore_changes = [password]
  }
}
