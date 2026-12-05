# A CI destroy removed CI's own identity

**Date:** 2026-09-15/16 · **Severity:** low (learning environment, no users) · **Status:** resolved

## Summary

A `destroy` workflow run was started to tear the stack down. The stack's
Terraform root also defined the IAM role that GitHub Actions was using to
run that destroy. Terraform deleted the role part-way through; every AWS
call after that failed, the run died holding the state lock, and the
half-destroyed stack had to be cleaned up by hand from a laptop.

## Impact

- The CI role and its policy attachment were deleted. CI could not reach
  AWS until the role was recreated.
- The destroy stopped part-way, leaving some resources running and the state
  lock held.
- Manual recovery from a laptop. No user impact; no data lost.

## Timeline (US Eastern; approximate, reconstructed from memory and commit history)

- **Sep 15, 22:38–23:45.** v0.2 lands: CI with OIDC, a single CI role with
  `AdministratorAccess`, defined in `oidc.tf` in the same root as the stack.
- **Sep 15, late evening.** The `destroy` workflow is run from the Actions tab.
- **During that run.** It fails with authentication errors: Terraform has
  deleted the role it was running as. The state lock is left in place.
- **Recovery.** `terraform force-unlock` from the laptop, a refresh-only
  apply to bring state back in line with what actually remained, then a
  local `terraform destroy` with administrator credentials.
- **Sep 16, 00:03.** `oidc.tf` is removed from the stack and moved to a
  separate bootstrap configuration
  ([1fb26ba](https://github.com/ricakristian11/platform-stack/commit/1fb26ba)).

## Root cause

The identity CI ran as was a resource in the plan CI was executing. A
destroy plan orders resources by dependency, and nothing depends on the role
from Terraform's point of view, so it was free to delete it early.

## Contributing factors

- **One role for everything.** The same role planned, applied and destroyed,
  so the destroy job necessarily held the power to delete IAM roles.
- **`AdministratorAccess`.** Nothing stopped the role from deleting itself.
- **No separation of layers.** State bucket aside, everything lived in one
  root, so "destroy the stack" meant "destroy everything, including the
  means of destroying it".

## What went well

- State was remote and versioned, so nothing was lost when the run died.
- The cause was obvious from the error and fixed the same night.

## What went poorly

- The fix that night moved the role to a directory on a laptop, with local
  state and no review: safer, but invisible and unrepeatable.
- The push that carried the fix triggered an automatic apply. See the
  [next postmortem](2026-10-20-idle-stack-and-alert-fatigue.md).

## Action items

| Action | Done in |
|---|---|
| CI identity lives in a layer CI cannot change | [`bootstrap/`](../../bootstrap), [ADR-0003](../adr/0003-bootstrap-layer.md) |
| That layer is in the repository, reviewed, with remote state | [`bootstrap/backend.tf`](../../bootstrap/backend.tf) |
| CI is explicitly denied any IAM action on its own roles | `NeverTouchCiIdentity` in [`bootstrap/ci-roles.tf`](../../bootstrap/ci-roles.tf) |
| Split the single role; drop `AdministratorAccess` | [ADR-0004](../adr/0004-ci-roles.md) |
| A test fails if the deny or the split is removed | [`bootstrap/tests`](../../bootstrap/tests/bootstrap.tftest.hcl) |
| A runbook for a stuck lock and for unsaved state | [lock](../runbooks/terraform-state-lock-stuck.md), [errored state](../runbooks/terraform-errored-tfstate.md) |

## Lessons

- Ask of any automation: *can it delete the thing that makes it work?*
- Being careful is not a control. The deny is.
