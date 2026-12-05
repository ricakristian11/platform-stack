# Runs with a mocked AWS provider: no credentials, no cost.
# The random provider is real (it makes no network calls).
mock_provider "aws" {
  mock_data "aws_region" {
    defaults = {
      region = "us-east-1"
    }
  }

  # Other resources validate these as ARNs, so the mocks must return real-looking ones.
  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::123456789012:role/test-role"
    }
  }

  mock_resource "aws_lb_target_group" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:targetgroup/api/0123456789abcdef"
    }
  }

  mock_resource "aws_ecs_task_definition" {
    defaults = {
      arn = "arn:aws:ecs:us-east-1:123456789012:task-definition/test-api:1"
    }
  }

  mock_resource "aws_secretsmanager_secret" {
    defaults = {
      arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:test/api/MOCK-AbCdEf"
    }
  }
}

variables {
  project            = "test"
  name               = "api"
  cluster_arn        = "arn:aws:ecs:us-east-1:123456789012:cluster/test-cluster"
  vpc_id             = "vpc-0123456789abcdef0"
  subnet_ids         = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
  security_group_ids = ["sg-0123456789abcdef0"]
  listener_arn       = "arn:aws:elasticloadbalancing:us-east-1:123456789012:listener/app/test-alb/0123456789abcdef/0123456789abcdef"
  image              = "123456789012.dkr.ecr.us-east-1.amazonaws.com/platform-stack/api@sha256:0000000000000000000000000000000000000000000000000000000000000000"
  priority           = 100
  path_patterns      = ["/*"]
}

run "container_is_locked_down" {
  command = plan

  assert {
    condition     = jsondecode(aws_ecs_task_definition.this.container_definitions)[0].readonlyRootFilesystem == true
    error_message = "the root filesystem must be read-only by default"
  }

  assert {
    condition     = jsondecode(aws_ecs_task_definition.this.container_definitions)[0].linuxParameters.capabilities.drop[0] == "ALL"
    error_message = "the container must drop all Linux capabilities"
  }

  assert {
    condition     = aws_ecs_service.this.enable_execute_command == false
    error_message = "ECS Exec must be off"
  }

  assert {
    condition     = aws_ecs_service.this.deployment_circuit_breaker[0].enable && aws_ecs_service.this.deployment_circuit_breaker[0].rollback
    error_message = "failed deployments must roll back"
  }

  assert {
    condition     = aws_ecs_service.this.wait_for_steady_state == true
    error_message = "apply must wait for a healthy deployment"
  }
}

run "no_empty_lists_in_container_definition" {
  command = plan

  assert {
    condition     = !can(jsondecode(aws_ecs_task_definition.this.container_definitions)[0].environment)
    error_message = "environment must be omitted when empty"
  }

  assert {
    condition     = !can(jsondecode(aws_ecs_task_definition.this.container_definitions)[0].secrets)
    error_message = "secrets must be omitted when empty"
  }

  assert {
    condition     = length(aws_iam_role_policy.execution_secrets) == 0
    error_message = "no secrets policy without secrets"
  }
}

run "environment_is_sorted_and_plain" {
  command = plan

  variables {
    environment = { ZED = "last", ALPHA = "first" }
  }

  assert {
    condition     = jsondecode(aws_ecs_task_definition.this.container_definitions)[0].environment[0].name == "ALPHA"
    error_message = "environment variables must be sorted so plans are stable"
  }
}

run "valid_fargate_sizes_plan" {
  command = plan

  variables {
    cpu    = 1024
    memory = 4096
  }

  assert {
    condition     = aws_ecs_task_definition.this.cpu == "1024" && aws_ecs_task_definition.this.memory == "4096"
    error_message = "cpu and memory must reach the task definition"
  }
}

run "rejects_invalid_fargate_pair" {
  command = plan

  variables {
    cpu    = 256
    memory = 4096
  }

  expect_failures = [aws_ecs_task_definition.this]
}

run "rejects_invalid_cpu" {
  command = plan

  variables {
    cpu    = 300
    memory = 512
  }

  expect_failures = [aws_ecs_task_definition.this]
}

run "rejects_service_without_route" {
  command = plan

  variables {
    path_patterns = []
    host_headers  = []
  }

  expect_failures = [aws_lb_listener_rule.this]
}

run "routes_by_host_and_path" {
  command = plan

  variables {
    host_headers  = ["api.example.com"]
    path_patterns = ["/v1/*"]
  }

  assert {
    condition     = length(aws_lb_listener_rule.this.condition) == 2
    error_message = "host and path must both become rule conditions"
  }

  assert {
    condition     = aws_lb_listener_rule.this.priority == 100
    error_message = "the rule must use the given priority"
  }
}

