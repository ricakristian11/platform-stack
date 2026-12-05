# What dev runs and how. Committed on purpose: changing an environment is a
# pull request. This file is public, so never put secret values in it.
#
# To ship a new version: publish the image (the `image` workflow), then change
# image_tag here. The plan resolves the tag to a digest and fails if the image
# does not exist.

services = {
  hbsvc = {
    image_tag     = "1.2.0"
    priority      = 100
    path_patterns = ["/*"]

    environment       = { LOG_LEVEL = "debug" }
    generated_secrets = ["API_TOKEN"]
  }

  # A second project behind the same load balancer costs one more Fargate
  # task, not another load balancer. Add its repository to
  # bootstrap/terraform.tfvars (ecr_repositories) first.
  #
  # notes = {
  #   image_tag     = "0.1.0"
  #   priority      = 90             # lower wins: /notes/* is matched before /*
  #   path_patterns = ["/notes/*"]
  #   # host_headers = ["notes.example.com"]   # or route by hostname instead
  #   port          = 3000
  # }
}

# Other settings for this environment (see variables.tf for all of them):
#
# certificate_domain = "dev.example.com"    # serve HTTPS with this ACM certificate
# alb_ingress_cidrs  = ["203.0.113.7/32"]   # only this address may reach dev
# secret_version     = 2                    # rotate every generated secret
