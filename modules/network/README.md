# network

A VPC with public subnets in two or more Availability Zones, an internet
gateway, and the two security groups everything else uses:

- **alb**: accepts 80 (and 443 with `enable_https`) from `alb_ingress_cidrs`;
  may only send traffic to the task ports.
- **app**: accepts the task ports from the alb group only; outbound limited to
  `app_egress_tcp_ports` (443 by default).

The VPC's default security group is adopted and emptied so nothing can use it
by accident. VPC flow logs are optional (`flow_log_retention_days`).

There is no NAT gateway on purpose: see [ADR-0001](../../docs/adr/0001-public-subnets-no-nat.md).

```hcl
module "network" {
  source = "../../modules/network"

  project        = "platform-stack-dev"
  vpc_cidr       = "10.10.0.0/16"
  public_subnets = { a = "10.10.1.0/24", b = "10.10.2.0/24" }
  app_ports      = [8080]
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
| [aws_cloudwatch_log_group.flow](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_default_security_group.locked](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/default_security_group) | resource |
| [aws_flow_log.vpc](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/flow_log) | resource |
| [aws_iam_role.flow](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.flow](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_internet_gateway.main](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/internet_gateway) | resource |
| [aws_route.public_internet](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route) | resource |
| [aws_route_table.public](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route_table) | resource |
| [aws_route_table_association.public](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route_table_association) | resource |
| [aws_security_group.alb](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_security_group.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_subnet.public](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/subnet) | resource |
| [aws_vpc.main](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc) | resource |
| [aws_vpc_security_group_egress_rule.alb_to_app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_egress_rule) | resource |
| [aws_vpc_security_group_egress_rule.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_egress_rule) | resource |
| [aws_vpc_security_group_ingress_rule.alb](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [aws_vpc_security_group_ingress_rule.app_from_alb](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [aws_availability_zones.available](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/availability_zones) | data source |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| project | Naming prefix, e.g. platform-stack-dev. | `string` | n/a | yes |
| public\_subnets | Subnet key => CIDR. An ALB needs at least two, in different AZs. | `map(string)` | n/a | yes |
| vpc\_cidr | CIDR for the VPC. | `string` | n/a | yes |
| alb\_ingress\_cidrs | IPv4 CIDRs allowed to reach the ALB. Narrow this (e.g. to your own IP/32) for a private dev environment. | `set(string)` | <pre>[<br/>  "0.0.0.0/0"<br/>]</pre> | no |
| app\_egress\_tcp\_ports | Outbound TCP ports tasks may use. 443 covers ECR, CloudWatch Logs and Secrets Manager. | `set(number)` | <pre>[<br/>  443<br/>]</pre> | no |
| app\_ports | Container ports the ALB may reach on the app security group. One rule per port. | `set(number)` | `[]` | no |
| enable\_https | Also open port 443 on the ALB security group. | `bool` | `false` | no |
| flow\_log\_retention\_days | Days to keep VPC flow logs in CloudWatch. 0 disables flow logs. | `number` | `0` | no |
| permissions\_boundary\_arn | IAM permissions boundary attached to the flow-log role. Required by the CI apply role. | `string` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| alb\_security\_group\_id | Security group for the load balancer. |
| app\_security\_group\_id | Security group for ECS tasks. |
| public\_subnet\_ids | IDs of the public subnets, one per AZ. |
| vpc\_id | ID of the VPC. |
<!-- END_TF_DOCS -->
