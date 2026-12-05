# 0003. CI identity lives in a human-applied bootstrap layer

**Status:** Accepted

## Context

In v0.2 the GitHub OIDC provider and the CI role were defined in the same
Terraform root as the application stack. A destroy run from CI therefore
included, in its plan, the role CI was using to run it. On 2026-09-16 that
is exactly what happened: the role was deleted part-way through and the
rest of the run failed without credentials
([postmortem](../postmortems/2026-09-16-ci-destroy-removed-own-identity.md)).

More generally: whatever CI can change, a compromised or mistaken CI run can
change. That set should not include CI's own permissions.

## Decision

A separate root, `bootstrap/`, owns everything that defines or outlives the
environments:

- the state bucket,
- the GitHub OIDC provider,
- the CI roles and the permissions boundary,
- the image repositories,
- the budget.

It is applied only by a person with administrator credentials. CI cannot
write its state key, and the apply role is explicitly denied every IAM
action on these resources.

## Consequences

- Changing what CI may do is a deliberate, local act with a reviewed diff.
- Destroying an environment can no longer destroy CI, the state bucket or
  the images.
- One more thing to apply by hand, and it needs credentials on a laptop.
  Those should be short-lived (see SECURITY.md).

## Alternatives considered

- **`prevent_destroy` on the role, same root.** Stops a destroy, but leaves
  CI able to edit its own policy.
- **Create the role by hand in the console.** No drift detection, no review,
  no tests.
