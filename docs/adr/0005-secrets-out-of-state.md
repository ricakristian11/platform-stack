# 0005. Secrets never enter state; CI cannot read them

**Status:** Accepted

## Context

Marking a value `sensitive` only hides it in command output. It is still
written to Terraform state in plain text, and state is read by every plan,
including plans run for pull requests. A secret in state is a secret
readable by anything that can read state.

## Decision

Application secrets are generated and delivered without ever being stored
by Terraform:

1. `ephemeral "random_password"` produces the value. Ephemeral resources
   exist only during a run and are never written to state or plan files.
2. `aws_secretsmanager_secret_version` receives it through
   `secret_string_wo`, a write-only argument, which is likewise never stored.
   `secret_string_wo_version` is stored, and is the rotation switch: a new
   value is sent only when that number changes.
3. The task definition references the secret by ARN (`secrets` /
   `valueFrom`). ECS fetches the value when the task starts, using the
   execution role, which may read that service's secrets and no others.

No CI role is granted `secretsmanager:GetSecretValue`. With a write-only
argument the AWS provider refreshes the resource from version metadata, so
neither plan nor apply needs it.

## Consequences

- State, plan files and CI logs contain ARNs, never values. The README's
  setup ends by proving it (`state pull | grep`).
- Rotation is a reviewed change: bump `secret_version`, deploy.
- Terraform cannot detect that someone changed a secret's value by hand,
  because it never knows the value.
- Needs Terraform 1.11 or newer.
- Secrets you manage yourself (an API key from a vendor) are created
  outside Terraform and passed by ARN (`external_secrets`).

## Alternatives considered

- **`random_password` resource + `sensitive`.** The value sits in state.
- **Secrets as plain environment variables in the task definition.** Visible
  in the ECS console, in state, and to anyone who can describe the task.
- **SSM Parameter Store SecureString.** Free, and supported by the same
  mechanism; Secrets Manager was chosen for built-in rotation support later.
