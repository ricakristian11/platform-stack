data "aws_region" "current" {}

locals {
  full_name = "${var.project}-${var.name}"

  # Valid Fargate memory sizes (MiB) for each CPU size.
  fargate_memory = {
    "256"  = [512, 1024, 2048]
    "512"  = range(1024, 4097, 1024)
    "1024" = range(2048, 8193, 1024)
    "2048" = range(4096, 16385, 1024)
    "4096" = range(8192, 30721, 1024)
  }
  valid_memory = lookup(local.fargate_memory, tostring(var.cpu), [])

  environment = [
    for k in sort(keys(var.environment)) : { name = k, value = var.environment[k] }
  ]

  # Every secret the container receives: generated here, or managed elsewhere.
  secret_arns = merge(
    { for k, s in aws_secretsmanager_secret.generated : k => s.arn },
    var.external_secrets,
  )
  secrets = [
    for k in sort(keys(local.secret_arns)) : { name = k, valueFrom = local.secret_arns[k] }
  ]

  container = merge(
    {
      name      = var.name
      image     = var.image
      essential = true

      portMappings = [{ containerPort = var.port, protocol = "tcp" }]

      readonlyRootFilesystem = var.readonly_root_filesystem
      linuxParameters = {
        capabilities = { drop = ["ALL"] }
      }

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.this.name
          "awslogs-region"        = data.aws_region.current.region
          "awslogs-stream-prefix" = "ecs"
        }
      }
    },
    # Empty lists are left out so the task definition never shows a phantom diff.
    length(var.environment) > 0 ? { environment = local.environment } : {},
    length(var.generated_secrets) + length(var.external_secrets) > 0 ? { secrets = local.secrets } : {},
  )
}

resource "aws_cloudwatch_log_group" "this" {
  name              = "/ecs/${var.project}/${var.name}"
  retention_in_days = var.log_retention_days
}

resource "aws_ecs_task_definition" "this" {
  family                   = local.full_name
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.cpu
  memory                   = var.memory
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = var.cpu_architecture
  }

  container_definitions = jsonencode([local.container])

  lifecycle {
    precondition {
      condition     = contains(local.valid_memory, var.memory)
      error_message = "Invalid Fargate size for ${var.name}: cpu=${var.cpu} memory=${var.memory}. Valid memory for this cpu: ${jsonencode(local.valid_memory)}. Valid cpu values: 256, 512, 1024, 2048, 4096."
    }
  }
}

resource "aws_ecs_service" "this" {
  name            = var.name
  cluster         = var.cluster_arn
  task_definition = aws_ecs_task_definition.this.arn
  desired_count   = var.desired_count
  launch_type     = "FARGATE"

  enable_execute_command  = false # no shell into running containers
  enable_ecs_managed_tags = true
  propagate_tags          = "SERVICE"

  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200
  health_check_grace_period_seconds  = 30

  # A deployment that never becomes healthy is rolled back, and with
  # wait_for_steady_state the apply fails instead of reporting success.
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
  wait_for_steady_state = var.wait_for_steady_state

  network_configuration {
    subnets          = var.subnet_ids
    security_groups  = var.security_group_ids
    assign_public_ip = var.assign_public_ip
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.this.arn
    container_name   = var.name
    container_port   = var.port
  }

  depends_on = [
    aws_lb_listener_rule.this,                  # the target group must be attached to a load balancer first
    aws_iam_role_policy.execution_secrets,      # tasks cannot start before they may read their secrets
    aws_secretsmanager_secret_version.generated # ...or before the secrets have a value
  ]
}
