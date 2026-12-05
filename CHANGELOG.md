# Changelog

## v1.0.0 (unreleased)

A restructure from one root and one all-powerful CI role into layers, with
the security and cost controls the earlier versions lacked.

### Added

- `bootstrap/` layer, applied by a human: state bucket (versioned, TLS-only,
  no public access), GitHub OIDC provider, three CI roles, a permissions
  boundary, ECR repositories and a budget.
- Three CI roles with exact-match trust: `plan` (read-only), `apply`
  (fenced, environment-gated) and `push` (images only). An explicit deny
  keeps CI from ever modifying its own identity.
- `envs/dev` and `envs/prod` with separate state and VPCs.
- `modules/cluster`: one shared load balancer per environment, default
  action 404, optional HTTPS with a redirect from HTTP.
- `modules/service` rewritten to run any number of services from a manifest:
  routing by path or host, hardened containers, Fargate size validation,
  generated secrets that never enter state.
- Network hardening: emptied default security group, load balancer egress
  limited to the task ports, task egress limited to 443, optional flow logs.
- Workflows: `deploy` (plan, review, apply exactly that plan), `ttl-dev`
  (nightly destroy), `drift` (one rolling issue per environment), `image`
  (build, test, scan, publish) and `oidc-debug`.
- The example service `app/` (Go, standard library only) with tests.
- Mocked Terraform tests for every layer, including assertions on the real
  IAM policy documents.
- ADRs, two postmortems, runbooks, `SECURITY.md`.

### Changed

- CI no longer applies on push to `main`. Changes are deployed on purpose.
- Images are deployed by digest, resolved at plan time; a missing image
  fails the plan.
- Applies wait for a healthy service and fail if the deployment rolls back.
- Third-party actions updated and pinned to commit SHAs; workflows start
  with no permissions.
- The Trivy scan now fails the build on HIGH and CRITICAL findings.
- State keys are per environment (`platform-stack/<env>/…`), and the bucket
  name is supplied at init time instead of being committed.

### Removed

- The single CI role and the `AWS_ROLE_ARN` secret.
- The refresh-only drift job that opened a new issue every day.
- ECR from the environment stack (it now lives in `bootstrap/`).

## v0.2 (2026-09-15)

Modules for network and service; CI with OIDC, TFLint, Trivy and drift
detection.

## v0.1 (2026-09-10)

An ECS Fargate service behind an Application Load Balancer.
