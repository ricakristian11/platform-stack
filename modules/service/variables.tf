# ---------- identity ----------
variable "project" {
  type        = string
  description = "Naming prefix, e.g. platform-stack-dev."
}

variable "name" {
  type        = string
  description = "Service name. Used for the container, task family, log group and secrets."

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,23}$", var.name))
    error_message = "name must start with a letter and be 2-24 characters of lowercase letters, digits and hyphens."
  }
}

# ---------- where it runs ----------
variable "cluster_arn" {
  type        = string
  description = "ECS cluster to run in."
}

variable "vpc_id" {
  type        = string
  description = "VPC for the target group."
}

variable "subnet_ids" {
  type        = list(string)
  description = "Subnets for the tasks."
}

variable "security_group_ids" {
  type        = list(string)
  description = "Security groups for the tasks."
}

variable "assign_public_ip" {
  type        = bool
  description = "Give tasks a public IP. Required in public subnets without a NAT gateway."
  default     = true
}

# ---------- what it runs ----------
variable "image" {
  type        = string
  description = "Full image reference. Prefer a digest (repo@sha256:...) over a tag."
}

variable "port" {
  type        = number
  description = "Port the container listens on."
  default     = 8080

  validation {
    condition     = var.port >= 1024 && var.port <= 65535
    error_message = "port must be between 1024 and 65535: the container runs without the capability to bind low ports."
  }
}

variable "cpu" {
  type        = number
  description = "Task CPU units (1024 = 1 vCPU)."
  default     = 256
}

variable "memory" {
  type        = number
  description = "Task memory in MiB. Must be a valid Fargate pairing with cpu."
  default     = 512
}

variable "cpu_architecture" {
  type        = string
  description = "X86_64 or ARM64. Must match the image."
  default     = "X86_64"

  validation {
    condition     = contains(["X86_64", "ARM64"], var.cpu_architecture)
    error_message = "cpu_architecture must be X86_64 or ARM64."
  }
}

variable "desired_count" {
  type        = number
  description = "Number of tasks."
  default     = 1

  validation {
    condition     = var.desired_count >= 0 && floor(var.desired_count) == var.desired_count
    error_message = "desired_count must be a whole number, 0 or greater."
  }
}

variable "environment" {
  type        = map(string)
  description = "Plain environment variables. Never put secrets here: they end up in state and in the task definition."
  default     = {}
}

variable "readonly_root_filesystem" {
  type        = bool
  description = "Mount the container's root filesystem read-only."
  default     = true
}

# ---------- secrets ----------
variable "generated_secrets" {
  type        = set(string)
  description = "Environment variable names to fill with a generated 32-character secret. Values are created in Secrets Manager and never written to Terraform state."
  default     = []

  validation {
    condition     = alltrue([for n in var.generated_secrets : can(regex("^[A-Z][A-Z0-9_]*$", n))])
    error_message = "Secret names must look like environment variables: A-Z, 0-9 and underscores, starting with a letter."
  }
}

variable "secret_version" {
  type        = number
  description = "Bump this to rotate every generated secret on the next apply."
  default     = 1
}

variable "secret_recovery_days" {
  type        = number
  description = "Days Secrets Manager keeps a deleted secret. 0 deletes immediately, which lets a destroyed environment be re-created right away."
  default     = 7

  validation {
    condition     = var.secret_recovery_days == 0 || (var.secret_recovery_days >= 7 && var.secret_recovery_days <= 30)
    error_message = "secret_recovery_days must be 0 or between 7 and 30."
  }
}

variable "external_secrets" {
  type        = map(string)
  description = "Environment variable name => ARN of a Secrets Manager secret you manage yourself."
  default     = {}
}

# ---------- routing ----------
variable "listener_arn" {
  type        = string
  description = "Load balancer listener to attach the routing rule to."
}

variable "priority" {
  type        = number
  description = "Listener rule priority. Lower wins. Must be unique per listener."

  validation {
    condition     = var.priority >= 1 && var.priority <= 50000
    error_message = "priority must be between 1 and 50000."
  }
}

variable "host_headers" {
  type        = list(string)
  description = "Hostnames routed to this service, e.g. [\"api.example.com\"]."
  default     = []
}

variable "path_patterns" {
  type        = list(string)
  description = "Paths routed to this service, e.g. [\"/api/*\"]."
  default     = []
}

variable "health_check_path" {
  type        = string
  description = "Path the load balancer polls. Must return 200."
  default     = "/health"
}

variable "deregistration_delay" {
  type        = number
  description = "Seconds the load balancer waits for in-flight requests before removing a task."
  default     = 30
}

# ---------- IAM and logs ----------
variable "permissions_boundary_arn" {
  type        = string
  description = "IAM permissions boundary for both task roles. The CI apply role can only create roles that carry it."
  default     = null
}

variable "task_policy_json" {
  type        = string
  description = "Optional IAM policy (JSON) for the application's own AWS calls. Capped by the permissions boundary."
  default     = null
}

variable "log_retention_days" {
  type        = number
  description = "Days to keep container logs."
  default     = 14

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365], var.log_retention_days)
    error_message = "log_retention_days must be a CloudWatch Logs retention value: 1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180 or 365."
  }
}

variable "wait_for_steady_state" {
  type        = bool
  description = "Make apply wait until the deployment is healthy, and fail if it is not."
  default     = true
}
