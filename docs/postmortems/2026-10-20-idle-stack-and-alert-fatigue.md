# An idle stack and 26 ignored alerts

**Date:** 2026-09-16 to 2026-10-20 (found) · **Severity:** low (cost only) · **Status:** resolved

> **To confirm before relying on the details.** Two parts of this account are
> the most likely explanation rather than verified fact, and two numbers are
> missing. They are marked *(unverified)* and listed under
> [Open questions](#open-questions).

## Summary

After the stack was destroyed on the night of September 15, it came back.
It then sat idle for about five weeks. A drift-detection job noticed
something every weekday and opened an issue each time: 26 issues, none of
them read, because every one said the same uninformative thing. The idle
stack was found on October 20 during a review of the repository, not by any
alert.

## Impact

- A load balancer and its public addresses ran unused from September 16.
- Cost: about $10 had been billed by October 20 *(owner's estimate; exact
  figure to confirm)*.
- 26 open issues of noise in a public repository.
- No user impact: nothing was being served.

## Timeline (US Eastern)

- **Sep 15, late evening.** The stack is destroyed by hand after a failed CI
  destroy ([previous postmortem](2026-09-16-ci-destroy-removed-own-identity.md)).
  The image repository is part of the stack and has `force_delete` on, so
  the images go with it.
- **Sep 16, 00:03.** A commit is pushed to `main`. The `terraform` workflow
  runs `terraform apply -auto-approve` on every push to `main`. State is
  empty, so the apply creates the whole stack again *(unverified: this is
  what the workflow was written to do; the run history would confirm it)*.
- **Sep 16 onward.** The task definition points at image tag `1.0`, which no
  longer exists. Tasks cannot pull it, so the service never becomes healthy
  *(unverified; consistent with how little was billed)*. Terraform had
  reported the apply as successful: it did not wait for the service.
- **Sep 16 to Oct 20, every weekday.** The `drift` job runs
  `plan -refresh-only -detailed-exitcode`, gets exit code 2, and opens a new
  issue titled "Drift detected <date>". 26 issues accumulate.
- **Oct 20.** The open issues are noticed during a repository review. Their
  existence shows the stack is up; their content shows nothing has actually
  drifted.
- **After Oct 20.** The stack is destroyed and the drift workflow disabled
  *(date to confirm)*.

## Root causes

**1. Infrastructure changed as a side effect of an unrelated push.** An
apply ran because code was merged, not because anyone decided to deploy. It
re-planned at apply time, so nobody saw what it was about to create.

**2. A destroy and a later apply could silently disagree about the image.**
Images lived inside the stack, the tag was hard-coded, and Terraform
considered the service "created" as soon as the API accepted it.

**3. The alert that fired was not worth reading.** `-refresh-only` reports
any attribute that differs from state, including ones AWS fills in after
creation (route lists, security group rule lists, empty tag maps). It was
"drift" every day from the first day. With a new issue per run and nothing
ever closed, the signal was indistinguishable from the noise within a week.

**4. Nothing bounded the lifetime of an environment.** The only control on
cost was a person remembering.

## Contributing factors

- Budget alerts were set, and were no help here: the spend was small. A
  budget measures money, hours later; it cannot notice that something exists
  that should not.
- The README said the stack was "destroyed between sessions". It was a habit
  described as a property.

## What went well

- It cost little, because the expensive part (the task) never ran.
- The stack was tagged and named consistently, so finding and removing it
  was quick.

## What went poorly

- Five weeks to detection, by accident.
- 26 alerts were produced and none acted on.

## Action items

| Action | Done in |
|---|---|
| No apply on push; deploys are started on purpose and apply a reviewed plan | [`deploy.yml`](../../.github/workflows/deploy.yml) |
| dev is destroyed every night regardless | [`ttl.yml`](../../.github/workflows/ttl.yml) |
| Images live outside the environments; `force_delete` off | [`bootstrap/ecr.tf`](../../bootstrap/ecr.tf), [ADR-0008](../adr/0008-images.md) |
| A missing image fails the plan | `data "aws_ecr_image"` in [`envs/dev/main.tf`](../../envs/dev/main.tf) |
| An apply waits for a healthy service and fails otherwise | `wait_for_steady_state` in [`modules/service`](../../modules/service/main.tf) |
| Drift means "an apply would change something", not "an attribute moved" | [`drift.yml`](../../.github/workflows/drift.yml) uses a normal plan |
| One rolling issue per environment, closed automatically when clean | [`drift.yml`](../../.github/workflows/drift.yml) |
| Budget defined in code, with a forecast alert | [`bootstrap/budget.tf`](../../bootstrap/budget.tf) |
| The README describes mechanisms, not habits | [README, Cost](../../README.md#cost) |

## Open questions

- [ ] Confirm from the Actions history that the Sep 16 push ran the `apply` job.
- [ ] Confirm from ECS service events that tasks failed to pull the image.
- [ ] Record the total billed for Sep 16 to the destroy date, from Billing.
- [ ] Record the date the stack was destroyed.

## Lessons

- An alert that fires every day is not an alert. Decide what action it asks
  for; if there is none, it should not fire.
- A brake has to work when nobody is paying attention. That is the whole job.
- "Apply succeeded" should mean "it works", not "the API said yes".
