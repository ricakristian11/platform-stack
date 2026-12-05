#!/usr/bin/env bash
# One-time GitHub settings for this repository. Safe to run again.
#
#   scripts/github-setup.sh              # the repository of the current directory
#   scripts/github-setup.sh owner/name   # or name it
#
# Needs the GitHub CLI, logged in as an admin of the repository (`gh auth status`).
# Every step is independent: if one cannot be applied, the script says so and
# carries on, and the README ("GitHub settings") has the same step for the UI.
set -euo pipefail

REPO="${1:-$(gh repo view --json nameWithOwner --jq .nameWithOwner)}"
ME="$(gh api user --jq .login)"
ME_ID="$(gh api user --jq .id)"
failed=0

step() { printf '\n==> %s\n' "$*"; }
try() {
  if ! "$@" > /dev/null; then
    echo "    !! could not apply this automatically; do it in the UI (see README, GitHub settings)"
    failed=$((failed + 1))
  fi
}

echo "Configuring ${REPO} as ${ME}"

step "Environment 'dev': deploys from main only"
try gh api --method PUT "repos/${REPO}/environments/dev" --input - <<JSON
{"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}
JSON

step "Environment 'production': deploys from main only, and ${ME} must approve each one"
try gh api --method PUT "repos/${REPO}/environments/production" --input - <<JSON
{"prevent_self_review":false,
 "reviewers":[{"type":"User","id":${ME_ID}}],
 "deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}
JSON

for env in dev production; do
  # Answers 422 when the rule already exists, which is fine.
  gh api --method POST "repos/${REPO}/environments/${env}/deployment-branch-policies" \
    -f name=main -f type=branch > /dev/null 2>&1 || true
done

step "Workflows get a read-only token by default and cannot approve pull requests"
try gh api --method PUT "repos/${REPO}/actions/permissions/workflow" \
  -f default_workflow_permissions=read -F can_approve_pull_request_reviews=false

step "Secret scanning with push protection"
try gh api --method PATCH "repos/${REPO}" --input - <<JSON
{"security_and_analysis":{
   "secret_scanning":{"status":"enabled"},
   "secret_scanning_push_protection":{"status":"enabled"}},
 "delete_branch_on_merge":true}
JSON

step "Dependabot alerts and security updates"
try gh api --method PUT "repos/${REPO}/vulnerability-alerts"
try gh api --method PUT "repos/${REPO}/automated-security-fixes"

step "Private vulnerability reporting"
try gh api --method PUT "repos/${REPO}/private-vulnerability-reporting"

step "Protect main: pull requests only, CI must pass, no force-push, no deletion"
rulesets="$(gh api "repos/${REPO}/rulesets" --jq '.[].name' 2> /dev/null || true)"
if grep -qx 'protect-main' <<< "$rulesets"; then
  echo "    ruleset 'protect-main' already exists; leaving it alone"
else
  try gh api --method POST "repos/${REPO}/rulesets" --input - <<JSON
{"name":"protect-main",
 "target":"branch",
 "enforcement":"active",
 "conditions":{"ref_name":{"include":["~DEFAULT_BRANCH"],"exclude":[]}},
 "rules":[
   {"type":"deletion"},
   {"type":"non_fast_forward"},
   {"type":"pull_request","parameters":{
      "required_approving_review_count":0,
      "dismiss_stale_reviews_on_push":false,
      "require_code_owner_review":false,
      "require_last_push_approval":false,
      "required_review_thread_resolution":false}},
   {"type":"required_status_checks","parameters":{
      "strict_required_status_checks_policy":false,
      "required_status_checks":[{"context":"checks"},{"context":"app"}]}}
 ]}
JSON
fi

echo
if [ "$failed" -eq 0 ]; then
  echo "Done. Check the result under Settings -> Environments, Rules and Code security."
else
  echo "Done, with ${failed} step(s) left for the UI (marked '!!' above)."
fi
