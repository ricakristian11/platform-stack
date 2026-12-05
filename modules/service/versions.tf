terraform {
  required_version = ">= 1.11" # ephemeral resources (1.10) and write-only arguments (1.11)

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.75"
    }
    random = {
      source  = "hashicorp/random"
      version = ">= 3.7"
    }
  }
}
