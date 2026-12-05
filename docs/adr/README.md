# Architecture decision records

One page each: the situation, the decision, what it costs, and what was
considered instead. A decision that is later reversed gets a new record that
supersedes the old one; old records are not edited.

| # | Decision | Status |
|---|---|---|
| [0001](0001-public-subnets-no-nat.md) | Public subnets, no NAT gateway | Accepted |
| [0002](0002-s3-state-native-locking.md) | S3 state with native locking; bucket name by convention | Accepted |
| [0003](0003-bootstrap-layer.md) | CI identity lives in a human-applied bootstrap layer | Accepted |
| [0004](0004-ci-roles.md) | Three CI roles, exact trust, a permissions boundary and an explicit deny | Accepted |
| [0005](0005-secrets-out-of-state.md) | Secrets never enter state; CI cannot read them | Accepted |
| [0006](0006-directory-per-environment.md) | A directory per environment; prod pins releases | Accepted |
| [0007](0007-shared-load-balancer.md) | One load balancer per environment, services as a manifest | Accepted |
| [0008](0008-images.md) | Images outlive environments: immutable version tags, deployed by digest | Accepted |
