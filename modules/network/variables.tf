variable "project" {
  type        = string
  description = "Naming prefix, e.g. platform-stack-dev."
}

variable "vpc_cidr" {
  type        = string
  description = "CIDR for the VPC."

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr must be a valid CIDR block."
  }
}

variable "public_subnets" {
  type        = map(string)
  description = "Subnet key => CIDR. An ALB needs at least two, in different AZs."

  validation {
    condition     = length(var.public_subnets) >= 2
    error_message = "An Application Load Balancer needs subnets in at least two Availability Zones."
  }
}

variable "app_ports" {
  type        = set(number)
  description = "Container ports the ALB may reach on the app security group. One rule per port."
  default     = []
}

variable "alb_ingress_cidrs" {
  type        = set(string)
  description = "IPv4 CIDRs allowed to reach the ALB. Narrow this (e.g. to your own IP/32) for a private dev environment."
  default     = ["0.0.0.0/0"]

  validation {
    condition     = alltrue([for c in var.alb_ingress_cidrs : can(cidrhost(c, 0))])
    error_message = "Every entry in alb_ingress_cidrs must be a valid IPv4 CIDR block."
  }
}

variable "enable_https" {
  type        = bool
  description = "Also open port 443 on the ALB security group."
  default     = false
}

variable "app_egress_tcp_ports" {
  type        = set(number)
  description = "Outbound TCP ports tasks may use. 443 covers ECR, CloudWatch Logs and Secrets Manager."
  default     = [443]
}

variable "flow_log_retention_days" {
  type        = number
  description = "Days to keep VPC flow logs in CloudWatch. 0 disables flow logs."
  default     = 0

  validation {
    condition     = contains([0, 1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365], var.flow_log_retention_days)
    error_message = "flow_log_retention_days must be 0 (off) or a CloudWatch Logs retention value: 1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180 or 365."
  }
}

variable "permissions_boundary_arn" {
  type        = string
  description = "IAM permissions boundary attached to the flow-log role. Required by the CI apply role."
  default     = null
}
