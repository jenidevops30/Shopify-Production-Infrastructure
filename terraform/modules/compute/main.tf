# ─────────────────────────────────────────────
# Module: compute
# Provides: Launch Template + Auto Scaling Group
# ─────────────────────────────────────────────

resource "aws_launch_template" "this" {
  name            = "wishlist-lt"
  image_id        = "ami-049d3af1db376071a"
  instance_type   = "c6g.xlarge"
  key_name        = "Wishlist-key"
  
  vpc_security_group_ids = ["sg-00c56b8bcfb045340"]

  iam_instance_profile {
    name = "Wishlist-SSM-Profile"
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
    instance_metadata_tags      = "enabled"
  }

  user_data = "IyEvYmluL2Jhc2gKc2V0IC1ldW8gcGlwZWZhaWwKCiMgLS0tIENPTkZJR1VSQVRJT04gLS0tCmV4cG9ydCBQQVRIPSIvdXNyL2xvY2FsL2JpbjokUEFUSCIKTE9HPSIvaG9tZS91YnVudHUvdXNlci1kYXRhLmxvZyIKQVBQX0RJUj0iL3Zhci93d3cvaHRtbC93aXNobGlzdC1jbHViIgpBRE1JTl9ESVI9Ii92YXIvd3d3L2h0bWwvYWRtaW4iClJFTU9URV9BRE1JTj0idWJ1bnR1QDE3Mi4zMS42OS4xMjU6L3Zhci93d3cvaHRtbC9hZG1pbi8iCk5PVF9SRUFEWV9GTEFHPSIkQVBQX0RJUi9zdG9yYWdlL25vdC1yZWFkeSIKCkFTR19OQU1FPSJ3aXNobGlzdC1hc2ciCkxJRkVDWUNMRV9IT09LX05BTUU9IkVDMl9JTlNUQU5DRV9MQVVOQ0hJTkciCgpleGVjID4+ICIkTE9HIiAyPiYxCmVjaG8gIiQoZGF0ZSk6IFVzZXItZGF0YSBzdGFydGVkIg=="

  tag_specifications {
    resource_type = "instance"
    tags = {
      "Project"     = "Wishlist"
      "Environment" = "Production"
      "Name"        = "Wishlist-Instance"
    }
  }

  tag_specifications {
    resource_type = "volume"
    tags = {
      "Project"     = "Wishlist"
      "Environment" = "Production"
      "Name"        = "Wishlist-Volume"
    }
  }

  lifecycle {
    create_before_destroy = true
    ignore_changes        = [user_data, tag_specifications]
  }
}

resource "aws_autoscaling_group" "this" {
  name                = "wishlist-asg"
  vpc_zone_identifier = var.subnet_ids
  target_group_arns   = [var.target_group_arn]
  health_check_type   = "EC2"
  health_check_grace_period = 480

  min_size         = 1
  max_size         = 2
  desired_capacity = 1

  launch_template {
    id      = aws_launch_template.this.id
    version = "$Latest"
  }

  default_cooldown = 360

  termination_policies = ["OldestLaunchTemplate", "OldestInstance"]

  tag {
    key                 = "Component"
    value               = "Webserver"
    propagate_at_launch = true
  }

  tag {
    key                 = "CostCenter"
    value               = "Wishlist-Production"
    propagate_at_launch = true
  }

  tag {
    key                 = "Environment"
    value               = "Production"
    propagate_at_launch = true
  }

  tag {
    key                 = "Name"
    value               = "Wishlist"
    propagate_at_launch = true
  }

  tag {
    key                 = "Owner"
    value               = "DevOps"
    propagate_at_launch = true
  }

  tag {
    key                 = "Project"
    value               = "Wishlist"
    propagate_at_launch = true
  }

  tag {
    key                 = "Service"
    value               = "Wishlist-web"
    propagate_at_launch = true
  }

  tag {
    key                 = "Tier"
    value               = "Frontend"
    propagate_at_launch = true
  }

  lifecycle {
    create_before_destroy = true
  }
}

# Scale-out policy
resource "aws_autoscaling_policy" "scale_out" {
  name                   = "wishlist-scale-out-cpu-80"
  autoscaling_group_name = aws_autoscaling_group.this.name
  adjustment_type        = "ChangeInCapacity"
  scaling_adjustment     = 1
  cooldown               = 600
}

# Scale-in policy
resource "aws_autoscaling_policy" "scale_in" {
  name                   = "wishlist-scale-in-cpu-45"
  autoscaling_group_name = aws_autoscaling_group.this.name
  adjustment_type        = "ChangeInCapacity"
  scaling_adjustment     = -1
  cooldown               = 600
}
