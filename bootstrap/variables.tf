variable "project" {
  type        = string
  description = "Naming prefix for everything this repo creates. The CI roles are fenced to resources that start with it."
  default     = "platform-stack"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,20}$", var.project))
    error_message = "project must be 3-21 characters: lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "region" {
  type        = string
  description = "The one region CI is allowed to work in."
  default     = "us-east-1"
}

variable "github_sub_prefix" {
  type        = string
  description = "Everything before `:ref:` in the `sub` claim of this repository's OIDC token, exactly as the oidc-debug workflow prints it. Example: repo:octo-org@123456/octo-repo@456789"

  validation {
    condition     = can(regex("^repo:[^:/*?]+/[^:/*?]+$", var.github_sub_prefix))
    error_message = "github_sub_prefix must look like repo:OWNER@ID/REPO@ID (or repo:OWNER/REPO for repositories on the classic format), with no wildcards."
  }
}

variable "default_branch" {
  type        = string
  description = "The only branch whose pushes may plan and publish images."
  default     = "main"
}

variable "deploy_environments" {
  type        = set(string)
  description = "GitHub environments allowed to assume the apply role."
  default     = ["dev", "production"]
}

variable "ecr_repositories" {
  type        = set(string)
  description = "Image repositories to create, one per service. Each becomes <project>/<name>."
  default     = ["hbsvc"]

  validation {
    condition     = alltrue([for r in var.ecr_repositories : can(regex("^[a-z0-9][a-z0-9._-]*$", r))])
    error_message = "Repository names may contain lowercase letters, digits, dots, underscores and hyphens."
  }
}

variable "images_to_keep" {
  type        = number
  description = "Number of images kept per repository before the oldest are expired."
  default     = 10
}

variable "alert_email" {
  type        = string
  description = "Where budget alerts go. Leave null to skip the budget. Set it in terraform.tfvars, which is gitignored."
  default     = null
}

variable "monthly_budget_usd" {
  type        = number
  description = "Monthly cost budget for the whole account, in USD."
  default     = 20
}
