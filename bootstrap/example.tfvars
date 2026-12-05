# Copy to terraform.tfvars (gitignored) and fill in.

# From the "oidc-debug" workflow's output (Actions tab -> oidc-debug -> Run workflow).
github_sub_prefix = "repo:YOUR_USER@1234567/platform-stack@7654321"

# Budget alerts. Remove the line to skip the budget.
alert_email        = "you@example.com"
monthly_budget_usd = 20

# One image repository per service you plan to run.
ecr_repositories = ["hbsvc"]
