# service

One container behind the shared load balancer: target group, listener rule,
task definition, ECS service, log group, two IAM roles and, optionally,
generated secrets.

Secure by default:

- root filesystem read-only, all Linux capabilities dropped, ECS Exec off;
- both roles carry the permissions boundary you pass in;
- `generated_secrets` are created with an ephemeral resource and a write-only
  argument, so their values are never in Terraform state or plan files; the
  container reads them from Secrets Manager at start-up;
- a deployment that does not become healthy is rolled back, and `apply` fails
  instead of reporting success;
- an invalid Fargate CPU/memory pair fails at plan time with the valid options
  in the error message.

```hcl
module "service" {
  source = "../../modules/service"

  project = "platform-stack-dev"
  name    = "api"
  image   = "123456789012.dkr.ecr.us-east-1.amazonaws.com/platform-stack/api@sha256:..."

  cluster_arn        = module.cluster.cluster_arn
  vpc_id             = module.network.vpc_id
  subnet_ids         = module.network.public_subnet_ids
  security_group_ids = [module.network.app_security_group_id]

  listener_arn  = module.cluster.listener_arn
  priority      = 100
  path_patterns = ["/api/*"]

  generated_secrets        = ["API_TOKEN"]
  permissions_boundary_arn = "arn:aws:iam::123456789012:policy/platform-stack-task-boundary"
}
```

If both `host_headers` and `path_patterns` are set, a request must match both.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.11 |
| aws | >= 6.75 |
| random | >= 3.7 |

## Providers

| Name | Version |
| ---- | ------- |
| aws | >= 6.75 |

## Resources

| Name | Type |
| ---- | ---- |
| [aws_cloudwatch_log_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_ecs_service.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ecs_service) | resource |
| [aws_ecs_task_definition.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ecs_task_definition) | resource |
| [aws_iam_role.execution](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role.task](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.execution_secrets](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_iam_role_policy.task](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_iam_role_policy_attachment.execution](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_lb_listener_rule.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lb_listener_rule) | resource |
| [aws_lb_target_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lb_target_group) | resource |
| [aws_secretsmanager_secret.generated](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/secretsmanager_secret) | resource |
| [aws_secretsmanager_secret_version.generated](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/secretsmanager_secret_version) | resource |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| cluster\_arn | ECS cluster to run in. | `string` | n/a | yes |
| image | Full image reference. Prefer a digest (repo@sha256:...) over a tag. | `string` | n/a | yes |
| listener\_arn | Load balancer listener to attach the routing rule to. | `string` | n/a | yes |
| name | Service name. Used for the container, task family, log group and secrets. | `string` | n/a | yes |
| priority | Listener rule priority. Lower wins. Must be unique per listener. | `number` | n/a | yes |
| project | Naming prefix, e.g. platform-stack-dev. | `string` | n/a | yes |
| security\_group\_ids | Security groups for the tasks. | `list(string)` | n/a | yes |
| subnet\_ids | Subnets for the tasks. | `list(string)` | n/a | yes |
| vpc\_id | VPC for the target group. | `string` | n/a | yes |
| assign\_public\_ip | Give tasks a public IP. Required in public subnets without a NAT gateway. | `bool` | `true` | no |
| cpu | Task CPU units (1024 = 1 vCPU). | `number` | `256` | no |
| cpu\_architecture | X86\_64 or ARM64. Must match the image. | `string` | `"X86_64"` | no |
| deregistration\_delay | Seconds the load balancer waits for in-flight requests before removing a task. | `number` | `30` | no |
| desired\_count | Number of tasks. | `number` | `1` | no |
| environment | Plain environment variables. Never put secrets here: they end up in state and in the task definition. | `map(string)` | `{}` | no |
| external\_secrets | Environment variable name => ARN of a Secrets Manager secret you manage yourself. | `map(string)` | `{}` | no |
| generated\_secrets | Environment variable names to fill with a generated 32-character secret. Values are created in Secrets Manager and never written to Terraform state. | `set(string)` | `[]` | no |
| health\_check\_path | Path the load balancer polls. Must return 200. | `string` | `"/health"` | no |
| host\_headers | Hostnames routed to this service, e.g. ["api.example.com"]. | `list(string)` | `[]` | no |
| log\_retention\_days | Days to keep container logs. | `number` | `14` | no |
| memory | Task memory in MiB. Must be a valid Fargate pairing with cpu. | `number` | `512` | no |
| path\_patterns | Paths routed to this service, e.g. ["/api/*"]. | `list(string)` | `[]` | no |
| permissions\_boundary\_arn | IAM permissions boundary for both task roles. The CI apply role can only create roles that carry it. | `string` | `null` | no |
| port | Port the container listens on. | `number` | `8080` | no |
| readonly\_root\_filesystem | Mount the container's root filesystem read-only. | `bool` | `true` | no |
| secret\_recovery\_days | Days Secrets Manager keeps a deleted secret. 0 deletes immediately, which lets a destroyed environment be re-created right away. | `number` | `7` | no |
| secret\_version | Bump this to rotate every generated secret on the next apply. | `number` | `1` | no |
| task\_policy\_json | Optional IAM policy (JSON) for the application's own AWS calls. Capped by the permissions boundary. | `string` | `null` | no |
| wait\_for\_steady\_state | Make apply wait until the deployment is healthy, and fail if it is not. | `bool` | `true` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| log\_group\_name | CloudWatch log group for the container. |
| secret\_arns | Environment variable name => secret ARN. ARNs only; values are never in state. |
| service\_name | Name of the ECS service. |
| target\_group\_arn | ARN of the service's target group. |
| task\_definition\_arn | ARN of the active task definition revision. |
| task\_role\_arn | Role the application assumes. |
<!-- END_TF_DOCS -->
