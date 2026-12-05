# Runbooks

What to do when something breaks. Each one is: what you see, how to find the
cause, how to fix it, how to check the fix.

Commands assume `us-east-1`, the AWS CLI with your own credentials, and the
repository root as the working directory. `ENV` is `dev` or `prod`.

| You see | Runbook |
|---|---|
| The `deploy` workflow failed | [deploy-failed.md](deploy-failed.md) |
| The site answers 503, 404, or not at all | [site-errors.md](site-errors.md) |
| `Not authorized to perform sts:AssumeRoleWithWebIdentity` | [oidc-assumerole-denied.md](oidc-assumerole-denied.md) |
| `AccessDenied` / `UnauthorizedOperation` in a plan or apply | [ci-access-denied.md](ci-access-denied.md) |
| `Error acquiring the state lock` | [terraform-state-lock-stuck.md](terraform-state-lock-stuck.md) |
| `Failed to save state` / `errored.tfstate` | [terraform-errored-tfstate.md](terraform-errored-tfstate.md) |
| An issue titled "Drift: … differs from main" | [drift-issue-open.md](drift-issue-open.md) |
| Rotating, restoring or re-creating a secret | [secrets.md](secrets.md) |
| You think CI's access has been abused | [ci-credentials-compromised.md](ci-credentials-compromised.md) |
