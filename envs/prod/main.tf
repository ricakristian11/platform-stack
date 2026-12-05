# prod: same modules as dev, different values. Deploys need a reviewer
# (the `production` GitHub environment) and run from main only.

data "aws_caller_identity" "current" {}

locals {
  environment = "prod"
  name        = "${var.project}-${local.environment}"

  # Created by the bootstrap layer. CI can only create roles that carry it.
  boundary_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:policy/${var.project}-task-boundary"
}

# Optional HTTPS: look the certificate up by domain so no ARN (and no account
# ID) has to be committed.
data "aws_acm_certificate" "this" {
  count = var.certificate_domain == null ? 0 : 1

  domain      = var.certificate_domain
  statuses    = ["ISSUED"]
  most_recent = true
}

# Resolve every tag to its digest. If the image was never pushed, the plan
# fails here instead of a deploy "succeeding" with tasks that cannot start.
data "aws_ecr_image" "service" {
  for_each = var.services

  repository_name = "${var.project}/${coalesce(each.value.repository, each.key)}"
  image_tag       = each.value.image_tag
}

# Secrets you created yourself are referenced by name, so no ARN (and no
# account ID) is committed.
data "aws_secretsmanager_secret" "external" {
  for_each = merge([
    for service, s in var.services : {
      for env_name, secret_name in s.external_secrets : "${service}/${env_name}" => secret_name
    }
  ]...)

  name = each.value
}

module "network" {
  source = "../../modules/network"

  project           = local.name
  vpc_cidr          = var.vpc_cidr
  public_subnets    = var.public_subnets
  app_ports         = toset([for s in var.services : s.port])
  alb_ingress_cidrs = var.alb_ingress_cidrs
  enable_https      = var.certificate_domain != null

  flow_log_retention_days  = var.flow_log_retention_days
  permissions_boundary_arn = local.boundary_arn
}

module "cluster" {
  source = "../../modules/cluster"

  project               = local.name
  subnet_ids            = module.network.public_subnet_ids
  alb_security_group_id = module.network.alb_security_group_id
  certificate_arn       = one(data.aws_acm_certificate.this[*].arn)
  deletion_protection   = var.deletion_protection
}

module "service" {
  source   = "../../modules/service"
  for_each = var.services

  project = local.name
  name    = each.key
  image   = data.aws_ecr_image.service[each.key].image_uri # repo@sha256:...

  cluster_arn        = module.cluster.cluster_arn
  vpc_id             = module.network.vpc_id
  subnet_ids         = module.network.public_subnet_ids
  security_group_ids = [module.network.app_security_group_id]

  listener_arn      = module.cluster.listener_arn
  priority          = each.value.priority
  path_patterns     = each.value.path_patterns
  host_headers      = each.value.host_headers
  health_check_path = each.value.health_check_path

  port             = each.value.port
  cpu              = each.value.cpu
  memory           = each.value.memory
  desired_count    = each.value.desired_count
  cpu_architecture = each.value.cpu_architecture

  environment       = each.value.environment
  generated_secrets = each.value.generated_secrets
  external_secrets = {
    for env_name, secret_name in each.value.external_secrets :
    env_name => data.aws_secretsmanager_secret.external["${each.key}/${env_name}"].arn
  }
  readonly_root_filesystem = each.value.readonly_root_filesystem

  secret_version       = var.secret_version
  secret_recovery_days = 7 # a deleted prod secret can be restored for a week

  permissions_boundary_arn = local.boundary_arn
  log_retention_days       = 30
}
