# Runs with a mocked AWS provider: no credentials, no cost.
# These tests read the real policy documents (they are built with jsonencode
# and fully known at plan time), so they fail if someone loosens the CI roles.
# Plan only: the state bucket has prevent_destroy, which would block the
# clean-up after an apply-mode test.
mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }

  mock_resource "aws_iam_openid_connect_provider" {
    defaults = {
      arn = "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::123456789012:role/platform-stack-github-mock"
    }
  }

  mock_resource "aws_iam_policy" {
    defaults = {
      arn = "arn:aws:iam::123456789012:policy/platform-stack-mock"
    }
  }

  mock_resource "aws_s3_bucket" {
    defaults = {
      id  = "tfstate-123456789012-us-east-1"
      arn = "arn:aws:s3:::tfstate-123456789012-us-east-1"
    }
  }
}

variables {
  github_sub_prefix = "repo:octo-org@123456/octo-repo@456789"
}

run "trust_is_exact" {
  command = plan

  assert {
    condition = (
      join(",", jsondecode(aws_iam_role.github_plan.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"])
      == "repo:octo-org@123456/octo-repo@456789:pull_request,repo:octo-org@123456/octo-repo@456789:ref:refs/heads/main"
    )
    error_message = "the plan role must trust pull requests and the default branch of this repository, nothing else"
  }

  assert {
    condition = (
      join(",", jsondecode(aws_iam_role.github_apply.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"])
      == "repo:octo-org@123456/octo-repo@456789:environment:dev,repo:octo-org@123456/octo-repo@456789:environment:production"
    )
    error_message = "the apply role must be reachable from the dev and production environments only"
  }

  assert {
    condition = (
      join(",", jsondecode(aws_iam_role.github_push.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"])
      == "repo:octo-org@123456/octo-repo@456789:ref:refs/heads/main"
    )
    error_message = "the push role must trust the default branch only"
  }

  assert {
    condition = alltrue([
      for r in [aws_iam_role.github_plan, aws_iam_role.github_apply, aws_iam_role.github_push] :
      !strcontains(r.assume_role_policy, "*") && !strcontains(r.assume_role_policy, "StringLike")
    ])
    error_message = "trust policies must not contain wildcards"
  }

  assert {
    condition = alltrue([
      for r in [aws_iam_role.github_plan, aws_iam_role.github_apply, aws_iam_role.github_push] :
      jsondecode(r.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
    ])
    error_message = "every trust policy must pin the token audience"
  }
}

run "plan_role_is_read_only" {
  command = plan

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role_policy.plan.policy).Statement :
      alltrue([for a in flatten([s.Action]) : can(regex(":(Describe|Get|List)", a))])
      if s.Sid != "StateLockFiles"
    ])
    error_message = "apart from state lock files, the plan role may only Describe, Get and List"
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role_policy.plan.policy).Statement :
      endswith(s.Resource, ".tflock")
      if s.Sid == "StateLockFiles"
    ])
    error_message = "the plan role's only write must be limited to .tflock objects"
  }
}

run "ci_cannot_read_secret_values" {
  command = plan

  assert {
    condition = alltrue([
      for p in [aws_iam_role_policy.plan.policy, aws_iam_policy.apply_read.policy, aws_iam_policy.apply_write.policy, aws_iam_role_policy.push.policy] :
      !strcontains(p, "GetSecretValue")
    ])
    error_message = "no CI role may read secret values"
  }
}

run "apply_role_is_fenced" {
  command = plan

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_policy.apply_write.policy).Statement :
      alltrue([for a in flatten([s.Action]) : !endswith(a, ":*") && a != "*"])
      if s.Effect == "Allow"
    ])
    error_message = "the apply role must list its actions; no service-wide wildcards"
  }

  assert {
    condition = length([
      for s in jsondecode(aws_iam_policy.apply_write.policy).Statement : s
      if s.Effect == "Deny" && s.Action == "iam:*" && contains(s.Resource, "arn:aws:iam::123456789012:role/platform-stack-github-*")
    ]) == 1
    error_message = "the apply role must be explicitly denied any IAM action on the CI roles"
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_policy.apply_write.policy).Statement :
      s.Condition.StringEquals["iam:PermissionsBoundary"] == "arn:aws:iam::123456789012:policy/platform-stack-task-boundary"
      if contains(flatten([s.Action]), "iam:CreateRole") || contains(flatten([s.Action]), "iam:PutRolePolicy") || contains(flatten([s.Action]), "iam:AttachRolePolicy")
    ])
    error_message = "creating roles or giving them policies must require the permissions boundary"
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_policy.apply_write.policy).Statement :
      !strcontains(jsonencode(s.Resource), "/bootstrap/")
      if s.Effect == "Allow"
    ])
    error_message = "the apply role must not be able to write bootstrap state"
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_policy.apply_write.policy).Statement :
      s.Condition.StringEquals["aws:RequestedRegion"] == "us-east-1"
      if contains(["Network", "LoadBalancing", "Containers"], s.Sid)
    ])
    error_message = "network, load balancer and container writes must be limited to one region"
  }
}

