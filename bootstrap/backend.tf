# The bucket name is account-specific, so it is supplied at init time:
#   terraform init -backend-config="bucket=tfstate-<account-id>-<region>" \
#                  -backend-config="region=<region>"
# (`make bootstrap-init` does this for you.)
#
# First run in a brand-new account: this bucket does not exist yet. See
# bootstrap/README.md for the one-time local-state start.
terraform {
  backend "s3" {
    key          = "bootstrap/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}
