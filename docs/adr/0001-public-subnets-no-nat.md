# 0001. Public subnets, no NAT gateway

**Status:** Accepted

## Context

Fargate tasks must reach ECR, CloudWatch Logs and Secrets Manager to start.
From private subnets that needs either a NAT gateway (about $33 a month
before any traffic, more than everything else here combined) or a set of
VPC interface endpoints (several, each billed hourly).

This platform runs personal projects. The largest fixed cost should not be
plumbing.

## Decision

Subnets are public and tasks are given public IP addresses. Reachability is
controlled by security groups instead of routing:

- tasks accept traffic only from the load balancer's security group, on the
  service ports;
- tasks may send only on TCP 443;
- subnets do not hand out public IPs by default; the ECS service asks for one.

## Consequences

- No NAT gateway charge. Each task costs one public IPv4 address (~$3.65 a month).
- A task has an internet-routable address. A mistake in the task security
  group would expose it directly, which is why that group has tests
  (`modules/network/tests`) and no rule that names a CIDR for ingress.
- Outbound traffic is not inspected and its destination is not restricted
  beyond the port.

## Alternatives considered

- **Private subnets + NAT gateway.** The conventional answer; rejected on cost.
- **Private subnets + VPC endpoints.** Better isolation and no per-GB NAT
  charge. The right next step once something here is worth the monthly fee;
  the change is contained in `modules/network` and one flag on the service
  (`assign_public_ip`).
