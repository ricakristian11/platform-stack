# Bucket and region are supplied at init time (see the Makefile), so no
# account ID lives in this repository.
terraform {
  backend "s3" {
    key          = "platform-stack/prod/terraform.tfstate"
    encrypt      = true
    use_lockfile = true # S3-native locking; no DynamoDB table
  }
}
