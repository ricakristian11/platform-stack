# Three CI identities, each reachable from a different place and able to do a
# different thing:
#
#   plan   pull requests + the default branch     read-only
#   apply  GitHub environments (dev, production)  create/change/destroy, fenced
#   push   the default branch                     push images to ECR
#
# Trust says WHO may become the role. Permissions say WHAT it may do.
# An explicit Deny says what it may NEVER do, whatever is allowed later.

locals {
  name_prefix = var.project
  sub         = var.github_sub_prefix
  iam         = "arn:aws:iam::${local.account_id}"

  # Written out rather than read from the resource so the whole trust policy
  # is known at plan time (and can be asserted on in tests).
  oidc_provider_arn = "${local.iam}:oidc-provider/token.actions.githubusercontent.com"
  boundary_arn      = "${local.iam}:policy/${local.name_prefix}-task-boundary"
  project_roles     = "${local.iam}:role/${local.name_prefix}-*"
  ci_roles          = "${local.iam}:role/${local.name_prefix}-github-*"
  project_policies  = "${local.iam}:policy/${local.name_prefix}-*"
  project_secrets   = "arn:aws:secretsmanager:${var.region}:${local.account_id}:secret:${local.name_prefix}-*"
  project_images    = "arn:aws:ecr:${var.region}:${local.account_id}:repository/${local.name_prefix}/*"
  project_logs      = "arn:aws:logs:${var.region}:${local.account_id}:log-group:/*/${local.name_prefix}-*"
  env_state         = "${local.state_bucket_arn}/${local.name_prefix}/*" # bootstrap/ is deliberately outside this

  this_region_only = { StringEquals = { "aws:RequestedRegion" = var.region } }

  # ---------- trust ----------
  trusted_subjects = {
    plan  = ["${local.sub}:pull_request", "${local.sub}:ref:refs/heads/${var.default_branch}"]
    apply = [for e in sort(tolist(var.deploy_environments)) : "${local.sub}:environment:${e}"]
    push  = ["${local.sub}:ref:refs/heads/${var.default_branch}"]
  }

  trust_policy = {
    for role, subjects in local.trusted_subjects : role => jsonencode({
      Version = "2012-10-17"
      Statement = [{
        Sid       = "GitHubActionsOidc"
        Effect    = "Allow"
        Action    = "sts:AssumeRoleWithWebIdentity"
        Principal = { Federated = local.oidc_provider_arn }
        Condition = {
          # Exact matches only. No wildcards: a wildcard on the owner would
          # trust every repository that owner has.
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
            "token.actions.githubusercontent.com:sub" = subjects
          }
        }
      }]
    })
  }

  # ---------- read (plan + apply) ----------
  read_statements = [
    {
      Sid    = "DescribeInfrastructure"
      Effect = "Allow"
      Action = [
        "acm:DescribeCertificate",
        "acm:GetCertificate",
        "acm:ListCertificates",
        "acm:ListTagsForCertificate",
        "ec2:Describe*",
        "ecr:Describe*",
        "ecr:List*",
        "ecs:Describe*",
        "ecs:List*",
        "elasticloadbalancing:Describe*",
        "logs:Describe*",
        "logs:List*",
      ]
      Resource  = "*"
      Condition = local.this_region_only
    },
    {
      Sid    = "ReadProjectRoles"
      Effect = "Allow"
      Action = [
        "iam:GetRole",
        "iam:GetRolePolicy",
        "iam:ListAttachedRolePolicies",
        "iam:ListInstanceProfilesForRole",
        "iam:ListRolePolicies",
        "iam:ListRoleTags",
      ]
      Resource = local.project_roles
    },
    {
      # Metadata only. With write-only secret arguments the provider never
      # needs GetSecretValue, so CI cannot read secret values at all.
      Sid    = "ReadProjectSecretMetadata"
      Effect = "Allow"
      Action = [
        "secretsmanager:DescribeSecret",
        "secretsmanager:GetResourcePolicy",
        "secretsmanager:ListSecretVersionIds",
      ]
      Resource = local.project_secrets
    },
    {
      Sid      = "ListStateBucket"
      Effect   = "Allow"
      Action   = "s3:ListBucket"
      Resource = local.state_bucket_arn
    },
    {
      Sid      = "ReadEnvironmentState"
      Effect   = "Allow"
      Action   = "s3:GetObject"
      Resource = local.env_state
    },
    {
      # A plan takes the state lock. Lock files are the only thing it may write.
      Sid      = "StateLockFiles"
      Effect   = "Allow"
      Action   = ["s3:DeleteObject", "s3:PutObject"]
      Resource = "${local.env_state}.tflock"
    },
  ]

  # ---------- write (apply only) ----------
  write_statements = [
    {
      Sid    = "Network"
      Effect = "Allow"
      Action = [
        "ec2:AssociateRouteTable",
        "ec2:AttachInternetGateway",
        "ec2:AuthorizeSecurityGroupEgress",
        "ec2:AuthorizeSecurityGroupIngress",
        "ec2:CreateFlowLogs",
        "ec2:CreateInternetGateway",
        "ec2:CreateRoute",
        "ec2:CreateRouteTable",
        "ec2:CreateSecurityGroup",
        "ec2:CreateSubnet",
        "ec2:CreateTags",
        "ec2:CreateVpc",
        "ec2:DeleteFlowLogs",
        "ec2:DeleteInternetGateway",
        "ec2:DeleteRoute",
        "ec2:DeleteRouteTable",
        "ec2:DeleteSecurityGroup",
        "ec2:DeleteSubnet",
        "ec2:DeleteTags",
        "ec2:DeleteVpc",
        "ec2:DetachInternetGateway",
        "ec2:DisassociateRouteTable",
        "ec2:ModifySecurityGroupRules",
        "ec2:ModifySubnetAttribute",
        "ec2:ModifyVpcAttribute",
        "ec2:ReplaceRoute",
        "ec2:ReplaceRouteTableAssociation",
        "ec2:RevokeSecurityGroupEgress",
        "ec2:RevokeSecurityGroupIngress",
        "ec2:UpdateSecurityGroupRuleDescriptionsEgress",
        "ec2:UpdateSecurityGroupRuleDescriptionsIngress",
      ]
      Resource  = "*"
      Condition = local.this_region_only
    },
    {
      Sid    = "LoadBalancing"
      Effect = "Allow"
      Action = [
        "elasticloadbalancing:AddListenerCertificates",
        "elasticloadbalancing:AddTags",
        "elasticloadbalancing:CreateListener",
        "elasticloadbalancing:CreateLoadBalancer",
        "elasticloadbalancing:CreateRule",
        "elasticloadbalancing:CreateTargetGroup",
        "elasticloadbalancing:DeleteListener",
        "elasticloadbalancing:DeleteLoadBalancer",
        "elasticloadbalancing:DeleteRule",
        "elasticloadbalancing:DeleteTargetGroup",
        "elasticloadbalancing:ModifyListener",
        "elasticloadbalancing:ModifyListenerAttributes",
        "elasticloadbalancing:ModifyLoadBalancerAttributes",
        "elasticloadbalancing:ModifyRule",
        "elasticloadbalancing:ModifyTargetGroup",
        "elasticloadbalancing:ModifyTargetGroupAttributes",
        "elasticloadbalancing:RemoveListenerCertificates",
        "elasticloadbalancing:RemoveTags",
        "elasticloadbalancing:SetIpAddressType",
        "elasticloadbalancing:SetRulePriorities",
        "elasticloadbalancing:SetSecurityGroups",
        "elasticloadbalancing:SetSubnets",
      ]
      Resource  = "*"
      Condition = local.this_region_only
    },
    {
      Sid    = "Containers"
      Effect = "Allow"
      Action = [
        "ecs:CreateCluster",
        "ecs:CreateService",
        "ecs:DeleteCluster",
        "ecs:DeleteService",
        "ecs:DeregisterTaskDefinition",
        "ecs:PutClusterCapacityProviders",
        "ecs:RegisterTaskDefinition",
        "ecs:StopServiceDeployment",
        "ecs:TagResource",
        "ecs:UntagResource",
        "ecs:UpdateCluster",
        "ecs:UpdateClusterSettings",
        "ecs:UpdateService",
      ]
      Resource  = "*"
      Condition = local.this_region_only
    },
    {
      Sid    = "ProjectLogGroups"
      Effect = "Allow"
      Action = [
        "logs:CreateLogGroup",
        "logs:DeleteLogGroup",
        "logs:DeleteRetentionPolicy",
        "logs:PutRetentionPolicy",
        "logs:TagResource",
        "logs:UntagResource",
      ]
      Resource = local.project_logs
    },
    {
      # Create and rotate, never read: there is no GetSecretValue here.
      Sid    = "ProjectSecrets"
      Effect = "Allow"
      Action = [
        "secretsmanager:CreateSecret",
        "secretsmanager:DeleteSecret",
        "secretsmanager:PutSecretValue",
        "secretsmanager:RestoreSecret",
        "secretsmanager:TagResource",
        "secretsmanager:UntagResource",
        "secretsmanager:UpdateSecret",
        "secretsmanager:UpdateSecretVersionStage",
      ]
      Resource = local.project_secrets
    },
    {
      Sid      = "WriteEnvironmentState"
      Effect   = "Allow"
      Action   = "s3:PutObject"
      Resource = local.env_state
    },
    {
      # CI may create roles only if they carry the permissions boundary, so it
      # can never mint a role more powerful than a task is allowed to be.
      Sid       = "CreateBoundedProjectRoles"
      Effect    = "Allow"
      Action    = ["iam:CreateRole", "iam:DeleteRolePolicy", "iam:PutRolePolicy"]
      Resource  = local.project_roles
      Condition = { StringEquals = { "iam:PermissionsBoundary" = local.boundary_arn } }
    },
    {
      Sid      = "AttachOnlyTheEcsExecutionPolicy"
      Effect   = "Allow"
      Action   = ["iam:AttachRolePolicy", "iam:DetachRolePolicy"]
      Resource = local.project_roles
      Condition = {
        StringEquals = { "iam:PermissionsBoundary" = local.boundary_arn }
        ArnEquals    = { "iam:PolicyARN" = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy" }
      }
    },
    {
      Sid    = "MaintainProjectRoles"
      Effect = "Allow"
      Action = [
        "iam:DeleteRole",
        "iam:TagRole",
        "iam:UntagRole",
        "iam:UpdateAssumeRolePolicy",
        "iam:UpdateRole",
        "iam:UpdateRoleDescription",
      ]
      Resource = local.project_roles
    },
    {
      Sid      = "PassProjectRolesToTheirServicesOnly"
      Effect   = "Allow"
      Action   = "iam:PassRole"
      Resource = local.project_roles
      Condition = {
        StringEquals = { "iam:PassedToService" = ["ecs-tasks.amazonaws.com", "vpc-flow-logs.amazonaws.com"] }
      }
    },
    {
      # Only needed the first time ECS or a load balancer is used in an account.
      Sid      = "FirstUseServiceLinkedRoles"
      Effect   = "Allow"
      Action   = "iam:CreateServiceLinkedRole"
      Resource = "${local.iam}:role/aws-service-role/*"
      Condition = {
        StringEquals = { "iam:AWSServiceName" = ["ecs.amazonaws.com", "elasticloadbalancing.amazonaws.com"] }
      }
    },
  ]

  # ---------- never (apply) ----------
  # "<project>-*" above also matches "<project>-github-apply". An explicit Deny
  # always beats an Allow, so CI can never edit or delete its own identity,
  # loosen the boundary, or remove a boundary from a role.
  deny_statements = [
    {
      Sid      = "NeverTouchCiIdentity"
      Effect   = "Deny"
      Action   = "iam:*"
      Resource = [local.ci_roles, local.project_policies, local.oidc_provider_arn]
    },
    {
      Sid      = "NeverChangeABoundary"
      Effect   = "Deny"
      Action   = ["iam:DeleteRolePermissionsBoundary", "iam:PutRolePermissionsBoundary"]
      Resource = "*"
    },
  ]

  plan_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = local.read_statements
  })

  apply_read_policy = local.plan_policy

  apply_write_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = concat(local.write_statements, local.deny_statements)
  })

  push_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "EcrLogin"
        Effect   = "Allow"
        Action   = "ecr:GetAuthorizationToken"
        Resource = "*"
      },
      {
        Sid    = "PushProjectImagesOnly"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:BatchGetImage",
          "ecr:CompleteLayerUpload",
          "ecr:DescribeImages",
          "ecr:GetDownloadUrlForLayer",
          "ecr:InitiateLayerUpload",
          "ecr:PutImage",
          "ecr:UploadLayerPart",
        ]
        Resource = local.project_images
      },
    ]
  })

  # ---------- ceiling for every role CI creates ----------
  boundary_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "PullImagesAndWriteLogs"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:BatchGetImage",
          "ecr:GetAuthorizationToken",
          "ecr:GetDownloadUrlForLayer",
          "logs:CreateLogStream",
          "logs:DescribeLogGroups",
          "logs:DescribeLogStreams",
          "logs:PutLogEvents",
        ]
        Resource = "*"
      },
      {
        Sid      = "ReadProjectSecrets"
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = local.project_secrets
      },
      {
        Sid      = "ReadProjectParameters"
        Effect   = "Allow"
        Action   = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"]
        Resource = "arn:aws:ssm:${var.region}:${local.account_id}:parameter/${local.name_prefix}*"
      },
      {
        # Room for the apps' own data, as long as it is named after the project.
        # The state bucket (tfstate-*) is outside this on purpose.
        Sid    = "ProjectDataStores"
        Effect = "Allow"
        Action = ["dynamodb:*", "s3:*", "sqs:*"]
        Resource = [
          "arn:aws:dynamodb:${var.region}:${local.account_id}:table/${local.name_prefix}-*",
          "arn:aws:s3:::${local.name_prefix}-*",
          "arn:aws:sqs:${var.region}:${local.account_id}:${local.name_prefix}-*",
        ]
      },
    ]
  })
}

