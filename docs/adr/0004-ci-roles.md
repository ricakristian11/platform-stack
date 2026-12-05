# 0004. Three CI roles, exact trust, a permissions boundary and an explicit deny

**Status:** Accepted

## Context

One role did everything in v0.2: plans on pull requests, applies, destroys
and drift checks. Any workflow run, on any branch, held full write access
for its whole duration. Its trust policy used a wildcard on the repository
owner, which matches every repository that owner has.

## Decision

**Three roles, split by where they can be assumed from and what they can do.**

| Role | Trusts (exact token subjects) | Permissions |
|---|---|---|
| plan | `…:pull_request`, `…:ref:refs/heads/main` | Describe/Get/List for the services used; read environment state; write only `.tflock` objects |
| apply | `…:environment:dev`, `…:environment:production` | Listed write actions, one region, project-named resources |
| push | `…:ref:refs/heads/main` | Push to `platform-stack/*` image repositories |

**Trust is exact.** `StringEquals` on the full subject, which includes the
repository's immutable numeric IDs, read from a real token by the
`oidc-debug` workflow. The audience is pinned too.

**The environment half lives in GitHub.** `environment:production` in a
token does not say which branch the job came from, so both environments
restrict deployments to `main`, and `production` requires a reviewer.

**A permissions boundary caps what CI can create.** The apply role must be
able to create task roles. Without a limit it could create a role with any
policy and hand it to a task: a privilege escalation path. So:

- `iam:CreateRole`, `PutRolePolicy` and `AttachRolePolicy` are allowed only
  when the role carries `platform-stack-task-boundary`;
- only the AWS-managed ECS execution policy may be attached;
- `iam:PassRole` is limited to ECS tasks and VPC flow logs.

**An explicit deny covers CI's own identity.** The apply role's allow on
`role/platform-stack-*` also matches `platform-stack-github-apply`. A deny
on the CI roles, the project's policies, the OIDC provider and any change to
a role's boundary wins over every allow, now and after future edits.

**Actions are listed, not wildcarded.** The list was built from the API
calls the AWS provider makes for each resource type used here.

## Consequences

- A pull request cannot change anything, and cannot read secret values.
- The first time the stack uses a new kind of resource, the apply role will
  get `AccessDenied` naming the missing action. That is the design working;
  `docs/runbooks/ci-access-denied.md` covers adding it.
- The plan role can read environment state. That is acceptable only because
  state holds no secrets ([0005](0005-secrets-out-of-state.md)).
- `bootstrap/tests` asserts these properties against the rendered policies.

## Alternatives considered

- **AWS-managed `ReadOnlyAccess` for the plan role.** Much shorter, but it
  can read object contents in every bucket and every SSM parameter in the
  account. Too much for a role that runs code from pull requests.
- **Service-wide wildcards for the apply role (`ecs:*`).** Fewer
  `AccessDenied` surprises; rejected because the explicit list is the
  evidence of least privilege.
- **Generate the policy from CloudTrail with IAM Access Analyzer.** A good
  way to check the list against real usage after a few deploys.
