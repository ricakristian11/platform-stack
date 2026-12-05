# 0006. A directory per environment; prod pins releases

**Status:** Accepted

## Context

One root meant one state file and one blast radius: every plan touched
everything, and there was no way to try a change somewhere before it
reached the only environment.

## Decision

- `envs/dev` and `envs/prod` are separate roots with separate state keys,
  VPCs (non-overlapping CIDRs) and name prefixes. They are deliberately
  thin: a backend, module calls and values. Logic lives in `modules/`.
- What differs between them is visible in a diff of the two directories:
  values, and prod's advisory `check` blocks.
- dev tracks `main`. After the first release, prod sources the modules from
  a git tag (`?ref=v1.0.0`), so a module change reaches prod only when that
  ref is changed in a pull request.

## Consequences

- A mistake in dev cannot corrupt prod's state, and CI credentials for one
  environment are requested per job.
- Some duplication: the two `main.tf` files are nearly identical. That is
  the price of each environment being readable on its own.
- Both environments share one AWS account, so the separation is by naming,
  state and network, not by an account boundary. See "Limits" in the README.

## Alternatives considered

- **CLI workspaces.** One configuration and one backend for all
  environments: prod cannot pin a different module version, and
  `terraform workspace select` is one typo from applying to the wrong place.
- **One root with an `environment` variable and `-var-file`.** Same
  single-version problem, plus the wrong var file is easy to pass.
- **Terragrunt or Stacks.** Remove the duplication at the cost of another
  tool. Not justified for two environments.
