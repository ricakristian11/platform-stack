# cluster

The runtime every service in an environment shares: one ECS cluster and one
Application Load Balancer.

- Port 80 answers `404` to anything no service has claimed. A request never
  falls through to a default backend.
- With `certificate_arn`, port 443 serves HTTPS (TLS 1.2 and 1.3 only) and
  port 80 redirects to it.
- Services attach with one listener rule each (`listener_arn` output), so a
  second project costs one more Fargate task, not a second load balancer.

```hcl
module "cluster" {
  source = "../../modules/cluster"

  project               = "platform-stack-dev"
  subnet_ids            = module.network.public_subnet_ids
  alb_security_group_id = module.network.alb_security_group_id
}
```

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.11 |
| aws | >= 6.75 |

## Providers

| Name | Version |
| ---- | ------- |
| aws | >= 6.75 |

## Resources

| Name | Type |
| ---- | ---- |
| [aws_ecs_cluster.main](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ecs_cluster) | resource |
| [aws_ecs_cluster_capacity_providers.main](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ecs_cluster_capacity_providers) | resource |
| [aws_lb.main](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lb) | resource |
| [aws_lb_listener.http](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lb_listener) | resource |
| [aws_lb_listener.https](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lb_listener) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| alb\_security\_group\_id | Security group attached to the load balancer. | `string` | n/a | yes |
| project | Naming prefix, e.g. platform-stack-dev. | `string` | n/a | yes |
| subnet\_ids | Public subnets for the load balancer, in at least two AZs. | `list(string)` | n/a | yes |
| certificate\_arn | ACM certificate ARN. When set, the load balancer serves HTTPS on 443 and redirects HTTP to it. | `string` | `null` | no |
| container\_insights | Enable CloudWatch Container Insights on the cluster (billed per metric). | `bool` | `false` | no |
| deletion\_protection | Block deletion of the load balancer. Turn on for environments that must not disappear. | `bool` | `false` | no |
| ssl\_policy | TLS policy for the HTTPS listener. The default allows TLS 1.2 and 1.3 only. | `string` | `"ELBSecurityPolicy-TLS13-1-2-2021-06"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| alb\_arn | ARN of the load balancer. |
| alb\_dns\_name | DNS name of the load balancer. Point your domain's CNAME/ALIAS record here. |
| alb\_zone\_id | Hosted zone ID of the load balancer, for Route 53 alias records. |
| cluster\_arn | ARN of the ECS cluster. |
| cluster\_name | Name of the ECS cluster. |
| https\_enabled | Whether the load balancer terminates TLS. |
| listener\_arn | The listener services attach their rules to: HTTPS when a certificate is set, HTTP otherwise. |
| url | Base URL of the load balancer. |
<!-- END_TF_DOCS -->
