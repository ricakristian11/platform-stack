# The state lock is stuck

```
Error: Error acquiring the state lock
Lock Info:
  ID:        6f2a...
  Path:      tfstate-.../platform-stack/dev/terraform.tfstate
  Operation: OperationTypeApply
  Who:       runner@...
  Created:   2026-...
```

Terraform holds a lock while it reads or changes state. The lock is an
object next to the state file (`terraform.tfstate.tflock`). If a run is
killed, the lock stays.

## 1. Make sure nothing is running

**Removing the lock under a live apply can corrupt state.** Check first:

```bash
gh run list --status in_progress
gh run list --status queued
```

Look at `Created` and `Who` in the error. A lock from minutes ago with a
workflow still running is not stuck: wait. CI waits up to three minutes for a
lock before failing, so a short overlap resolves itself.

## 2. Remove it

Use the ID from the error:

```bash
make init ENV=$ENV
terraform -chdir=envs/$ENV force-unlock <ID>
```

If Terraform cannot (for example the ID is unknown), look at and remove the
object directly:

```bash
BUCKET=tfstate-$(aws sts get-caller-identity --query Account --output text)-us-east-1
aws s3 cp "s3://$BUCKET/platform-stack/$ENV/terraform.tfstate.tflock" -      # who and when
aws s3 rm "s3://$BUCKET/platform-stack/$ENV/terraform.tfstate.tflock"
```

## 3. Check the state is whole

The run that died may have changed real infrastructure without recording it.

```bash
make plan ENV=$ENV
```

- "No changes", or only what you expect: done.
- Terraform wants to create things that already exist: the run died between
  creating and recording them. See
  [terraform-errored-tfstate.md](terraform-errored-tfstate.md).

## Prevent

Do not cancel a running `deploy` or `ttl-dev` job. Their concurrency settings
already stop a second run from starting on the same environment.
