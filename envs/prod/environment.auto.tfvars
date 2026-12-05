# What prod runs and how. Committed on purpose: changing an environment is a
# pull request, and the deploy itself needs a reviewer. This file is public,
# so never put secret values in it.
#
# Promote a version by copying the image_tag that has been running in dev.

services = {
  hbsvc = {
    image_tag     = "1.2.0"
    priority      = 100
    path_patterns = ["/*"]

    environment       = { LOG_LEVEL = "info" }
    generated_secrets = ["API_TOKEN"]

    # One task keeps the demo cheap. Something you rely on should run at
    # least 2 so it survives the loss of an Availability Zone; the plan
    # prints a warning until it does (checks.tf).
    desired_count = 1
  }
}

# Other settings for this environment (see variables.tf for all of them):
#
# certificate_domain  = "app.example.com"   # serve HTTPS with this ACM certificate
# deletion_protection = true                # the load balancer cannot be deleted
# secret_version      = 2                   # rotate every generated secret
