variable "project" {
  type        = string
  description = "Must match the bootstrap layer's project: the CI roles are fenced to this prefix."
  default     = "platform-stack"
}

variable "region" {
  type        = string
  description = "AWS region. Must match the bootstrap layer's region."
  default     = "us-east-1"
}

variable "vpc_cidr" {
  type        = string
  description = "CIDR for this environment's VPC. Keep environments from overlapping."
  default     = "10.20.0.0/16"
}

variable "public_subnets" {
  type        = map(string)
  description = "Subnet key => CIDR, one per AZ."
  default     = { a = "10.20.1.0/24", b = "10.20.2.0/24" }
}

variable "alb_ingress_cidrs" {
  type        = set(string)
  description = "Who may reach the load balancer."
  default     = ["0.0.0.0/0"]
}

variable "certificate_domain" {
  type        = string
  description = "Primary domain name of an issued ACM certificate in this region, e.g. \"dev.example.com\" or \"*.example.com\". When set, the load balancer serves HTTPS and redirects HTTP to it."
  default     = null
}

variable "flow_log_retention_days" {
  type        = number
  description = "Days to keep VPC flow logs. 0 turns them off."
  default     = 14
}

variable "deletion_protection" {
  type        = bool
  description = "Block deletion of the load balancer. Turn on once prod is something you rely on; turn off before a planned destroy."
  default     = false
}

variable "secret_version" {
  type        = number
  description = "Bump to rotate every generated secret in this environment."
  default     = 1
}

variable "services" {
  description = "The services this environment runs. Set in environment.auto.tfvars."
  default     = {}

  type = map(object({
    image_tag  = string           # tag in ECR; resolved to a digest at plan time
    repository = optional(string) # ECR repository under <project>/; defaults to the service name
    priority   = number           # listener rule priority; unique, lower wins

    path_patterns = optional(list(string), []) # e.g. ["/api/*"]
    host_headers  = optional(list(string), []) # e.g. ["api.example.com"]

    port              = optional(number, 8080)
    cpu               = optional(number, 256)
    memory            = optional(number, 512)
    desired_count     = optional(number, 1)
    cpu_architecture  = optional(string, "X86_64")
    health_check_path = optional(string, "/health")

    environment       = optional(map(string), {}) # plain settings only, never secrets
    generated_secrets = optional(set(string), []) # env var names to fill with a generated secret
    external_secrets  = optional(map(string), {}) # env var name => name of a secret you created yourself

    readonly_root_filesystem = optional(bool, true) # set false only for images that must write to disk
  }))

  validation {
    condition     = length(distinct([for s in var.services : s.priority])) == length(var.services)
    error_message = "Every service needs its own priority: two listener rules cannot share one."
  }

  validation {
    condition     = alltrue([for s in var.services : length(s.path_patterns) + length(s.host_headers) > 0])
    error_message = "Every service needs at least one path_patterns or host_headers entry, or no request can reach it."
  }
}
