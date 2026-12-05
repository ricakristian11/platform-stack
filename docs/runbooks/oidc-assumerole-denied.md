# A job cannot assume its role

```
Could not assume role with OIDC: Not authorized to perform sts:AssumeRoleWithWebIdentity
```

This is the **trust policy** refusing the job's identity. It has nothing to
do with what the role is allowed to do, so adding permissions will not help.

## 1. See what the job presented

Run the `oidc-debug` workflow from the same branch and compare its `sub`
with what the roles accept:

```bash
gh workflow run oidc-debug.yml
terraform -chdir=bootstrap output trusted_subjects     # after `make bootstrap-init`
```

The subject must equal one of the listed values exactly.

## 2. Match the cause

| The job's `sub` ends with | Role it tried | Why it was refused |
|---|---|---|
| `:ref:refs/heads/<branch>` (not main) | plan or push | Those roles trust `main` and pull requests only. Expected for a `workflow_dispatch` run on a branch. |
| `:ref:refs/heads/main` | apply | The apply role trusts environment jobs only. The job needs `environment: dev` or `production`. |
| `:pull_request` | apply or push | By design: pull requests can only plan. |
| `:environment:<name>` | plan or push | A job with an environment presents the environment instead of the branch. Plan and push jobs must not set one. |
| `:environment:<other>` | apply | Only `dev` and `production` are trusted. Add the environment to `deploy_environments` in bootstrap if it is intended. |
| a different `repo:` prefix | any | `github_sub_prefix` in `bootstrap/terraform.tfvars` does not match this repository. This also happens after renaming or transferring the repository (the name part changes; the numeric IDs do not). |

## 3. Fix

- Wrong place to run from: run it from `main`, or through the `deploy` workflow.
- Prefix changed: update `github_sub_prefix`, then `make bootstrap-apply`.
- The secret holds the wrong ARN: `make gh-secrets`.

## Related errors

- `No OpenIDConnect provider found in your account for https://token.actions.githubusercontent.com`:
  the bootstrap layer has not been applied in this account.
- `Credentials could not be loaded` with nothing else: the job is missing
  `permissions: id-token: write`.
- The `production` job is "waiting" or was rejected before any of this: that
  is GitHub's environment protection, not AWS. Approve it, or check the
  environment's deployment branch rule.

## Verify

Re-run the failed job. The first step of `terraform-init` prints no error and
the job continues to `terraform init`.
