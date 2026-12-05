# CI gets AccessDenied

```
Error: creating ... AccessDenied: User: arn:aws:sts::<account>:assumed-role/platform-stack-github-apply/...
is not authorized to perform: <service>:<Action> on resource: <arn> ...
```

The role's identity was accepted; the **permissions policy** does not allow
this call. The apply role lists its actions one by one
([ADR-0004](../adr/0004-ci-roles.md)), so this is expected the first time the
stack uses something new. Read the message: it names the action, the
resource, and often the reason.

## 1. Decide whether it should be allowed

| The message says | Meaning | Should you allow it? |
|---|---|---|
| `because no identity-based policy allows` | the action is not in the list | Usually yes, if the resource is one this stack manages |
| `with an explicit deny` | it hit `NeverTouchCiIdentity` or `NeverChangeABoundary` | No. CI is trying to change its own identity or a boundary. Find out why. |
| `iam:CreateRole` / `PutRolePolicy` / `AttachRolePolicy` denied | the role being created has no permissions boundary, or attaches a policy other than the ECS execution policy | No. Pass `permissions_boundary_arn` to the module; put app permissions in `task_policy_json` |
| `iam:PassRole` denied | a role is being passed to a service other than ECS tasks or VPC flow logs | Only if the new service is intended; add it to the `PassedToService` list |
| the region is not `us-east-1` | the region fence | No, unless you are moving regions |
| the resource is not named `platform-stack-*` | the naming fence | Rename the resource so it is |
| `...is not authorized ... because no permissions boundary allows` | a *task* was denied by the boundary | Extend `boundary_policy` deliberately |

The plan role (`platform-stack-github-plan`) should only ever need
`Describe*`, `Get*` or `List*`. If a plan asks for anything else, something
is wrong with the configuration, not the role.

## 2. Add the action

In `bootstrap/ci-roles.tf`, add the action to the narrowest statement that
fits (`read_statements` for the plan role and for refreshes, otherwise the
matching entry in `write_statements`). Keep the lists sorted.

```bash
terraform -chdir=bootstrap test     # the guard-rail tests must still pass
make bootstrap-plan                 # expect a change to one policy only
make bootstrap-apply
```

Open a pull request with the change so the reason is recorded.

## 3. Check without deploying

```bash
aws iam simulate-principal-policy \
  --policy-source-arn "$(terraform -chdir=bootstrap output -raw apply_role_arn)" \
  --action-names <service>:<Action> --resource-arns <arn> \
  --context-entries ContextKeyName=aws:RequestedRegion,ContextKeyValues=us-east-1,ContextKeyType=string \
  --query 'EvaluationResults[].[EvalActionName,EvalDecision]' --output table
```

`allowed`, `implicitDeny` (nothing allows it) or `explicitDeny` (a deny
matched). Statements with a region condition report `implicitDeny` unless you
pass the region as above.

## Verify

Re-run the failed job. If an apply stopped half-way, the next plan simply
shows what is left to do.