run "policies_fit_iam_limits" {
  command = plan

  assert {
    condition     = length(aws_iam_policy.apply_write.policy) < 6144 && length(aws_iam_policy.apply_read.policy) < 6144 && length(aws_iam_policy.task_boundary.policy) < 6144
    error_message = "a managed policy is over IAM's 6,144 character limit (write=${length(aws_iam_policy.apply_write.policy)}, read=${length(aws_iam_policy.apply_read.policy)}, boundary=${length(aws_iam_policy.task_boundary.policy)})"
  }

  assert {
    condition     = length(aws_iam_role_policy.plan.policy) < 10240 && length(aws_iam_role_policy.push.policy) < 10240
    error_message = "an inline policy is over IAM's 10,240 character limit"
  }
}

run "state_bucket_is_locked_down" {
  command = plan

  assert {
    condition     = aws_s3_bucket.state.bucket == "tfstate-123456789012-us-east-1"
    error_message = "the bucket name must follow the tfstate-<account>-<region> convention the Makefile and CI rely on"
  }

  assert {
    condition     = aws_s3_bucket_versioning.state.versioning_configuration[0].status == "Enabled"
    error_message = "state must be versioned"
  }

  assert {
    condition = (
      aws_s3_bucket_public_access_block.state.block_public_acls &&
      aws_s3_bucket_public_access_block.state.block_public_policy &&
      aws_s3_bucket_public_access_block.state.ignore_public_acls &&
      aws_s3_bucket_public_access_block.state.restrict_public_buckets
    )
    error_message = "all four public access blocks must be on"
  }

  assert {
    condition     = jsondecode(aws_s3_bucket_policy.state.policy).Statement[0].Condition.Bool["aws:SecureTransport"] == "false" && jsondecode(aws_s3_bucket_policy.state.policy).Statement[0].Effect == "Deny"
    error_message = "the bucket policy must deny non-TLS requests"
  }
}

run "image_repositories_are_immutable_and_scanned" {
  command = plan

  assert {
    condition     = aws_ecr_repository.this["hbsvc"].name == "platform-stack/hbsvc"
    error_message = "repositories must live under the project namespace the push role is fenced to"
  }

  assert {
    condition     = aws_ecr_repository.this["hbsvc"].image_tag_mutability == "IMMUTABLE" && aws_ecr_repository.this["hbsvc"].image_scanning_configuration[0].scan_on_push
    error_message = "repositories must have immutable tags and scan on push"
  }

  assert {
    condition     = aws_ecr_repository.this["hbsvc"].force_delete == false
    error_message = "a repository with images must not be deletable in one step"
  }
}

run "budget_is_optional" {
  command = plan

  assert {
    condition     = length(aws_budgets_budget.monthly) == 0
    error_message = "no budget without an alert email"
  }
}

run "budget_alerts_on_actual_and_forecast" {
  command = plan

  variables {
    alert_email = "alerts@example.com"
  }

  assert {
    condition     = length(aws_budgets_budget.monthly[0].notification) == 2
    error_message = "the budget needs an actual and a forecast alert"
  }
}

run "rejects_wildcard_subject" {
  command = plan

  variables {
    github_sub_prefix = "repo:octo-org@*/octo-repo@*"
  }

  expect_failures = [var.github_sub_prefix]
}

run "rejects_subject_with_ref" {
  command = plan

  variables {
    github_sub_prefix = "repo:octo-org@123456/octo-repo@456789:ref:refs/heads/main"
  }

  expect_failures = [var.github_sub_prefix]
}