run "target_group_is_fargate_ready" {
  command = plan

  assert {
    condition     = aws_lb_target_group.this.target_type == "ip"
    error_message = "Fargate needs ip targets"
  }

  assert {
    condition     = aws_lb_target_group.this.name_prefix == "api-"
    error_message = "target group prefix must come from the service name"
  }

  assert {
    condition     = aws_lb_target_group.this.health_check[0].path == "/health"
    error_message = "default health check path is /health"
  }
}

run "roles_carry_the_permissions_boundary" {
  command = plan

  variables {
    permissions_boundary_arn = "arn:aws:iam::123456789012:policy/platform-stack-task-boundary"
  }

  assert {
    condition     = aws_iam_role.execution.permissions_boundary == "arn:aws:iam::123456789012:policy/platform-stack-task-boundary"
    error_message = "the execution role must carry the boundary"
  }

  assert {
    condition     = aws_iam_role.task.permissions_boundary == "arn:aws:iam::123456789012:policy/platform-stack-task-boundary"
    error_message = "the task role must carry the boundary"
  }

  assert {
    condition     = aws_iam_role.execution.name == "test-api-exec" && aws_iam_role.task.name == "test-api-task"
    error_message = "role names must stay inside the project prefix the CI role is fenced to"
  }
}

run "generated_secret_goes_through_secrets_manager" {
  command = apply

  variables {
    generated_secrets = ["API_TOKEN"]
  }

  assert {
    condition     = aws_secretsmanager_secret.generated["API_TOKEN"].name == "test/api/API_TOKEN"
    error_message = "secret names must stay inside the project prefix"
  }

  assert {
    condition     = aws_secretsmanager_secret_version.generated["API_TOKEN"].secret_string_wo_version == 1
    error_message = "the write-only version must follow secret_version"
  }

  assert {
    condition     = jsondecode(aws_ecs_task_definition.this.container_definitions)[0].secrets[0].name == "API_TOKEN"
    error_message = "the container must receive the secret through `secrets`"
  }

  assert {
    condition     = jsondecode(aws_ecs_task_definition.this.container_definitions)[0].secrets[0].valueFrom == aws_secretsmanager_secret.generated["API_TOKEN"].arn
    error_message = "the task definition must hold the secret's ARN, not its value"
  }

  assert {
    condition     = !can(jsondecode(aws_ecs_task_definition.this.container_definitions)[0].environment)
    error_message = "a secret must never appear as a plain environment variable"
  }

  assert {
    condition     = length(aws_iam_role_policy.execution_secrets) == 1
    error_message = "the execution role needs permission to read the secret"
  }

  assert {
    condition     = jsondecode(aws_iam_role_policy.execution_secrets[0].policy).Statement[0].Action == "secretsmanager:GetSecretValue"
    error_message = "the execution role may only read secret values"
  }
}

run "bumping_secret_version_rotates" {
  command = apply

  variables {
    generated_secrets = ["API_TOKEN"]
    secret_version    = 2
  }

  assert {
    condition     = aws_secretsmanager_secret_version.generated["API_TOKEN"].secret_string_wo_version == 2
    error_message = "secret_version must drive the write-only version"
  }
}

run "external_secret_is_wired_by_arn" {
  command = plan

  variables {
    external_secrets = {
      DATABASE_URL = "arn:aws:secretsmanager:us-east-1:123456789012:secret:platform-stack-dev/api/DATABASE_URL-AbCdEf"
    }
  }

  assert {
    condition     = jsondecode(aws_ecs_task_definition.this.container_definitions)[0].secrets[0].valueFrom == "arn:aws:secretsmanager:us-east-1:123456789012:secret:platform-stack-dev/api/DATABASE_URL-AbCdEf"
    error_message = "external secrets must be passed by ARN"
  }

  assert {
    condition     = length(aws_secretsmanager_secret.generated) == 0
    error_message = "external secrets must not create new secrets"
  }
}

run "rejects_bad_name" {
  command = plan

  variables {
    name = "Not_Valid"
  }

  expect_failures = [var.name]
}

run "rejects_privileged_port" {
  command = plan

  variables {
    port = 80
  }

  expect_failures = [var.port]
}

run "rejects_bad_secret_name" {
  command = plan

  variables {
    generated_secrets = ["api-token"]
  }

  expect_failures = [var.generated_secrets]
}

run "rejects_bad_recovery_window" {
  command = plan

  variables {
    secret_recovery_days = 3
  }

  expect_failures = [var.secret_recovery_days]
}
