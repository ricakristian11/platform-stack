output "state_bucket" {
  description = "Bucket holding Terraform state for every layer."
  value       = aws_s3_bucket.state.bucket
}

output "plan_role_arn" {
  description = "Set as the AWS_PLAN_ROLE_ARN repository secret."
  value       = aws_iam_role.github_plan.arn
}

output "apply_role_arn" {
  description = "Set as the AWS_APPLY_ROLE_ARN repository secret."
  value       = aws_iam_role.github_apply.arn
}

output "push_role_arn" {
  description = "Set as the AWS_PUSH_ROLE_ARN repository secret."
  value       = aws_iam_role.github_push.arn
}

output "task_boundary_arn" {
  description = "Permissions boundary every role created by CI must carry."
  value       = aws_iam_policy.task_boundary.arn
}

output "ecr_repository_urls" {
  description = "Repository name => URL to push images to."
  value       = { for k, r in aws_ecr_repository.this : k => r.repository_url }
}

output "trusted_subjects" {
  description = "The exact GitHub token subjects each role accepts. Compare with the oidc-debug workflow if a job cannot assume its role."
  value       = local.trusted_subjects
}