resource "aws_iam_policy" "task_boundary" {
  name        = "${local.name_prefix}-task-boundary"
  description = "Permissions boundary: the most any role created by CI can ever do."
  policy      = local.boundary_policy
}

# ---------- plan ----------
resource "aws_iam_role" "github_plan" {
  name               = "${local.name_prefix}-github-plan"
  description        = "GitHub Actions: terraform plan and drift detection. Read-only."
  assume_role_policy = local.trust_policy["plan"]

  depends_on = [aws_iam_openid_connect_provider.github]
}

resource "aws_iam_role_policy" "plan" {
  name   = "plan"
  role   = aws_iam_role.github_plan.id
  policy = local.plan_policy
}

# Nothing may be added to a CI role outside this file: any other inline policy
# is removed on the next apply.
resource "aws_iam_role_policies_exclusive" "plan" {
  role_name    = aws_iam_role.github_plan.name
  policy_names = [aws_iam_role_policy.plan.name]
}

resource "aws_iam_role_policy_attachments_exclusive" "plan" {
  role_name   = aws_iam_role.github_plan.name
  policy_arns = []
}

# ---------- apply ----------
resource "aws_iam_role" "github_apply" {
  name               = "${local.name_prefix}-github-apply"
  description        = "GitHub Actions: terraform apply/destroy, from approved environments only."
  assume_role_policy = local.trust_policy["apply"]

  depends_on = [aws_iam_openid_connect_provider.github]
}

