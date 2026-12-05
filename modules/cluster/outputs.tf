output "cluster_arn" {
  description = "ARN of the ECS cluster."
  value       = aws_ecs_cluster.main.arn
}

output "cluster_name" {
  description = "Name of the ECS cluster."
  value       = aws_ecs_cluster.main.name
}

output "alb_arn" {
  description = "ARN of the load balancer."
  value       = aws_lb.main.arn
}

output "alb_dns_name" {
  description = "DNS name of the load balancer. Point your domain's CNAME/ALIAS record here."
  value       = aws_lb.main.dns_name
}

output "alb_zone_id" {
  description = "Hosted zone ID of the load balancer, for Route 53 alias records."
  value       = aws_lb.main.zone_id
}

output "listener_arn" {
  description = "The listener services attach their rules to: HTTPS when a certificate is set, HTTP otherwise."
  value       = local.https ? aws_lb_listener.https[0].arn : aws_lb_listener.http.arn
}

output "https_enabled" {
  description = "Whether the load balancer terminates TLS."
  value       = local.https
}

output "url" {
  description = "Base URL of the load balancer."
  value       = "${local.https ? "https" : "http"}://${aws_lb.main.dns_name}"
}
