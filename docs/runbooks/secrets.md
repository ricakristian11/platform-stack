# Secrets: rotate, restore, re-create

Generated secrets are named `platform-stack-<env>/<service>/<NAME>`. Their
values exist only in Secrets Manager: not in state, plans, logs or the
repository ([ADR-0005](../adr/0005-secrets-out-of-state.md)). CI cannot read
them; you can, with your own credentials.

## Read a value

```bash
aws secretsmanager get-secret-value \
  --secret-id platform-stack-$ENV/hbsvc/API_TOKEN --query SecretString --output text
```

Avoid leaving it in your shell history or a variable: `unset` it when done.

## Rotate

1. In `envs/$ENV/environment.auto.tfvars`, raise `secret_version` by one.
2. Pull request. The plan shows each `aws_secretsmanager_secret_version`
   changing its `secret_string_wo_version`.
3. Merge and run `deploy`.

Terraform writes a new random value to every generated secret in the
environment. ECS only reads secrets when a task starts, so restart the
services to pick it up:

```bash
aws ecs update-service --cluster platform-stack-$ENV-cluster --service hbsvc --force-new-deployment \
  --query 'service.deployments[0].rolloutState'
```

Anything outside the platform that held the old value (a client, a webhook)
must be given the new one.

Rotate immediately if a value was pasted somewhere it should not be, or
after [a suspected compromise](ci-credentials-compromised.md).

## A deploy fails: "scheduled for deletion"

```
InvalidRequestException: You can't create this secret because a secret with this name is already scheduled for deletion.
```

prod keeps deleted secrets for 7 days. If the environment or a service was
destroyed and is being re-created inside that window, either:

```bash
# bring it back (keeps the old value), then deploy again
aws secretsmanager restore-secret --secret-id platform-stack-prod/hbsvc/API_TOKEN

# or remove it for good, then deploy again
aws secretsmanager delete-secret --secret-id platform-stack-prod/hbsvc/API_TOKEN \
  --force-delete-without-recovery
```

After a restore, Terraform will report that the secret already exists.
Import it: add an `import` block for
`module.service["hbsvc"].aws_secretsmanager_secret.generated["API_TOKEN"]`
with the secret's ARN as `id`, deploy, then remove the block.

dev deletes secrets immediately, so the nightly destroy never blocks the
next deploy.

## A task fails: "unable to pull secrets"

`ResourceInitializationError: unable to pull secrets or registry auth`:
the execution role could not read a secret when the task started.

- The secret has no value: a `aws_secretsmanager_secret` exists without a
  version. Run `deploy` again.
- The secret is scheduled for deletion: see above.
- The task has no route to Secrets Manager: it needs a public IP and outbound
  443 (`modules/network`).

## Secrets you bring yourself

For a value Terraform should not generate (a vendor API key):

```bash
aws secretsmanager create-secret --name platform-stack-$ENV/hbsvc/VENDOR_KEY --secret-string '...'
```

The name must start with `platform-stack-` or the task's permissions boundary
will refuse it. Then reference it by name in the manifest:

```hcl
hbsvc = {
  # ...
  external_secrets = { VENDOR_KEY = "platform-stack-dev/hbsvc/VENDOR_KEY" }
}
```

The container receives it as the environment variable `VENDOR_KEY`. Its
value and rotation are yours to manage, and a nightly destroy of dev does
not delete it.
