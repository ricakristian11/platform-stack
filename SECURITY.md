# Security

## Reporting a problem

Please report vulnerabilities privately: **Security → Report a vulnerability**
on this repository (GitHub private vulnerability reporting). Do not open a
public issue for anything that could be exploited.

This is a personal project maintained by one person. Expect an
acknowledgement within a week.

## Threat model in one page

What this repository protects, from whom, and how.

| Threat | Control |
|---|---|
| Stolen long-lived cloud credentials | There are none. CI uses GitHub OIDC; each role session lasts at most an hour. |
| Another repository (or a fork, or a repo that later reuses this name) assuming the roles | Trust policies match the full token subject, including this repository's numeric owner and repository IDs. No wildcards. Tested in `bootstrap/tests`. |
| A pull request changing infrastructure | Pull requests can only assume the plan role, which is read-only. Fork and Dependabot pull requests get no credentials at all. |
| A branch other than `main` deploying | The apply role trusts only jobs in the `dev` and `production` GitHub environments, and both environments accept deployments from `main` only. |
| Applying something other than what was reviewed | `deploy` shows a plan made with the read-only role; the apply job re-plans and stops if the result differs. `production` waits for a reviewer. |
| CI escalating its own privileges | It can create roles only with the permissions boundary attached, attach only the ECS execution policy, pass roles only to ECS tasks and VPC flow logs, and is explicitly denied every IAM action on its own roles, the OIDC provider, the project's policies and any role's boundary. |
| CI destroying the thing that makes it CI | The state bucket, OIDC provider, roles and image repositories live in `bootstrap/`, which CI cannot write (see the 2026-09-16 postmortem). |
| Secrets leaking through Terraform state, plans or logs | Generated secrets use ephemeral resources and write-only arguments; no CI role has `secretsmanager:GetSecretValue`; containers receive secrets from Secrets Manager at start-up. |
| A compromised third-party action or tool | Actions are pinned to commit SHAs, tools are downloaded with checksum verification, providers are locked, and workflows start with no permissions and request them per job. |
| A tampered or silently replaced image | ECR tags are immutable and scanned on push; environments deploy by digest; the image is scanned before credentials are requested. |
| Lateral movement from a container | Tasks accept traffic only from the load balancer, send only on 443, run with a read-only root filesystem and no Linux capabilities, with ECS Exec off. Task roles are empty unless given a policy, and are capped by the boundary. |
| Account details leaking through public logs | The account ID is masked in logs and stripped from plans before they are posted; state Terraform could not save is copied to the private bucket, never uploaded as a public artifact. |
| Runaway cost | Nightly destroy of dev, a budget with actual and forecast alerts, one rolling drift issue per environment. |

`bootstrap/` is applied by a human with administrator credentials. Protect
that account: MFA on the root user and on your own identity, no root access
keys, and short-lived credentials (IAM Identity Center or `aws login`) rather
than access keys in `~/.aws/credentials`.

## Accepted risks

Each of these is a scanner finding or a known gap left open on purpose.
HIGH and CRITICAL findings are annotated next to the resource they apply to.

| Finding | Why it is accepted | What would change the answer |
|---|---|---|
| Load balancer is internet-facing | Serving the internet is its purpose. `alb_ingress_cidrs` narrows it. | n/a |
| Plain-HTTP listener | Needed to redirect to HTTPS; an environment without a certificate has no TLS to offer. prod warns on every plan until one is set. | A domain: set `certificate_domain`. |
| Task egress to `0.0.0.0/0` on 443 | Without a NAT gateway or VPC endpoints, AWS APIs are reached on public endpoints. The port list is the control. | Private subnets with VPC endpoints (ADR-0001). |
| S3, ECR and log groups use AWS-managed encryption, not customer-managed KMS keys | A CMK adds cost and a key policy to maintain; state holds no secrets by design. | Compliance requirements, or sharing the account. |
| No access logging on the state bucket or load balancer | Both need another bucket and add noise at this scale. CloudTrail records management events. | Anything multi-user or production-critical. |
| Container Insights off | Billed per metric. | When there is something to alert on. |
| VPC flow logs off in dev | dev lives for hours. They are on in prod (14 days). | n/a |
| No `HEALTHCHECK` in the Dockerfile | The image has no shell or curl by design; the load balancer performs the health check. | n/a |
| One AWS account for dev and prod | Simplicity. Naming, state and VPCs separate them; an account boundary would be stronger. | The first time prod matters. |
| No WAF | A fixed monthly cost with nothing behind it worth targeting yet. | Public traffic to anything with a login. |
| A plan runs code from the pull request | Terraform can execute external programs during a plan, so a pull request author could run code with the plan role. That role is read-only, cannot read secret values, and is only offered to branches of this repository. | More than one person with write access. |

## Supported versions

Only the latest release is maintained.
