# Generated secrets never touch Terraform state or plan files:
#   - the value is an ephemeral resource (exists only during the run),
#   - it is handed to Secrets Manager through a write-only argument,
#   - the container receives it at start-up via `secrets`/valueFrom.
# sensitive = true would only hide the value in CLI output; it would still be
# in state, and anyone who can read state could read it.

ephemeral "random_password" "generated" {
  for_each = var.generated_secrets

  length  = 32
  special = false
}

resource "aws_secretsmanager_secret" "generated" {
  for_each = var.generated_secrets

  name                    = "${var.project}/${var.name}/${each.key}"
  description             = "Generated for ${local.full_name}. Rotate by bumping secret_version."
  recovery_window_in_days = var.secret_recovery_days
}

resource "aws_secretsmanager_secret_version" "generated" {
  for_each = var.generated_secrets

  secret_id                = aws_secretsmanager_secret.generated[each.key].id
  secret_string_wo         = ephemeral.random_password.generated[each.key].result
  secret_string_wo_version = var.secret_version # a new value is sent only when this changes
}
