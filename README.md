# platform-stack

[![terraform](https://github.com/ricakristian11/platform-stack/actions/workflows/terraform.yml/badge.svg)](https://github.com/ricakristian11/platform-stack/actions/workflows/terraform.yml)

A small platform for running containers on AWS: ECS Fargate services behind
one shared load balancer per environment, defined in Terraform and operated
entirely from GitHub Actions with no stored cloud credentials.

It is built to run a handful of personal projects cheaply and safely, and to
show how the same things are done at work: least-privilege CI, separate
environments, secrets kept out of state, cost guardrails, and a written
record of decisions and incidents.

- **Add a project** by adding one block to a file. It shares the load balancer, so it costs one more Fargate task.
- **Nothing changes infrastructure except a reviewed plan.** Pull requests can only read.
- **dev destroys itself every night.** A forgotten environment costs hours, not weeks.

## Contents

- [Architecture](#architecture)
- [Repository layout](#repository-layout)
- [First-time setup](#first-time-setup)
- [Day to day](#day-to-day)
- [Security model](#security-model)
- [Cost](#cost)
- [Testing](#testing)
- [Releasing](#releasing)
- [Decisions, incidents and runbooks](#decisions-incidents-and-runbooks)
- [Limits and next steps](#limits-and-next-steps)

## Architecture

```mermaid
flowchart LR
  user([Internet]) -->|80 / 443| alb

  subgraph env["One environment (dev or prod): its own VPC and state file"]
    alb["Application Load Balancer<br/>default action: 404"]
    alb -->|"rule: /*"| svc1["ECS Fargate service<br/>hbsvc"]
    alb -->|"rule: /notes/*"| svc2["ECS Fargate service<br/>your next project"]
    sm[("Secrets Manager")] -. "at task start" .-> svc1
    svc1 --> logs[("CloudWatch Logs")]
    svc2 --> logs
  end

  subgraph boot["bootstrap: applied by a human, never by CI"]
    state[("S3 state bucket<br/>versioned, TLS only")]
    ecr[("ECR<br/>immutable tags")]
    roles["OIDC provider + 3 CI roles<br/>+ permissions boundary"]
    budget["Budget alerts"]
  end

  ecr -. "image by digest" .-> svc1

  subgraph gh["GitHub Actions (OIDC, no stored keys)"]
    pr["pull request / main"] -->|"plan role: read-only"| state
    deploy["deploy / ttl<br/>(GitHub environment)"] -->|"apply role: fenced"| env
    image["image workflow<br/>(main only)"] -->|"push role"| ecr
  end
```

Three layers, three blast radii:

| Layer | What it holds | Who applies it |
|---|---|---|
| `bootstrap/` | state bucket, GitHub OIDC provider, CI roles, permissions boundary, ECR, budget | you, locally, with admin credentials |
| `envs/dev`, `envs/prod` | VPC, load balancer, ECS cluster, services, secrets | GitHub Actions (`deploy` workflow) |
| `modules/` | `network`, `cluster`, `service`: the logic both environments share | (called by the environments) |

## Repository layout

```
bootstrap/                  state bucket, OIDC, CI roles, ECR, budget
envs/
  dev/                      thin root: backend + module calls + dev values
    environment.auto.tfvars the deploy manifest: what runs in dev, and how
  prod/                     same shape, prod values, advisory checks
modules/
  network/                  VPC, public subnets, security groups, optional flow logs
  cluster/                  ECS cluster + shared load balancer (+ optional HTTPS)
  service/                  one container: routing rule, task, roles, secrets
app/                        hbsvc, the example service (Go, standard library only)
.github/
  workflows/                terraform, deploy, ttl, drift, image, oidc-debug
  actions/terraform-init/   assume role + init, shared by every workflow
docs/
  adr/                      why it is built this way
  postmortems/              what went wrong, and what changed because of it
  runbooks/                 what to do when something breaks
scripts/github-setup.sh     one-time GitHub settings
Makefile                    wrappers: `make help`
```

## First-time setup

About 30 minutes. You do steps 1 to 6 once.

### What you need

- An AWS account and credentials with administrator access **on your own machine** (used only for `bootstrap/`).
- [Terraform](https://developer.hashicorp.com/terraform/install) 1.11 or newer (CI pins 1.15.9), the [AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) v2, the [GitHub CLI](https://cli.github.com/), `make`, and Docker.
- This repository on GitHub, with you as admin.

```bash
aws sts get-caller-identity   # the account you expect?
gh auth status                # logged in?
terraform version
```

Everything below assumes `us-east-1`. To use another region, change `REGION`
in the `Makefile`, `AWS_REGION` in the workflows, and `region` in
`bootstrap/` and `envs/*/variables.tf`.

### 1. Lock the provider versions

Lock files pin the exact provider builds CI is allowed to use. CI refuses to
run without them.

```bash
make lock
git add bootstrap/.terraform.lock.hcl envs/*/.terraform.lock.hcl
git commit -m "chore: provider lock files"
make test         # optional: validate + mocked tests for every layer
make check        # optional: everything CI checks (also needs tflint and trivy)
```

Push the branch and open a pull request. `checks` and `app` should pass. The
`plan` jobs are skipped until step 5 switches AWS on.

### 2. Find out who GitHub says you are

AWS will trust this repository by the exact identity in its OIDC token. Read
it from a real token instead of guessing the format.

Merge the pull request, then:

```bash
gh workflow run oidc-debug.yml
sleep 5
RUN="$(gh run list --workflow oidc-debug.yml --limit 1 --json databaseId --jq '.[0].databaseId')"
gh run watch "$RUN"
gh run view "$RUN" --log | grep -o 'github_sub_prefix = .*' | tail -n1
```

You get one line, for example
`github_sub_prefix = "repo:you@1234567/platform-stack@7654321"`.

### 3. Create the bootstrap layer

```bash
cp bootstrap/example.tfvars bootstrap/terraform.tfvars   # gitignored
# edit bootstrap/terraform.tfvars: paste the prefix, set your alert email
```

**Brand-new account** (no state bucket yet):

```bash
make bootstrap-create
```

This creates the bucket using local state, then moves that state into the
bucket. When `make bootstrap-plan` says "No changes", you can delete
`bootstrap/terraform.tfstate*`.

**The state bucket and GitHub OIDC provider already exist** (for example from
v0.2 of this repo): adopt them instead of creating them.

```bash
make bootstrap-init
cd bootstrap
sed "s/ACCOUNT_ID/$(aws sts get-caller-identity --query Account --output text)/" \
  adopt.tf.example > adopt.tf
terraform plan      # expect "2 to import" and nothing to destroy
terraform apply
rm adopt.tf
cd ..
```

The plan also adds the new roles, policies, ECR repository and budget, and
(re)applies the bucket's versioning, encryption, public access block and
TLS-only policy. See [Coming from v0.2](#coming-from-v02) for the old role.

Either way, finish by checking what each role trusts:

```bash
terraform -chdir=bootstrap output trusted_subjects
```

### 4. Configure GitHub

```bash
scripts/github-setup.sh
```

It creates the `dev` and `production` environments (both restricted to
`main`; `production` needs your approval for every deploy), makes workflow
tokens read-only by default, turns on secret scanning with push protection
and Dependabot alerts, and protects `main` (pull requests only, CI must
pass). Each step is also listed under [GitHub settings](#github-settings) if
you prefer the UI or a step reports that it could not be applied.

### 5. Hand GitHub the role names and switch AWS on

```bash
make gh-secrets
```

This stores the three role ARNs as repository secrets and sets the variable
`AWS_ENABLED=true`. That variable is the kill switch: set it to anything else
and no workflow will ask AWS for credentials.

### 6. Publish the example image

```bash
gh workflow run image.yml
gh run watch
```

It builds `app/`, runs its tests, scans the image, and pushes
`platform-stack/hbsvc:<app/VERSION>` to ECR. (Without CI: `make image`.)

### 7. Deploy dev

```bash
gh workflow run deploy.yml -f environment=dev -f action=apply
gh run watch
```

The run summary shows the plan, then the URL. The apply waits until the
service is healthy behind the load balancer and fails if it is not.

```bash
make output ENV=dev
curl -s "$(terraform -chdir=envs/dev output -raw url)/health"   # {"status":"ok"}
```

### 8. Prove the secret is not in state

The service gets a generated `API_TOKEN`. Its value should exist in Secrets
Manager and nowhere in Terraform state.

```bash
URL="$(terraform -chdir=envs/dev output -raw url)"
TOKEN="$(aws secretsmanager get-secret-value \
  --secret-id platform-stack-dev/hbsvc/API_TOKEN --query SecretString --output text)"

curl -s -o /dev/null -w '%{http_code}\n' "$URL/admin/ping"                     # 401
curl -s -H "Authorization: Bearer $TOKEN" "$URL/admin/ping"                     # {"pong":"authenticated"}
terraform -chdir=envs/dev state pull | grep -c "$TOKEN" || true                  # 0
unset TOKEN
```

### 9. Tear dev down (or let the night do it)

```bash
gh workflow run deploy.yml -f environment=dev -f action=destroy
```

The `ttl-dev` workflow does this every night at 05:17 UTC regardless.

### 10. prod, when you want it

```bash
gh workflow run deploy.yml -f environment=prod -f action=apply
```

The plan job runs, then the apply job waits for your approval in the Actions
UI. Read the plan in the run summary first. Every prod plan prints two
warnings until you act on them: prod is serving plain HTTP, and its services
run a single task ([`envs/prod/checks.tf`](envs/prod/checks.tf)).

### Coming from v0.2

v0.2 kept everything in one root with one all-powerful CI role.

1. **Check the old stack is gone.** The old state key was `platform-stack/v0.1/terraform.tfstate`.
   ```bash
   aws elbv2 describe-load-balancers --query 'LoadBalancers[].LoadBalancerName' --output text   # empty
   aws ecs list-clusters --query clusterArns --output text                                     # empty
   ```
2. **Adopt the bucket and OIDC provider** as in step 3. Your old local bootstrap directory is no longer needed, and its local state still claims the bucket, so never run Terraform in it again. Move it somewhere outside any repository and delete it once `make bootstrap-plan` shows no changes.
3. **Delete the old role** once the new workflows are green:
   ```bash
   ROLE=platform-stack-github-actions
   for p in $(aws iam list-attached-role-policies --role-name "$ROLE" --query 'AttachedPolicies[].PolicyArn' --output text); do
     aws iam detach-role-policy --role-name "$ROLE" --policy-arn "$p"
   done
   for p in $(aws iam list-role-policies --role-name "$ROLE" --query 'PolicyNames[]' --output text); do
     aws iam delete-role-policy --role-name "$ROLE" --policy-name "$p"
   done
   aws iam delete-role --role-name "$ROLE"
   gh secret delete AWS_ROLE_ARN
   ```
4. **Close the old drift issues**: `gh issue list --search "Drift detected in:title" --json number --jq '.[].number' | xargs -I{} gh issue close {} --reason "not planned"`.
5. A budget you created in the console is separate from the one Terraform now manages (`platform-stack-monthly`). Delete the console one, or leave `alert_email` unset to keep it.

### GitHub settings

What `scripts/github-setup.sh` does, for the UI:

| Setting | Where |
|---|---|
| Environments `dev` and `production`: deployment branches = `main` only | Settings → Environments |
| `production`: required reviewer = you; "prevent self-review" off | Settings → Environments → production |
| Workflow permissions: read-only; Actions may not approve pull requests | Settings → Actions → General |
| Secret scanning + push protection | Settings → Code security |
| Dependabot alerts + security updates; private vulnerability reporting | Settings → Code security |
| Ruleset on `main`: require a pull request, require checks `checks` and `app`, block force-push and deletion | Settings → Rules → Rulesets |

Worth setting by hand as well: Settings → Actions → General → "Require
approval for all external contributors" before fork pull requests run.

## Day to day

### Add another project

1. Add its image repository: in `bootstrap/terraform.tfvars`, `ecr_repositories = ["hbsvc", "notes"]`, then `make bootstrap-apply`.
2. Push an image tagged with a version to `<account>.dkr.ecr.<region>.amazonaws.com/platform-stack/notes`.
3. Add a block to `services` in `envs/dev/environment.auto.tfvars`:
   ```hcl
   notes = {
     image_tag     = "0.1.0"
     priority      = 90             # lower wins: /notes/* is matched before /*
     path_patterns = ["/notes/*"]   # and/or host_headers = ["notes.example.com"]
     port          = 3000
   }
   ```
4. Open a pull request. The plan shows the new target group, rule, task definition and service. Merge, then run `deploy`.

Every option (`cpu`, `memory`, `desired_count`, `environment`,
`generated_secrets`, `external_secrets`, `health_check_path`,
`cpu_architecture`, `readonly_root_filesystem`) is documented in
[`envs/dev/variables.tf`](envs/dev/variables.tf) and
[`modules/service`](modules/service/README.md). The container must listen on
a port above 1023 and answer `200` on its health check path. Its root
filesystem is read-only unless you say otherwise.

### Ship a new version of a service

1. Change the code and bump `app/VERSION`. Merge. The `image` workflow publishes the new tag.
2. Change `image_tag` in `envs/dev/environment.auto.tfvars`. Pull request, merge, `deploy` to dev.
3. Promote: make the same one-line change in `envs/prod/environment.auto.tfvars`.

The plan resolves the tag to an image digest and fails if the image does not
exist, so a deploy cannot "succeed" with tasks that will never start.

### Rotate secrets

Bump `secret_version` in the environment's `environment.auto.tfvars` (pull request, deploy). Every
generated secret gets a new value and the services restart with it. See
[docs/runbooks/secrets.md](docs/runbooks/secrets.md).

### HTTPS with your own domain

1. Request a certificate (free) and validate it by DNS:
   ```bash
   aws acm request-certificate --domain-name app.example.com --validation-method DNS \
     --query CertificateArn --output text
   aws acm describe-certificate --certificate-arn <arn> \
     --query 'Certificate.DomainValidationOptions[].ResourceRecord'
   # create that CNAME at your DNS provider, then:
   aws acm wait certificate-validated --certificate-arn <arn>
   ```
2. Tell the environment which certificate to use, by its domain. In `envs/prod/environment.auto.tfvars` add `certificate_domain = "app.example.com"` (the certificate's primary name; `"*.example.com"` for a wildcard certificate).
3. Route by hostname: in the same file, give the service `host_headers = ["app.example.com"]`.
4. Deploy, then point DNS at the load balancer: a CNAME from `app.example.com` to the `alb_dns_name` output (for a bare domain, use your provider's ALIAS/ANAME record).

The load balancer then serves TLS 1.2 and 1.3 on 443 and redirects port 80
to it.

### Keep dev private, or keep it up

- Only you can reach dev: add `alb_ingress_cidrs = ["<your-ip>/32"]` to `envs/dev/environment.auto.tfvars`. The file is public, so that address will be too.
- Keep dev overnight: `gh variable set DEV_TTL --body off` (and `gh variable delete DEV_TTL` when you are done).

### Cut CI off from AWS

```bash
gh variable set AWS_ENABLED --body false
```

No workflow will request credentials until you set it back to `true`. See
[docs/runbooks/ci-credentials-compromised.md](docs/runbooks/ci-credentials-compromised.md).

### Local commands

```bash
make help
make plan ENV=prod      # read-only; uses your own credentials
make test               # every root and module, mocked: no AWS needed
```

## Security model

No long-lived AWS credentials exist. GitHub Actions presents a short-lived
OIDC token; AWS decides what that token may become.

| Role | Can be assumed from | Can do |
|---|---|---|
| `platform-stack-github-plan` | pull requests and `main` of this repository | Describe/Get/List the project's resources and read environment state. Its only write is state lock files. |
| `platform-stack-github-apply` | jobs running in the `dev` or `production` GitHub environment | Create, change and destroy the stack: listed actions only, one region, project-named resources. |
| `platform-stack-github-push` | `main` | Push images to `platform-stack/*` repositories. |

The controls, and where each one lives:

- **Exact-match trust.** Every trust policy lists full token subjects with the repository's numeric IDs. No wildcards. ([`bootstrap/ci-roles.tf`](bootstrap/ci-roles.tf))
- **Environment gates.** The apply role only trusts environment jobs; both environments deploy from `main` only; `production` needs a reviewer.
- **Apply what was reviewed.** `deploy` plans with the read-only role, shows the plan, and the apply job refuses to continue if its own plan differs from the one shown.
- **Permissions boundary.** CI can create IAM roles only if they carry `platform-stack-task-boundary`, and can attach only the ECS execution policy. It cannot mint a role more powerful than a task is allowed to be.
- **Explicit deny.** CI can never modify its own roles, the OIDC provider, the boundary, or any role's boundary, whatever is allowed elsewhere.
- **CI cannot read secret values.** No CI role has `secretsmanager:GetSecretValue`. Generated secrets use ephemeral resources and write-only arguments, so they are not in state or plan files either.
- **Bootstrap is out of reach.** The apply role can write `platform-stack/*` state keys, not `bootstrap/*`.
- **Forks and Dependabot get no credentials.** Their pull requests run the credential-free checks only.
- **Supply chain.** Third-party actions are pinned to commit SHAs; downloaded tools are checksum-verified; provider versions are locked; images are deployed by digest from immutable tags; Dependabot proposes updates.
- **Network.** Tasks accept traffic only from the load balancer's security group, send only on port 443, and the VPC's default security group is emptied.
- **Containers.** Read-only root filesystem, all capabilities dropped, ECS Exec off. The example image runs as a non-root user and has no shell.
- **Public logs stay clean.** The account ID is masked in logs and removed from plans before they are posted. State that Terraform could not save goes to the private bucket, not to a public workflow artifact.

The automated tests assert most of the above against the real policy
documents (`bootstrap/tests`), so loosening a role fails CI.

What is deliberately *not* done, and why, is in [SECURITY.md](SECURITY.md).

## Cost

Approximate `us-east-1` list prices; check the AWS pricing pages before
relying on them.

| Item | Rate | If left on all month |
|---|---|---|
| Load balancer | $0.0225/hour + capacity units | ~$16.50 |
| Load balancer public IPv4 (one per AZ, two AZs) | $0.005/hour each | ~$7.30 |
| One service: Fargate 0.25 vCPU / 0.5 GB | ~$0.0123/hour | ~$9 |
| One service: task public IPv4 | $0.005/hour | ~$3.65 |
| One generated secret | $0.40/month | $0.40 |
| Logs | $0.50/GB ingested | pennies at this scale |
| NAT gateway | not used | $0 (would be ~$33) |

- An always-on environment with one service is roughly **$37/month**; each extra service on the same load balancer adds roughly **$13**. Separate load balancers per project would add ~$24 each.
- dev with the nightly TTL, used a couple of hours a day, is roughly **$3/month**.
- The brake is the TTL workflow. The budget (`bootstrap/budget.tf`) is the seatbelt: billing data lags by hours, so its alerts arrive after the money is spent.

## Testing

`make test` (and the `checks` job) runs, with no AWS credentials:

| Suite | What it proves |
|---|---|
| `bootstrap/tests` | trust policies are exact; plan role is read-only; no CI role can read secrets; apply role is fenced, bounded and explicitly denied its own identity; policies fit IAM size limits; state bucket and ECR are locked down |
| `modules/network/tests` | subnets spread across AZs; tasks reachable from the load balancer only; egress limited; HTTPS and ingress narrowing work; bad input is rejected |
| `modules/cluster/tests` | default action is 404; a certificate adds HTTPS and turns HTTP into a redirect; TLS policy floor |
| `modules/service/tests` | container hardening; Fargate size validation; routing; secrets go through Secrets Manager by ARN and never as plain environment variables; roles carry the boundary |
| `envs/*/tests` | the whole environment plans with several services; prod's advisory checks fire |
| `app/` | health, routing, the token check (including the empty-token case), security headers, and that logs never contain the token |

These use Terraform's mocked providers, so they test the configuration's
logic, not AWS's behaviour. The first real `deploy` of an environment is the
integration test; the apply waits for a healthy service and fails otherwise.

Also on every pull request: `terraform fmt`, `validate`, TFLint with the AWS
ruleset, a Trivy configuration scan and image scan (HIGH and CRITICAL fail
the build), up-to-date module docs, and `actionlint` on the workflows.

## Releasing

Releases let prod run a fixed version of the modules while dev follows `main`.

```bash
git switch main && git pull
git tag -a v1.0.0 -m "v1.0.0"
git push origin v1.0.0
gh release create v1.0.0 --title "v1.0.0" --notes-file CHANGELOG.md --verify-tag
```

Then pin prod to it. In `envs/prod/main.tf`, change each module source from
`../../modules/<name>` to:

```hcl
source = "git::https://github.com/ricakristian11/platform-stack.git//modules/<name>?ref=v1.0.0"
```

Open a pull request: the prod plan should show no changes. From then on,
promoting module changes to prod is a one-line change of `ref`
([ADR-0006](docs/adr/0006-directory-per-environment.md)).

## Decisions, incidents and runbooks

**Decisions** ([docs/adr](docs/adr))

| # | Decision |
|---|---|
| [0001](docs/adr/0001-public-subnets-no-nat.md) | Public subnets, no NAT gateway |
| [0002](docs/adr/0002-s3-state-native-locking.md) | S3 state with native locking; bucket name by convention |
| [0003](docs/adr/0003-bootstrap-layer.md) | CI identity lives in a human-applied bootstrap layer |
| [0004](docs/adr/0004-ci-roles.md) | Three CI roles, exact trust, a permissions boundary and an explicit deny |
| [0005](docs/adr/0005-secrets-out-of-state.md) | Secrets never enter state; CI cannot read them |
| [0006](docs/adr/0006-directory-per-environment.md) | A directory per environment; prod pins releases |
| [0007](docs/adr/0007-shared-load-balancer.md) | One load balancer per environment, services as a manifest |
| [0008](docs/adr/0008-images.md) | Images outlive environments: immutable version tags, deployed by digest |

**Incidents** ([docs/postmortems](docs/postmortems))

- [2026-09-16: a CI destroy removed CI's own identity](docs/postmortems/2026-09-16-ci-destroy-removed-own-identity.md)
- [2026-10-20: an idle stack and 26 ignored alerts](docs/postmortems/2026-10-20-idle-stack-and-alert-fatigue.md)

**Runbooks** ([docs/runbooks](docs/runbooks))

- [A deploy failed](docs/runbooks/deploy-failed.md)
- [The site returns 503, 404 or times out](docs/runbooks/site-errors.md)
- [A job cannot assume its role](docs/runbooks/oidc-assumerole-denied.md)
- [CI gets AccessDenied](docs/runbooks/ci-access-denied.md)
- [The state lock is stuck](docs/runbooks/terraform-state-lock-stuck.md)
- [Terraform could not save state](docs/runbooks/terraform-errored-tfstate.md)
- [A drift issue is open](docs/runbooks/drift-issue-open.md)
- [Secrets: rotate, restore, re-create](docs/runbooks/secrets.md)
- [CI credentials may be compromised](docs/runbooks/ci-credentials-compromised.md)

## Limits and next steps

Honest edges of this design:

- **One AWS account.** dev and prod are separated by VPC, state and naming, not by an account boundary. Separate accounts are the biggest single improvement available.
- **Scheduled workflows stop** if a public repository has no activity for 60 days. GitHub emails you first; re-enable `ttl-dev` and `drift` in the Actions tab.
- **No WAF, no load balancer access logs, no autoscaling, no alarms.** Each is a reasonable next step once something here matters to other people.
- **Tasks have public IPs** (reachable only from the load balancer). Private subnets with VPC endpoints are the next step up ([ADR-0001](docs/adr/0001-public-subnets-no-nat.md)).
- **The image pipeline builds one service.** Other projects push their own images to their ECR repositories; signing and provenance are not set up.
