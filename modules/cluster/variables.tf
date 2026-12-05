variable "project" {
  type        = string
  description = "Naming prefix, e.g. platform-stack-dev."

  validation {
    condition     = can(regex("^[a-z0-9-]{1,28}$", var.project))
    error_message = "project must be 1-28 characters of lowercase letters, digits and hyphens (load balancer names are capped at 32)."
  }
}

variable "subnet_ids" {
  type        = list(string)
  description = "Public subnets for the load balancer, in at least two AZs."
}

variable "alb_security_group_id" {
  type        = string
  description = "Security group attached to the load balancer."
}

variable "certificate_arn" {
  type        = string
  description = "ACM certificate ARN. When set, the load balancer serves HTTPS on 443 and redirects HTTP to it."
  default     = null
}

variable "ssl_policy" {
  type        = string
  description = "TLS policy for the HTTPS listener. The default allows TLS 1.2 and 1.3 only."
  default     = "ELBSecurityPolicy-TLS13-1-2-2021-06"
}

variable "deletion_protection" {
  type        = bool
  description = "Block deletion of the load balancer. Turn on for environments that must not disappear."
  default     = false
}

variable "container_insights" {
  type        = bool
  description = "Enable CloudWatch Container Insights on the cluster (billed per metric)."
  default     = false
}
