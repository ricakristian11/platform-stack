# Terraform could not save state

```
Error: Failed to save state
...
Error: Failed to persist state to backend
The error shown above has prevented Terraform from writing the updated state to
the configured backend. To allow for recovery, the state has been written to the
file "errored.tfstate" in the current working directory.
```

Terraform changed real infrastructure and then could not record it.
`errored.tfstate` is the only complete record of what it did. **Do not run
another apply until it has been pushed**, or Terraform will try to create
everything in it a second time.

## In CI

The `deploy` workflow copies the file to the private state bucket (a
workflow artifact on a public repository would be public) and prints its key:

```
platform-stack/<env>/errored-<run id>.tfstate
```

Recover from your machine:

```bash
BUCKET=tfstate-$(aws sts get-caller-identity --query Account --output text)-us-east-1
aws s3 cp "s3://$BUCKET/platform-stack/$ENV/errored-<run id>.tfstate" errored.tfstate

make init ENV=$ENV
terraform -chdir=envs/$ENV state push "$PWD/errored.tfstate"
```

## Locally

The file is in the directory you ran from:

```bash
terraform -chdir=envs/$ENV state push errored.tfstate
```

## If the push is refused

- **"serial is not greater" / lineage mismatch:** someone else wrote state in
  the meantime. Do not force it. Compare first:
  `terraform -chdir=envs/$ENV state pull > current.tfstate`, then diff the
  resource lists of the two files. Push with `-force` only if the errored
  file is the more complete one.
- **Lock held:** see [terraform-state-lock-stuck.md](terraform-state-lock-stuck.md).
- **AccessDenied:** the original failure may have been expired credentials
  (role sessions last an hour). Use fresh ones.

## Verify

```bash
make plan ENV=$ENV      # no surprise "create" for things that exist
rm errored.tfstate
aws s3 rm "s3://$BUCKET/platform-stack/$ENV/errored-<run id>.tfstate"
```

## If the file is gone

The bucket is versioned, so earlier states exist:

```bash
aws s3api list-object-versions --bucket "$BUCKET" \
  --prefix "platform-stack/$ENV/terraform.tfstate" \
  --query 'Versions[0:5].[VersionId,LastModified,Size]' --output table
```

Restore the last good one, then bring the resources Terraform does not know
about back under management with `import` blocks. Destroying them by hand and
re-applying is the fallback for dev.
