locals {
  ecs_tasks_trust = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
    }]
  })
}

# Used by ECS itself, before the container starts: pull the image, write logs,
# fetch secrets.
resource "aws_iam_role" "execution" {
  name                 = "${local.full_name}-exec"
  assume_role_policy   = local.ecs_tasks_trust
  permissions_boundary = var.permissions_boundary_arn
}

resource "aws_iam_role_policy_attachment" "execution" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role_policy" "execution_secrets" {
  # Counted from the inputs, not from the ARNs, so it is always known at plan time.
  count = length(var.generated_secrets) + length(var.external_secrets) > 0 ? 1 : 0

  name = "read-own-secrets"
  role = aws_iam_role.execution.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "ReadOnlyThisServicesSecrets"
      Effect   = "Allow"
      Action   = "secretsmanager:GetSecretValue"
      Resource = [for k in sort(keys(local.secret_arns)) : local.secret_arns[k]]
    }]
  })
}

# Assumed by the application. Empty unless task_policy_json is set.
resource "aws_iam_role" "task" {
  name                 = "${local.full_name}-task"
  assume_role_policy   = local.ecs_tasks_trust
  permissions_boundary = var.permissions_boundary_arn
}

resource "aws_iam_role_policy" "task" {
  count = var.task_policy_json != null ? 1 : 0

  name   = "app"
  role   = aws_iam_role.task.id
  policy = var.task_policy_json
}
