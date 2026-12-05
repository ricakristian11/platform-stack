# The deploy workflow failed

Find the failing step in the run, then match it below.

## The plan fails: `ImageNotFoundException` / "couldn't find resource" on `data.aws_ecr_image`

The tag in `envs/<env>/environment.auto.tfvars` has not been published.

```bash
aws ecr describe-images --repository-name platform-stack/hbsvc \
  --query 'sort_by(imageDetails,&imagePushedAt)[].imageTags[]' --output text
```

Fix: run the `image` workflow (or `make image`), or point `image_tag` at a
tag that exists. This check exists so that a deploy cannot "succeed" with
tasks that will never start.

## The plan fails: "Invalid Fargate size"

The error lists the memory values that are valid for the chosen CPU. Fix the
service's `cpu`/`memory` in the manifest.

## The apply job stops: "The plan changed between review and apply"

Something moved between the plan you were shown and the apply: a merge to
`main`, a manual change, or another deploy. Nothing was applied. Run the
workflow again and review the new plan.

## The apply fails on `aws_ecs_service` after several minutes

The new tasks never became healthy. The circuit breaker rolled the service
back (on a first deploy there is nothing to roll back to, so it has no
running tasks).

```bash
CLUSTER=platform-stack-$ENV-cluster
SERVICE=hbsvc

# 1. What does ECS say?
aws ecs describe-services --cluster $CLUSTER --services $SERVICE \
  --query 'services[0].events[0:8].message' --output text | tr '\t' '\n'

# 2. Why did the last task stop?
TASK=$(aws ecs list-tasks --cluster $CLUSTER --service-name $SERVICE --desired-status STOPPED \
  --query 'taskArns[0]' --output text)
aws ecs describe-tasks --cluster $CLUSTER --tasks $TASK \
  --query 'tasks[0].{reason:stoppedReason,container:containers[0].reason,exit:containers[0].exitCode}'

# 3. What did the application log?
aws logs tail /ecs/platform-stack-$ENV/$SERVICE --since 30m
```

| Stopped reason | Meaning | Fix |
|---|---|---|
| `CannotPullContainerError` | The task could not fetch the image | Check the task has a public IP and outbound 443 (`modules/network`), and that the image architecture matches `cpu_architecture` |
| `ResourceInitializationError: unable to pull secrets` | The execution role could not read a secret | The secret has no value yet, or is scheduled for deletion: see [secrets.md](secrets.md) |
| `Task failed ELB health checks` | The app started but did not answer `200` on the health path in time | Check `port` and `health_check_path` in the manifest match the app; read the logs |
| `Essential container in task exited` with an exit code | The app crashed | Read the logs. If it failed writing to disk: the root filesystem is read-only by default. Set `readonly_root_filesystem = false` for that service in the manifest if the image really needs to write |
| `OutOfMemoryError` | The container exceeded its memory | Raise `memory` (a valid Fargate value for the CPU) |

Fix the cause, merge, and deploy again.

## The apply fails with `AccessDenied`

See [ci-access-denied.md](ci-access-denied.md).

## The apply fails with "Failed to save state"

Stop. See [terraform-errored-tfstate.md](terraform-errored-tfstate.md).

## Verify

```bash
make output ENV=$ENV
curl -s "$(terraform -chdir=envs/$ENV output -raw url)/health"
```
