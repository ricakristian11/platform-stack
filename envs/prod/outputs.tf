output "url" {
  description = "Base URL of this environment's load balancer."
  value       = module.cluster.url
}

output "alb_dns_name" {
  description = "Point your domain's CNAME (or Route 53 alias) here."
  value       = module.cluster.alb_dns_name
}

output "cluster_name" {
  description = "ECS cluster name, for `aws ecs` commands."
  value       = module.cluster.cluster_name
}

output "services" {
  description = "What is running: image digest and log group per service."
  value = {
    for name, svc in module.service : name => {
      image     = data.aws_ecr_image.service[name].image_uri
      log_group = svc.log_group_name
    }
  }
}
