# Implementation Guide: Production-Style AWS Infrastructure Demo

**Wishlist Application on AWS · Terraform · Laravel/PHP · MariaDB**

> *This is an independent demonstration environment I built from scratch. All code is my own. No proprietary configuration from my professional work appears here. The purpose is to show the same infrastructure patterns I used in production — deployable, observable, and explainable.*

---

## Table of Contents

1. [What This Demonstrates](#1-what-this-demonstrates)
2. [Architecture](#2-architecture)
3. [Prerequisites](#3-prerequisites)
4. [Repository Structure](#4-repository-structure)
5. [Terraform Configuration](#5-terraform-configuration)
6. [Deploying the Environment](#6-deploying-the-environment)
7. [Verifying the Deployment](#7-verifying-the-deployment)
8. [Observability: CloudWatch Setup](#8-observability-cloudwatch-setup)
9. [Triggering Auto Scaling](#9-triggering-auto-scaling)
10. [Load Balancer Behavior](#10-load-balancer-behavior)
11. [Tearing Down](#11-tearing-down)
12. [Lessons from Production](#12-lessons-from-production)

---

## 1. What This Demonstrates

This environment replicates the core infrastructure patterns from production work:

- **Networking**: VPC with public and private subnet tiers across two AZs
- **Load balancing**: ALB with health checks, sticky sessions, and listener rules
- **Compute**: EC2 Auto Scaling group with launch template
- **Database**: RDS MariaDB with Multi-AZ and automated backups
- **DNS**: Route 53 A record with ALB alias
- **Monitoring**: CloudWatch dashboards, CPU and latency alarms, log groups
- **Security**: IAM instance profiles, security groups using resource references

The Wishlist application is a minimal Laravel/PHP app that lets users save items to a personal list. It's intentionally simple — the point is the infrastructure, not the application.

---

## 2. Architecture

```
                    ┌─────────────────────────────────────────┐
                    │  Route 53                               │
                    │  demo.your-domain.com → ALB alias       │
                    └──────────────────┬──────────────────────┘
                                       │
                    ┌──────────────────▼──────────────────────┐
                    │  VPC: 10.0.0.0/16                       │
                    │                                         │
                    │  ┌─────────────┐  ┌─────────────┐      │
                    │  │ Public AZ-A │  │ Public AZ-B │      │
                    │  │ 10.0.1.0/24 │  │ 10.0.2.0/24 │      │
                    │  │    ALB      │  │    ALB      │      │
                    │  └──────┬──────┘  └──────┬──────┘      │
                    │         └────────┬────────┘            │
                    │  ┌──────────────▼──────────────────┐   │
                    │  │ Private App Subnets (Multi-AZ)  │   │
                    │  │  10.0.10.0/24 / 10.0.11.0/24   │   │
                    │  │  EC2 Auto Scaling Group          │   │
                    │  │  (min: 2, desired: 2, max: 6)   │   │
                    │  └──────────────┬──────────────────┘   │
                    │  ┌──────────────▼──────────────────┐   │
                    │  │ Private DB Subnets (Multi-AZ)   │   │
                    │  │  10.0.20.0/24 / 10.0.21.0/24   │   │
                    │  │  RDS MariaDB (Multi-AZ)          │   │
                    │  └─────────────────────────────────┘   │
                    │                                         │
                    │  NAT Gateway (AZ-A) for outbound       │
                    └─────────────────────────────────────────┘
```

---

## 3. Prerequisites

- AWS CLI configured with a profile that has sufficient permissions (see IAM note below)
- Terraform >= 1.5
- An AWS account with an existing Route 53 hosted zone (or remove the Route 53 module and use the ALB DNS name directly)
- An EC2 key pair created in the target region

```bash
# Verify prerequisites
aws --version          # aws-cli/2.x
terraform --version    # Terraform v1.5+
aws sts get-caller-identity  # Confirms credentials are working
```

**IAM permissions required**: EC2, VPC, RDS, ELB, Route53, CloudWatch, IAM (for instance profiles), S3 (for Terraform state). The included `iam-policy.json` lists the minimum required permissions.

---

## 4. Repository Structure

```
wishlist-infra/
├── terraform/
│   ├── main.tf              # Root module, provider config
│   ├── variables.tf         # Input variables
│   ├── outputs.tf           # ALB DNS, RDS endpoint
│   ├── terraform.tfvars.example
│   ├── modules/
│   │   ├── vpc/             # VPC, subnets, IGW, NAT, route tables
│   │   ├── alb/             # ALB, listeners, target group, security group
│   │   ├── asg/             # Launch template, Auto Scaling group, policies
│   │   ├── rds/             # RDS instance, subnet group, parameter group
│   │   ├── cloudwatch/      # Dashboards, alarms, log groups
│   │   └── iam/             # Instance profile, roles, policies
│   └── backend.tf           # S3 remote state config
├── app/
│   ├── (Laravel Wishlist app source)
│   └── scripts/
│       ├── user-data.sh     # EC2 bootstrap: Apache, PHP, app deployment
│       └── health-check.php # ALB health check endpoint
├── iam-policy.json          # Minimum IAM permissions for deployment
└── README.md → (this file)
```

---

## 5. Terraform Configuration

### Root Module (`main.tf`)

```hcl
terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
  backend "s3" {
    # Configure in backend.tf
  }
}

provider "aws" {
  region  = var.aws_region
  profile = var.aws_profile
  default_tags {
    tags = {
      Project     = "wishlist-demo"
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}

module "vpc" {
  source = "./modules/vpc"
  vpc_cidr             = var.vpc_cidr
  availability_zones   = var.availability_zones
  environment          = var.environment
}

module "iam" {
  source      = "./modules/iam"
  environment = var.environment
}

module "alb" {
  source            = "./modules/alb"
  vpc_id            = module.vpc.vpc_id
  public_subnet_ids = module.vpc.public_subnet_ids
  environment       = var.environment
  certificate_arn   = var.acm_certificate_arn
}

module "rds" {
  source               = "./modules/rds"
  vpc_id               = module.vpc.vpc_id
  db_subnet_ids        = module.vpc.db_subnet_ids
  app_security_group_id = module.asg.app_security_group_id
  db_name              = var.db_name
  db_username          = var.db_username
  db_password          = var.db_password  # Use SSM Parameter Store in production
  environment          = var.environment
}

module "asg" {
  source               = "./modules/asg"
  vpc_id               = module.vpc.vpc_id
  app_subnet_ids       = module.vpc.app_subnet_ids
  alb_target_group_arn = module.alb.target_group_arn
  alb_security_group_id = module.alb.alb_security_group_id
  iam_instance_profile = module.iam.instance_profile_name
  rds_endpoint         = module.rds.endpoint
  db_name              = var.db_name
  db_username          = var.db_username
  db_password          = var.db_password
  key_name             = var.key_name
  environment          = var.environment
}

module "cloudwatch" {
  source        = "./modules/cloudwatch"
  asg_name      = module.asg.asg_name
  alb_arn_suffix = module.alb.alb_arn_suffix
  tg_arn_suffix  = module.alb.tg_arn_suffix
  environment   = var.environment
  alarm_email   = var.alarm_email
}
```

### VPC Module (`modules/vpc/main.tf`)

```hcl
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = { Name = "${var.environment}-vpc" }
}

resource "aws_subnet" "public" {
  count                   = length(var.availability_zones)
  vpc_id                  = aws_vpc.main.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, count.index + 1)
  availability_zone       = var.availability_zones[count.index]
  map_public_ip_on_launch = false  # ALB gets EIPs via resource; no auto-assign

  tags = { Name = "${var.environment}-public-${count.index + 1}" }
}

resource "aws_subnet" "app" {
  count             = length(var.availability_zones)
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, count.index + 10)
  availability_zone = var.availability_zones[count.index]

  tags = { Name = "${var.environment}-app-${count.index + 1}" }
}

resource "aws_subnet" "db" {
  count             = length(var.availability_zones)
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, count.index + 20)
  availability_zone = var.availability_zones[count.index]

  tags = { Name = "${var.environment}-db-${count.index + 1}" }
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${var.environment}-igw" }
}

resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "${var.environment}-nat-eip" }
}

resource "aws_nat_gateway" "main" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public[0].id  # NAT in first public subnet only
  depends_on    = [aws_internet_gateway.main]
  tags          = { Name = "${var.environment}-nat" }
}

# Public route table: to internet via IGW
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }
  tags = { Name = "${var.environment}-public-rt" }
}

# Private route table: outbound via NAT
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main.id
  }
  tags = { Name = "${var.environment}-private-rt" }
}

resource "aws_route_table_association" "public" {
  count          = length(aws_subnet.public)
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "app" {
  count          = length(aws_subnet.app)
  subnet_id      = aws_subnet.app[count.index].id
  route_table_id = aws_route_table.private.id
}

# DB subnets: no route table association (no outbound internet needed)
```

### ALB Module (`modules/alb/main.tf`)

```hcl
resource "aws_security_group" "alb" {
  name_prefix = "${var.environment}-alb-"
  vpc_id      = var.vpc_id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  lifecycle { create_before_destroy = true }
}

resource "aws_lb" "main" {
  name               = "${var.environment}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = var.public_subnet_ids

  access_logs {
    bucket  = aws_s3_bucket.alb_logs.id
    prefix  = "alb"
    enabled = true
  }
}

resource "aws_lb_target_group" "app" {
  name        = "${var.environment}-app-tg"
  port        = 80
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "instance"

  health_check {
    enabled             = true
    path                = "/health"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 15
    matcher             = "200"
  }

  stickiness {
    type            = "lb_cookie"
    cookie_duration = 86400  # 24 hours
    enabled         = true
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.main.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}
```

### Auto Scaling Module (`modules/asg/main.tf`)

```hcl
resource "aws_security_group" "app" {
  name_prefix = "${var.environment}-app-"
  vpc_id      = var.vpc_id

  ingress {
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [var.alb_security_group_id]  # Only from ALB, not open internet
  }

  ingress {
    from_port       = 443
    to_port         = 443
    protocol        = "tcp"
    security_groups = [var.alb_security_group_id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  lifecycle { create_before_destroy = true }
}

data "aws_ami" "amazon_linux_2023" {
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }
}

resource "aws_launch_template" "app" {
  name_prefix   = "${var.environment}-app-"
  image_id      = data.aws_ami.amazon_linux_2023.id
  instance_type = "t3.small"
  key_name      = var.key_name

  iam_instance_profile {
    name = var.iam_instance_profile
  }

  vpc_security_group_ids = [aws_security_group.app.id]

  user_data = base64encode(templatefile("${path.module}/../../app/scripts/user-data.sh", {
    db_host     = var.rds_endpoint
    db_name     = var.db_name
    db_username = var.db_username
    db_password = var.db_password
  }))

  metadata_options {
    http_tokens                 = "required"  # IMDSv2 only
    http_put_response_hop_limit = 1
  }

  monitoring { enabled = true }

  lifecycle { create_before_destroy = true }
}

resource "aws_autoscaling_group" "app" {
  name_prefix         = "${var.environment}-app-"
  min_size            = 2
  max_size            = 6
  desired_capacity    = 2
  vpc_zone_identifier = var.app_subnet_ids

  launch_template {
    id      = aws_launch_template.app.id
    version = "$Latest"
  }

  target_group_arns = [var.alb_target_group_arn]

  health_check_type         = "ELB"    # Use ALB health checks, not EC2 status checks
  health_check_grace_period = 120      # 2 minutes for app to boot before health checks count

  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 50
    }
  }

  tag {
    key                 = "Name"
    value               = "${var.environment}-app"
    propagate_at_launch = true
  }
}

# Scale-out: add 2 instances when CPU > 70% for 2 minutes
resource "aws_autoscaling_policy" "scale_out" {
  name                   = "${var.environment}-scale-out"
  autoscaling_group_name = aws_autoscaling_group.app.name
  adjustment_type        = "ChangeInCapacity"
  scaling_adjustment     = 2
  cooldown               = 120
}

resource "aws_cloudwatch_metric_alarm" "cpu_high" {
  alarm_name          = "${var.environment}-cpu-high"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 60
  statistic           = "Average"
  threshold           = 70
  alarm_actions       = [aws_autoscaling_policy.scale_out.arn]

  dimensions = {
    AutoScalingGroupName = aws_autoscaling_group.app.name
  }
}

# Scale-in: remove 1 instance when CPU < 30% for 10 minutes (conservative)
resource "aws_autoscaling_policy" "scale_in" {
  name                   = "${var.environment}-scale-in"
  autoscaling_group_name = aws_autoscaling_group.app.name
  adjustment_type        = "ChangeInCapacity"
  scaling_adjustment     = -1
  cooldown               = 600  # 10 minutes — conservative to avoid oscillation
}

resource "aws_cloudwatch_metric_alarm" "cpu_low" {
  alarm_name          = "${var.environment}-cpu-low"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 10
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 60
  statistic           = "Average"
  threshold           = 30
  alarm_actions       = [aws_autoscaling_policy.scale_in.arn]

  dimensions = {
    AutoScalingGroupName = aws_autoscaling_group.app.name
  }
}
```

### Variables (`variables.tf`)

```hcl
variable "aws_region"           { default = "ap-south-1" }
variable "aws_profile"          { default = "demo" }
variable "environment"          { default = "demo" }
variable "vpc_cidr"             { default = "10.0.0.0/16" }
variable "availability_zones"   { default = ["ap-south-1a", "ap-south-1b"] }
variable "key_name"             { description = "EC2 key pair name" }
variable "db_name"              { default = "wishlist" }
variable "db_username"          { default = "wishlistapp" }
variable "db_password"          { sensitive = true }
variable "acm_certificate_arn"  { description = "ACM cert ARN for HTTPS listener" }
variable "alarm_email"          { description = "Email for CloudWatch alarm notifications" }
```

---

## 6. Deploying the Environment

```bash
# 1. Clone and navigate
git clone https://github.com/jeni/wishlist-infra.git
cd wishlist-infra/terraform

# 2. Set up Terraform state backend (S3 + DynamoDB lock table)
#    Create bucket and table manually first, then configure backend.tf
cat > backend.tf << 'EOF'
terraform {
  backend "s3" {
    bucket         = "your-tfstate-bucket"
    key            = "wishlist-demo/terraform.tfstate"
    region         = "ap-south-1"
    dynamodb_table = "terraform-locks"
    encrypt        = true
  }
}
EOF

# 3. Copy and fill in variables
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your key_name, db_password, acm_certificate_arn, etc.

# 4. Initialize and plan
terraform init
terraform plan -out=tfplan

# 5. Apply (takes ~10-12 minutes for RDS to come up)
terraform apply tfplan

# 6. Get outputs
terraform output
# alb_dns_name = "demo-alb-xxxx.ap-south-1.elb.amazonaws.com"
# rds_endpoint = "demo-db.xxxx.ap-south-1.rds.amazonaws.com"
```

Expected apply time: approximately 10–15 minutes. RDS provisioning is the longest step.

---

## 7. Verifying the Deployment

### Health Check Endpoint

```bash
ALB_DNS=$(terraform output -raw alb_dns_name)

# Basic reachability
curl -I "https://${ALB_DNS}/health"
# HTTP/1.1 200 OK

# Confirm request reaches backend (shows instance ID in response)
curl "https://${ALB_DNS}/health"
# {"status":"ok","instance":"i-0abc123def456","db":"connected","timestamp":"2026-09-03T10:12:57Z"}
```

### Verify Target Group Health

```bash
# Get target group ARN
TG_ARN=$(aws elbv2 describe-target-groups \
  --query "TargetGroups[?contains(TargetGroupName,'demo')].TargetGroupArn" \
  --output text)

# Check health of registered targets
aws elbv2 describe-target-health --target-group-arn "$TG_ARN" \
  --query "TargetHealthDescriptions[].{Instance:Target.Id, State:TargetHealth.State, Reason:TargetHealth.Reason}" \
  --output table
```

Expected output:
```
-----------------------------------------------
|        DescribeTargetHealth                 |
+-------------+------------+-----------------+
| Instance    |  State     | Reason          |
+-------------+------------+-----------------+
| i-0abc...   | healthy    | None            |
| i-0def...   | healthy    | None            |
+-------------+------------+-----------------+
```

### Verify Auto Scaling Group

```bash
aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names "demo-app-xxxx" \
  --query "AutoScalingGroups[0].{Min:MinSize,Desired:DesiredCapacity,Max:MaxSize,Instances:Instances[*].InstanceId}" \
  --output json
```

---

## 8. Observability: CloudWatch Setup

### What's Instrumented

The `cloudwatch` module provisions:

- **Dashboard**: `demo-infrastructure` — ALB request count, target response time, 5xx error rate, ASG instance count, RDS connections, CPU utilization
- **Alarms**:
  - `demo-alb-5xx-rate`: triggers when 5xx responses exceed 1% of requests for 5 consecutive minutes
  - `demo-alb-latency`: triggers when p95 response time exceeds 500ms
  - `demo-cpu-high` / `demo-cpu-low`: feeds Auto Scaling policies (see Section 9)
  - `demo-rds-connections`: triggers when active connections exceed 80% of `max_connections`
- **Log groups**: `/demo/app/apache-access`, `/demo/app/apache-error`, `/demo/app/laravel`

### CloudWatch Logs Insights Queries

```sql
-- Top 10 slowest endpoints (last 1 hour)
fields @timestamp, request_uri, response_time
| filter response_time > 0
| stats avg(response_time) as avg_ms, max(response_time) as max_ms, count() as requests
    by request_uri
| sort avg_ms desc
| limit 10
```

```sql
-- 5xx error rate by minute
fields @timestamp, status_code
| filter status_code >= 500
| stats count() as errors by bin(1m)
| sort @timestamp asc
```

```sql
-- Laravel error log — grouped by error message
fields @timestamp, level, message
| filter level = "ERROR"
| stats count() as occurrences by message
| sort occurrences desc
| limit 20
```

### SNS Notifications

```bash
# Alarms are configured to notify an SNS topic
# Verify SNS subscription is confirmed (check email)
aws sns list-subscriptions-by-topic \
  --topic-arn "$(terraform output -raw alarm_sns_topic_arn)"
```

---

## 9. Triggering Auto Scaling

This section demonstrates the Auto Scaling behavior that matters in production: scale-out under load, stability during load, and conservative scale-in after load drops.

### Generate CPU Load

The demo application has a `/load-test` endpoint that spawns a CPU-bound task. Use it with [hey](https://github.com/rakyll/hey) or Apache Bench:

```bash
ALB_DNS=$(terraform output -raw alb_dns_name)

# 200 concurrent requests, 3 minutes
hey -c 200 -z 3m "https://${ALB_DNS}/load-test"
```

### Watch Scaling Events in Real Time

```bash
# Terminal 1: Watch ASG activity
watch -n 10 'aws autoscaling describe-scaling-activities \
  --auto-scaling-group-name demo-app-xxxx \
  --max-items 5 \
  --query "Activities[*].{Time:StartTime,Status:StatusCode,Cause:Cause}" \
  --output table'

# Terminal 2: Watch instance count
watch -n 10 'aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names demo-app-xxxx \
  --query "AutoScalingGroups[0].Instances[*].{ID:InstanceId,State:LifecycleState,Health:HealthStatus}" \
  --output table'
```

### Expected Sequence

```
t+0:00  Load test starts, CPU climbs across 2 instances
t+2:00  CPU alarm transitions to ALARM state (70% for 2 periods)
t+2:01  Scale-out policy fires: desired capacity 2 → 4
t+2:30  2 new instances launch, enter Pending state
t+4:30  New instances pass health checks, enter InService state
t+5:00  Load distributes across 4 instances, CPU drops
t+3:00  Load test ends
t+13:00 CPU below 30% for 10 periods: scale-in policy fires
t+13:01 1 instance enters Terminating state (connection draining: 30s)
t+23:00 2nd scale-in event: down to 2 instances (minimum)
```

*The 10-minute scale-in delay is intentional — see [Incident 1 in PROJECT.md](./PROJECT.md#incident-1-auto-scaling-thrash-during-promotional-event) for why.*

---

## 10. Load Balancer Behavior

### Health Check Behavior

Kill an instance to observe ALB health check failure and deregistration:

```bash
# Get an instance ID from the ASG
INSTANCE_ID=$(aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names demo-app-xxxx \
  --query "AutoScalingGroups[0].Instances[0].InstanceId" \
  --output text)

# Stop the instance (simulates a crash)
aws ec2 stop-instances --instance-ids "$INSTANCE_ID"

# Watch ALB health status — should go unhealthy within ~45 seconds (3 failed checks × 15s interval)
watch -n 5 'aws elbv2 describe-target-health \
  --target-group-arn "$TG_ARN" \
  --query "TargetHealthDescriptions[].{Instance:Target.Id,State:TargetHealth.State}" \
  --output table'
```

ALB stops routing to the instance before the ASG replaces it. No requests are dropped after the health check failure threshold is crossed.

### Sticky Session Verification

```bash
# Request 1 — note which instance responds (instance ID in response header)
curl -c cookies.txt -v "https://${ALB_DNS}/" 2>&1 | grep -i "x-instance-id"

# Request 2 — reuse session cookie — should hit same instance
curl -b cookies.txt -v "https://${ALB_DNS}/" 2>&1 | grep -i "x-instance-id"
```

### HTTP → HTTPS Redirect

```bash
curl -I "http://${ALB_DNS}/"
# HTTP/1.1 301 Moved Permanently
# Location: https://...
```

---

## 11. Tearing Down

```bash
# Remove all resources (no orphaned charges)
terraform destroy

# Confirm: type "yes" at prompt
# Takes ~5 minutes (RDS deletion is the longest step)
```

Resources Terraform will destroy:
- VPC and all networking components
- ALB, listeners, target group
- Auto Scaling group and all running EC2 instances
- RDS instance (final snapshot NOT taken — demo environment)
- CloudWatch dashboards, alarms, log groups
- IAM roles and instance profiles
- S3 bucket for ALB access logs

> **Note**: The S3 state bucket and DynamoDB lock table are not managed by this Terraform config — they must be deleted manually if you want to clean up completely.

---

## 12. Lessons from Production

The configuration in this demo encodes lessons from real production incidents. A few are worth calling out explicitly:

| Configuration choice | Why it's there |
|---|---|
| `health_check_grace_period = 120` | Prevents premature health check failures on boot. Too short = instances killed before they're ready. |
| Scale-in `cooldown = 600` | Conservative. Prevents the oscillation pattern that caused the [ASG thrash incident](./PROJECT.md#incident-1-auto-scaling-thrash-during-promotional-event). |
| `health_check_type = "ELB"` | Uses ALB-level health checks instead of EC2 status checks. An instance that's running but returning 500s is "unhealthy." |
| `http_tokens = "required"` | IMDSv2 only. Prevents SSRF-based metadata credential theft. |
| Security group ingress from security group ID (not CIDR) | Stays correct if subnet CIDRs change. More precise than IP-range rules. |
| ALB access logs to S3 | Enables post-incident analysis. CloudWatch metrics tell you something went wrong; access logs tell you what. |

---

*← [README.md](./README.md) · [PROJECT.md](./PROJECT.md)*
