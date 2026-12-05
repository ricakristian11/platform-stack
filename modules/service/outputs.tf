output "service_name" {
  description = "Name of the ECS service."
  value       = aws_ecs_service.this.name
}

output "task_definition_arn" {
  description = "ARN of the active task definition revision."
  value       = aws_ecs_task_definition.this.arn
}

output "log_group_name" {
  description = "CloudWatch log group for the container."
  value       = aws_cloudwatch_log_group.this.name
}

output "target_group_arn" {
  description = "ARN of the service's target group."
  value       = aws_lb_target_group.this.arn
}

output "task_role_arn" {
  description = "Role the application assumes."
  value       = aws_iam_role.task.arn
}

output "secret_arns" {
  description = "Environment variable name => secret ARN. ARNs only; values are never in state."
  value       = local.secret_arns
}
