# Advisory checks. A failed check prints a warning on every plan and apply but
# never blocks: these are accepted risks kept visible, not errors.

check "prod_serves_https" {
  assert {
    condition     = var.certificate_domain != null
    error_message = "prod is serving plain HTTP. Set certificate_domain once you have an ACM certificate (README: HTTPS with your own domain)."
  }
}

check "prod_services_are_redundant" {
  assert {
    condition     = alltrue([for s in var.services : s.desired_count >= 2])
    error_message = "At least one prod service runs a single task, so losing its Availability Zone takes it down. Set desired_count to 2 or more for anything you rely on."
  }
}
