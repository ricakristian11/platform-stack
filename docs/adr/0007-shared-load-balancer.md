# 0007. One load balancer per environment, services as a manifest

**Status:** Accepted

## Context

The service module used to create its own load balancer. An Application
Load Balancer costs about $16.50 a month before traffic, plus its public
addresses: more than the Fargate task behind it. Running four small projects
that way would spend most of the bill on four idle load balancers.

## Decision

- `modules/cluster` owns one ECS cluster and one load balancer per
  environment. Its listener's default action is a fixed `404`: a request no
  service has claimed never reaches a backend.
- `modules/service` attaches to that listener with one rule (by path, host,
  or both) and owns everything else a service needs.
- An environment's services are a typed map in `environment.auto.tfvars`.
  Adding a project is a block in that file; the environment instantiates the
  service module once per entry.
- Rule priorities are explicit and must be unique (validated at plan time).

## Consequences

- A second project costs roughly one more Fargate task.
- Services share a failure domain: the load balancer, the cluster and the
  security group. Acceptable for personal projects; the first service that
  needs isolation gets its own environment.
- With HTTPS, one certificate must cover every hostname the environment
  serves (a wildcard, or one with alternative names).
- Target groups use a name prefix and `create_before_destroy`, so changing a
  service's port replaces the group without a name clash or downtime.

## Alternatives considered

- **A load balancer per service.** Simplest module; rejected on cost.
- **API Gateway + VPC link, or CloudFront in front.** Cheaper at very low
  traffic, but a different architecture with its own moving parts.
- **Automatic priorities from map order.** Adding a service would renumber
  existing rules and can collide mid-apply.