# Customer managed rather than inline: together these exceed the 10,240
# character limit that applies to a role's inline policies.
resource "aws_iam_policy" "apply_read" {
  name        = "${local.name_prefix}-github-apply-read"
  description = "Read access the apply role shares with the plan role."
  policy      = local.apply_read_policy
}

resource "aws_iam_policy" "apply_write" {
  name        = "${local.name_prefix}-github-apply-write"
  description = "Scoped create/change/destroy for the apply role, plus its explicit denies."
  policy      = local.apply_write_policy
}

resource "aws_iam_role_policy_attachment" "apply_read" {
  role       = aws_iam_role.github_apply.name
  policy_arn = aws_iam_policy.apply_read.arn
}

resource "aws_iam_role_policy_attachment" "apply_write" {
  role       = aws_iam_role.github_apply.name
  policy_arn = aws_iam_policy.apply_write.arn
}

resource "aws_iam_role_policies_exclusive" "apply" {
  role_name    = aws_iam_role.github_apply.name
  policy_names = []
}

resource "aws_iam_role_policy_attachments_exclusive" "apply" {
  role_name = aws_iam_role.github_apply.name
  policy_arns = [
    aws_iam_role_policy_attachment.apply_read.policy_arn,
    aws_iam_role_policy_attachment.apply_write.policy_arn,
  ]
}

# ---------- push ----------
resource "aws_iam_role" "github_push" {
  name               = "${local.name_prefix}-github-push"
  description        = "GitHub Actions: push container images. Default branch only."
  assume_role_policy = local.trust_policy["push"]

  depends_on = [aws_iam_openid_connect_provider.github]
}

resource "aws_iam_role_policy" "push" {
  name   = "push-images"
  role   = aws_iam_role.github_push.id
  policy = local.push_policy
}

resource "aws_iam_role_policies_exclusive" "push" {
  role_name    = aws_iam_role.github_push.name
  policy_names = [aws_iam_role_policy.push.name]
}

resource "aws_iam_role_policy_attachments_exclusive" "push" {
  role_name   = aws_iam_role.github_push.name
  policy_arns = []
}
