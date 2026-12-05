# bootstrap

The layer everything else stands on. It holds the things CI must never be
able to change, because they define what CI is:

| File | What it creates |
|---|---|
| `state.tf` | the S3 bucket for all Terraform state (versioned, encrypted, TLS-only, never public, `prevent_destroy`) |
| `oidc.tf` | the trust between AWS and GitHub Actions |
| `ci-roles.tf` | the plan, apply and push roles, and the permissions boundary |
| `ecr.tf` | image repositories (immutable tags, scanned on push) |
| `budget.tf` | a monthly budget with actual and forecast alerts |

**Applied by a human with administrator credentials, never by CI.** The apply
role cannot write this layer's state, and it is explicitly denied any change
to the roles defined here.

## Use

```bash
cp example.tfvars terraform.tfvars    # gitignored; fill it in
make -C .. bootstrap-plan
make -C .. bootstrap-apply
```

Changing a CI role's permissions is a pull request against `ci-roles.tf`
followed by `make bootstrap-apply`. `tests/` asserts the properties that must
not regress (run `terraform test`).

## Starting from nothing

The bucket that stores state does not exist until this layer creates it, so
the first run keeps state locally and then moves it:

```bash
make -C .. bootstrap-create
```

which does:

1. writes `backend_override.tf` (a local backend; override files take
   precedence over `backend.tf`),
2. `terraform init` and `terraform apply`,
3. deletes the override and runs `terraform init -migrate-state`, copying the
   local state into the new bucket.

`-migrate-state` carries the existing state to the new backend.
`-reconfigure` would ignore it and start empty, after which Terraform would
try to create everything a second time.

## Adopting existing resources

If the bucket and the GitHub OIDC provider already exist, import them rather
than creating them: see `adopt.tf.example`.

## Recovering

- **A bad apply:** the bucket is versioned. `aws s3api list-object-versions
  --bucket <bucket> --prefix bootstrap/` shows earlier states.
- **Locked out of CI:** nothing here depends on CI. Fix the role and apply
  again from your machine.
- **`terraform destroy` here fails** on the state bucket by design
  (`prevent_destroy`). Removing this layer for good means emptying the bucket
  and deleting it by hand, last.
