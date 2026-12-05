# A drift issue is open

An issue titled **"Drift: <env> differs from main"** means the weekday
`drift` job ran a plan and the plan was not empty: applying `main` would
change the environment. The issue body is that plan.

There is one issue per environment. It is updated while the difference
lasts and closed automatically by the first clean run.

## 1. Read the plan in the issue

| The plan shows | Cause | Fix |
|---|---|---|
| Changes that match a recent merge | Code was merged and not deployed | Run `deploy` for the environment |
| A value going back to what the code says (a tag removed, a rule restored, a count reset) | Someone changed it outside Terraform | Decide which is right. To keep the code: run `deploy`. To keep the manual change: put it in the code, merge, deploy. |
| A resource to be created that you thought existed | It was deleted outside Terraform | Run `deploy` to recreate it, after finding out why it went |
| A new task definition with no code change | An image tag now resolves to a different digest (should be impossible with immutable tags), or a provider upgrade changed a default | Investigate before deploying |
| The same change every day, even after deploying | A perpetual diff: a provider normalises a value differently from how it is written | Fix the configuration to match what the provider reads back. Do not ignore it: a permanent alert teaches you to ignore the real one. |

Who changed something by hand:

```bash
aws cloudtrail lookup-events --max-results 20 \
  --lookup-attributes AttributeKey=ResourceName,AttributeValue=<resource id or name> \
  --query 'Events[].[EventTime,Username,EventName]' --output table
```

## 2. Confirm

```bash
gh workflow run drift.yml
```

A clean run closes the issue with a link to itself.

## The job failed instead of opening an issue

A red `drift` run is an error (credentials, a provider failure), not drift.
Open the run log. Common: [oidc-assumerole-denied.md](oidc-assumerole-denied.md),
[ci-access-denied.md](ci-access-denied.md),
[terraform-state-lock-stuck.md](terraform-state-lock-stuck.md).

## The job has not run for a while

GitHub disables scheduled workflows in public repositories after 60 days
without repository activity. Re-enable `drift` and `ttl-dev` in the Actions
tab.

## Why not `plan -refresh-only`

It reports every attribute that differs from state, including ones AWS fills
in after creation. That produced a new "drift" issue every weekday for five
weeks ([postmortem](../postmortems/2026-10-20-idle-stack-and-alert-fatigue.md)).
A normal plan answers the useful question: would an apply change anything?
