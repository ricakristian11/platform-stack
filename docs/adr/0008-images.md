# 0008. Images outlive environments: immutable version tags, deployed by digest

**Status:** Accepted

## Context

The image repository used to be part of the application stack, with
`force_delete` on and a tag hard-coded in the module call. Destroying the
stack deleted every image. The next apply then created a service whose
tasks could never start, and reported success
([postmortem](../postmortems/2026-10-20-idle-stack-and-alert-fatigue.md)).

## Decision

- Repositories are created in `bootstrap/`, one per service, under the
  `platform-stack/` namespace. Destroying an environment does not touch them.
- Tags are immutable and are the service's version (`app/VERSION`). The
  `image` workflow publishes a version once; to release again, bump it.
- Environments name a tag in their manifest. At plan time a data source
  resolves the tag to its digest and the task definition uses the digest.
  If the image does not exist, **the plan fails**.
- The service waits for a steady state, with the deployment circuit breaker
  on: an image that cannot start fails the apply and rolls back.
- Images are scanned before the workflow asks for credentials, and again by
  ECR on push.

## Consequences

- "Which code is running?" has one answer: the digest in the task
  definition, resolved from a tag that cannot move.
- Shipping is two reviewed steps: publish the image, then change the tag in
  an environment. It cannot be done in one pull request, because the plan
  for the second needs the image from the first.
- The lifecycle policy keeps the newest 10 images per repository. An
  environment pinned to something older would fail its next plan, loudly.

## Alternatives considered

- **Mutable `latest`.** No record of what ran when; rollbacks are guesses.
- **Git SHA tags.** Precise, but unreadable in a manifest and unknown until
  after the merge. Version tags carry the SHA as an image label instead.
- **Build and deploy in one workflow.** Fewer steps; couples every code
  change to an infrastructure change and removes the review of what is
  being promoted.
