# 0002. S3 state with native locking; bucket name by convention

**Status:** Accepted

## Context

State needs to be remote, versioned and locked. The S3 backend used to need
a DynamoDB table for locking; since Terraform 1.11 it can lock with a
conditional write of a `.tflock` object, and the DynamoDB arguments are
deprecated.

Backend blocks cannot use variables, and the natural bucket name contains
the AWS account ID. Committing it would publish the account ID and make the
repository unusable by anyone else without editing files.

## Decision

- One bucket for every layer, named `tfstate-<account-id>-<region>`, with
  `use_lockfile = true`.
- Backend blocks commit only the state key. The bucket and region are passed
  at `terraform init` time (partial configuration). The Makefile and the CI
  action derive the name from the caller's account, so it is never stored.
- Keys: `bootstrap/terraform.tfstate` and `platform-stack/<env>/terraform.tfstate`.
  The split lets IAM grant CI the environments' keys and nothing else.

The bucket is versioned, encrypted, blocks all public access, denies
non-TLS requests, expires old versions after 90 days (always keeping the
newest 20) and has `prevent_destroy`.

## Consequences

- No DynamoDB table to create, pay for or secure.
- `terraform init` needs two `-backend-config` flags; `make init` hides that.
- State keys name environments, not versions. (An earlier key included
  `v0.1`; changing a key silently starts from empty state.)
- A lock left behind by a killed run is an object that can be inspected and
  removed (`docs/runbooks/terraform-state-lock-stuck.md`).

## Alternatives considered

- **Commit the bucket name.** Simpler to read; leaks the account ID and
  hard-codes one account.
- **HCP Terraform.** Managed state, locking and runs. A good option; not
  chosen because the point here is to show the pieces.
