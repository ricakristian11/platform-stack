resource "aws_lb_target_group" "this" {
  # A prefix (max 6 characters) plus create_before_destroy lets Terraform
  # replace the target group without a name clash when its port changes.
  name_prefix = "${trimsuffix(substr(var.name, 0, 5), "-")}-"
  port        = var.port
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "ip" # required for Fargate

  deregistration_delay = var.deregistration_delay

  health_check {
    enabled             = true
    path                = var.health_check_path
    protocol            = "HTTP"
    port                = "traffic-port"
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  tags = { Name = local.full_name }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_lb_listener_rule" "this" {
  listener_arn = var.listener_arn
  priority     = var.priority

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this.arn
  }

  dynamic "condition" {
    for_each = length(var.host_headers) > 0 ? [1] : []

    content {
      host_header {
        values = var.host_headers
      }
    }
  }

  dynamic "condition" {
    for_each = length(var.path_patterns) > 0 ? [1] : []

    content {
      path_pattern {
        values = var.path_patterns
      }
    }
  }

  tags = { Name = local.full_name }

  lifecycle {
    precondition {
      condition     = length(var.host_headers) + length(var.path_patterns) > 0
      error_message = "Service ${var.name} needs at least one host_headers or path_patterns entry, or no request can reach it."
    }
  }
}
