# GitHub Actions proves who it is with a short-lived signed token (OIDC).
# AWS trusts tokens from this issuer; each role below then decides which
# repository, branch or environment it accepts. No access keys exist anywhere.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}
