# ─────────────────────────────────────────────
# Module: alb
# Provides: ALB + Target Group + HTTP Listener
#           (add HTTPS listener when ACM cert is ready)
# ─────────────────────────────────────────────

resource "aws_lb" "this" {
  name               = "${lower(var.project)}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [var.alb_sg_id]
  subnets            = var.subnet_ids

  # Prevent accidental deletion in prod
  enable_deletion_protection = var.enable_deletion_protection

  # Access logs — recommended for prod
  dynamic "access_logs" {
    for_each = var.access_logs_bucket != "" ? [1] : []
    content {
      bucket  = var.access_logs_bucket
      prefix  = "${var.project}-alb"
      enabled = true
    }
  }

  tags = merge(var.tags, { Name = "${var.project}-alb" })
}

resource "aws_lb_target_group" "this" {
  name        = "${lower(var.project)}-tg"
  port        = 80
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "instance"

  health_check {
    enabled             = true
    path                = var.health_check_path
    port                = "traffic-port"
    protocol            = "HTTP"
    matcher             = "200-299"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    interval            = 30
    timeout             = 5
  }

  deregistration_delay = 60

  tags = merge(var.tags, { Name = "${var.project}-tg" })

  lifecycle {
    create_before_destroy = true
    ignore_changes        = [health_check]
  }
}

# HTTP Listener — redirects to HTTPS when cert_arn is provided
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = var.certificate_arn != "" ? "redirect" : "forward"

    dynamic "redirect" {
      for_each = var.certificate_arn != "" ? [1] : []
      content {
        port        = "443"
        protocol    = "HTTPS"
        status_code = "HTTP_301"
      }
    }

    dynamic "forward" {
      for_each = var.certificate_arn == "" ? [1] : []
      content {
        target_group {
          arn = aws_lb_target_group.this.arn
        }
      }
    }
  }
}

# HTTPS Listener — only created when cert_arn is provided
resource "aws_lb_listener" "https" {
  count             = var.certificate_arn != "" ? 1 : 0
  load_balancer_arn = aws_lb.this.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this.arn
  }
}
